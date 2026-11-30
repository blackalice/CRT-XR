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
##
## A game that can't be fetched for a reason that passes (RomM or the network
## unreachable, no ROM folder yet, its SD card out, a stalled download) waits in
## the queue and is tried again; only a reason that won't pass ends it as failed.
## Each game shows as a job (Activity, the chip beside the clock) under this source.
const SOURCE := "RomM"
const SCOPES := ["devices.read", "devices.write", "roms.read", "platforms.read"]
const NEEDED_SCOPES := ["devices.write", "roms.read"]
## Left free on the drive after a download.
const SPACE_MARGIN := 64 * 1024 * 1024
## RomM keeps at most 500 characters of a failure reason.
const REASON_LIMIT := 480
## Refused claims in a row before the key is dropped (one can come from a proxy or a restart).
const MAX_UNAUTHORIZED := 3

## Seconds between claims. RomM shows a device as online for 90 s after one.
var poll_seconds := 30.0
## Seconds before a game that had to wait is tried again.
var retry_seconds := 30.0
## Seconds without a byte before a download counts as stalled.
var stall_seconds := 60.0
## Seconds between progress lines while a game downloads.
var progress_seconds := 0.5
## Shortest wait between pairing polls (RomM asks for 5 s; tests use less).
var min_pair_interval := 2.0
## {server, token, device_id, device_name, client_id, scopes, remote_install}
var state: Dictionary = {}
## Requests waiting their turn: [{request, name, platform, job}]. One downloads at a time.
var queue: Array = []
## The game being fetched now ({} when none): a queue job plus dest, received, total.
var active: Dictionary = {}
## Request ids this run has taken on, so a claim (which returns them all again) adds each once.
var known: Dictionary = {}
## Outcomes RomM didn't receive (it or the network was down): request id -> body, sent again after a claim.
var unsent: Dictionary = {}
var running := false
## Bumped by stop() and unpairing: loops and downloads of an older generation end quietly.
var generation := 0
var pair_generation := 0
var checking := false
var unauthorized := 0
## Games arrived since the library was last found again: one rescan when the queue empties.
var library_dirty := false
## Why the queue is waiting, and when it may try again (ticks in ms).
var waiting_note := ""
var retry_after := 0
var watch_serial := 0
## {state: "starting" | "waiting" | "finishing" | "error", user_code, link, message, device_code, interval, expires}
var pairing: Dictionary = {}
## The server's own report (GET /api/heartbeat): {state: "checking" | "ok" | "error", message}
var server_info: Dictionary = {}
var last_check := 0
## The last claim's problem ("" when it worked).
var last_problem := ""

func setup(plugin_api) -> void:
	super.setup(plugin_api)
	var saved = read_json("state.json")
	if saved is Dictionary: state = saved
	if text(state.get("client_id")).is_empty():
		state["client_id"] = Crypto.new().generate_random_bytes(16).hex_encode()
		save_state()

func entry_detail() -> String:
	if paired(): return "Paired with " + server()
	return "Pair with your RomM server, then send games from its web page"

## A JSON value as text, "" when it is missing or null (str(null) would be "<null>").
static func text(value) -> String:
	return value if value is String else ""

## A JSON value as an Array, [] when it is missing or null.
static func list(value) -> Array:
	return value if value is Array else []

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
	discard_jobs()
	queue.clear()
	known.clear()
	api.status("", "root")

func paired() -> bool:
	return not server().is_empty() and not text(state.get("token")).is_empty() and not text(state.get("device_id")).is_empty()

func server() -> String:
	return text(state.get("server"))

func poll_loop(mine: int) -> void:
	while mine == generation and running and paired():
		await check()
		if mine != generation: return
		await api.timer(poll_seconds).timeout

# --- Talking to RomM -------------------------------------------------------

func headers(json := false) -> PackedStringArray:
	var result := PackedStringArray(["Accept: application/json"])
	if not text(state.get("token")).is_empty(): result.append("Authorization: Bearer " + str(state.token))
	if json: result.append("Content-Type: application/json")
	return result

func send(method: int, path: String, body = null, signed := true) -> Dictionary:
	var payload := "" if body == null else JSON.stringify(body)
	var sent := headers(body != null) if signed else PackedStringArray(["Accept: application/json", "Content-Type: application/json"])
	return await api.http().send(method, server() + path, sent, payload)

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
static func normalise_server(typed: String) -> String:
	var value := typed.strip_edges()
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
		var system = info.get("SYSTEM")
		var version := text(system.get("VERSION")) if system is Dictionary else ""
		var install = info.get("DEVICE_INSTALL")
		if not install is Dictionary:
			server_info = {"state": "error", "message": "RomM %s has no Install on device. It needs RomM 5.4 or later." % version}
		elif not bool(install.get("ENABLED", false)):
			server_info = {"state": "error", "message": "Install on device is switched off on this RomM server (DEVICE_INSTALL_ENABLED)."}
		else:
			server_info = {"state": "ok", "message": "RomM %s · Install on device is on" % version}
	api.redraw()

## Tells RomM this device takes Install on device. Without it RomM lists the
## device but refuses to queue games for it. Tried again on each claim until it works.
func enable_installs() -> void:
	var update := await send(HTTPClient.METHOD_PUT, "/api/devices/%s" % text(state.get("device_id")),
		{"capabilities": {"remote_install": true}, "client_version": str(ProjectSettings.get_setting("application/config/version", ""))})
	if not update.ok or not update.json is Dictionary: return
	var capabilities = update.json.get("capabilities")
	state["remote_install"] = capabilities is Dictionary and bool(capabilities.get("remote_install", false))
	if update.json.get("name") is String: state["device_name"] = str(update.json.name)
	save_state()

## Problems with the pairing itself, worked out from what was saved (so a
## successful claim never hides them): "" when games can be sent here.
func setup_problem() -> String:
	if not paired(): return ""
	var scopes := list(state.get("scopes"))
	var missing: Array = NEEDED_SCOPES.filter(func(scope): return not scope in scopes)
	if not missing.is_empty(): return "RomM approved this device without %s, so games can't be sent. Unpair, pair again and allow them." % ", ".join(PackedStringArray(missing))
	if not bool(state.get("remote_install", false)): return "RomM hasn't turned on Install on device for this device yet; trying again every %d seconds." % int(poll_seconds)
	return ""

## Takes every queued game and starts the next download.
func check() -> void:
	if checking or not paired(): return
	checking = true
	var mine := generation
	if not bool(state.get("remote_install", false)):
		await enable_installs()
		if mine != generation:
			checking = false
			return
	var result := await send(HTTPClient.METHOD_POST, "/api/devices/%s/installs/claim" % text(state.get("device_id")))
	checking = false
	if mine != generation: return
	last_check = int(Time.get_unix_time_from_system())
	if result.code == 401:
		unauthorized += 1
		if unauthorized >= MAX_UNAUTHORIZED:
			forget_pairing("RomM no longer accepts this device's key. Pair it again.")
		else:
			note_problem("RomM refused this device's key; trying again (%d of %d)." % [unauthorized, MAX_UNAUTHORIZED])
		return
	unauthorized = 0
	if result.code == 404 and detail_of(result).begins_with("Device"):
		forget_pairing("This device was removed in RomM. Pair it again.")
		return
	if not result.ok or not result.json is Array:
		note_problem("Can't check RomM for games (%s)" % describe(result))
		return
	note_problem("")
	take(result.json)
	if not unsent.is_empty(): send_unsent(mine)

func note_problem(problem: String) -> void:
	if problem == last_problem: return
	last_problem = problem
	api.redraw()

## Outcomes RomM missed, sent again; it ends each request then.
func send_unsent(mine: int) -> void:
	for id in unsent.keys():
		var answer := await send(HTTPClient.METHOD_PUT, "/api/devices/%s/installs/%s" % [text(state.get("device_id")), id], unsent[id])
		if mine != generation: return
		if answer.ok or answer.code in [404, 409]: unsent.erase(id)

## `taken`: every request RomM says this device holds. New ones join the queue;
## ones no longer held were cancelled in RomM.
func take(taken: Array) -> void:
	var held := {}
	var changed := false
	for request in taken:
		if not request is Dictionary: continue
		var id := text(request.get("id"))
		if id.is_empty(): continue
		held[id] = true
		if known.has(id) or unsent.has(id): continue
		known[id] = true
		var entry := {"request": request, "name": "Game %d" % int(request.get("rom_id", 0)), "platform": ""}
		entry["job"] = api.jobs().start({"title": entry.name, "source": SOURCE, "detail": "Waiting its turn", "stop": func(): stop_request(id)})
		queue.append(entry)
		changed = true
	for job in queue.duplicate():
		if not held.has(text(job.request.get("id"))):
			queue.erase(job)
			job.job.stopped("Cancelled in RomM")
			changed = true
	for id in unsent.keys():
		if not held.has(id): unsent.erase(id)
	# While its outcome is being sent RomM ends the request itself: that is not a cancel.
	if not active.is_empty() and not held.has(text(active.request.get("id"))) and not active.get("reporting", false):
		active["cancelled_in_romm"] = true
		if active.has("dest"): api.http().cancel_download(str(active.dest))
	if changed: api.redraw()
	pump()

func pump() -> void:
	if not active.is_empty() or queue.is_empty() or not running or api.busy(): return
	if Time.get_ticks_msec() < retry_after: return
	process(queue.pop_front())

## A game or video started: work on the current game stops and it goes back to
## the front of the queue (RomM still holds it). It ended: work carries on.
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
	# Unpaired meanwhile (which clears `active`), and perhaps a newer game started: leave it alone.
	if not is_same(active, job): return
	if mine != generation:
		# Stopped: RomM still holds the request and hands it back next time.
		active = {}
		pump()
		return
	api.status("", "root")
	# A game that keeps failing (weak Wi-Fi, a stall) mustn't hold up the rest:
	# after a couple of tries it waits at the back, and after MAX_ATTEMPTS it fails.
	if outcome.status == "wait":
		job["attempts"] = int(job.get("attempts", 0)) + 1
		if int(job.attempts) >= MAX_ATTEMPTS:
			outcome = {"status": "failed", "reason": "%s (tried %d times)" % [str(outcome.reason).get_slice(";", 0), int(job.attempts)]}
	if outcome.status in ["held", "wait"]:
		for key in ["held", "dest", "downloaded", "received", "total", "stalled", "watch"]: job.erase(key)
		if outcome.status == "wait" and int(job.get("attempts", 0)) >= 2: queue.push_back(job)
		else: queue.push_front(job)
		active = {}
		job.job.waiting("Paused while a game is open" if outcome.status == "held" else str(outcome.reason))
		if outcome.status == "wait":
			waiting_note = str(outcome.reason)
			retry_after = Time.get_ticks_msec() + int(retry_seconds * 1000.0)
			api.timer(retry_seconds + 0.05).timeout.connect(pump)
		api.redraw()
		pump()
		return
	waiting_note = ""
	var cancelled_in_romm := bool(job.get("cancelled_in_romm", false))
	if not cancelled_in_romm:
		var body := {"status": outcome.status}
		if not str(outcome.get("reason", "")).is_empty(): body["reason"] = str(outcome.reason).left(REASON_LIMIT)
		job["reporting"] = true
		var answer := await send(HTTPClient.METHOD_PUT, "/api/devices/%s/installs/%s" % [text(state.get("device_id")), text(job.request.get("id"))], body)
		job.erase("reporting")
		# A 404/409 means RomM ended the request meanwhile. No answer: send it after the next claim.
		if answer.code == 0 or answer.code >= 500: unsent[text(job.request.get("id"))] = body
	report_job(job, outcome)
	if outcome.status == "done":
		library_dirty = true
		api.notify("“%s” is in your library" % job.name)
	elif outcome.status == "failed" and not cancelled_in_romm:
		api.notify("RomM: “%s” wasn't installed. %s" % [job.name, outcome.reason])
	if is_same(active, job): active = {}
	api.redraw()
	if mine == generation: pump()
	# One rescan for a batch: a rescan empties the library list while it runs.
	if active.is_empty() and queue.is_empty() and library_dirty:
		library_dirty = false
		api.library_changed()

static func failed(reason: String) -> Dictionary:
	return {"status": "failed", "reason": reason}

## Not now, but later: the game stays queued and is tried again.
## Tries before a game that keeps failing is reported as failed.
const MAX_ATTEMPTS := 5

static func later(reason: String) -> Dictionary:
	return {"status": "wait", "reason": reason}

## Why work on `job` must stop now, or {}: stopped, cancelled, or held for play.
func interruption(job: Dictionary, mine: int) -> Dictionary:
	if mine != generation: return failed("Stopped")
	if job.get("cancelled_in_romm", false): return {"status": "cancelled", "reason": "Cancelled in RomM"}
	if job.get("cancelled_here", false): return failed("Cancelled on CRT XR")
	if job.get("held", false): return {"status": "held"}
	return {}

## Fetches one request's game: {status, reason, file}.
func install(job: Dictionary, mine: int) -> Dictionary:
	var request: Dictionary = job.request
	var rom_id := int(request.get("rom_id", 0))
	var ids: Array = []
	for id in list(request.get("file_ids")): ids.append(int(id))
	if ids.is_empty(): return failed("RomM sent no files for this game")
	var info := await send(HTTPClient.METHOD_GET, "/api/roms/%d" % rom_id)
	var halt := interruption(job, mine)
	if not halt.is_empty(): return halt
	if info.code == 0 or info.code >= 500: return later("Can't reach RomM (%s); trying again shortly" % describe(info))
	if not info.ok or not info.json is Dictionary: return failed("Could not read the game from RomM (%s)" % describe(info))
	var rom: Dictionary = info.json
	var title := text(rom.get("name"))
	if title.is_empty(): title = text(rom.get("fs_name_no_tags"))
	if title.is_empty(): title = text(rom.get("fs_name"))
	if not title.is_empty(): job.name = title
	job.platform = text(rom.get("platform_display_name"))
	if job.get("job") != null:
		job.job.title = str(job.name)
		job.job.running(str(job.platform) if not str(job.platform).is_empty() else "Getting ready")
	api.redraw()
	var folder: Dictionary = api.folder_for([text(rom.get("platform_fs_slug")), text(rom.get("platform_slug"))])
	if str(folder.system).is_empty(): return failed("CRT XR doesn't play %s games" % (job.platform if not str(job.platform).is_empty() else text(rom.get("platform_slug"))))
	if not str(folder.problem).is_empty(): return later(str(folder.problem)) if bool(folder.get("wait", false)) else failed(str(folder.problem))
	var sizes := {}
	var names := {}
	var wanted: Array = []
	for file in list(rom.get("files")):
		if not file is Dictionary: continue
		var id := int(file.get("id", 0))
		sizes[id] = int(file.get("file_size_bytes", 0))
		names[id] = text(file.get("file_name"))
		if id in ids: wanted.append(file)
	var single := ids.size() == 1
	var name := text(names.get(ids[0])) if single else ""
	if name.is_empty(): name = text(rom.get("fs_name"))
	if not single and not name.is_empty(): name += ".zip"
	name = safe_name(name)
	if name.is_empty() or name == ".zip": return failed("RomM gave no usable file name for this game")
	var expected := 0
	for id in ids: expected += int(sizes.get(id, 0))
	if single and expected == 0: expected = int(rom.get("fs_size_bytes", 0))
	var dest := str(folder.path).path_join(name)
	if FileAccess.file_exists(dest):
		if not single or expected <= 0 or file_length(dest) == expected: return {"status": "already_installed", "file": dest}
		return failed("A different file called %s is already in %s" % [name, str(folder.path)])
	# The same game under another name, format or folder (by size, then checksum).
	var piece := content_piece(wanted)
	if not piece.is_empty():
		# Shown while it looks; Stop (or RomM cancelling) ends the look at once.
		if job.get("job") != null: job.job.running("%s · checking your library for a copy" % job.platform)
		var stop_looking := func() -> bool: return mine != generation or not interruption(job, mine).is_empty()
		var looked := func(checked: int, total: int):
			if job.get("job") != null: job.job.describe("%s · checking your library for a copy (%d of %d)" % [job.platform, checked, total])
		var found: String = await api.find_in_library(str(folder.system), piece, stop_looking, looked)
		halt = interruption(job, mine)
		if not halt.is_empty(): return halt
		if not found.is_empty(): return {"status": "already_installed", "reason": "Already in your library as " + found.get_file(), "file": found}
	DirAccess.make_dir_recursive_absolute(str(folder.path))
	var space := space_left(str(folder.path))
	if space < 0: return later("The ROM folder can't be written (is its SD card in?)")
	if space < expected + SPACE_MARGIN:
		return failed("Not enough space: it needs %s and %s is free" % [String.humanize_size(expected), String.humanize_size(space)])
	job.dest = dest
	job.received = 0
	job.total = expected
	watch_progress(job, mine)
	var link := "/api/roms/%d/content/%s?file_ids=%s" % [rom_id, name.uri_encode(), ",".join(PackedStringArray(ids.map(func(i): return str(i))))]
	var result: Dictionary = await api.http().download(server() + link, dest, headers())
	job.downloaded = true
	if job.get("stalled", false) and mine == generation and not job.get("cancelled_in_romm", false) and not job.get("cancelled_here", false):
		return later("The download stalled; trying again shortly")
	halt = interruption(job, mine)
	# A cancelled game must not stay behind; a finished one may (play only stops unfinished work).
	if not halt.is_empty() and halt.status in ["cancelled", "failed"] and result.ok and mine == generation: DirAccess.remove_absolute(dest)
	if not halt.is_empty() and not (halt.status == "held" and result.ok): return halt
	if not result.ok:
		match str(result.get("kind", "")):
			"storage": return later("Can't write to the ROM folder (is its SD card in, with space?)")
			"network": return later("The download was interrupted; trying again shortly")
		return failed("The download failed (%s)" % str(result.message))
	if single and expected > 0 and file_length(dest) != expected:
		DirAccess.remove_absolute(dest)
		return failed("The download was incomplete")
	# Written out to the card before it counts as done (see plugin_http.flush_to_disk).
	if api.http().has_method("flush_to_disk"):
		if job.get("job") != null: job.job.describe("%s · saving to the SD card" % job.platform)
		await api.http().flush_to_disk(dest)
	return {"status": "done", "file": dest}

## What identifies a game's contents, from RomM's file records: its largest
## file, or largest entry inside a zip (a disc's track, not its .cue), as
## {size, crc, sha1, chd_sha1}; {} when RomM has no checksums for it.
static func content_piece(files: Array) -> Dictionary:
	var best := {}
	for file in files:
		if not file is Dictionary: continue
		var chd := text(file.get("chd_sha1_hash"))
		if not chd.is_empty(): return {"size": 0, "crc": "", "sha1": "", "chd_sha1": chd}
		var members := list(file.get("archive_members"))
		var pieces: Array = []
		if not members.is_empty():
			for member in members:
				if member is Dictionary: pieces.append({"size": int(member.get("size", 0)), "crc": text(member.get("crc_hash")), "sha1": text(member.get("sha1_hash"))})
		else:
			pieces.append({"size": int(file.get("file_size_bytes", 0)), "crc": text(file.get("crc_hash")), "sha1": text(file.get("sha1_hash"))})
		for piece in pieces:
			if int(piece.size) > int(best.get("size", 0)) and (not str(piece.crc).is_empty() or not str(piece.sha1).is_empty()): best = piece
	return best

## Progress lines while someone looks, and a watchdog: a download that receives
## nothing for stall_seconds is stopped and tried again later.
func watch_progress(job: Dictionary, mine: int) -> void:
	watch_serial += 1
	var serial := watch_serial
	job.watch = serial
	var last_received := -1
	var still_since := Time.get_ticks_msec()
	while mine == generation and is_same(active, job) and not job.get("downloaded", false) and job.get("watch") == serial:
		var progress: Array = api.http().download_progress(str(job.dest))
		job.received = int(progress[0])
		if int(progress[1]) > 0: job.total = int(progress[1])
		if job.get("job") != null: job.job.progress(int(job.received), int(job.total), "%s · %s of %s" % [job.platform, String.humanize_size(int(job.received)), String.humanize_size(int(job.total))] if int(job.total) > 0 else str(job.platform))
		if int(job.received) != last_received:
			last_received = int(job.received)
			still_since = Time.get_ticks_msec()
		elif Time.get_ticks_msec() - still_since > int(stall_seconds * 1000.0):
			job.stalled = true
			api.http().cancel_download(str(job.dest))
			return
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

## The game's job ends the way the game did.
func report_job(job: Dictionary, outcome: Dictionary) -> void:
	var tracked = job.get("job")
	if tracked == null: return
	tracked.title = str(job.name)
	var where := str(job.platform)
	var file := str(outcome.get("file", ""))
	match str(outcome.status):
		"done":
			tracked.done(where, {"game": file})
			api.jobs().arrived(file)
		"already_installed": tracked.done((where + " · " if not where.is_empty() else "") + "already here: " + file.get_file(), {"game": file} if not file.is_empty() else {})
		"cancelled": tracked.stopped("Cancelled in RomM")
		_:
			if bool(job.get("cancelled_here", false)): tracked.stopped("Stopped on CRT XR")
			else: tracked.failed(str(outcome.get("reason", "")))

## Y on a game's row in Activity: one downloading stops; one still queued is
## taken off RomM's queue for this device.
func stop_request(id: String) -> void:
	if not active.is_empty() and text(active.request.get("id")) == id:
		run("cancel_active", {})
		return
	for entry in queue.duplicate():
		if text(entry.request.get("id")) != id: continue
		queue.erase(entry)
		send(HTTPClient.METHOD_DELETE, "/api/devices/%s/installs/%s" % [text(state.get("device_id")), id])
		entry.job.stopped("Stopped on CRT XR")
		api.redraw()

## The plugin stopped or the pairing went: the games' jobs go quietly (RomM still
## holds the requests and hands them back next time).
func discard_jobs() -> void:
	if not active.is_empty() and active.get("job") != null: api.jobs().discard(active.job)
	for entry in queue:
		if entry.get("job") != null: api.jobs().discard(entry.job)

## Games this device received, newest first (shared with Activity).
func romm_history() -> Array:
	return api.jobs().history_of(SOURCE)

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
	var body := {"client_device_identifier": text(state.get("client_id")), "name": device_label(), "client": "crt-xr", "platform": OS.get_name(),
		"client_version": str(ProjectSettings.get_setting("application/config/version", "")), "requested_scopes": SCOPES}
	var result := await send(HTTPClient.METHOD_POST, "/api/auth/device/init", body, false)
	if mine != pair_generation: return
	if not result.ok or not result.json is Dictionary or text(result.json.get("device_code")).is_empty():
		fail_pairing("RomM did not start pairing (%s)" % describe(result))
		return
	var answer: Dictionary = result.json
	var code := text(answer.get("user_code"))
	var complete := text(answer.get("verification_path_complete"))
	if complete.is_empty(): complete = "/pair/device?user_code=" + code.uri_encode()
	pairing = {"state": "waiting", "device_code": text(answer.device_code), "user_code": code, "link": server() + complete,
		"interval": maxf(min_pair_interval, float(answer.get("interval", 5))), "expires": Time.get_unix_time_from_system() + float(answer.get("expires_in", 600))}
	api.redraw()
	while mine == pair_generation:
		await api.timer(float(pairing.interval)).timeout
		if mine != pair_generation: return
		if Time.get_unix_time_from_system() > float(pairing.expires):
			fail_pairing("The code expired. Choose Pair with RomM for a new one.")
			return
		var poll := await send(HTTPClient.METHOD_POST, "/api/auth/device/token", {"device_code": pairing.device_code}, false)
		if poll.ok and poll.json is Dictionary and not text(poll.json.get("access_token")).is_empty():
			# Approved: finish even if Cancel was pressed meanwhile, or RomM keeps a device that never checks in.
			pairing = {"state": "finishing"}
			api.redraw()
			await finish_pairing(poll.json)
			return
		if mine != pair_generation: return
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

func finish_pairing(answer: Dictionary) -> void:
	state["token"] = text(answer.access_token)
	state["device_id"] = text(answer.get("device_id"))
	state["scopes"] = list(answer.get("scopes"))
	state["remote_install"] = false
	state["device_name"] = device_label()
	save_state()
	unauthorized = 0
	unsent.clear()
	await enable_installs()
	pairing = {}
	last_problem = ""
	api.notify("Paired with RomM. In RomM, choose Install on device on a game to send it here.")
	api.redraw()
	generation += 1
	if running and paired(): poll_loop(generation)

## Drops the key (RomM refused it, or the player unpaired); RomM's address stays.
func forget_pairing(message: String) -> void:
	generation += 1
	if not active.is_empty() and active.has("dest"): api.http().cancel_download(str(active.dest))
	discard_jobs()
	active = {}
	queue.clear()
	known.clear()
	unsent.clear()
	unauthorized = 0
	waiting_note = ""
	for key in ["token", "device_id", "device_name", "scopes", "remote_install"]: state.erase(key)
	save_state()
	last_problem = message
	api.status("", "root")
	api.redraw()

func set_server(typed: String) -> Dictionary:
	var address := normalise_server(typed)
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
		"check_server":
			check_server()
			return {"ok": true, "message": "Asking RomM again…"}
		"pair":
			if server().is_empty(): return {"ok": false, "message": "Enter your RomM address first."}
			begin_pairing()
			return {"ok": true}
		"cancel_pairing":
			if pairing.get("state", "") == "finishing": return {"ok": false, "message": "RomM already approved it; finishing pairing."}
			pair_generation += 1
			pairing = {}
			return {"ok": true}
		"check":
			if not paired(): return {"ok": false, "message": "Pair with RomM first."}
			retry_after = 0
			check()
			return {"ok": true, "message": "Checking RomM for games…"}
		"unpair":
			var device := text(state.get("device_id"))
			if not device.is_empty(): send(HTTPClient.METHOD_DELETE, "/api/devices/%s" % device)
			forget_pairing("")
			return {"ok": true, "message": "Unpaired. RomM no longer sends games here."}
		"cancel_active":
			# Works at any step: the game stops at its next step, or now if it is downloading.
			if active.is_empty(): return {"ok": false, "message": "Nothing is being fetched."}
			active["cancelled_here"] = true
			if active.has("dest") and not active.get("downloaded", false): api.http().cancel_download(str(active.dest))
			return {"ok": true, "message": "Stopping…"}
		"clear_history":
			api.jobs().forget_source(SOURCE)
			return {"ok": true}
	return {"ok": false, "message": "Not supported"}

func page(_page_id: String, _args: Dictionary) -> Dictionary:
	var rows: Array = []
	var address := server()
	rows.append({"id": "server", "label": "RomM address", "detail": address if not address.is_empty() else "Not set: the address you open RomM at in a browser", "icon": "network", "section": "SERVER",
		"help": "Type the address you use for RomM's web page, such as http://192.168.1.10:8080.",
		"go": {"text": {"prompt": "RomM address", "call": "set_server", "arg": "url", "initial": address if not address.is_empty() else "http://", "button": "Save"}}})
	var page_error := {}
	if not address.is_empty() and not server_info.is_empty():
		if server_info.state == "error": page_error = {"message": str(server_info.message), "call": "check_server"}
		else: rows.append({"id": "server_info", "label": "Checking RomM…" if server_info.state == "checking" else str(server_info.message), "section": "SERVER", "go": {"info": true}})
	if pairing.get("state", "") == "finishing":
		rows.append({"id": "pairing", "label": "Approved; finishing pairing…", "section": "PAIR", "go": {"info": true}})
	elif paired():
		rows.append({"id": "paired", "label": "Paired as “%s”" % text(state.get("device_name")), "section": "SERVER", "go": {"info": true}})
		var setup := setup_problem()
		if not setup.is_empty(): rows.append({"id": "setup_problem", "label": setup, "section": "SERVER", "go": {"info": true}})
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
		rows.append({"id": "no_root", "label": "Choose a ROM folder first (Games → Sources); games sent meanwhile wait", "section": section, "go": {"info": true}})
	if not last_problem.is_empty():
		rows.append({"id": "problem", "label": last_problem, "section": section, "go": {"info": true}})
	if not active.is_empty():
		var downloading: bool = active.has("dest") and not active.get("downloaded", false)
		rows.append({"id": "active", "label": str(active.name), "detail": progress_line(active) if downloading else "Getting ready…", "icon": "drive", "section": section,
			"go": {"call": "cancel_active", "confirm": {"title": "Stop this game?", "detail": "RomM is told it failed; send it again to retry."}}})
	if api.busy() and (not queue.is_empty() or not active.is_empty()):
		rows.append({"id": "held", "label": "Downloads wait until the game or video is closed", "section": section, "go": {"info": true}})
	elif not waiting_note.is_empty() and not queue.is_empty():
		rows.append({"id": "waiting", "label": waiting_note, "section": section, "go": {"info": true}})
	for job in queue:
		rows.append({"id": "queued:" + text(job.request.get("id")), "label": "Waiting: " + str(job.name), "section": section, "go": {"info": true}})
	for failed_job in api.jobs().attention().filter(func(job): return job.source == SOURCE):
		rows.append({"id": "failed:%d" % failed_job.id, "label": "✗ %s: %s" % [failed_job.title, failed_job.reason], "section": section, "go": {"info": true}})
	var history := romm_history()
	for entry in history:
		rows.append({"id": "done:%s:%d" % [str(entry.get("title", "")).md5_text().left(8), int(entry.get("time", 0))], "label": history_label(entry), "section": section, "go": {"info": true}})
	if not history.is_empty():
		rows.append({"id": "clear_history", "label": "Clear this list", "icon": "clear", "section": section, "go": {"call": "clear_history"}})
	if active.is_empty() and queue.is_empty() and history.is_empty() and paired():
		rows.append({"id": "empty", "label": "Nothing sent yet. In RomM, open a game's menu and choose Install on device.", "section": section, "go": {"info": true}})
	var subtitle := "Not paired"
	if paired():
		var minutes := int((Time.get_unix_time_from_system() - last_check) / 60.0)
		subtitle = "Waiting for games" if last_check == 0 or minutes < 1 else "Last checked %d min ago" % minutes
	var data := {"title": "RomM", "subtitle": subtitle, "section": "SERVER", "rows": rows}
	if not page_error.is_empty(): data["error"] = page_error
	return data

## A finished game's line, from its job record (jobs.gd).
static func history_label(entry: Dictionary) -> String:
	var detail := str(entry.get("detail", ""))
	match str(entry.get("state", "")):
		"done": return "✓ %s%s" % [entry.get("title", ""), (" · " + detail) if not detail.is_empty() else ""]
		"stopped": return "✗ %s: %s" % [entry.get("title", ""), str(entry.get("reason", "")).to_lower()]
	return "✗ %s: %s" % [entry.get("title", ""), entry.get("reason", "")]

# --- Files -----------------------------------------------------------------

func save_state() -> void:
	write_json("state.json", state)

func read_json(name: String):
	var path: String = api.data_dir().path_join(name)
	if not FileAccess.file_exists(path): return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

## Written beside and renamed over the old file, so a crash mid-write never loses the pairing.
func write_json(name: String, value) -> void:
	var path: String = api.data_dir().path_join(name)
	var file := FileAccess.open(path + ".new", FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(value, "\t"))
	file.close()
	DirAccess.rename_absolute(path + ".new", path)
