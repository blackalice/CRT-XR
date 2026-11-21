extends RefCounted
## Finds optional plugins without running any of their code. A plugin is a
## folder holding plugin.json and an entry script. Folders are read from the
## bundled res://plugins, a plugins folder beside the executable, and
## user://plugins, in that order: a later location replaces an earlier one with
## the same id, so a plugin can be added, updated or removed without a new build.
const API_VERSION := 1
const KNOWN_CAPABILITIES := ["video_source"]
const ID_PATTERN := "^[a-z0-9][a-z0-9._-]{1,47}$"
## id -> {id, name, version, summary, capabilities, dir, origin, entry, manifest}
var plugins: Dictionary = {}
## Human-readable problems found by the last scan; also kept in the log.
var diagnostics: PackedStringArray = []
var roots: Array = []
var loaded: Dictionary = {}

func _init(search_roots: Array = []) -> void:
	roots = search_roots if not search_roots.is_empty() else default_roots()

static func default_roots() -> Array:
	var result: Array = [{"path": "res://plugins", "origin": "bundled"},
		{"path": OS.get_executable_path().get_base_dir().path_join("plugins"), "origin": "installed"},
		{"path": "user://plugins", "origin": "user"}]
	var extra := OS.get_environment("CRT_XR_PLUGINS_DIR")
	if not extra.is_empty(): result.append({"path": extra, "origin": "user"})
	return result

## "windows", "macos", "android", or "linuxbsd" for Linux and the BSDs (Godot's feature name).
static func platform_key() -> String:
	var name := OS.get_name().to_lower()
	return "linuxbsd" if name in ["linux", "freebsd", "netbsd", "openbsd", "bsd"] else name

func scan() -> void:
	plugins = {}; diagnostics = []; loaded = {}
	for root in roots:
		var found: Dictionary = {}
		var directory := DirAccess.open(root.path)
		if directory == null: continue
		var names := Array(directory.get_directories())
		names.sort()
		for name in names:
			var dir: String = str(root.path).path_join(name)
			var record := read_package(dir, str(root.origin))
			if record.has("error"): diagnostics.append("%s: %s" % [dir, record.error]); continue
			if record.has("skip"): continue
			if found.has(record.id):
				diagnostics.append("Duplicate plugin id “%s”: %s and %s are both in %s. Kept %s." % [record.id, found[record.id].dir, dir, root.path, found[record.id].dir])
				continue
			found[record.id] = record
		for id in found:
			if plugins.has(id) and str(plugins[id].version) != str(found[id].version):
				diagnostics.append("Plugin “%s” %s (%s) replaced version %s (%s)." % [id, found[id].version, found[id].origin, plugins[id].version, plugins[id].origin])
			plugins[id] = found[id]
	for line in diagnostics: push_warning("Plugin: " + line)

## Reads one folder's manifest. Returns {error} for a bad package, {skip} for
## one built for another platform, or the plugin's record.
static func read_package(dir: String, origin: String) -> Dictionary:
	var path := dir.path_join("plugin.json")
	if not FileAccess.file_exists(path): return {"error": "no plugin.json"}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary: return {"error": "plugin.json is not valid JSON"}
	var parsed: Dictionary = json.data
	var problem := validate(parsed)
	if not problem.is_empty(): return {"error": problem}
	var platforms = parsed.get("platforms", [])
	if platforms is Array and not platforms.is_empty() and platform_key() not in platforms.map(func(p): return str(p).to_lower()):
		return {"skip": true}
	var entry := str(parsed.entry)
	if entry.is_absolute_path() or ".." in entry: return {"error": "entry must be a file inside the plugin folder"}
	if not FileAccess.file_exists(dir.path_join(entry)) and not ResourceLoader.exists(dir.path_join(entry)): return {"error": "entry script %s is missing" % entry}
	return {"id": str(parsed.id), "name": str(parsed.name), "version": str(parsed.version), "summary": str(parsed.get("summary", "")),
		"capabilities": Array(parsed.capabilities), "dir": dir, "origin": origin, "entry": entry, "manifest": parsed}

## "" when the manifest is acceptable, else what is wrong with it.
static func validate(manifest: Dictionary) -> String:
	for key in ["id", "name", "version", "entry"]:
		if not manifest.get(key) is String or str(manifest[key]).strip_edges().is_empty(): return "“%s” is missing" % key
	var expression := RegEx.new()
	expression.compile(ID_PATTERN)
	if expression.search(str(manifest.id)) == null: return "id “%s” must be lower-case letters, digits, . _ - (2–48 characters)" % manifest.id
	if not (manifest.get("api") is float or manifest.get("api") is int): return "“api” (the host API version) is missing"
	if int(manifest.api) != API_VERSION: return "needs host API %s; this CRT XR provides %d" % [str(manifest.api), API_VERSION]
	if not manifest.get("capabilities") is Array or manifest.capabilities.is_empty(): return "“capabilities” must list at least one capability"
	for capability in manifest.capabilities:
		if str(capability) not in KNOWN_CAPABILITIES: return "unknown capability “%s”" % str(capability)
	return ""

func with_capability(capability: String) -> Array:
	var result: Array = []
	var ids := plugins.keys()
	ids.sort()
	for id in ids:
		if capability in plugins[id].capabilities: result.append(plugins[id])
	return result

## Loads a script from a plugin folder at run time (also from user://, which a
## preload cannot reach). Cached by path.
static var script_cache: Dictionary = {}
static func load_script(path: String) -> GDScript:
	if script_cache.has(path): return script_cache[path]
	var script: GDScript
	if path.begins_with("res://"):
		script = load(path) as GDScript
	else:
		script = GDScript.new()
		script.source_code = FileAccess.get_file_as_string(path)
		script.resource_path = path
		if script.reload() != OK: script = null
	if script != null: script_cache[path] = script
	return script

## The plugin's running object, created on first use and kept. Null with a
## diagnostic when its script fails to load.
func instance(id: String, api: RefCounted) -> RefCounted:
	if loaded.has(id): return loaded[id]
	if not plugins.has(id): return null
	var record: Dictionary = plugins[id]
	var script := load_script(str(record.dir).path_join(str(record.entry)))
	if script == null:
		diagnostics.append("%s: entry script could not be loaded" % record.dir)
		return null
	var object = script.new()
	if not object is RefCounted:
		diagnostics.append("%s: entry script must extend RefCounted" % record.dir)
		return null
	object.dir = record.dir
	object.manifest = record.manifest
	object.setup(api)
	loaded[id] = object
	return object
