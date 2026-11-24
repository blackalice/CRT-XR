extends RefCounted
## Folder names guide discovery; file contents/extensions still choose the core.
## Each console lists its folder names ("folders" in core_registry.gd or its
## plugin); the registry fills `aliases` from them.
const UNSUPPORTED := ["32x","3do","amiga","amiga600","amiga1200","amigacd32","amstradcpc","arcade","atari5200","atari7800","atarijaguar","atarist","atomiswave","c64","cdi","colecovision","fbneo","fds","gamecube","gc","intellivision","mame","mame2003","mame2010","mame2015","mame2016","mamecurrent","model2","model3","msx","msx2","n3ds","nintendo3ds","nintendods","naomi","nds","neogeo","neogeocd","odyssey2","pc","pcenginecd","pcfx","pico8","ports","ps2","ps3","ps4","psp","psvita","playstation2","playstation3","saturn","scummvm","sega32x","supergrafx","switch","tgcd","wii","wiiu","wonderswan","wonderswancolor","xbox","xbox360","zx81","zxspectrum"]

## Folder name key -> console, from every console's "folders", set by
## core_registry.gd. Built-in consoles' names win over plugins'.
static var aliases := {}

## The registry fills `aliases` when it loads; load it if nothing has yet.
static func known() -> Dictionary:
	if aliases.is_empty(): load("res://scripts/emulation/core_registry.gd")
	return aliases

static func key(name: String) -> String:
	return name.to_lower().replace(" ","").replace("-","").replace("_","")


static func system(name: String) -> String:
	return known().get(key(name), "")

static func unsupported(name: String) -> bool:
	return key(name) in UNSUPPORTED and not known().has(key(name))

