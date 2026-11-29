extends Node
## The "video_source" service: playing a plugin's items and the queue behind
## them, and the titles of the files plugins make. Owned by plugin_host.gd as
## `videos`. One item resolves at a time; a late answer for something the user
## has left is dropped.
## Progress that must not rebuild the page: a line under the heading, and the loading item's row.
signal status_changed(text: String, page: String)
signal progress_changed
signal loading(title: String)
signal load_finished(ok: bool, message: String)
const PluginApi = preload("res://scripts/plugins/plugin_api.gd")
const VideoSession = preload("res://scripts/video/video_session.gd")
const CAPABILITY := "video_source"
## Items that fail to resolve in a row before the queue gives up.
const MAX_SKIPS := 3
const TITLES_PATH := "user://plugin_data/titles.json"
## The plugin host this belongs to.
var hub: Node
var token := 0
var resolving_plugin := ""
## The play queue: {plugin, items, index, path}. Active only while its video plays.
var queue: Dictionary = {}
## Display names for files a plugin made (a cached video is named by its id).
var titles: Dictionary = {}
## The video being made ready, as a job (jobs.gd): it shows in the chip while it
## loads and goes once it plays or fails (the player sees that at once).
var loading_job = null

## What a video source sees of CRT XR, on top of the common plugin API.
class VideoApi extends PluginApi:
	var videos: Node
	func playback_problem() -> String: return videos.playback_problem()

func make_api() -> RefCounted:
	var api := VideoApi.new()
	api.videos = self
	return api

## The main scene, which plays the files.
var host: Node:
	get: return hub.host if hub != null else null

func _ready() -> void:
	progress_changed.connect(func():
		if loading_job == null or resolving_plugin.is_empty(): return
		var object: RefCounted = hub.instances.get(resolving_plugin)
		if object != null and not str(object.progress()).is_empty(): loading_job.describe(str(object.progress())))
	if FileAccess.file_exists(TITLES_PATH):
		var saved = JSON.parse_string(FileAccess.get_file_as_string(TITLES_PATH))
		if saved is Dictionary: titles = saved

func title_for(path: String) -> String:
	return str(titles.get(path, path.get_file().get_basename()))

func remember_title(path: String, title: String) -> void:
	if title.is_empty() or titles.get(path, "") == title: return
	titles[path] = title
	DirAccess.make_dir_recursive_absolute(TITLES_PATH.get_base_dir())
	var file := FileAccess.open(TITLES_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(titles))
		file.close()

## Switched-on video sources, for the Videos menu.
func providers() -> Array:
	return hub.registry.with_capability(CAPABILITY).filter(func(record): return hub.is_enabled(record.id))

func playback_problem() -> String:
	return "" if VideoSession.available() else "Video playback is unavailable: " + VideoSession.unavailable_reason()

## The host switched a plugin off: stop waiting for it.
func plugin_disabled(id: String) -> void:
	if resolving_plugin == id: cancel_pending()

func begin_job(item: Dictionary) -> void:
	end_job()
	if hub == null or hub.jobs == null: return
	loading_job = hub.jobs.start({"title": str(item.get("title", "Video")), "source": str(hub.registry.plugins.get(resolving_plugin, {}).get("name", resolving_plugin)),
		"kind": "wanted", "state": "running", "detail": "Getting it ready", "stop": func(): cancel_pending()})

func end_job() -> void:
	if loading_job != null and hub != null and hub.jobs != null: hub.jobs.discard(loading_job)
	loading_job = null

func announce_loading(item: Dictionary) -> void:
	begin_job(item)
	var title := str(item.get("title", "video"))
	loading.emit(title)
	# With the menu closed (autoplay, Next from the pause menu) the TV says what is coming.
	if host != null and is_instance_valid(host.settings_panel) and not host.settings_panel.visible: host.flash_video_bar("Loading “%s”…" % title)

## Resolves `item` and plays it; `items` and `index` set up the queue.
func play(plugin_id: String, item: Dictionary, items: Array = [], index := 0) -> void:
	cancel_pending(false)
	token += 1
	var mine := token
	var object: RefCounted = hub.plugin(plugin_id)
	if object == null: load_finished.emit(false, "The plugin could not be loaded."); return
	resolving_plugin = plugin_id
	announce_loading(item)
	var result: Dictionary = await object.resolve(item)
	if mine != token: return
	resolving_plugin = ""
	end_job()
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
	var object: RefCounted = hub.instances.get(resolving_plugin)
	token += 1
	resolving_plugin = ""
	end_job()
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
	var object: RefCounted = hub.plugin(plugin_id)
	if object == null: return
	var skipped := 0
	while index >= 0 and index < items.size() and skipped <= MAX_SKIPS:
		var item: Dictionary = items[index]
		resolving_plugin = plugin_id
		announce_loading(item)
		var result: Dictionary = await object.resolve(item)
		if mine != token: return
		resolving_plugin = ""
		end_job()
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
