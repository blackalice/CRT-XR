extends RefCounted
## Finds optional plugins without running any of their code. A plugin is a
## folder holding plugin.json and an entry script. Folders are read from the
## bundled res://plugins, a plugins folder beside the executable, and
## user://plugins, in that order: a later location replaces an earlier one with
## the same id, so a plugin can be added, updated or removed without a new build.
const API_VERSION := 1
const KNOWN_CAPABILITIES := ["video_source", "emulator", "rom_source"]
## Capabilities whose plugins run GDScript and so need an entry script. An
## "emulator" plugin is data only: consoles described for core_registry.gd.
## A "rom_source" brings games into the ROM folder (rom_sources.gd).
const CODE_CAPABILITIES := ["video_source", "rom_source"]
## Keys an emulator plugin's console may use: the ones core_registry.gd's
## DEFINITIONS already understand, plus the folder names that mean it.
const SYSTEM_KEYS := ["name", "short", "icon", "core", "extensions", "aspect", "controller", "analog", "triggers",
	"preview", "hardware", "context_first", "options", "bios_any", "bios_optional", "bios_option", "core_data", "folders",
	"speed", "buttons", "layout", "layout_remove", "layout_add", "presets", "core_options", "loading", "wide_tv", "cabinet", "discs",
	"bios_folder", "bios_note", "save_folder", "regions", "badge", "metadata", "arcade_sets_folder",
	"detect", "identity", "sram", "memory_card", "sampled_hash", "vmu", "other_names", "order"]
## Behaviours the host has, which a console switches on by name. DETECTORS must
## match core_registry.gd's DETECTORS and FOLDER_DETECTORS (tests/console_traits.gd checks).
const DETECTORS := ["gamecube_disc", "wii_disc", "sega_cd_header", "sega_header", "psx_disc", "ps2_disc", "psp_disc",
	"psx_eboot", "psp_eboot", "chd_folder", "zip_disc", "m3u", "arcade_romset"]
const BEHAVIOURS := {"identity": ["sha1", "sha1_skip_copier_header", "nintendo_id", "psp_serial", "ps2_serial", "arcade_set"],
	"sram": ["keep_tail"], "memory_card": ["per_game"]}
const NAME_SOURCES := ["game_db", "gametdb", "redump_csv", "arcade_dat"]
## Libretro button names a console's "buttons" and layouts may use.
const BUTTON_NAMES := ["b", "y", "select", "start", "up", "down", "left", "right", "a", "x", "l", "r", "l2", "r2", "l3", "r3"]
const SYSTEM_PATTERN := "^[a-z0-9_]{2,32}$"
## Switched-off plugins, written by plugin_host.gd and read here so code without
## the host (the core registry, tests) honours them too.
const STATE_PATH := "user://plugin_data/plugins.json"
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

## Plugin ids the player has switched off (Settings → Plugins).
static func disabled_ids() -> Dictionary:
	var result := {}
	if not FileAccess.file_exists(STATE_PATH): return result
	var state = JSON.parse_string(FileAccess.get_file_as_string(STATE_PATH))
	if state is Dictionary and state.get("disabled") is Array:
		for id in state.disabled: result[str(id)] = true
	return result

## `quiet` leaves the warnings to the plugin host, for a second scan of the same folders.
func scan(quiet := false) -> void:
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
	if not quiet:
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
	# CRT_XR_TEST_ALL_PLATFORMS=1 (tests only, never a release) reads plugins built for
	# other platforms too, so a Windows test run sees the consoles the Deck has.
	if platforms is Array and not platforms.is_empty() and platform_key() not in platforms.map(func(p): return str(p).to_lower()) and OS.get_environment("CRT_XR_TEST_ALL_PLATFORMS") != "1":
		return {"skip": true}
	var entry := str(parsed.get("entry", ""))
	if not entry.is_empty():
		if entry.is_absolute_path() or ".." in entry: return {"error": "entry must be a file inside the plugin folder"}
		if not FileAccess.file_exists(dir.path_join(entry)) and not ResourceLoader.exists(dir.path_join(entry)): return {"error": "entry script %s is missing" % entry}
	return {"id": str(parsed.id), "name": str(parsed.name), "version": str(parsed.version), "summary": str(parsed.get("summary", "")),
		"capabilities": Array(parsed.capabilities), "dir": dir, "origin": origin, "entry": entry, "manifest": parsed}

## "" when the manifest is acceptable, else what is wrong with it.
static func validate(manifest: Dictionary) -> String:
	for key in ["id", "name", "version"]:
		if not manifest.get(key) is String or str(manifest[key]).strip_edges().is_empty(): return "“%s” is missing" % key
	if manifest.has("entry") and not manifest.entry is String: return "“entry” must be a file name"
	# The page its Settings entry opens at (a video source's own settings).
	if manifest.has("settings_page") and not (manifest.settings_page is String and not str(manifest.settings_page).is_empty()): return "“settings_page” must name one of its pages"
	var expression := RegEx.new()
	expression.compile(ID_PATTERN)
	if expression.search(str(manifest.id)) == null: return "id “%s” must be lower-case letters, digits, . _ - (2–48 characters)" % manifest.id
	if not (manifest.get("api") is float or manifest.get("api") is int): return "“api” (the host API version) is missing"
	if int(manifest.api) != API_VERSION: return "needs host API %s; this CRT XR provides %d" % [str(manifest.api), API_VERSION]
	if not manifest.get("capabilities") is Array or manifest.capabilities.is_empty(): return "“capabilities” must list at least one capability"
	for capability in manifest.capabilities:
		if str(capability) not in KNOWN_CAPABILITIES: return "unknown capability “%s”" % str(capability)
	var needs_code: bool = manifest.capabilities.any(func(c): return str(c) in CODE_CAPABILITIES)
	if needs_code and str(manifest.get("entry", "")).strip_edges().is_empty(): return "“entry” is missing"
	if "emulator" in manifest.capabilities: return validate_emulator(manifest)
	return ""

static func is_text(value) -> bool: return value is String
static func is_list_of(value, check: Callable) -> bool: return value is Array and value.all(check)

## "" when a console's optional keys (docs/EMULATOR-PLUGINS-PLAN.md) have the right shape.
static func validate_traits(spec: Dictionary) -> String:
	for key in ["speed", "wide_tv", "discs", "analog", "triggers", "preview", "hardware", "context_first", "sampled_hash", "vmu"]:
		if spec.has(key) and not spec[key] is bool: return "“%s” must be true or false" % key
	var named := func(value): return value is String and str(value) in BUTTON_NAMES
	var button_map := func(value): return value is Dictionary and value.values().all(named)
	if spec.has("buttons") and not is_list_of(spec.buttons, func(e): return e is Array and e.size() == 2 and named.call(e[0]) and e[1] is String):
		return "“buttons” must list [button, name] pairs, buttons named " + ", ".join(BUTTON_NAMES)
	if spec.has("layout") and not (spec.layout is Dictionary and button_map.call(spec.layout.get("buttons")) and is_text(spec.layout.get("left_stick")) and is_text(spec.layout.get("right_stick"))):
		return "“layout” needs “buttons” (input: button), “left_stick” and “right_stick”"
	if spec.has("layout_remove") and not is_list_of(spec.layout_remove, is_text): return "“layout_remove” must list inputs"
	if spec.has("detect") and not is_list_of(spec.detect, func(d): return d is String and str(d) in DETECTORS): return "“detect” must list checks the host has: " + ", ".join(DETECTORS)
	for key in BEHAVIOURS:
		if spec.has(key) and not str(spec[key]) in BEHAVIOURS[key]: return "“%s” must be one of %s" % [key, ", ".join(BEHAVIOURS[key])]
	if spec.has("layout_add") and not button_map.call(spec.layout_add): return "“layout_add” must map inputs to buttons"
	if spec.has("presets") and not is_list_of(spec.presets, func(e): return e is Array and e.size() == 4 and e.slice(0, 3).all(is_text) and e[3] is Dictionary and button_map.call(e[3].get("buttons", {}))):
		return "“presets” must list [id, name, help, changes]"
	if spec.has("core_options") and not is_list_of(spec.core_options, func(o): return o is Array and o.size() >= 5 and o[0] is String and o[2] is Array and o[3] is Array and o[2].size() == o[3].size() and not o[2].is_empty()):
		return "“core_options” must list [option, label, choices, values, help, default label]"
	if spec.has("loading") and not (spec.loading is Dictionary and spec.loading.get("card", false) is bool and (spec.loading.get("hold_ms", 0) is float or spec.loading.get("hold_ms", 0) is int)):
		return "“loading” must be {card, hold_ms}"
	if spec.has("bios_folder") and not (spec.bios_folder is String and not str(spec.bios_folder).is_absolute_path() and not ".." in str(spec.bios_folder)): return "“bios_folder” must be a folder inside the system folder"
	if spec.has("bios_note") and not spec.bios_note is String: return "“bios_note” must be text"
	if spec.has("other_names") and not is_list_of(spec.other_names, is_text): return "“other_names” must list names"
	if spec.has("order") and not (spec.order is float or spec.order is int): return "“order” must be a number (its place in the library)"
	# Only the saves folder: a plugin console cannot write elsewhere.
	# Where in the system folder an arcade core looks for BIOS and parent sets.
	if spec.has("arcade_sets_folder") and not (spec.arcade_sets_folder is String and not str(spec.arcade_sets_folder).is_empty() and not str(spec.arcade_sets_folder).is_absolute_path() and not ".." in str(spec.arcade_sets_folder)): return "“arcade_sets_folder” must be a folder inside the system folder"
	if spec.has("save_folder") and not (spec.save_folder is String and str(spec.save_folder).begins_with("user://saves") and not ".." in str(spec.save_folder)): return "“save_folder” must be inside user://saves"
	if spec.has("regions") and not (spec.regions is Dictionary and spec.regions.values().all(func(r): return r is Dictionary and r.values().all(is_text))): return "“regions” must map a region to names"
	if spec.has("badge") and not (spec.badge is Array and spec.badge.size() == 2 and spec.badge.all(is_text) and Color.html_is_valid(str(spec.badge[1]))): return "“badge” must be [text, colour]"
	if spec.has("metadata"):
		var metadata = spec.metadata
		if not metadata is Dictionary: return "“metadata” must be an object"
		if metadata.has("game_db") and not (metadata.game_db is String and str(metadata.game_db).is_valid_filename()): return "“metadata.game_db” must be a file in the plugin folder"
		if metadata.has("names") and not str(metadata.names) in NAME_SOURCES: return "“metadata.names” must be one of " + ", ".join(NAME_SOURCES)
		for key in ["no_intro", "logos"]:
			if metadata.has(key) and not metadata[key] is String: return "“metadata.%s” must be text" % key
		if metadata.has("wikidata") and not is_list_of(metadata.wikidata, func(id): return id is String and str(id).begins_with("Q") and str(id).substr(1).is_valid_int()): return "“metadata.wikidata” must list Wikidata ids (“Q183259”)"
		if metadata.has("no_intro_by_extension") and not (metadata.no_intro_by_extension is Dictionary and metadata.no_intro_by_extension.values().all(is_text)): return "“metadata.no_intro_by_extension” must map extensions to names"
	return ""

## "" when an emulator plugin's consoles and cores are acceptable. Core names
## become file names, so they are checked as strictly as ids.
static func validate_emulator(manifest: Dictionary) -> String:
	if not manifest.get("systems") is Dictionary or manifest.systems.is_empty(): return "“systems” must describe at least one console"
	var pattern := RegEx.new()
	pattern.compile(SYSTEM_PATTERN)
	var extension := RegEx.new()
	extension.compile("^[a-z0-9]{1,8}$")
	for id in manifest.systems:
		var spec = manifest.systems[id]
		if pattern.search(str(id)) == null: return "console id “%s” must be lower-case letters, digits or _ (2–32 characters)" % id
		if not spec is Dictionary: return "console “%s” must be an object" % id
		for key in spec:
			if str(key) not in SYSTEM_KEYS: return "console “%s” has an unknown key “%s”" % [id, key]
		if not spec.get("name") is String or str(spec.name).strip_edges().is_empty(): return "console “%s” needs a “name”" % id
		if not spec.get("core") is String or pattern.search(str(spec.core)) == null: return "console “%s” needs a “core” (lower-case letters, digits or _)" % id
		# A console is found by its extensions, or by checks the host has ("detect").
		var detected: bool = spec.get("detect") is Array and not spec.detect.is_empty()
		if not spec.get("extensions") is Array or (spec.extensions.is_empty() and not detected) or not spec.extensions.all(func(e): return e is String and extension.search(str(e)) != null):
			return "console “%s” needs “extensions”, a list of lower-case file extensions without dots, or “detect”" % id
		if not (spec.get("aspect") is float or spec.get("aspect") is int) or float(spec.aspect) <= 0.0: return "console “%s” needs a positive “aspect”" % id
		for list_key in ["folders", "bios_any", "bios_optional"]:
			if spec.has(list_key) and not (spec[list_key] is Array and spec[list_key].all(func(v): return v is String and not str(v).is_empty())):
				return "console “%s”: “%s” must be a list of names" % [id, list_key]
		if spec.has("options") and not spec.options is Dictionary: return "console “%s”: “options” must be an object" % id
		if spec.has("core_data"):
			var data = spec.core_data
			var inside := func(path): return path is String and not str(path).is_empty() and not str(path).is_absolute_path() and not ".." in str(path)
			if not (data is Dictionary and inside.call(data.get("source")) and inside.call(data.get("target")) and is_list_of(data.get("required", []), inside)):
				return "console “%s”: “core_data” needs a “source” and “target” folder inside the plugin and its “required” files" % id
			if data.has("override_env") and not (data.override_env is String and str(data.override_env).begins_with("CRT_XR_")):
				return "console “%s”: “core_data.override_env” must be a CRT_XR_ variable" % id
		var problem := validate_traits(spec)
		if not problem.is_empty(): return "console “%s”: %s" % [id, problem]
	var cores = manifest.get("cores", {})
	if not cores is Dictionary: return "“cores” must be an object"
	for core in cores:
		if pattern.search(str(core)) == null or not cores[core] is Dictionary: return "core “%s” must map platforms to file names" % core
		for platform in cores[core]:
			# The core's licence files, copied beside it when an export stages it.
			if platform == "licenses":
				if not (cores[core].licenses is Array and cores[core].licenses.all(func(f): return f is String and str(f).is_valid_filename())): return "core “%s”: “licenses” must be a list of file names" % core
				continue
			# Its build record in cores/, when it is not in core-builds.json (exports copy it in).
			if platform == "build_record":
				if not (cores[core].build_record is String and str(cores[core].build_record).is_valid_filename()): return "core “%s”: “build_record” must be a file name" % core
				continue
			var file := str(cores[core][platform])
			if file.is_empty() or "/" in file or "\\" in file or ".." in file or not file.is_valid_filename(): return "core “%s” for %s must be a file inside the plugin folder" % [core, platform]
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
	if str(record.entry).is_empty(): return null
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
