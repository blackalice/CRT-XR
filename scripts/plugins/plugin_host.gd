extends Node
## Owns the plugin registry and what every plugin shares: switching plugins on
## and off, HTTP, a place to keep data, and creating a plugin's running object.
## What a capability does lives in its own service: `videos` (video_sources.gd)
## plays video sources' items; `roms` (rom_sources.gd) runs ROM sources in the
## background; emulator plugins are read by core_registry.gd.
## The job list and storage (scripts/activity) belong to the app, not to plugins:
## the main scene owns them and passes them in. Standalone (plugin tests) the
## host makes its own.
## Data changed, or a plugin was switched on or off: pages should rebuild.
signal changed
## A plugin page's progress, written in place without rebuilding it (any plugin
## with pages): a line under the heading for `page` (all pages when empty), and
## the loading item's own row.
signal status_changed(text: String, page: String)
signal progress_changed
const Registry = preload("res://scripts/plugins/plugin_registry.gd")
const PluginHttp = preload("res://scripts/plugins/plugin_http.gd")
const PluginApi = preload("res://scripts/plugins/plugin_api.gd")
const VideoSources = preload("res://scripts/plugins/video_sources.gd")
const RomSources = preload("res://scripts/plugins/rom_sources.gd")
const Jobs = preload("res://scripts/activity/jobs.gd")
const Storage = preload("res://scripts/activity/storage.gd")
const DATA_ROOT := "user://plugin_data"
const STATE_PATH := Registry.STATE_PATH
## The main scene.
var host: Node
var registry: RefCounted
var http: Node
var videos: Node
var roms: Node
## The app's job list (jobs.gd) and caches (storage.gd), borrowed from the main scene.
var jobs: Node
var storage: Node
var instances: Dictionary = {}
## Plugin ids the player has switched off. A plugin stays installed; it just is not offered.
var disabled: Dictionary = {}

func _init(search_roots: Array = [], app_jobs: Node = null, app_storage: Node = null) -> void:
	registry = Registry.new(search_roots)
	videos = VideoSources.new()
	videos.name = "VideoSources"
	videos.hub = self
	add_child(videos)
	jobs = app_jobs
	if jobs == null:
		jobs = Jobs.new()
		jobs.name = "Jobs"
		add_child(jobs)
	storage = app_storage
	if storage == null:
		storage = Storage.new()
		storage.name = "Storage"
		add_child(storage)
	roms = RomSources.new()
	roms.name = "RomSources"
	roms.hub = self
	add_child(roms)

func is_enabled(id: String) -> bool:
	return not disabled.has(id)

func set_enabled(id: String, enabled: bool) -> void:
	if enabled: disabled.erase(id)
	else:
		disabled[id] = true
		videos.plugin_disabled(id)
		roms.plugin_disabled(id)
	DirAccess.make_dir_recursive_absolute(DATA_ROOT)
	var file := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"disabled": disabled.keys()}))
		file.close()
	if enabled: roms.plugin_enabled(id)
	# Consoles come and go at once (the game playing runs on; see core_registry.gd).
	if "emulator" in registry.plugins.get(id, {}).get("capabilities", []) and host != null and host.has_method("emulator_plugins_changed"):
		host.emulator_plugins_changed()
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
	if jobs.host == null: jobs.host = host
	disabled = Registry.disabled_ids()
	http = PluginHttp.new()
	http.name = "PluginHttp"
	add_child(http)
	registry.scan()
	declare_caches()
	# ROM sources work in the background (an install queue), so they start now, not when opened.
	roms.start_all.call_deferred()

## Plugin caches: the thumbnails plugin lists share, and each plugin's own
## (from its manifest, or api.cache()). CRT XR's own caches are declared by the main scene.
func declare_caches() -> void:
	storage.declare("thumbnails", {"title": "Thumbnails", "path": PluginHttp.IMAGE_CACHE, "limit": PluginHttp.IMAGE_LIMIT, "note": "Pictures in plugin lists"})
	# A plugin's caches come from its manifest ("caches"), so they're listed
	# without loading its code: {title, folder (inside its data folder), limit_mb, note}.
	for record in registry.plugins.values():
		for cache in record.manifest.get("caches", []):
			if not cache is Dictionary or str(cache.get("folder", "")).is_empty() or ".." in str(cache.folder): continue
			storage.declare(str(record.id) + ":" + str(cache.get("title", cache.folder)), {"title": str(cache.get("title", cache.folder)),
				"path": DATA_ROOT.path_join(str(record.id)).path_join(str(cache.folder)), "limit": int(cache.get("limit_mb", 0)) * 1024 * 1024,
				"note": str(cache.get("note", "")), "source": str(record.id)})

func _exit_tree() -> void:
	for object in instances.values(): object.shutdown()

## The plugin's running object, created on first use. Null for a data-only
## plugin or one whose script fails to load.
func plugin(id: String) -> RefCounted:
	if instances.has(id): return instances[id]
	if not registry.plugins.has(id): return null
	var capabilities: Array = registry.plugins[id].capabilities
	var api: RefCounted = videos.make_api() if VideoSources.CAPABILITY in capabilities else roms.make_api() if RomSources.CAPABILITY in capabilities else PluginApi.new()
	api.owner = self
	api.plugin_id = id
	var object: RefCounted = registry.instance(id, api)
	if object != null: instances[id] = object
	return object
