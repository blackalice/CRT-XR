extends Node
## The "rom_source" service: plugins that bring games into the ROM folder. Owned
## by plugin_host.gd as `roms`. A switched-on ROM source starts with CRT XR and
## runs in the background (a RomM server's install queue, say); this gives it
## the ROM folder, a console's folder in it and the duplicate check (both from
## library_lookup.gd), and a way to say the library changed.
## While a game plays nothing may cost it frames: ROM sources are told
## (busy_changed) so they hold downloads, the library rescan waits until play
## ends, and notices are held for the pause menu (jobs.gd).
const PluginApi = preload("res://scripts/plugins/plugin_api.gd")
const LibraryLookup = preload("res://scripts/content/library_lookup.gd")
const CAPABILITY := "rom_source"
## The plugin host this belongs to.
var hub: Node
## Ids of ROM sources whose start() has run.
var running: Dictionary = {}
## A game was loaded at the last frame.
var was_busy := false
## Asked for while busy, done when play ends.
var rescan_waiting := false

## What a ROM source sees of CRT XR, on top of the common plugin API.
class RomApi extends PluginApi:
	var roms: Node
	func rom_root() -> String: return roms.rom_root()
	func folder_for(names: Array) -> Dictionary: return roms.folder_for(names)
	func library_changed() -> void: roms.library_changed()
	func notify(text: String) -> void: roms.notify(text)
	func timer(seconds: float) -> SceneTreeTimer: return roms.get_tree().create_timer(seconds)
	## A game is loaded: hold heavy work (downloads) until busy_changed(false).
	func busy() -> bool: return roms.busy()
	## This plugin's page is on screen, so progress lines are worth sending.
	func page_open() -> bool: return roms.page_open(plugin_id)
	## Awaitable: a library file with the same contents as `piece`, or "" (also when
	## play started meanwhile). See find_in_library().
	func find_in_library(system: String, piece: Dictionary, stop := Callable(), progress := Callable()) -> String: return await roms.find_in_library(system, piece, stop, progress)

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

## Where a platform's games go: {path, system, problem, wait} (library_lookup.gd).
func folder_for(names: Array) -> Dictionary:
	return LibraryLookup.folder_for(rom_root(), names)

## A library file with the same contents as `piece`, or "" (also when play
## starts meanwhile): library_lookup.gd does the looking.
## `stop` (optional) ends the look early, as play starting does; `progress` gets (checked, total).
func find_in_library(system: String, piece: Dictionary, stop := Callable(), progress := Callable()) -> String:
	var menu = host.get("settings_panel") if host != null else null
	var index = menu.get("rom_index") if menu != null and is_instance_valid(menu) else null
	var give_up := func() -> bool: return busy() or (stop.is_valid() and stop.call())
	return await LibraryLookup.find(get_tree(), index, system, piece, give_up, progress)

## A game is loaded (playing, or paused under the menu): background work waits.
## Videos don't count (see jobs.gd).
func busy() -> bool:
	return hub.jobs.busy() if hub != null and hub.jobs != null else false

func page_open(id: String) -> bool:
	var menu = host.get("settings_panel") if host != null else null
	if menu == null or not is_instance_valid(menu) or not menu.visible or str(menu.get("mode")) != "plugin": return false
	return str(menu.plugins.current().get("plugin", "")) == id

## Checked once a frame (two property reads): tells ROM sources when play starts
## and ends, and does what waited for it.
func _process(_delta: float) -> void:
	if running.is_empty() and not rescan_waiting: return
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

func library_changed() -> void:
	if busy():
		rescan_waiting = true
		return
	if host != null and host.has_method("rom_library_changed"): host.rom_library_changed()

## Held for the pause menu while a game is loaded (jobs.gd), shown now otherwise.
func notify(text: String) -> void:
	hub.jobs.notify(text)
