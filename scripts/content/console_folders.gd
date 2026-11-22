extends RefCounted
## Folder names guide discovery; file contents/extensions still choose the core.
const ALIASES := {
	"snes":"snes","supernintendo":"snes","supernintendoentertainmentsystem":"snes","nintendosuperfamicom":"snes","supernes":"snes","superfamicom":"snes","sfc":"snes",
	"nes":"nes","famicom":"nes","nintendoentertainmentsystem":"nes",
	"megadrive":"megadrive","genesis":"megadrive","segagenesis":"megadrive","segamegadrive":"megadrive","gen":"megadrive","md":"megadrive",
	"mastersystem":"mastersystem","segamastersystem":"mastersystem","sms":"mastersystem",
	"gamegear":"gamegear","segagamegear":"gamegear","gg":"gamegear",
	"gameboy":"gameboy","gb":"gameboy","gbc":"gameboy","gameboycolor":"gameboy",
	"gba":"gba","gameboyadvance":"gba","advance":"gba",
	"pcengine":"pcengine","pce":"pcengine","turbografx":"pcengine","turbografx16":"pcengine","tg16":"pcengine",
	"segacd":"segacd","megacd":"segacd",
	"atari2600":"atari2600","atarivcs":"atari2600","vcs":"atari2600","2600":"atari2600","atari":"atari2600",
	"atarilynx":"atarilynx","lynx":"atarilynx",
	"ngpc":"ngpc","ngp":"ngpc","neogeopocket":"ngpc","neogeopocketcolor":"ngpc","neopocketcolor":"ngpc",
	"vectrex":"vectrex",
	"dreamcast":"dreamcast","segadreamcast":"dreamcast","dc":"dreamcast",
	"psx":"psx","ps1":"psx","playstation":"psx","playstation1":"psx","sonyplaystation":"psx","psone":"psx",
	"n64":"n64","nintendo64":"n64"}
const UNSUPPORTED := ["32x","3do","amiga","amiga600","amiga1200","amigacd32","amstradcpc","arcade","atari5200","atari7800","atarijaguar","atarist","atomiswave","c64","cdi","colecovision","fbneo","fds","gamecube","gc","intellivision","mame","mame2003","mame2010","mame2015","mame2016","mamecurrent","model2","model3","msx","msx2","n3ds","nintendo3ds","nintendods","naomi","nds","neogeo","neogeocd","odyssey2","pc","pcenginecd","pcfx","pico8","ports","ps2","ps3","ps4","psp","psvita","playstation2","playstation3","saturn","scummvm","sega32x","supergrafx","switch","tgcd","wii","wiiu","wonderswan","wonderswancolor","xbox","xbox360","zx81","zxspectrum"]

## Folder names declared by emulator plugins (key -> console), set by
## core_registry.gd when it reads them. Built-in names win over these.
static var plugin_aliases := {}

static func key(name: String) -> String:
	return name.to_lower().replace(" ","").replace("-","").replace("_","")

## Consoles behind a development opt-in, with their folder names. Wii shares
## the GameCube opt-in: both run on Dolphin.
const EXPERIMENTAL := {
	"gamecube": ["gamecube", "nintendogamecube", "gc", "ngc"],
	"wii": ["wii", "nintendowii"],
	"ps2": ["ps2", "playstation2", "sonyplaystation2"],
	"psp": ["psp", "playstationportable", "sonyplaystationportable"]}
const OPT_IN := {"gamecube": "CRT_XR_EXPERIMENTAL_GAMECUBE", "wii": "CRT_XR_EXPERIMENTAL_GAMECUBE",
	"ps2": "CRT_XR_EXPERIMENTAL_PS2", "psp": "CRT_XR_EXPERIMENTAL_PSP"}

static func system(name: String) -> String:
	for console in EXPERIMENTAL:
		if experimental_enabled(console) and key(name) in EXPERIMENTAL[console]: return console
	return ALIASES.get(key(name), plugin_aliases.get(key(name), ""))

static func unsupported(name: String) -> bool:
	for console in EXPERIMENTAL:
		if experimental_enabled(console) and key(name) in EXPERIMENTAL[console]: return false
	return key(name) in UNSUPPORTED and not plugin_aliases.has(key(name))

## Development opt-in until the Dolphin build, system data and Deck runtime are validated.
static func gamecube_enabled() -> bool:
	return experimental_enabled("gamecube")

static func experimental_enabled(console: String) -> bool:
	return OPT_IN.has(console) and OS.get_environment(OPT_IN[console]) == "1"
