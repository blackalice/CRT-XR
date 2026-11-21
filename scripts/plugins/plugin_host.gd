extends Node
## Owns the plugin registry and everything plugins share: HTTP, a place to keep
## data, picture fetching, playing a plugin's items and the queue behind them.
## One item resolves at a time; a late answer for something the user has left is
## dropped.
signal changed
## Progress that must not rebuild the page: a line under the heading, and the loading item's row.
signal status_changed(text: String, page: String)
signal progress_changed
signal loading(title: String)
signal load_finished(ok: bool, message: String)
const Registry = preload("res://scripts/plugins/plugin_registry.gd")
const PluginHttp = preload("res://scripts/plugins/plugin_http.gd")
const VideoSession = preload("res://scripts/video/video_session.gd")
const DATA_ROOT := "user://plugin_data"
## Items that fail to resolve in a row before the queue gives up.
const MAX_SKIPS := 3
var host: Node
var registry: RefCounted
var http: Node
var instances: Dictionary = {}
var token := 0
var resolving_plugin := ""
## The play queue: {plugin, items, index, path}. Active only while its video plays.
var queue: Dictionary = {}
## Display names for files a plugin made (a cached video is named by its id).
var titles: Dictionary = {}
const TITLES_PATH := "user://plugin_data/titles.json"
const STATE_PATH := "user://plugin_data/plugins.json"
## Plugin ids the player has switched off. A plugin stays installed; it just is not offered.
var disabled: Dictionary = {}

func _init(search_roots: Array = []) -> void:
	registry = Registry.new(search_roots)

func title_for(path: String) -> String:
	return str(titles.get(path, path.get_file().get_basename()))

func remember_title(path: String, title: String) -> void:
	if title.is_empty() or titles.get(path, "") == title: return
	titles[path] = title
	DirAccess.make_dir_recursive_absolute(DATA_ROOT)
	var file := FileAccess.open(TITLES_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(titles))
		file.close()

func is_enabled(id: String) -> bool:
	return not disabled.has(id)

func set_enabled(id: String, enabled: bool) -> void:
	if enabled: disabled.erase(id)
	else:
		disabled[id] = true
		if resolving_plugin == id: cancel_pending()
	DirAccess.make_dir_recursive_absolute(DATA_ROOT)
	var file := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"disabled": disabled.keys()}))
		file.close()
	changed.emit()

## Every plugin found, switched on or off, for the settings page.
func installed() -> Array:
	var result: Array = registry.plugins.values()
	result.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	return result

func origin_text(origin: String) -> String:
	return {"bundled": "Bundled with CRT XR", "installed": "Installed beside the program", "user": "In your plugins folder"}.get(origin, origin)

func plugin_folders() -> Array:
	var result: Array = []
	for root in registry.roots:
		if str(root.origin) == "bundled": continue
		result.append(ProjectSettings.globalize_path(str(root.path)) if str(root.path).begins_with("user://") else str(root.path))
	return result

func _ready() -> void:
	if FileAccess.file_exists(STATE_PATH):
		var state = JSON.parse_string(FileAccess.get_file_as_string(STATE_PATH))
		if state is Dictionary:
			for id in state.get("disabled", []): disabled[str(id)] = true
	if FileAccess.file_exists(TITLES_PATH):
		var saved = JSON.parse_string(FileAccess.get_file_as_string(TITLES_PATH))
		if saved is Dictionary: titles = saved
	http = PluginHttp.new()
	http.name = "PluginHttp"
	add_child(http)
	registry.scan()

## What a plugin sees of CRT XR.
class Api extends RefCounted:
	var owner: Node
	var plugin_id := ""
	func http() -> Node: return owner.http
	func data_dir() -> String:
		var path: String = owner.DATA_ROOT.path_join(plugin_id)
		DirAccess.make_dir_recursive_absolute(path)
		return path
	func load_script(relative: String) -> GDScript:
		return owner.Registry.load_script(str(owner.registry.plugins[plugin_id].dir).path_join(relative))
	## The page's data changed: rebuilds it. Use sparingly; it redraws every row.
	func redraw() -> void: owner.changed.emit()
	## A progress line for `page` (all pages when empty), written in place. "" clears it.
	func status(text: String, page := "") -> void: owner.status_changed.emit(text, page)
	## The loading item's progress() changed: updated in place, nothing is rebuilt.
	func progress_changed() -> void: owner.progress_changed.emit()
	func playback_problem() -> String: return owner.playback_problem()

func playback_problem() -> String:
	return "" if VideoSession.available() else "Video playback is unavailable: " + VideoSession.unavailable_reason()

func _exit_tree() -> void:
	for object in instances.values(): object.shutdown()

func providers() -> Array:
	return registry.with_capability("video_source").filter(func(record): return is_enabled(record.id))

func plugin(id: String) -> RefCounted:
	if instances.has(id): return instances[id]
	var api := Api.new()
	api.owner = self
	api.plugin_id = id
	var object: RefCounted = registry.instance(id, api)
	if object != null: instances[id] = object
	return object

func announce_loading(item: Dictionary) -> void:
	var title := str(item.get("title", "video"))
	loading.emit(title)
	# With the menu closed (autoplay, Next from the pause menu) the TV says what is coming.
	if host != null and is_instance_valid(host.settings_panel) and not host.settings_panel.visible: host.flash_video_bar("Loading \u201c%s\u201d\u2026" % title)

## Resolves `item` and plays it; `items` and `index` set up the queue.
func play(plugin_id: String, item: Dictionary, items: Array = [], index := 0) -> void:
	cancel_pending(false)
	token += 1
	var mine := token
	var object := plugin(plugin_id)
	if object == null: load_finished.emit(false, "The plugin could not be loaded."); return
	resolving_plugin = plugin_id
	announce_loading(item)
	var result: Dictionary = await object.resolve(item)
	if mine != token: return
	resolving_plugin = ""
	var problem := start(result, plugin_id, items, index)
	load_finished.emit(problem.is_empty(), problem)

## Plays a resolved file and sets the queue. "" on success, else what went wrong.
func start(result: Dictionary, plugin_id: String, items: Array, index: int) -> String:
	if not bool(result.get("ok", false)): return str(result.get("message", "Could not play this item."))
	var path := str(result.path)
	if index >= 0 and index < items.size(): remember_title(path, str(items[index].get("title", "")))
	if host != null:
		var from: float = host.video_library.position(path)
		if from < host.video_library.RESUME_MIN_SECONDS: from = 0.0
		if not host.play_video(path, from): return host.startup_message
	queue = {"plugin": plugin_id, "items": items, "index": index, "path": path}
	return ""

## B while loading: stop waiting and let the plugin end its work.
func cancel_pending(announce := true) -> void:
	if resolving_plugin.is_empty(): return
	var object: RefCounted = instances.get(resolving_plugin)
	token += 1
	resolving_plugin = ""
	if object != null: object.cancel()
	if announce: load_finished.emit(false, "Cancelled")

func is_loading() -> bool:
	return not resolving_plugin.is_empty()

func has_queue() -> bool:
	return not queue.is_empty() and host != null and host.video.loaded and host.video.path == queue.path

func queue_position() -> String:
	return "%d of %d" % [int(queue.index) + 1, queue.items.size()] if has_queue() else ""

func can_step(direction: int) -> bool:
	return has_queue() and int(queue.index) + direction >= 0 and int(queue.index) + direction < queue.items.size()

## Plays the neighbour, skipping items that cannot be resolved (bounded).
func step(direction: int) -> void:
	if not can_step(direction): return
	var plugin_id: String = queue.plugin
	var items: Array = queue.items
	var index: int = int(queue.index) + direction
	cancel_pending(false)
	token += 1
	var mine := token
	var object := plugin(plugin_id)
	if object == null: return
	var skipped := 0
	while index >= 0 and index < items.size() and skipped <= MAX_SKIPS:
		var item: Dictionary = items[index]
		resolving_plugin = plugin_id
		announce_loading(item)
		var result: Dictionary = await object.resolve(item)
		if mine != token: return
		resolving_plugin = ""
		if start(result, plugin_id, items, index).is_empty():
			load_finished.emit(true, "")
			return
		skipped += 1
		index += direction
	queue = {}
	load_finished.emit(false, "Stopped: the following items could not be played.")

## Wired to the video session's end: the queue moves on for its own video only.
func video_finished() -> bool:
	if not has_queue() or not can_step(1): return false
	step.call_deferred(1)
	return true
