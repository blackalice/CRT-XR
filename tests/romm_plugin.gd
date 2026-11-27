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

## The main scene, as far as a ROM source sees it.
class FakeHost extends Node:
	var emulator := FakePlayer.new()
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
	var reject := false
	var deleted := ""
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
		if path.begins_with("/api/devices/device-1/installs/") and method == HTTPClient.METHOD_PUT:
			var id := path.get_file()
			var held := taken.filter(func(request): return request.id == id)
			if held.is_empty(): return answer(404, {"detail": "Install request %s not found" % id})
			taken.erase(held[0])
			reports.append({"id": id, "status": data.status, "reason": data.get("reason", "")})
			return answer(200, held[0])
		if path.begins_with("/api/roms/"):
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
	hub.videos.status_changed.connect(func(text: String, _page: String): statuses.append(text))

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
	check(by_id.get("r3", {}).get("status") == "failed" and str(by_id.r3.reason).contains("does not play"), "A console CRT XR can't play is reported failed, with why: %s" % [by_id.get("r3")])
	var first: Dictionary = fake.downloads[0]
	check(first.signed and str(first.url).contains("/api/roms/1/content/Fixture%20Quest%20") and str(first.url).ends_with(".sfc?file_ids=11"), "Downloads ask for the request's files, signed: %s" % [first.url])
	check(str(fake.downloads[1].url).contains("file_ids=21,22"), "A several-file game asks for all its files")
	check(host.library_changes == 2, "The library is found again after each new game (%d)" % host.library_changes)
	check(host.notices.any(func(text): return text.contains("Fixture Quest") and text.contains("library")), "The TV says a game arrived")
	check(not statuses.any(func(text): return str(text).begins_with("Downloading")), "No progress lines are sent while the RomM page is closed")
	var history_labels: Array = plugin.page("root", {}).rows.map(func(row): return row.label)
	check(history_labels.has("✓ Disc Saga · PlayStation") and history_labels.any(func(label): return str(label).begins_with("✗ Office Game")), "The page lists what arrived and what didn't: %s" % [history_labels])

	# --- a request RomM hands back again (taken but not ended) is not downloaded twice
	var count: int = fake.downloads.size()
	fake.taken = [request("r1", 1, [11])]
	plugin.known.erase("r1")
	plugin.check()
	check(await wait_until(func(): return fake.reports.size() == 4), "A game sent again is reported")
	check(fake.reports.back().status == "already_installed" and fake.downloads.size() == count, "A game already in the folder is not downloaded again")

	# --- cancelled in RomM mid-download: the download stops and nothing is reported
	fake.hold = true
	fake.taken = [request("r5", 1, [11])]
	DirAccess.remove_absolute(cartridge)
	plugin.check()
	check(await wait_until(func(): return fake.holding.size() == 1), "A download is under way")
	check(plugin.page("root", {}).rows.any(func(row): return row.id == "active"), "The page shows the game downloading")
	fake.taken = []
	plugin.check()
	check(await wait_until(func(): return plugin.active.is_empty()), "Cancelled in RomM, the download stops")
	check(fake.cancelled.size() == 1 and fake.reports.size() == 4, "Nothing is reported for a request RomM already ended")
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
	host.emulator.loaded = false
	check(await wait_until(func(): return host.library_changes == changes_before + 1 and host.notices.back() == "Fixture notice"), "Both happen once play ends")

	# --- RomM stops accepting the key
	fake.reject = true
	plugin.check()
	check(await wait_until(func(): return not plugin.paired()), "A refused key unpairs the device")
	check(plugin.last_problem.contains("Pair it again") and plugin.server() == "http://192.168.0.5:8080", "It says to pair again and keeps the address")
	fake.reject = false

	# --- switched off: background work stops; on again: it resumes
	hub.set_enabled("romm", false)
	check(not plugin.running and not hub.roms.running.has("romm"), "Switching the plugin off stops it")
	hub.set_enabled("romm", true)
	check(plugin.running, "Switching it on starts it again")

	remove_tree(library)
	remove_tree(ProjectSettings.globalize_path(data_dir))
	quit(1 if failures > 0 else 0)
