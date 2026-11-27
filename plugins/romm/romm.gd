extends "res://scripts/plugins/rom_source_base.gd"
## RomM (romm.app) for CRT XR. Pair once with a code you approve in RomM; then
## choose Install on device on a game in RomM's web interface and it downloads
## into that console's folder in your ROM library, ready to play. RomM 5.4+.
## While a game or video plays only the claim runs (one small request every
## poll, which keeps the device listed in RomM): downloads wait, and one under
## way stops and starts again from the beginning when play ends.
##
## RomM's device API, as used here:
##   POST /api/auth/device/init, /api/auth/device/token   pairing: RomM shows the code's approval page
##   PUT  /api/devices/{id}                                {"capabilities": {"remote_install": true}}
##   POST /api/devices/{id}/installs/claim                 every poll: takes queued games and returns every
##                                                         request this device holds (it also keeps the
##                                                         device "online" in RomM's menu for 90 s)
##   GET  /api/roms/{id}, /api/roms/{id}/content/{name}    the game, and its file (a zip for several files)
##   PUT  /api/devices/{id}/installs/{request}             done, already_installed or failed (ends it)
const SCOPES := ["devices.read", "devices.write", "roms.read", "platforms.read"]
const NEEDED_SCOPES := ["devices.write", "roms.read"]
const HISTORY_LIMIT := 20
## Left free on the drive after a download.
const SPACE_MARGIN := 64 * 1024 * 1024
## RomM keeps at most 500 characters of a failure reason.
const REASON_LIMIT := 480

## Seconds between claims. RomM shows a device as online for 90 s after one.
var poll_seconds := 30.0
## Seconds between progress lines while a game downloads.
var progress_seconds := 0.5
## Shortest wait between pairing polls (RomM asks for 5 s; tests use less).
var min_pair_interval := 2.0
## {server, token, device_id, device_name, client_id, scopes, remote_install}
var state: Dictionary = {}
## Games handled, newest first: [{request_id, name, platform, status, reason, file, time}].
var history: Array = []
## Requests waiting their turn: [{request, name, platform}]. One downloads at a time.
var queue: Array = []
## The game downloading now ({} when none): a queue job plus dest, received, total.
var active: Dictionary = {}
## Request ids this run has taken on, so a claim (which returns them all again) adds each once.
var known: Dictionary = {}
var running := false
## Bumped by stop() and unpairing: loops and downloads of an older generation end quietly.
var generation := 0
var pair_generation := 0
var checking := false
## {state: "starting" | "waiting" | "error", user_code, link, short_link, message, device_code, interval, expires}
var pairing: Dictionary = {}
## The server's own report (GET /api/heartbeat): {state: "checking" | "ok" | "error", message}
var server_info: Dictionary = {}
var last_check := 0
var last_problem := ""

func setup(plugin_api) -> void:
	super.setup(plugin_api)
	var saved = read_json("state.json")
	if saved is Dictionary: state = saved
	var kept = read_json("history.json")
	if kept is Array: history = kept
	if str(state.get("client_id", "")).is_empty():
		state["client_id"] = Crypto.new().generate_random_bytes(16).hex_encode()
		save_state()

func entry_detail() -> String:
	if paired(): return "Paired with " + server()
	return "Pair with your RomM server, then send games from its web page"

# --- Lifecycle -------------------------------------------------------------

func start() -> void:
	running = true
	generation += 1
	if not server().is_empty(): check_server()
	if paired(): poll_loop(generation)

func stop() -> void:
	running = false
	generation += 1
	pair_generation += 1
	if pairing.get("state", "") != "error": pairing = {}
	# The request stays taken in RomM, so the next start's claim hands it back.
	if not active.is_empty() and active.has("dest"): api.http().cancel_download(str(active.dest))
	queue.clear()
	known.clear()

func paired() -> bool:
	return not server().is_empty() and not str(state.get("token", "")).is_empty() and not str(state.get("device_id", "")).is_empty()

func server() -> String:
	return str(state.get("server", ""))

func poll_loop(mine: int) -> void:
	while mine == generation and running and paired():
		await check()
		if mine != generation: return
		await api.timer(poll_seconds).timeout

# --- Talking to RomM -------------------------------------------------------

func headers(json := false) -> PackedStringArray:
	var result := PackedStringArray(["Accept: application/json"])
	if not str(state.get("token", "")).is_empty(): result.append("Authorization: Bearer " + str(state.token))
	if json: result.append("Content-Type: application/json")
	return result

func send(method: int, path: String, body = null, signed := true) -> Dictionary:
	var text := "" if body == null else JSON.stringify(body)
	var sent := headers(body != null) if signed else PackedStringArray(["Accept: application/json", "Content-Type: application/json"])
	return await api.http().send(method, server() + path, sent, text)

## RomM's reason for an error ({"detail": "..."}), or "".
static func detail_of(result: Dictionary) -> String:
	var json = result.get("json")
	if json is Dictionary and json.get("detail") is String: return str(json.detail)
	return ""

static func describe(result: Dictionary) -> String:
	if int(result.get("code", 0)) == 0: return "no answer; check the address and that RomM is running"
	var detail := detail_of(result)
	return "error %d%s" % [int(result.code), (": " + detail) if not detail.is_empty() else ""]

## "http://host:port" from what was typed: a scheme is added, a trailing / or /api dropped.
static func normalise_server(text: String) -> String:
	var value := text.strip_edges()
	if value.is_empty(): return ""
	if not value.contains("://"): value = "http://" + value
	value = value.trim_suffix("/")
	value = value.trim_suffix("/api")
	return value.trim_suffix("/")

func check_server() -> void:
	server_info = {"state": "checking"}
	var address := server()
	var result := await send(HTTPClient.METHOD_GET, "/api/heartbeat", null, false)
	if address != server(): return
	if not result.ok or not result.json is Dictionary:
		server_info = {"state": "error", "message": "Can't reach RomM at %s (%s)" % [address, describe(result)]}
	else:
		var info: Dictionary = result.json
		var version := str(info.get("SYSTEM", {}).get("VERSION", "?"))
		var install = info.get("DEVICE_INSTALL")
		if not install is Dictionary:
			server_info = {"state": "error", "message": "RomM %s has no Install on device. It needs RomM 5.4 or later." % version}
		elif not bool(install.get("ENABLED", false)):
			server_info = {"state": "error", "message": "Install on device is switched off on this RomM server (DEVICE_INSTALL_ENABLED)."}
		else:
			server_info = {"state": "ok", "message": "RomM %s · Install on device is on" % version}
	api.redraw()

## Takes every queued game and starts the next download.
func check() -> void:
	if checking or not paired(): return
	checking = true
	var mine := generation
	var result := await send(HTTPClient.METHOD_POST, "/api/devices/%s/installs/claim" % str(state.device_id))
	checking = false
	if mine != generation: return
	last_check = int(Time.get_unix_time_from_system())
	if result.code == 401:
		forget_pairing("RomM no longer accepts this device's key. Pair it again.")
		return
	if result.code == 404 and detail_of(result).begins_with("Device"):
		forget_pairing("This device was removed in RomM. Pair it again.")
		return
	if not result.ok or not result.json is Array:
		note_problem("Can't check RomM for games (%s)" % describe(result))
		return
	note_problem("")
	take(result.json)

func note_problem(text: String) -> void:
	if text == last_problem: return
	last_problem = text
	api.redraw()

## `taken`: every request RomM says this device holds. New ones join the queue;
## ones no longer held were cancelled in RomM.
func take(taken: Array) -> void:
	var held := {}
	var changed := false
	for request in taken:
		if not request is Dictionary: continue
		var id := str(request.get("id", ""))
		held[id] = true
		if known.has(id): continue
		known[id] = true
		queue.append({"request": request, "name": "Game %d" % int(request.get("rom_id", 0)), "platform": ""})
		changed = true
	for job in queue.duplicate():
		if not held.has(str(job.request.id)):
			queue.erase(job)
			changed = true
	if not active.is_empty() and not held.has(str(active.request.id)):
		active["cancelled_in_romm"] = true
		if active.has("dest"): api.http().cancel_download(str(active.dest))
	if changed: api.redraw()
	pump()

func pump() -> void:
	if active.is_empty() and not queue.is_empty() and running and not api.busy(): process(queue.pop_front())

## A game or video started: a download under way stops and goes back to the
## front of the queue (RomM still holds it). It ended: downloads carry on.
func busy_changed(now: bool) -> void:
	if not now:
		pump()
		return
	if active.is_empty(): return
	active["held"] = true
	if active.has("dest") and not active.get("downloaded", false): api.http().cancel_download(str(active.dest))

func process(job: Dictionary) -> void:
	var mine := generation
	active = job
	api.redraw()
	var outcome: Dictionary = await install(job, mine)
	if mine != generation:
		# Stopped mid-way: RomM still holds the request and hands it back next time.
		active = {}
		return
	api.status("", "root")
	if outcome.status == "held":
		for key in ["held", "dest", "downloaded", "received", "total"]: job.erase(key)
		queue.push_front(job)
		active = {}
		api.redraw()
		pump()
		return
	if not bool(job.get("cancelled_in_romm", false)):
		var body := {"status": outcome.status}
		if not str(outcome.get("reason", "")).is_empty(): body["reason"] = str(outcome.reason).left(REASON_LIMIT)
		# A 404/409 here means RomM ended the request meanwhile: nothing to do.
		await send(HTTPClient.METHOD_PUT, "/api/devices/%s/installs/%s" % [str(state.device_id), str(job.request.id)], body)
		if mine != generation: active = {}; return
	remember(job, outcome)
	active = {}
	if outcome.status == "done":
		api.library_changed()
		api.notify("“%s” is in your library" % job.name)
	elif outcome.status == "failed" and not bool(job.get("cancelled_in_romm", false)):
		api.notify("RomM: “%s” wasn't installed. %s" % [job.name, outcome.reason])
	api.redraw()
	pump()

static func failed(reason: String) -> Dictionary:
	return {"status": "failed", "reason": reason}

## Downloads one request's game: {status, reason, file}.
func install(job: Dictionary, mine: int) -> Dictionary:
	var request: Dictionary = job.request
	var rom_id := int(request.get("rom_id", 0))
	var info := await send(HTTPClient.METHOD_GET, "/api/roms/%d" % rom_id)
	if mine != generation: return failed("Stopped")
	if not info.ok or not info.json is Dictionary: return failed("Could not read the game from RomM (%s)" % describe(info))
	var rom: Dictionary = info.json
	job.name = str(rom.name) if rom.get("name") is String and not str(rom.name).is_empty() else str(rom.get("fs_name_no_tags", rom.get("fs_name", job.name)))
	job.platform = str(rom.get("platform_display_name", ""))
	api.redraw()
	if bool(job.get("held", false)): return {"status": "held"}
	var folder: Dictionary = api.folder_for([str(rom.get("platform_fs_slug", "")), str(rom.get("platform_slug", ""))])
	if not str(folder.problem).is_empty(): return failed(str(folder.problem))
	var ids: Array = []
	for id in request.get("file_ids", []): ids.append(int(id))
	var sizes := {}
	var names := {}
	var wanted: Array = []
	for file in rom.get("files", []):
		if file is Dictionary:
			sizes[int(file.get("id", 0))] = int(file.get("file_size_bytes", 0))
			names[int(file.get("id", 0))] = str(file.get("file_name", ""))
			if int(file.get("id", 0)) in ids: wanted.append(file)
	var single := ids.size() == 1
	var name := str(names.get(ids[0], rom.get("fs_name", ""))) if single else str(rom.get("fs_name", "")) + ".zip"
	name = safe_name(name)
	if name.is_empty() or name == ".zip": return failed("RomM gave no file name for this game")
	var expected := 0
	for id in ids: expected += int(sizes.get(id, 0))
	if single and expected == 0: expected = int(rom.get("fs_size_bytes", 0))
	var dest := str(folder.path).path_join(name)
	job.dest = dest
	if FileAccess.file_exists(dest):
		if not single or expected <= 0 or file_length(dest) == expected: return {"status": "already_installed", "file": dest}
		return failed("A different file called %s is already in %s" % [name, str(folder.path)])
	# The same game under another name, format or folder (by size, then checksum).
	var piece := content_piece(wanted)
	if not piece.is_empty():
		var found: String = await api.find_in_library(str(folder.system), piece)
		if mine != generation: return failed("Stopped")
		if bool(job.get("held", false)): return {"status": "held"}
		if not found.is_empty(): return {"status": "already_installed", "reason": "Already in your library as " + found.get_file(), "file": found}
	DirAccess.make_dir_recursive_absolute(str(folder.path))
	var space := space_left(str(folder.path))
	if space >= 0 and space < expected + SPACE_MARGIN:
		return failed("Not enough space: it needs %s and %s is free" % [String.humanize_size(expected), String.humanize_size(space)])
	job.received = 0
	job.total = expected
	watch_progress(job, mine)
	var link := "/api/roms/%d/content/%s?file_ids=%s" % [rom_id, name.uri_encode(), ",".join(PackedStringArray(ids.map(func(i): return str(i))))]
	var result: Dictionary = await api.http().download(server() + link, dest, headers())
	job.downloaded = true
	if mine != generation: return failed("Stopped")
	if bool(job.get("cancelled_in_romm", false)): return {"status": "cancelled", "reason": "Cancelled in RomM"}
	if bool(job.get("held", false)):
		if FileAccess.file_exists(dest) and not result.ok: DirAccess.remove_absolute(dest)
		if not result.ok: return {"status": "held"}
	if bool(job.get("cancelled_here", false)): return failed("Cancelled on CRT XR")
	if not result.ok: return failed("The download failed (%s)" % str(result.message))
	if single and expected > 0 and file_length(dest) != expected:
		DirAccess.remove_absolute(dest)
		return failed("The download was incomplete")
	return {"status": "done", "file": dest}

## What identifies a game's contents, from RomM's file records: its largest
## file, or largest entry inside a zip (a disc's track, not its .cue), as
## {size, crc, sha1, chd_sha1}; {} when RomM has no checksums for it.
static func content_piece(files: Array) -> Dictionary:
	var best := {}
	for file in files:
		if not file is Dictionary: continue
		var chd := str(file.get("chd_sha1_hash", "")) if file.get("chd_sha1_hash") is String else ""
		if not chd.is_empty(): return {"size": 0, "crc": "", "sha1": "", "chd_sha1": chd}
		var members = file.get("archive_members")
		var pieces: Array = []
		if members is Array and not members.is_empty():
			for member in members:
				if member is Dictionary: pieces.append({"size": int(member.get("size", 0)), "crc": str(member.get("crc_hash", "")), "sha1": str(member.get("sha1_hash", ""))})
		else:
			pieces.append({"size": int(file.get("file_size_bytes", 0)), "crc": str(file.get("crc_hash", "")) if file.get("crc_hash") is String else "",
				"sha1": str(file.get("sha1_hash", "")) if file.get("sha1_hash") is String else ""})
		for piece in pieces:
			if int(piece.size) > int(best.get("size", 0)) and (not str(piece.crc).is_empty() or not str(piece.sha1).is_empty()): best = piece
	return best

func watch_progress(job: Dictionary, mine: int) -> void:
	while mine == generation and is_same(active, job) and not job.get("downloaded", false):
		var progress: Array = api.http().download_progress(str(job.dest))
		job.received = int(progress[0])
		if int(progress[1]) > 0: job.total = int(progress[1])
		# Progress is only worth a line when someone is looking at it.
		var looking: bool = api.page_open()
		if looking: api.status(progress_line(job), "root")
		await api.timer(progress_seconds if looking else progress_seconds * 4.0).timeout

static func progress_line(job: Dictionary) -> String:
	var received := int(job.get("received", 0))
	var total := int(job.get("total", 0))
	if total <= 0: return "Downloading “%s” · %s" % [job.name, String.humanize_size(received)]
	return "Downloading “%s” · %d%% of %s" % [job.name, int(100.0 * received / total), String.humanize_size(total)]

## A file name with no folders or characters a file system would refuse.
static func safe_name(name: String) -> String:
	return name.replace("\\", "/").get_file().strip_edges().validate_filename()

static func file_length(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file != null else -1

static func space_left(path: String) -> int:
	var dir := DirAccess.open(path)
	return dir.get_space_left() if dir != null else -1

func remember(job: Dictionary, outcome: Dictionary) -> void:
	history.push_front({"request_id": str(job.request.id), "name": str(job.name), "platform": str(job.platform), "status": str(outcome.status),
		"reason": str(outcome.get("reason", "")), "file": str(outcome.get("file", "")), "time": int(Time.get_unix_time_from_system())})
	if history.size() > HISTORY_LIMIT: history.resize(HISTORY_LIMIT)
	write_json("history.json", history)

# --- Pairing ---------------------------------------------------------------

func device_label() -> String:
	var name := OS.get_environment("COMPUTERNAME")
	if name.is_empty() and FileAccess.file_exists("/etc/hostname"): name = FileAccess.get_file_as_string("/etc/hostname").strip_edges()
	if name.is_empty(): name = OS.get_name()
	return "CRT XR on " + name

func begin_pairing() -> void:
	pair_generation += 1
	var mine := pair_generation
	pairing = {"state": "starting"}
	api.redraw()
	var body := {"client_device_identifier": str(state.client_id), "name": device_label(), "client": "crt-xr", "platform": OS.get_name(),
		"client_version": str(ProjectSettings.get_setting("application/config/version", "")), "requested_scopes": SCOPES}
	var result := await send(HTTPClient.METHOD_POST, "/api/auth/device/init", body, false)
	if mine != pair_generation: return
	if not result.ok or not result.json is Dictionary or str(result.json.get("device_code", "")).is_empty():
		fail_pairing("RomM did not start pairing (%s)" % describe(result))
		return
	var answer: Dictionary = result.json
	pairing = {"state": "waiting", "device_code": str(answer.device_code), "user_code": str(answer.get("user_code", "")),
		"short_link": server() + str(answer.get("verification_path", "/pair/device")),
		"link": server() + str(answer.get("verification_path_complete", "/pair/device?user_code=" + str(answer.get("user_code", "")).uri_encode())),
		"interval": maxf(min_pair_interval, float(answer.get("interval", 5))), "expires": Time.get_unix_time_from_system() + float(answer.get("expires_in", 600))}
	api.redraw()
	while mine == pair_generation:
		await api.timer(float(pairing.interval)).timeout
		if mine != pair_generation: return
		if Time.get_unix_time_from_system() > float(pairing.expires):
			fail_pairing("The code expired. Choose Pair with RomM for a new one.")
			return
		var poll := await send(HTTPClient.METHOD_POST, "/api/auth/device/token", {"device_code": pairing.device_code}, false)
		if mine != pair_generation: return
		if poll.ok and poll.json is Dictionary and not str(poll.json.get("access_token", "")).is_empty():
			await finish_pairing(poll.json, mine)
			return
		match detail_of(poll):
			"authorization_pending": continue
			"slow_down": pairing.interval = float(pairing.interval) + 5.0; continue
			"access_denied": fail_pairing("Pairing was declined in RomM."); return
			"expired_token": fail_pairing("The code expired. Choose Pair with RomM for a new one."); return
		# Rate limits and network blips: keep trying until the code expires.
		if poll.code == 429 or poll.code == 0 or poll.code >= 500:
			pairing.interval = minf(float(pairing.interval) + 5.0, 30.0)
			continue
		fail_pairing("RomM refused pairing (%s)" % describe(poll))
		return

func fail_pairing(message: String) -> void:
	pairing = {"state": "error", "message": message}
	api.redraw()

func finish_pairing(answer: Dictionary, mine: int) -> void:
	state["token"] = str(answer.access_token)
	state["device_id"] = str(answer.get("device_id", ""))
	state["scopes"] = answer.get("scopes", [])
	state["remote_install"] = false
	save_state()
	# Without this flag RomM lists the device but refuses to queue games for it.
	var update := await send(HTTPClient.METHOD_PUT, "/api/devices/%s" % str(state.device_id),
		{"capabilities": {"remote_install": true}, "client_version": str(ProjectSettings.get_setting("application/config/version", ""))})
	if mine != pair_generation: return
	pairing = {}
	if update.ok and update.json is Dictionary:
		state["remote_install"] = bool(update.json.get("capabilities", {}).get("remote_install", false)) if update.json.get("capabilities") is Dictionary else false
		state["device_name"] = str(update.json.get("name", device_label())) if update.json.get("name") is String else device_label()
	save_state()
	var missing: Array = NEEDED_SCOPES.filter(func(scope): return not scope in Array(state.get("scopes", [])))
	if not missing.is_empty(): last_problem = "RomM approved this device without %s; games can't be sent. Pair again and allow them." % ", ".join(PackedStringArray(missing))
	elif not bool(state.remote_install): last_problem = "Paired, but RomM didn't turn on Install on device for it (%s)." % describe(update)
	else: last_problem = ""
	api.notify("Paired with RomM. In RomM, choose Install on device on a game to send it here.")
	api.redraw()
	generation += 1
	if running: poll_loop(generation)

## Drops the key (RomM refused it, or the player unpaired); RomM's address stays.
func forget_pairing(message: String) -> void:
	generation += 1
	if not active.is_empty() and active.has("dest"): api.http().cancel_download(str(active.dest))
	active = {}
	queue.clear()
	known.clear()
	for key in ["token", "device_id", "device_name", "scopes", "remote_install"]: state.erase(key)
	save_state()
	last_problem = message
	api.redraw()

func set_server(text: String) -> Dictionary:
	var address := normalise_server(text)
	if not address.begins_with("http://") and not address.begins_with("https://"): return {"ok": false, "message": "Use an address like http://192.168.1.10:8080"}
	if address != server():
		if paired(): forget_pairing("")
		pair_generation += 1
		pairing = {}
		state["server"] = address
		save_state()
	check_server()
	return {"ok": true, "message": "RomM address saved"}

# --- Pages -----------------------------------------------------------------

func run(name: String, args: Dictionary) -> Dictionary:
	match name:
		"set_server": return set_server(str(args.get("url", "")))
		"pair":
			if server().is_empty(): return {"ok": false, "message": "Enter your RomM address first."}
			begin_pairing()
			return {"ok": true}
		"cancel_pairing":
			pair_generation += 1
			pairing = {}
			return {"ok": true}
		"check":
			if not paired(): return {"ok": false, "message": "Pair with RomM first."}
			check()
			return {"ok": true, "message": "Checking RomM for games…"}
		"unpair":
			var device := str(state.get("device_id", ""))
			if not device.is_empty(): send(HTTPClient.METHOD_DELETE, "/api/devices/%s" % device)
			forget_pairing("")
			return {"ok": true, "message": "Unpaired. RomM no longer sends games here."}
		"cancel_active":
			if active.is_empty() or not active.has("dest"): return {"ok": false, "message": "Nothing is downloading."}
			active["cancelled_here"] = true
			api.http().cancel_download(str(active.dest))
			return {"ok": true}
		"clear_history":
			history.clear()
			write_json("history.json", history)
			return {"ok": true}
	return {"ok": false, "message": "Not supported"}

func page(_page_id: String, _args: Dictionary) -> Dictionary:
	var rows: Array = []
	var address := server()
	rows.append({"id": "server", "label": "RomM address", "detail": address if not address.is_empty() else "Not set: the address you open RomM at in a browser", "icon": "network", "section": "SERVER",
		"help": "Type the address you use for RomM's web page, such as http://192.168.1.10:8080.",
		"go": {"text": {"prompt": "RomM address", "call": "set_server", "arg": "url", "initial": address if not address.is_empty() else "http://", "button": "Save"}}})
	if not address.is_empty() and not server_info.is_empty():
		var text: String = "Checking RomM…" if server_info.state == "checking" else str(server_info.message)
		rows.append({"id": "server_info", "label": text, "section": "SERVER", "go": {"info": true}})
	if paired():
		rows.append({"id": "paired", "label": "Paired as “%s”" % str(state.get("device_name", device_label())), "section": "SERVER", "go": {"info": true}})
		rows.append({"id": "check", "label": "Check for games now", "detail": "RomM is checked every %d seconds" % int(poll_seconds), "icon": "refresh", "section": "SERVER", "go": {"call": "check"}})
		rows.append({"id": "unpair", "label": "Unpair this device", "icon": "clear", "emphasis": "danger", "section": "SERVER",
			"go": {"call": "unpair", "confirm": {"title": "Unpair from RomM?", "detail": "RomM stops sending games here. Games already downloaded stay in your library."}}})
	elif pairing.get("state", "") == "starting":
		rows.append({"id": "pairing", "label": "Asking RomM for a code…", "section": "PAIR", "go": {"info": true}})
	elif pairing.get("state", "") == "waiting":
		rows.append({"id": "code", "label": "Your code: " + str(pairing.user_code), "section": "PAIR", "go": {"info": true}})
		# RomM's /pair/device page has no box to type the code into: the link must carry it.
		rows.append({"id": "link", "label": "In a browser, open " + str(pairing.link), "section": "PAIR", "go": {"info": true}})
		rows.append({"id": "how", "label": "Sign in to RomM if asked, check the code matches, and choose Approve", "section": "PAIR", "go": {"info": true}})
		rows.append({"id": "cancel_pairing", "label": "Cancel pairing", "icon": "clear", "section": "PAIR", "go": {"call": "cancel_pairing"}})
	else:
		if pairing.get("state", "") == "error": rows.append({"id": "pair_error", "label": str(pairing.message), "section": "PAIR", "go": {"info": true}})
		if not address.is_empty():
			rows.append({"id": "pair", "label": "Pair with RomM", "detail": "Shows a code to approve in RomM's web page", "icon": "check", "emphasis": "primary", "section": "PAIR",
				"help": "CRT XR shows a code; approve it in RomM and this device appears under Install on device.", "go": {"call": "pair"}})
	var section := "SENT TO THIS DEVICE"
	if api.rom_root().is_empty():
		rows.append({"id": "no_root", "label": "Choose a ROM folder first (Games → Library locations)", "section": section, "go": {"info": true}})
	if not last_problem.is_empty():
		rows.append({"id": "problem", "label": last_problem, "section": section, "go": {"info": true}})
	if not active.is_empty():
		rows.append({"id": "active", "label": str(active.name), "detail": progress_line(active) if active.has("dest") and not active.get("downloaded", false) else "Starting…", "icon": "drive", "section": section,
			"go": {"call": "cancel_active", "confirm": {"title": "Stop this download?", "detail": "RomM is told it failed; send it again to retry."}}})
	if api.busy() and (not queue.is_empty() or not active.is_empty()):
		rows.append({"id": "held", "label": "Downloads wait until the game or video is closed", "section": section, "go": {"info": true}})
	for job in queue:
		rows.append({"id": "queued:" + str(job.request.id), "label": "Waiting: " + str(job.name), "section": section, "go": {"info": true}})
	for entry in history:
		rows.append({"id": "done:" + str(entry.request_id), "label": history_label(entry), "section": section, "go": {"info": true}})
	if not history.is_empty():
		rows.append({"id": "clear_history", "label": "Clear this list", "icon": "clear", "section": section, "go": {"call": "clear_history"}})
	if active.is_empty() and queue.is_empty() and history.is_empty() and paired():
		rows.append({"id": "empty", "label": "Nothing sent yet. In RomM, open a game's menu and choose Install on device.", "section": section, "go": {"info": true}})
	var subtitle := "Not paired"
	if paired():
		var minutes := int((Time.get_unix_time_from_system() - last_check) / 60.0)
		subtitle = "Waiting for games" if last_check == 0 or minutes < 1 else "Last checked %d min ago" % minutes
	return {"title": "RomM", "subtitle": subtitle, "section": "SERVER", "rows": rows}

static func history_label(entry: Dictionary) -> String:
	var where := (" · " + str(entry.platform)) if not str(entry.get("platform", "")).is_empty() else ""
	match str(entry.status):
		"done": return "✓ %s%s" % [entry.name, where]
		"already_installed": return "✓ %s%s (already here%s)" % [entry.name, where, (": " + str(entry.file).get_file()) if not str(entry.get("file", "")).is_empty() else ""]
		"cancelled": return "✗ %s: cancelled in RomM" % entry.name
	return "✗ %s: %s" % [entry.name, entry.reason]

# --- Files -----------------------------------------------------------------

func save_state() -> void:
	write_json("state.json", state)

func read_json(name: String):
	var path: String = api.data_dir().path_join(name)
	if not FileAccess.file_exists(path): return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func write_json(name: String, value) -> void:
	var file := FileAccess.open(api.data_dir().path_join(name), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(value, "\t"))
		file.close()
