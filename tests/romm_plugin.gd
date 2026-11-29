extends SceneTree
## The RomM plugin against a fake RomM 5.4 server: pairing with a code, the
## install queue (claim, download into the right console folder, report back),
## games RomM cancels, ones already here, and a key RomM stops accepting.
const Host = preload("res://scripts/plugins/plugin_host.gd")
var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

class FakePlayer extends RefCounted:
	var loaded := false

class FakeIndex extends RefCounted:
	var games := {}
	var scanning := false

## The menu, as far as a ROM source sees it: closed, with the library index.
class FakeMenu extends Control:
	var rom_index := FakeIndex.new()
	var mode := "pause"

## The main scene, as far as a ROM source sees it.
class FakeHost extends Node:
	var emulator := FakePlayer.new()
	var video := FakePlayer.new()
	var settings_panel := FakeMenu.new()
	var default_rom_dir := ""
	var notices: Array = []
	var library_changes := 0
	func show_notice(text: String) -> void: notices.append(text)
	func rom_library_changed() -> void: library_changes += 1

## RomM's device API, in memory.
class FakeRomm extends Node:
	const TOKEN := "rmm_fixture"
	var tree: SceneTree
	var approved := false
	var token_polls := 0
	var device_update: Dictionary = {}
	var taken: Array = []
	var reports: Array = []
	var downloads: Array = []
	var holding: Dictionary = {}
	var cancelled: Array = []
	var hold := false
	## GET /api/roms waits while true: the game stays at "Getting ready".
	var hold_info := false
	var reject := false
	var deleted := ""
	var removed: Array = []
	var heartbeat_down := false
	var roms := {
		1: {"id": 1, "name": "Fixture Quest", "platform_fs_slug": "snes", "platform_slug": "snes", "platform_display_name": "Super Nintendo", "fs_name": "Fixture Quest (USA).sfc",
			"fs_size_bytes": 16, "files": [{"id": 11, "file_name": "Fixture Quest (USA).sfc", "file_size_bytes": 16}]},
		2: {"id": 2, "name": "Disc Saga", "platform_fs_slug": "psx", "platform_slug": "psx", "platform_display_name": "PlayStation", "fs_name": "Disc Saga (Europe)",
			"fs_size_bytes": 40, "files": [{"id": 21, "file_name": "Disc Saga (Europe).cue", "file_size_bytes": 8}, {"id": 22, "file_name": "Disc Saga (Europe).bin", "file_size_bytes": 32}]},
		3: {"id": 3, "name": "Office Game", "platform_fs_slug": "win", "platform_slug": "win", "platform_display_name": "Windows", "fs_name": "office.exe",
			"fs_size_bytes": 4, "files": [{"id": 31, "file_name": "office.exe", "file_size_bytes": 4}]},
	}

	static func answer(code: int, json) -> Dictionary:
		var text := JSON.stringify(json) if json != null else ""
		return {"ok": code > 0 and code < 400, "code": code, "json": json, "text": text, "body": text.to_utf8_buffer(), "headers": PackedStringArray()}

	func send(method: int, url: String, headers: PackedStringArray = PackedStringArray(), body := "", _timeout := 20.0) -> Dictionary:
		await tree.process_frame
		var path := url.get_slice("://", 1)
		path = path.substr(path.find("/"))
		var signed := ("Authorization: Bearer " + TOKEN) in headers
		var data = JSON.parse_string(body) if not body.is_empty() else null
		if path == "/api/heartbeat" and heartbeat_down: return answer(0, null)
		if path == "/api/heartbeat": return answer(200, {"SYSTEM": {"VERSION": "5.4.1"}, "DEVICE_INSTALL": {"ENABLED": true, "EXCLUDED_PLATFORM_SLUGS": ["win"]}})
		if path == "/api/auth/device/init":
			return answer(201, {"device_code": "dev-code", "user_code": "ABCD-1234", "verification_path": "/pair/device", "verification_path_complete": "/pair/device?user_code=ABCD-1234", "expires_in": 600, "interval": 0})
		if path == "/api/auth/device/token":
			token_polls += 1
			if not approved: return answer(400, {"detail": "authorization_pending"})
			return answer(200, {"access_token": TOKEN, "device_id": "device-1", "scopes": ["devices.read", "devices.write", "platforms.read", "roms.read"], "expires_at": null})
		if not signed or reject: return answer(401, {"detail": "Invalid token"})
		if path == "/api/devices/device-1" and method == HTTPClient.METHOD_PUT:
			device_update = data
			return answer(200, {"id": "device-1", "name": "CRT XR on fixture", "capabilities": data.get("capabilities", {})})
		if path == "/api/devices/device-1" and method == HTTPClient.METHOD_DELETE:
			deleted = "device-1"
			return answer(200, null)
		if path == "/api/devices/device-1/installs/claim": return answer(200, taken.duplicate(true))
		if path.begins_with("/api/devices/device-1/installs/") and method == HTTPClient.METHOD_DELETE:
			var gone := path.get_file()
			taken = taken.filter(func(request): return request.id != gone)
			removed.append(gone)
			return answer(200, null)
		if path.begins_with("/api/devices/device-1/installs/") and method == HTTPClient.METHOD_PUT:
			var id := path.get_file()
			var held := taken.filter(func(request): return request.id == id)
			if held.is_empty(): return answer(404, {"detail": "Install request %s not found" % id})
			taken.erase(held[0])
			reports.append({"id": id, "status": data.status, "reason": data.get("reason", "")})
			return answer(200, held[0])
		if path.begins_with("/api/roms/"):
			while hold_info: await tree.process_frame
			var rom_id := int(path.get_file())
			if roms.has(rom_id): return answer(200, roms[rom_id])
			return answer(404, {"detail": "Rom not found"})
		return answer(404, {"detail": "Not found: " + path})

	func download(url: String, dest: String, headers: PackedStringArray = PackedStringArray()) -> Dictionary:
		downloads.append({"url": url, "dest": dest, "signed": ("Authorization: Bearer " + TOKEN) in headers})
		await tree.process_frame
		if hold:
			holding[dest] = true
			while holding.has(dest): await tree.process_frame
			return {"ok": false, "code": 0, "path": dest, "message": "Cancelled"}
		var rom_id := int(url.get_slice("/api/roms/", 1).get_slice("/", 0))
		var size := 0
		for file in roms[rom_id].files: size += int(file.file_size_bytes) if url.get_slice("file_ids=", 1).split(",").has(str(file.id)) else 0
		DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
		var out := FileAccess.open(dest, FileAccess.WRITE)
		var bytes := PackedByteArray()
		bytes.resize(size)
		out.store_buffer(bytes)
		out.close()
		return {"ok": true, "code": 200, "path": dest, "message": ""}

	func download_progress(_dest: String) -> Array: return [5, 10]

	func cancel_download(dest: String) -> void:
		cancelled.append(dest)
		holding.erase(dest)

func request(id: String, rom_id: int, file_ids: Array) -> Dictionary:
	return {"id": id, "user_id": 1, "device_id": "device-1", "rom_id": rom_id, "file_ids": file_ids, "status": "taken", "reason": null, "created_at": "", "updated_at": ""}

func history_has(plugin, entry: Dictionary, text: String) -> bool:
	return str(plugin.history_label(entry)).contains(text)

func wait_until(condition: Callable, frames := 600) -> bool:
	for index in frames:
		if condition.call(): return true
		await process_frame
	return condition.call()

func remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null: return
	for sub in dir.get_directories(): remove_tree(path.path_join(sub))
	for file in dir.get_files(): DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)

func run() -> void:
	var data_dir := "user://plugin_data/romm"
	remove_tree(ProjectSettings.globalize_path(data_dir))
	var library := ProjectSettings.globalize_path("user://romm_library")
	remove_tree(library)
	DirAccess.make_dir_recursive_absolute(library.path_join("Super Nintendo"))

	var host := FakeHost.new()
	host.default_rom_dir = library
	root.add_child(host)
	var fake := FakeRomm.new()
	fake.tree = self
	var hub := Host.new([{"path": "res://plugins", "origin": "bundled"}])
	hub.host = host
	root.add_child(hub)
	hub.http = fake
	await process_frame
	await process_frame
	var providers: Array = hub.roms.providers().map(func(record): return record.id)
	check(providers == ["romm"] and not Array(hub.registry.diagnostics).any(func(line): return str(line).contains("romm")), "The bundled RomM plugin is found as a ROM source: %s" % [providers])
	var plugin = hub.plugin("romm")
	check(plugin != null and hub.roms.running.has("romm") and plugin.running, "It starts with CRT XR, not when its page opens")
	plugin.poll_seconds = 1000.0
	plugin.progress_seconds = 0.01
	plugin.min_pair_interval = 0.02
	plugin.retry_seconds = 0.1

	# --- addresses
	check(plugin.normalise_server(" 192.168.0.5:8080/ ") == "http://192.168.0.5:8080", "A bare host:port gets http:// and loses the trailing /")
	check(plugin.normalise_server("https://romm.example/api/") == "https://romm.example", "A pasted /api address is trimmed to the server")
	var rows: Array = plugin.page("root", {}).rows.map(func(row): return row.id)
	check(rows.has("server") and not rows.has("pair"), "Without an address the page asks for one and offers no pairing: %s" % [rows])
	check(not plugin.run("pair", {}).ok, "Pairing needs an address first")
	check(not plugin.run("set_server", {"url": "ftp://nowhere"}).ok, "Only http and https addresses are taken")
	check(plugin.run("set_server", {"url": "192.168.0.5:8080"}).ok and plugin.server() == "http://192.168.0.5:8080", "The address is saved")
	check(await wait_until(func(): return plugin.server_info.get("state", "") == "ok"), "The server is checked: %s" % [plugin.server_info])
	check(str(plugin.server_info.message).contains("5.4.1"), "Its version and Install on device show on the page")
	fake.heartbeat_down = true
	plugin.check_server()
	check(await wait_until(func(): return plugin.server_info.get("state", "") == "error"), "An unreachable server is reported")
	var down: Dictionary = plugin.page("root", {})
	check(down.get("error", {}).get("call") == "check_server" and str(down.error.message).contains("Can't reach RomM"), "The page returns the shared error, with Try again: %s" % [down.get("error")])
	fake.heartbeat_down = false
	check(plugin.run("check_server", {}).ok and await wait_until(func(): return plugin.server_info.get("state", "") == "ok"), "Try again asks the server again")

	# --- pairing
	check(plugin.run("pair", {}).ok, "Pair with RomM starts pairing")
	check(await wait_until(func(): return plugin.pairing.get("state", "") == "waiting"), "RomM gives a code")
	var labels: Array = plugin.page("root", {}).rows.map(func(row): return row.label)
	check(labels.has("Your code: ABCD-1234") and labels.has("In a browser, open http://192.168.0.5:8080/pair/device?user_code=ABCD-1234"), "The code and where to approve it are shown: %s" % [labels])
	check(await wait_until(func(): return fake.token_polls >= 2), "It keeps asking while the code waits for approval")
	check(not plugin.paired(), "Not paired until approved")
	fake.approved = true
	check(await wait_until(func(): return plugin.paired() and plugin.pairing.is_empty()), "Approving in RomM pairs it")
	check(fake.device_update.get("capabilities", {}).get("remote_install", false) == true and plugin.state.remote_install, "It tells RomM it takes Install on device (remote_install)")
	check(str(plugin.state.device_name) == "CRT XR on fixture" and plugin.last_problem.is_empty(), "The device's name in RomM is shown and nothing is wrong")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(data_dir.path_join("state.json")))
	check(saved is Dictionary and saved.token == FakeRomm.TOKEN and saved.device_id == "device-1" and not str(saved.client_id).is_empty(), "The key and device id are kept for next time")
	check(host.notices.any(func(text): return text.begins_with("Paired with RomM")), "The TV says it is paired")

	var statuses: Array = []
	hub.status_changed.connect(func(text: String, _page: String): statuses.append(text))

	# --- installs: a cartridge, a disc (several files: a zip) and a console CRT XR does not play
	fake.taken = [request("r1", 1, [11]), request("r2", 2, [21, 22]), request("r3", 3, [31])]
	plugin.check()
	check(await wait_until(func(): return fake.reports.size() == 3 and plugin.active.is_empty()), "Every queued game is handled and reported: %s" % [fake.reports])
	var by_id := {}
	for report in fake.reports: by_id[report.id] = report
	var cartridge := library.path_join("Super Nintendo").path_join("Fixture Quest (USA).sfc")
	check(by_id.get("r1", {}).get("status") == "done" and FileAccess.file_exists(cartridge), "A cartridge joins the console's existing folder (Super Nintendo)")
	check(FileAccess.open(cartridge, FileAccess.READ).get_length() == 16, "Its size is checked")
	var disc := library.path_join("psx").path_join("Disc Saga (Europe).zip")
	check(by_id.get("r2", {}).get("status") == "done" and FileAccess.file_exists(disc), "A game of several files is kept as one zip in a new console folder (psx)")
	check(by_id.get("r3", {}).get("status") == "failed" and str(by_id.r3.reason) == "CRT XR doesn't play Windows games", "A console CRT XR can't play is reported failed, with why: %s" % [by_id.get("r3")])
	var first: Dictionary = fake.downloads[0]
	check(first.signed and str(first.url).contains("/api/roms/1/content/Fixture%20Quest%20") and str(first.url).ends_with(".sfc?file_ids=11"), "Downloads ask for the request's files, signed: %s" % [first.url])
	check(str(fake.downloads[1].url).contains("file_ids=21,22"), "A several-file game asks for all its files")
	check(host.library_changes == 1, "The library is found again once for the batch, not after each game (%d)" % host.library_changes)
	check(host.notices.any(func(text): return text.contains("Fixture Quest") and text.contains("library")), "The TV says a game arrived")
	check(not statuses.any(func(text): return str(text).begins_with("Downloading")), "No progress lines are sent while the RomM page is closed")
	var history_labels: Array = plugin.page("root", {}).rows.map(func(row): return row.label)
	check(history_labels.has("✓ Disc Saga · PlayStation") and history_labels.any(func(label): return str(label).begins_with("✗ Office Game")), "The page lists what arrived and what didn't: %s" % [history_labels])
	var romm_done: Array = hub.jobs.history_of("RomM")
	check(romm_done.any(func(entry): return entry.title == "Disc Saga" and str(entry.opens.get("game", "")).ends_with("Disc Saga (Europe).zip")), "Each arrived game is a finished job that opens the game")
	var needs: Array = hub.jobs.attention()
	check(needs.size() == 1 and needs[0].title == "Office Game" and needs[0].source == "RomM", "A game that couldn't be installed waits under Needs you")
	hub.jobs.dismiss(needs[0])
	check(hub.jobs.attention().is_empty() and hub.jobs.history_of("RomM")[0].state == "failed", "Dismissing it moves it to the history")
	check(hub.jobs.chip_text().is_empty(), "With nothing running or failed the clock chip is hidden")

	# --- a request RomM hands back again (taken but not ended) is not downloaded twice
	var count: int = fake.downloads.size()
	fake.taken = [request("r1", 1, [11])]
	plugin.known.erase("r1")
	plugin.check()
	check(await wait_until(func(): return fake.reports.size() == 4), "A game sent again is reported")
	check(fake.reports.back().status == "already_installed" and fake.downloads.size() == count, "A game already in the folder is not downloaded again")

	# --- the same game already in the library under another name, format or folder
	var zeros := PackedByteArray()
	zeros.resize(16)
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA1)
	hashing.update(zeros)
	var zeros_sha1 := hashing.finish().hex_encode()
	var packer := ZIPPacker.new()
	var local_zip := library.path_join("gba").path_join("My Copy.zip")
	DirAccess.make_dir_recursive_absolute(local_zip.get_base_dir())
	packer.open(local_zip)
	packer.start_file("My Copy.gba"); packer.write_file("fixture gba game".to_utf8_buffer()); packer.close_file()
	packer.close()
	var zip_entry: Dictionary = load("res://scripts/content/rom_archive.gd").entries(local_zip)[0]
	var local_chd := library.path_join("psx").path_join("Disc Saga.chd")
	var chd_bytes := "MComprHD".to_utf8_buffer()
	chd_bytes.resize(124)
	for index in 20: chd_bytes[64 + index] = 0xA0 + index
	var chd_file := FileAccess.open(local_chd, FileAccess.WRITE)
	chd_file.store_buffer(chd_bytes); chd_file.close()
	host.settings_panel.rom_index.games = {"snes": [{"path": cartridge}], "gba": [{"path": local_zip}], "psx": [{"path": local_chd}]}
	fake.roms[4] = {"id": 4, "name": "Renamed Quest", "platform_fs_slug": "snes", "platform_slug": "snes", "platform_display_name": "Super Nintendo", "fs_name": "Renamed Quest (Europe).sfc",
		"files": [{"id": 41, "file_name": "Renamed Quest (Europe).sfc", "file_size_bytes": 16, "crc_hash": "deadbeef", "sha1_hash": zeros_sha1}]}
	fake.roms[5] = {"id": 5, "name": "Same Size Other Game", "platform_fs_slug": "snes", "platform_slug": "snes", "platform_display_name": "Super Nintendo", "fs_name": "Other (USA).sfc",
		"files": [{"id": 51, "file_name": "Other (USA).sfc", "file_size_bytes": 16, "crc_hash": "01234567", "sha1_hash": "ffffffffffffffffffffffffffffffffffffffff"}]}
	fake.roms[6] = {"id": 6, "name": "Zipped Pocket", "platform_fs_slug": "gba", "platform_slug": "gba", "platform_display_name": "Game Boy Advance", "fs_name": "Zipped Pocket.zip",
		"files": [{"id": 61, "file_name": "Zipped Pocket.zip", "file_size_bytes": 200, "crc_hash": "11111111", "sha1_hash": "2222",
			"archive_members": [{"name": "Zipped Pocket.gba", "size": int(zip_entry.size), "crc_hash": "%08x" % int(zip_entry.crc), "sha1_hash": "3333"}]}]}
	fake.roms[7] = {"id": 7, "name": "Disc Saga CHD", "platform_fs_slug": "psx", "platform_slug": "psx", "platform_display_name": "PlayStation", "fs_name": "Disc Saga (USA).chd",
		"files": [{"id": 71, "file_name": "Disc Saga (USA).chd", "file_size_bytes": 124, "crc_hash": "1", "sha1_hash": "2", "chd_sha1_hash": chd_bytes.slice(64, 84).hex_encode()}]}
	count = fake.downloads.size()
	var reported: int = fake.reports.size()
	fake.taken = [request("r7", 4, [41]), request("r8", 6, [61]), request("r9", 7, [71]), request("r10", 5, [51])]
	plugin.check()
	check(await wait_until(func(): return fake.reports.size() == reported + 4), "Games already in the library under other names are reported")
	var outcomes := {}
	for report in fake.reports.slice(reported): outcomes[report.id] = report
	check(outcomes.r7.status == "already_installed" and str(outcomes.r7.reason).contains("Fixture Quest (USA).sfc"), "A cartridge with another name is found by its SHA-1: %s" % [outcomes.r7])
	check(outcomes.r8.status == "already_installed" and str(outcomes.r8.reason).contains("My Copy.zip"), "A game RomM keeps zipped is found in a local zip by its entry's CRC: %s" % [outcomes.r8])
	check(outcomes.r9.status == "already_installed", "A CHD is found by the SHA-1 in its header: %s" % [outcomes.r9])
	check(outcomes.r10.status == "done" and fake.downloads.size() == count + 1, "A different game of the same size still downloads")
	check(plugin.romm_history().any(func(entry): return history_has(plugin, entry, "already here: My Copy.zip")), "The page names the copy already there")

	# --- disc-sized files aren't hashed: a size match means nothing for them (every
	# full GameCube ISO is the same size), and hashing them all would read gigabytes
	var lookup = load("res://scripts/content/library_lookup.gd")
	lookup.hash_limit = 8
	var no_stop := func() -> bool: return false
	var big_piece := {"size": 16, "crc": "", "sha1": zeros_sha1}
	check(await hub.roms.find_in_library("snes", big_piece, no_stop) == "", "A file over the hashing limit isn't hashed, even when its size matches")
	lookup.hash_limit = lookup.HASH_LIMIT
	check(await hub.roms.find_in_library("snes", big_piece, no_stop) == cartridge, "Under the limit the same file is found by its checksum")
	var stop_now := func() -> bool: return true
	check(await hub.roms.find_in_library("snes", big_piece, stop_now) == "", "Stop ends the look at once")
	var seen: Array = []
	await hub.roms.find_in_library("snes", {"size": 999, "crc": "", "sha1": "00"}, no_stop, func(done: int, total: int): seen.append([done, total]))
	check(true, "The look can report how far it got (%d updates)" % seen.size())

	# --- cancelled in RomM mid-download: the download stops and nothing is reported
	var reports_at_cancel: int = fake.reports.size()
	fake.hold = true
	fake.taken = [request("r5", 1, [11])]
	DirAccess.remove_absolute(cartridge)
	plugin.check()
	check(await wait_until(func(): return fake.holding.size() == 1), "A download is under way")
	check(plugin.page("root", {}).rows.any(func(row): return row.id == "active"), "The page shows the game downloading")
	fake.taken = []
	plugin.check()
	check(await wait_until(func(): return plugin.active.is_empty()), "Cancelled in RomM, the download stops")
	check(fake.cancelled.size() == 1 and fake.reports.size() == reports_at_cancel, "Nothing is reported for a request RomM already ended")
	check(not FileAccess.file_exists(cartridge), "No file is left behind")
	fake.hold = false

	# --- a game starts mid-download: the download stops, waits, and starts again when play ends
	fake.hold = true
	fake.taken = [request("r6", 1, [11])]
	plugin.check()
	check(await wait_until(func(): return fake.holding.size() == 1), "A download is under way before the game starts")
	var reports_before: int = fake.reports.size()
	host.emulator.loaded = true
	check(await wait_until(func(): return plugin.active.is_empty() and plugin.queue.size() == 1), "Starting a game stops the download and keeps it queued")
	check(fake.cancelled.size() == 2 and fake.reports.size() == reports_before and not FileAccess.file_exists(cartridge), "Nothing is reported and no partial file is left")
	check(plugin.page("root", {}).rows.any(func(row): return row.id == "held"), "The page says downloads wait for the game")
	var downloads_before: int = fake.downloads.size()
	plugin.check()
	for index in 30: await process_frame
	check(fake.downloads.size() == downloads_before and plugin.active.is_empty(), "While playing, checks still run but nothing downloads")
	fake.hold = false
	host.emulator.loaded = false
	check(await wait_until(func(): return fake.reports.size() == reports_before + 1), "When play ends the held game downloads")
	check(fake.reports.back().id == "r6" and fake.reports.back().status == "done" and FileAccess.file_exists(cartridge), "…and arrives")

	# --- the library rescan and notices wait for play to end
	var changes_before: int = host.library_changes
	var notices_before: int = host.notices.size()
	host.emulator.loaded = true
	await process_frame
	hub.roms.library_changed()
	hub.roms.notify("Fixture notice")
	check(host.library_changes == changes_before and host.notices.size() == notices_before, "During play the library is not rescanned and no notice appears")
	check(hub.jobs.held.size() == 1 and hub.jobs.held[0].text == "Fixture notice", "The notice is kept for the pause menu")
	host.emulator.loaded = false
	check(await wait_until(func(): return host.library_changes == changes_before + 1), "The rescan happens once play ends")
	check(host.notices.size() == notices_before and hub.jobs.held.size() == 1, "The notice stays held until the pause menu shows it, never over the game")
	hub.jobs.clear_held()

	# --- a video playing doesn't hold downloads (only games do)
	host.video.loaded = true
	check(not hub.roms.busy() and not hub.jobs.busy(), "Only a loaded game counts as busy, not a video")
	var during_video: int = fake.reports.size()
	DirAccess.remove_absolute(cartridge)
	fake.taken = [request("r15", 1, [11])]
	plugin.check()
	check(await wait_until(func(): return fake.reports.size() == during_video + 1), "A game sent while a video plays downloads straight away")
	check(fake.reports.back().status == "done", "…and arrives")
	host.video.loaded = false

	# --- cancelled on the TV while still getting ready: nothing downloads
	reported = fake.reports.size()
	count = fake.downloads.size()
	fake.hold_info = true
	fake.taken = [request("r11", 1, [11])]
	plugin.check()
	check(await wait_until(func(): return not plugin.active.is_empty()), "A game is getting ready")
	check(not plugin.active.has("dest") and plugin.run("cancel_active", {}).ok, "It can be stopped before its download starts")
	fake.hold_info = false
	check(await wait_until(func(): return fake.reports.size() == reported + 1), "Stopping it is reported")
	check(fake.reports.back().status == "failed" and str(fake.reports.back().reason).contains("Cancelled on CRT XR") and fake.downloads.size() == count, "…as cancelled, and nothing was downloaded")

	# --- a queued game stopped from Activity leaves RomM's queue
	fake.hold = true
	DirAccess.remove_absolute(cartridge)
	fake.taken = [request("r16", 1, [11]), request("r17", 4, [41])]
	plugin.check()
	check(await wait_until(func(): return fake.holding.size() == 1 and plugin.queue.size() == 1), "One game downloads while the next waits")
	check(hub.jobs.chip_text().begins_with("▼ 2"), "The clock chip counts both: %s" % hub.jobs.chip_text())
	var waiting_job = plugin.queue[0].job
	check(waiting_job.can_stop() and hub.jobs.stop(waiting_job), "The waiting game can be stopped from Activity")
	check(await wait_until(func(): return fake.removed.has("r17")) and plugin.queue.is_empty() and waiting_job.state == "stopped", "…which takes it off RomM's queue for this device")
	var running_job = plugin.active.job
	check(hub.jobs.stop(running_job), "The downloading game can be stopped too")
	check(await wait_until(func(): return plugin.active.is_empty() and running_job.state == "stopped"), "…and its job ends as stopped")
	fake.hold = false

	# --- a request with no files fails cleanly instead of jamming the queue
	reported = fake.reports.size()
	var empty_request := request("r12", 1, [])
	empty_request["file_ids"] = null
	fake.taken = [empty_request]
	plugin.check()
	check(await wait_until(func(): return fake.reports.size() == reported + 1 and plugin.active.is_empty()), "A request with no files is reported")
	check(str(fake.reports.back().reason).contains("no files"), "…as failed, with why: %s" % [fake.reports.back()])

	# --- Install on device not switched on in RomM: shown on the page and tried again
	plugin.state.remote_install = false
	fake.device_update = {}
	check(plugin.page("root", {}).rows.any(func(row): return row.id == "setup_problem"), "The page says RomM hasn't turned on Install on device")
	fake.taken = []
	plugin.check()
	check(await wait_until(func(): return plugin.state.remote_install == true and fake.device_update.has("capabilities")), "The next check asks RomM again, and it sticks")
	check(not plugin.page("root", {}).rows.any(func(row): return row.id == "setup_problem"), "…and the warning goes")

	# --- no ROM folder: the game waits instead of failing, and arrives once there is one
	reported = fake.reports.size()
	DirAccess.remove_absolute(cartridge)
	host.default_rom_dir = ""
	fake.taken = [request("r13", 1, [11])]
	plugin.check()
	check(await wait_until(func(): return plugin.waiting_note.contains("No ROM folder") and plugin.queue.size() == 1), "Without a ROM folder the game waits: %s" % plugin.waiting_note)
	check(fake.reports.size() == reported, "…and RomM is not told it failed")
	host.default_rom_dir = library
	check(await wait_until(func(): return fake.reports.size() == reported + 1), "With a ROM folder again it is tried by itself")
	check(fake.reports.back().id == "r13" and fake.reports.back().status == "done" and FileAccess.file_exists(cartridge), "…and arrives")

	# --- a download that stalls is stopped and tried again
	reported = fake.reports.size()
	DirAccess.remove_absolute(cartridge)
	plugin.stall_seconds = 0.2
	fake.hold = true
	fake.taken = [request("r14", 1, [11])]
	plugin.check()
	check(await wait_until(func(): return plugin.waiting_note.contains("stalled")), "A download with no progress counts as stalled: %s" % plugin.waiting_note)
	check(fake.reports.size() == reported, "…without failing it in RomM")
	fake.hold = false
	check(await wait_until(func(): return fake.reports.size() == reported + 1), "It is tried again")
	check(fake.reports.back().id == "r14" and fake.reports.back().status == "done", "…and arrives")
	plugin.stall_seconds = 60.0

	# --- RomM stops accepting the key: one refusal is not enough (it may be a proxy or a restart)
	fake.taken = []
	fake.reject = true
	plugin.check()
	check(await wait_until(func(): return plugin.unauthorized == 1 and not plugin.checking), "A refused claim is counted")
	check(plugin.paired() and plugin.last_problem.contains("1 of 3"), "One refusal keeps the pairing: %s" % plugin.last_problem)
	plugin.check()
	await wait_until(func(): return plugin.unauthorized == 2 and not plugin.checking)
	plugin.check()
	check(await wait_until(func(): return not plugin.paired()), "Three refusals in a row unpair the device")
	check(plugin.last_problem.contains("Pair it again") and plugin.server() == "http://192.168.0.5:8080", "It says to pair again and keeps the address")
	fake.reject = false

	# --- switched off: background work stops; on again: it resumes
	hub.set_enabled("romm", false)
	check(not plugin.running and not hub.roms.running.has("romm"), "Switching the plugin off stops it")
	hub.set_enabled("romm", true)
	check(plugin.running, "Switching it on starts it again")

	host.settings_panel.free()
	remove_tree(library)
	remove_tree(ProjectSettings.globalize_path(data_dir))
	quit(1 if failures > 0 else 0)
