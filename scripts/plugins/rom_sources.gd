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
	## Awaitable: a library file with the same contents as `piece`, or "". See find_in_library().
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

## Where a platform's games go: {path, system, problem}. `names` are the
## platform's folder names as the source knows them ("psx", "ps"), best first.
## An existing folder for the same console under the ROM folder wins (so games
## join "PlayStation" when that is what the player named it); otherwise the
## first name that CRT XR knows becomes a new folder.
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
		return {"path": "", "system": "", "problem": "CRT XR does not play %s games" % (str(names[0]) if not names.is_empty() else "these")}
	if root.is_empty():
		return {"path": "", "system": system, "problem": "No ROM folder is set in CRT XR (Games → Library setup)"}
	var dir := DirAccess.open(root)
	if dir == null:
		return {"path": "", "system": system, "problem": "The ROM folder is not available (is its SD card in?)"}
	var existing := ""
	for sub in dir.get_directories():
		if ConsoleFolders.system(sub) != system: continue
		if ConsoleFolders.key(sub) == ConsoleFolders.key(chosen): existing = sub; break
		if existing.is_empty(): existing = sub
	return {"path": root.path_join(existing if not existing.is_empty() else chosen), "system": system, "problem": ""}

## Hashing reads this much per frame, so a large cartridge never stalls the menu.
const HASH_CHUNK := 4 * 1024 * 1024
## Files opened per frame while sizes are compared.
const FILES_PER_FRAME := 32
## A disc's sheet (.cue) names its tracks: files beside it are compared too.
const SHEETS := ["cue", "gdi", "m3u", "ccd", "toc"]
const Archive = preload("res://scripts/content/rom_archive.gd")

## A library file of `system` with the same contents as `piece` ({size, crc,
## sha1, chd_sha1}, from the source), whatever its name, format or folder; ""
## when none is found or the library is not available. Only sizes are compared
## until one matches: a ZIP entry then matches by its CRC, a CHD by the SHA-1 in
## its header, and a loose file by its SHA-1, read a few MiB per frame.
func find_in_library(system: String, piece: Dictionary) -> String:
	var size := int(piece.get("size", 0))
	var crc := str(piece.get("crc", "")).to_lower()
	var sha1 := str(piece.get("sha1", "")).to_lower()
	var chd_sha1 := str(piece.get("chd_sha1", "")).to_lower()
	var menu = host.get("settings_panel") if host != null else null
	var index = menu.get("rom_index") if menu != null and is_instance_valid(menu) else null
	if index == null or (size <= 0 and chd_sha1.is_empty()): return ""
	var opened := 0
	for game in Array(index.games.get(system, [])).duplicate():
		var path := str(game.path)
		var extension := path.get_extension().to_lower()
		if extension == "zip":
			if crc.is_empty(): continue
			for entry in Archive.entries(path):
				if int(entry.size) == size and ("%08x" % int(entry.crc)) == crc: return path
		elif extension == "chd":
			if not chd_sha1.is_empty() and chd_sha1 in chd_hashes(path): return path
		else:
			var candidates: Array = [path]
			if extension in SHEETS:
				var dir := DirAccess.open(path.get_base_dir())
				if dir != null:
					for file in dir.get_files(): if file != path.get_file(): candidates.append(path.get_base_dir().path_join(file))
			for candidate in candidates:
				opened += 1
				if opened % FILES_PER_FRAME == 0: await get_tree().process_frame
				var file := FileAccess.open(candidate, FileAccess.READ)
				if file == null or file.get_length() != size or sha1.is_empty(): continue
				if await sha1_of(file) == sha1: return candidate
		opened += 1
		if opened % FILES_PER_FRAME == 0: await get_tree().process_frame
	return ""

func sha1_of(file: FileAccess) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA1)
	while file.get_position() < file.get_length():
		hashing.update(file.get_buffer(mini(HASH_CHUNK, file.get_length() - file.get_position())))
		await get_tree().process_frame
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
