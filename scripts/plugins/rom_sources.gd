extends Node
## The "rom_source" service: plugins that bring games into the ROM folder. Owned
## by plugin_host.gd as `roms`. A switched-on ROM source starts with CRT XR and
## runs in the background (a RomM server's install queue, say); this gives it
## the ROM folder, a console's folder in it, and a way to say the library changed.
## While a game or video plays nothing may cost it frames: ROM sources are told
## (busy_changed) so they hold downloads, and the library rescan and notices they
## ask for wait until play ends.
const PluginApi = preload("res://scripts/plugins/plugin_api.gd")
const ConsoleFolders = preload("res://scripts/content/console_folders.gd")
const CAPABILITY := "rom_source"
## The plugin host this belongs to.
var hub: Node
## Ids of ROM sources whose start() has run.
var running: Dictionary = {}
## A game or video was playing at the last frame.
var was_busy := false
## Asked for while busy, done when play ends.
var rescan_waiting := false
var notices_waiting: Array = []

## What a ROM source sees of CRT XR, on top of the common plugin API.
class RomApi extends PluginApi:
	var roms: Node
	func rom_root() -> String: return roms.rom_root()
	func folder_for(names: Array) -> Dictionary: return roms.folder_for(names)
	func library_changed() -> void: roms.library_changed()
	func notify(text: String) -> void: roms.notify(text)
	func timer(seconds: float) -> SceneTreeTimer: return roms.get_tree().create_timer(seconds)
	## A game or video is playing: hold heavy work (downloads) until busy_changed(false).
	func busy() -> bool: return roms.busy()
	## This plugin's page is on screen, so progress lines are worth sending.
	func page_open() -> bool: return roms.page_open(plugin_id)
	## Awaitable: a library file with the same contents as `piece`, or "" (also when
	## play started meanwhile). See find_in_library().
	func find_in_library(system: String, piece: Dictionary) -> String: return await roms.find_in_library(system, piece)

func make_api() -> RefCounted:
	var api := RomApi.new()
	api.roms = self
	return api

## The main scene.
var host: Node:
	get: return hub.host if hub != null else null

## Switched-on ROM sources, for the Games menu.
func providers() -> Array:
	return hub.registry.with_capability(CAPABILITY).filter(func(record): return hub.is_enabled(record.id))

## Starts every switched-on ROM source. Called once the registry has been read.
func start_all() -> void:
	for record in providers(): start(str(record.id))

func start(id: String) -> void:
	if running.has(id) or not hub.is_enabled(id): return
	var object: RefCounted = hub.plugin(id)
	if object == null or not object.has_method("start"): return
	running[id] = true
	object.start()

func plugin_disabled(id: String) -> void:
	if not running.has(id): return
	running.erase(id)
	var object: RefCounted = hub.instances.get(id)
	if object != null: object.stop()

func plugin_enabled(id: String) -> void:
	if CAPABILITY in hub.registry.plugins.get(id, {}).get("capabilities", []): start(id)

func rom_root() -> String:
	return str(host.default_rom_dir) if host != null and host.get("default_rom_dir") != null else ""

## Where a platform's games go: {path, system, problem, wait}. `names` are the
## platform's folder names as the source knows them ("psx", "ps"), best first.
## An existing folder for the same console under the ROM folder wins (so games
## join "PlayStation" when that is what the player named it); otherwise the
## first name that CRT XR knows becomes a new folder. When the ROM folder is
## itself that console's folder, games go straight into it. `wait` is true when
## the problem can pass (no ROM folder yet, its SD card out): hold the game, don't fail it.
func folder_for(names: Array) -> Dictionary:
	var root := rom_root()
	var system := ""
	var chosen := ""
	for name in names:
		var found := ConsoleFolders.system(str(name))
		if not found.is_empty():
			system = found
			chosen = str(name)
			break
	if system.is_empty():
		return {"path": "", "system": "", "problem": "CRT XR does not play %s games" % (str(names[0]) if not names.is_empty() else "these"), "wait": false}
	if root.is_empty():
		return {"path": "", "system": system, "problem": "No ROM folder is set yet (Games → Library locations)", "wait": true}
	var dir := DirAccess.open(root)
	if dir == null:
		return {"path": "", "system": system, "problem": "The ROM folder is not available (is its SD card in?)", "wait": true}
	var own := ConsoleFolders.system(root.get_file())
	if own == system: return {"path": root, "system": system, "problem": "", "wait": false}
	if not own.is_empty():
		return {"path": "", "system": system, "problem": "Your ROM folder is one console's folder (%s); choose the folder above it to receive other consoles' games" % root.get_file(), "wait": false}
	var existing := ""
	for sub in dir.get_directories():
		if ConsoleFolders.system(sub) != system: continue
		if ConsoleFolders.key(sub) == ConsoleFolders.key(chosen): existing = sub; break
		if existing.is_empty(): existing = sub
	return {"path": root.path_join(existing if not existing.is_empty() else chosen), "system": system, "problem": "", "wait": false}

## Main-thread time the library check may use per frame.
const SCAN_BUDGET_USEC := 2000
## Frames to wait for a library rescan to finish before checking anyway.
const SCAN_WAIT_FRAMES := 3600
const HASH_CHUNK := 1024 * 1024
## A disc's sheet (.cue) names its tracks: those files are compared too.
const SHEETS := ["cue", "gdi", "m3u", "ccd", "toc"]
const SHEET_LIMIT := 64 * 1024
const Archive = preload("res://scripts/content/rom_archive.gd")

## A library file of `system` with the same contents as `piece` ({size, crc,
## sha1, chd_sha1}, from the source), whatever its name, format or folder; ""
## when none is found, the library is not available, or play starts meanwhile
## (the caller holds its work then). It waits for a rescan to finish (a rescan
## empties the list first), compares sizes within a small time budget per frame,
## then a ZIP entry's CRC, a CHD's header SHA-1, or a loose file's SHA-1, which
## is computed on a worker thread so frames are never held up.
func find_in_library(system: String, piece: Dictionary) -> String:
	var size := int(piece.get("size", 0))
	var crc := str(piece.get("crc", "")).to_lower()
	var sha1 := str(piece.get("sha1", "")).to_lower()
	var chd_sha1 := str(piece.get("chd_sha1", "")).to_lower()
	var menu = host.get("settings_panel") if host != null else null
	var index = menu.get("rom_index") if menu != null and is_instance_valid(menu) else null
	if index == null or (size <= 0 and chd_sha1.is_empty()) or busy(): return ""
	var waited := 0
	while bool(index.get("scanning")) and waited < SCAN_WAIT_FRAMES:
		await get_tree().process_frame
		if busy(): return ""
		waited += 1
	var listings := {}
	var started := Time.get_ticks_usec()
	for game in Array(index.games.get(system, [])).duplicate():
		if Time.get_ticks_usec() - started > SCAN_BUDGET_USEC:
			await get_tree().process_frame
			if busy(): return ""
			started = Time.get_ticks_usec()
		var path := str(game.get("path", ""))
		var extension := path.get_extension().to_lower()
		if extension == "zip":
			if crc.is_empty(): continue
			for entry in Archive.entries(path):
				if int(entry.size) == size and ("%08x" % int(entry.crc)) == crc: return path
		elif extension == "chd":
			if not chd_sha1.is_empty() and chd_sha1 in chd_hashes(path): return path
		elif not sha1.is_empty():
			var candidates: Array = [path]
			if extension in SHEETS: candidates.append_array(sheet_files(path, listings))
			for candidate in candidates:
				var file := FileAccess.open(candidate, FileAccess.READ)
				if file == null or file.get_length() != size: continue
				file.close()
				var digest: String = await sha1_on_thread(candidate)
				if digest == "busy": return ""
				if digest == sha1: return candidate
				started = Time.get_ticks_usec()
	return ""

## The files beside a disc sheet that it names (its tracks), not the whole folder.
static func sheet_files(sheet: String, listings: Dictionary) -> Array:
	var file := FileAccess.open(sheet, FileAccess.READ)
	if file == null: return []
	var text := file.get_buffer(mini(file.get_length(), SHEET_LIMIT)).get_string_from_utf8().to_lower()
	var folder := sheet.get_base_dir()
	if not listings.has(folder): listings[folder] = DirAccess.get_files_at(folder)
	var result: Array = []
	for name in listings[folder]:
		if name != sheet.get_file() and text.contains(str(name).to_lower()): result.append(folder.path_join(name))
	return result

## SHA-1 of a file, read on a worker thread; "busy" when play started meanwhile.
func sha1_on_thread(path: String) -> String:
	var stop := [false]
	var digest := [""]
	var task := WorkerThreadPool.add_task(func(): digest[0] = hash_file(path, stop))
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
		if busy(): stop[0] = true
	WorkerThreadPool.wait_for_task_completion(task)
	return "busy" if stop[0] else str(digest[0])

static func hash_file(path: String, stop: Array) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return ""
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA1)
	while file.get_position() < file.get_length():
		if stop[0]: return ""
		hashing.update(file.get_buffer(mini(HASH_CHUNK, file.get_length() - file.get_position())))
	return hashing.finish().hex_encode()

## The SHA-1s a CHD (v5) header records: of its raw data, and of data and metadata.
static func chd_hashes(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 124 or file.get_buffer(8).get_string_from_ascii() != "MComprHD": return []
	file.seek(64)
	var raw := file.get_buffer(20).hex_encode()
	return [raw, file.get_buffer(20).hex_encode()]

## A game or a video is loaded (playing, or paused under the menu).
func busy() -> bool:
	if host == null: return false
	for name in ["emulator", "video"]:
		var player = host.get(name)
		if player != null and bool(player.get("loaded")): return true
	return false

func page_open(id: String) -> bool:
	var menu = host.get("settings_panel") if host != null else null
	if menu == null or not is_instance_valid(menu) or not menu.visible or str(menu.get("mode")) != "plugin": return false
	return str(menu.plugins.current().get("plugin", "")) == id

## Checked once a frame (two property reads): tells ROM sources when play starts
## and ends, and does what waited for it.
func _process(_delta: float) -> void:
	if running.is_empty() and not rescan_waiting and notices_waiting.is_empty(): return
	var now := busy()
	if now == was_busy: return
	was_busy = now
	for id in running:
		var object: RefCounted = hub.instances.get(id)
		if object != null and object.has_method("busy_changed"): object.busy_changed(now)
	if now: return
	if rescan_waiting:
		rescan_waiting = false
		library_changed()
	for text in notices_waiting: notify(text)
	notices_waiting.clear()

func library_changed() -> void:
	if busy():
		rescan_waiting = true
		return
	if host != null and host.has_method("rom_library_changed"): host.rom_library_changed()

func notify(text: String) -> void:
	if busy():
		notices_waiting.append(text)
		return
	if host != null and host.has_method("show_notice"): host.show_notice(text)
