extends RefCounted
## Curated options from the pinned core sources. Empty means the core/app default.
const Store = preload("res://scripts/ui/settings_store.gd")
const PATH := "user://core-options.cfg"
const Registry = preload("res://scripts/emulation/core_registry.gd")
## A console's options ("core_options" in its spec): [option, label, choices,
## values, help, default label?]. Consoles on one core share a list but keep
## their own settings.
static func definitions(system: String) -> Array:
 return Registry.SYSTEMS.get(system, Registry.BASE.get(system, {})).get("core_options", [])
static func section(system: String, game: String = "") -> String:
 return ("game." + game + "." if not game.is_empty() else "console.") + system
## The parsed file, kept between calls: menus ask for option values many times
## a second. Read again only when the file changed (here or elsewhere).
static var cached: ConfigFile = null
static var cached_stamp := -1
static func config() -> ConfigFile:
 var stamp := FileAccess.get_modified_time(PATH) if FileAccess.file_exists(PATH) else 0
 if cached == null or stamp != cached_stamp:
  cached = Store.new().read(PATH)
  cached_stamp = stamp
 return cached
static func read_value(system: String, game: String, key: String) -> String:
 var cfg := config()
 var value = cfg.get_value(section(system, game), key, "")
 return value if value is String else ""
static func write_value(system: String, game: String, key: String, value: String) -> Error:
 var cfg := Store.new().read(PATH)
 cached = null
 if value.is_empty():
  if cfg.has_section_key(section(system, game), key): cfg.erase_section_key(section(system, game), key)
 else: cfg.set_value(section(system, game), key, value)
 return Store.write(PATH, cfg)
static func overrides(system: String, game: String) -> Dictionary:
 var cfg := config()
 var result := {}
 for option in definitions(system):
  var key: String = option[0]
  var value = cfg.get_value(section(system, game), key, "") if not game.is_empty() else ""
  if not value is String or value not in option[3] or value.is_empty(): value = cfg.get_value(section(system), key, "")
  if value is String and value in option[3] and not value.is_empty(): result[key] = value
 return result

static func choice_index(system: String, game: String, definition: Array) -> int:
 return maxi(0, definition[3].find(read_value(system, game, definition[0])))
static func console_label(system: String, definition: Array) -> String:
 var index := choice_index(system, "", definition)
 # The sixth field names the pinned build's default; it does not override the core.
 return str(definition[2][index]) if index > 0 else str(definition[5] if definition.size() > 5 else definition[2][0])
