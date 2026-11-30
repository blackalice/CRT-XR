extends SceneTree
## Step 4 of docs/EMULATOR-PLUGINS-PLAN.md moved per-console tables into the
## console specs. The tables and layout code below are the previous versions,
## pasted from the commit before the move; every console must get exactly what
## it got then.
const Registry = preload("res://scripts/emulation/core_registry.gd")
const Layouts = preload("res://scripts/emulation/controller_layouts.gd")
const CoreOptions = preload("res://scripts/emulation/core_options.gd")
const Folders = preload("res://scripts/content/console_folders.gd")
const Fetch = preload("res://scripts/content/box_art_fetch.gd")
const Identity = preload("res://scripts/content/game_identity.gd")
const Prefs = preload("res://scripts/ui/display_preferences.gd")
const B := 0; const Y := 1; const SELECT := 2; const START := 3; const UP := 4; const DOWN := 5; const LEFT := 6; const RIGHT := 7
const A := 8; const X := 9; const L := 10; const R := 11; const L2 := 12; const R2 := 13; const L3 := 14; const R3 := 15
const SPEED_SYSTEMS := ["nes", "snes", "megadrive", "mastersystem", "gamegear", "segacd", "gameboy", "gba", "pcengine", "atari2600", "atarilynx", "ngpc", "vectrex"]
const ASYNC := ["gamecube", "wii", "dreamcast", "n64", "ps2", "psp"]
const LOADING_CARD_SYSTEMS := ["psx", "segacd", "gamecube", "wii", "dreamcast", "ps2", "psp"]
const LOADING_HOLD_MSEC := {"gamecube": 3000, "wii": 3000, "ps2": 3000, "psp": 3000}
const WIDE_TV_PLATFORMS := ["ps2","gamecube","psp"]
const DISCS := ["segacd", "psx", "dreamcast", "gamecube", "wii", "ps2"]
const BIOS_FOLDERS := {"dreamcast": "dc", "ps2": "pcsx2/bios"}
const BIOS_NOTES := {"segacd": ". Sega CD needs the BIOS matching the disc region.", "atarilynx": ".", "psx": ". A real BIOS can improve compatibility."}
const CORE_SYSTEMS := ["snes", "nes", "megadrive", "mastersystem", "gamegear", "segacd", "gameboy", "gba", "ngpc", "psx", "n64", "dreamcast", "gamecube", "wii", "ps2", "psp"]
const IDENTITY := {"snes":["NINTENDO · 16-BIT","ba9fdb"],"nes":["NINTENDO · 8-BIT","dc9b8e"],"megadrive":["SEGA · 16-BIT","8ebfdc"],"mastersystem":["SEGA · 8-BIT","9ac4ab"],"gamegear":["SEGA · HANDHELD","d4bb7d"],"gameboy":["NINTENDO · HANDHELD","b7bfa8"],"gba":["NINTENDO · 32-BIT HANDHELD","b0a6e8"],"pcengine":["NEC · 16-BIT","e0908a"],"segacd":["SEGA · CD ADD-ON","7fb6dd"],"atari2600":["ATARI · 8-BIT","e0a75f"],"atarilynx":["ATARI · HANDHELD","cf8560"],"ngpc":["SNK · HANDHELD","c4a8d8"],"vectrex":["GCE · VECTOR","8fc4c9"],"psx":["SONY · 32-BIT CD","a9b6cf"],"n64":["NINTENDO · 64-BIT","8fcf9a"],"dreamcast":["SEGA · 128-BIT","c3cbd9"],"gamecube":["NINTENDO · GAMECUBE","b0a6e8"],"wii":["NINTENDO · WII","c9d3dc"],"ps2":["SONY · 128-BIT DVD","8fa3d6"],"psp":["SONY · HANDHELD","b4b8c4"]}
const OLD_NAMES := {
	"gamecube": [[A,"A"],[B,"B"],[X,"X"],[Y,"Y"],[L2,"L"],[R2,"R"],[R,"Z"],[L3,"L soft press"],[R3,"R soft press"],[START,"Start"]],
	"dreamcast": [[B,"A"],[A,"B"],[Y,"X"],[X,"Y"],[L2,"L"],[R2,"R"],[START,"Start"]],
	# A Wii Remote with a Classic Controller: SNES-style face buttons.
	"wii": [[B,"b"],[A,"a"],[Y,"y"],[X,"x"],[L,"ZL"],[R,"ZR"],[L2,"L"],[R2,"R"],[SELECT,"−"],[START,"+"]],
	"ps2": [[B,"Cross"],[A,"Circle"],[Y,"Square"],[X,"Triangle"],[L,"L1"],[R,"R1"],[L2,"L2"],[R2,"R2"],[L3,"L3"],[R3,"R3"],[SELECT,"Select"],[START,"Start"]],
	"psp": [[B,"Cross"],[A,"Circle"],[Y,"Square"],[X,"Triangle"],[L,"L"],[R,"R"],[SELECT,"Select"],[START,"Start"]],
	"snes": [[B,"B"],[A,"A"],[Y,"Y"],[X,"X"],[L,"L"],[R,"R"],[SELECT,"Select"],[START,"Start"]],
	"nes": [[B,"B"],[A,"A"],[Y,"Turbo B"],[X,"Turbo A"],[SELECT,"Select"],[START,"Start"]],
	"megadrive": [[Y,"A"],[B,"B"],[A,"C"],[L,"X"],[X,"Y"],[R,"Z"],[SELECT,"Mode"],[START,"Start"]],
	"segacd": [[Y,"A"],[B,"B"],[A,"C"],[L,"X"],[X,"Y"],[R,"Z"],[SELECT,"Mode"],[START,"Start"]],
	"mastersystem": [[B,"Button 1"],[A,"Button 2"],[START,"Pause"]],
	"gamegear": [[B,"Button 1"],[A,"Button 2"],[START,"Start"]],
	"gameboy": [[B,"B"],[A,"A"],[SELECT,"Select"],[START,"Start"]],
	"gba": [[B,"B"],[A,"A"],[L,"L"],[R,"R"],[SELECT,"Select"],[START,"Start"]],
	"pcengine": [[B,"II"],[A,"I"],[Y,"III"],[X,"IV"],[L,"V"],[R,"VI"],[SELECT,"Select"],[START,"Run"]],
	"atari2600": [[B,"Fire"],[SELECT,"Select"],[START,"Reset"]],
	"atarilynx": [[B,"A"],[A,"B"],[L,"Option 1"],[R,"Option 2"],[START,"Pause"]],
	"ngpc": [[B,"A"],[A,"B"],[START,"Option"]],
	"vectrex": [[A,"1"],[B,"2"],[X,"3"],[Y,"4"]],
	"psx": [[B,"Cross"],[A,"Circle"],[Y,"Square"],[X,"Triangle"],[L,"L1"],[R,"R1"],[L2,"L2"],[R2,"R2"],[L3,"L3"],[R3,"R3"],[SELECT,"Select"],[START,"Start"]],
	# With the core's independent C-buttons (alt-map) on: see core_registry.gd.
	"n64": [[B,"A"],[Y,"B"],[L2,"Z"],[R2,"R"],[SELECT,"L"],[X,"C-Up"],[A,"C-Down"],[L,"C-Left"],[R,"C-Right"],[START,"Start"]],
}
# PS2's renderer help was shortened in step 9 to fit the help strip; the rest is as pasted.
const OLD_OPTIONS := {
 "gamecube": [["dolphin_widescreen_hack", "Force widescreen", ["Default", "Off", "On"], ["", "disabled", "enabled"], "Forces 16:9 rendering. Some games reveal missing scenery or incorrect effects. Choose a wide TV separately."], ["dolphin_aspect_ratio", "Emulator aspect ratio", ["Default", "Automatic", "16:9", "4:3"], ["", "0", "1", "2"], "Automatic detects the rendered picture. Native widescreen may also need enabling inside the game."], ["dolphin_widescreen", "Wii system widescreen", ["Default", "Off", "On"], ["", "disabled", "enabled"], "Wii system preference; supported games read this at startup. Does not patch GameCube games."], ["dolphin_efb_scale", "Internal resolution", ["Default", "2× native"], ["", "2"], "Default is native resolution. Higher resolutions cost more performance."], ["dolphin_shader_compilation_mode", "Shader compilation", ["Default", "Synchronous", "Hybrid ubershaders"], ["", "0", "2"], "Hybrid ubershaders can reduce shader stutter but cost more GPU time."], ["dolphin_osd_enabled", "Dolphin messages", ["Default", "Off", "On"], ["", "disabled", "enabled"], "Default is off. On shows Dolphin's own status messages at the top of the game picture."], ["dolphin_immediate_xfb", "Immediate frame output", ["Default", "Off", "On"], ["", "disabled", "enabled"], "On shows each frame about one frame sooner. Some games then flicker or show glitches."], ["dolphin_dsp_hle", "Audio emulation", ["Default", "HLE (fast)", "LLE (accurate)"], ["", "enabled", "disabled"], "LLE costs more performance and may help games with audio problems."]],
 "dreamcast": [["reicast_widescreen_hack", "Force widescreen", ["Default", "Off", "On"], ["", "disabled", "enabled"], "Draws beyond the original 4:3 picture. Some games reveal missing scenery or incorrect effects. TV selection stays separate."], ["reicast_internal_resolution", "Internal resolution", ["Default", "960×720"], ["", "960x720"], "Default is 640×480. Higher resolutions cost more performance."], ["reicast_alpha_sorting", "Transparency", ["Default", "Fast", "Accurate"], ["", "per-strip (fast, least accurate)", "per-triangle (normal)"], "Fast sorting can cause visual glitches."], ["reicast_enable_dsp", "Audio DSP", ["Default", "Off", "On"], ["", "disabled", "enabled"], "Accurate audio effects cost more performance."]],
 "snes": [["snes9x_region", "Region", ["Automatic", "NTSC", "PAL"], ["", "ntsc", "pal"], "Incorrect regions can change game speed."], ["snes9x_reduce_sprite_flicker", "Reduce sprite flicker", ["Default", "Off", "On"], ["", "disabled", "enabled"], "Can cause visual glitches in some games."]],
 "nes": [["nestopia_nospritelimit", "Remove sprite limit", ["Default", "Off", "On"], ["", "disabled", "enabled"], "Reduces flicker but can cause visual glitches."]],
 "megadrive": [["genesis_plus_gx_region_detect", "Region", ["Automatic", "USA", "Europe", "Japan"], ["", "ntsc-u", "pal", "ntsc-j"], "Incorrect regions can change game speed."], ["genesis_plus_gx_no_sprite_limit", "Remove sprite limit", ["Default", "Off", "On"], ["", "disabled", "enabled"], "Can cause visual glitches."]],
 "gameboy": [["gambatte_gbc_color_correction", "Colour correction", ["Default", "Game Boy Color", "Always", "Off"], ["", "GBC only", "always", "disabled"], "Approximates the original screen colours."]],
 "gba": [["mgba_color_correction", "Colour correction", ["Default", "Off", "GBA", "Game Boy Color", "Automatic"], ["", "OFF", "GBA", "GBC", "Auto"], "Approximates handheld screen colours."]],
 "ngpc": [["ngp_language", "Language", ["Default", "English", "Japanese"], ["", "english", "japanese"], "Selects the console language."]],
 "psx": [["pcsx_rearmed_dithering", "Dithering", ["Default", "Off", "On", "Force"], ["", "disabled", "enabled", "force"], "Controls the PlayStation colour dithering pattern."]],
 "ps2": [["pcsx2_widescreen_hint", "Widescreen patch", ["Default", "Off", "16:9"], ["", "disabled", "enabled (16:9)"], "Applies a patch only if the emulator has one for this game. Select 16:9 under Picture aspect ratio if the game remains anamorphic."], ["pcsx2_ee_cycle_rate", "EE cycle rate", ["Default", "75% (underclock)", "60% (underclock)"], ["", "75% (Underclock)", "60% (Underclock)"], "Underclocking the Emotion Engine smooths heavy games such as Burnout 3. A game that needs every cycle can slow down instead."], ["pcsx2_upscale_multiplier", "Internal resolution", ["Default", "2× native"], ["", "2x"], "Default is native resolution. Higher resolutions cost more performance and change the CRT appearance."], ["pcsx2_renderer", "Renderer", ["Default", "Software"], ["", "Software (HW)"], "Software draws on the processor: slower, but without graphics glitches. Try it if a game flashes or shows wrong colours."], ["pcsx2_deinterlace_mode", "Deinterlacing", ["Default", "Off", "Bob", "Blend", "Adaptive"], ["", "Off", "Bob TFF", "Blend TFF", "Adaptive TFF"], "How the two halves of an interlaced picture are combined. Try another if a game shows flickering lines or black stripes."]],
 "psp": [["ppsspp_internal_resolution", "Internal resolution", ["Default", "960×544"], ["", "960x544"], "Default is the PSP's 480×272. Higher resolutions cost more performance."]],
 "n64": [["mupen64plus-43screensize", "Internal resolution", ["Default", "640×480", "960×720"], ["", "640x480", "960x720"], "Higher resolutions cost more performance and change the CRT appearance."]]
}
const OLD_LABELS := {
 "dolphin_widescreen_hack":"Off", "dolphin_aspect_ratio":"Follow game", "dolphin_widescreen":"On",
 "reicast_widescreen_hack":"Off", "pcsx2_widescreen_hint":"Off",
 "dolphin_efb_scale":"Native", "dolphin_shader_compilation_mode":"Synchronous", "dolphin_dsp_hle":"HLE (fast)",
 "reicast_internal_resolution":"640×480", "reicast_alpha_sorting":"Accurate", "reicast_enable_dsp":"On",
 "snes9x_region":"Automatic", "snes9x_reduce_sprite_flicker":"Off",
 "nestopia_nospritelimit":"Off", "genesis_plus_gx_region_detect":"Automatic",
 "genesis_plus_gx_no_sprite_limit":"Off", "gambatte_gbc_color_correction":"Game Boy Color",
 "mgba_color_correction":"Off", "ngp_language":"English", "pcsx_rearmed_dithering":"On",
 "mupen64plus-43screensize":"Default", "pcsx2_ee_cycle_rate":"100%", "pcsx2_upscale_multiplier":"Native", "pcsx2_renderer":"Hardware", "pcsx2_deinterlace_mode":"Automatic",
 "ppsspp_internal_resolution":"480×272"
}
const OLD_REGIONAL := {
	"snes": {"ntsc":{"icon":"snes_ntsc"}, "japan":{"name":"Super Famicom", "short":"SFC"}},
	"nes": {"japan":{"name":"Famicom", "short":"FC", "icon":"famicom"}},
	"megadrive": {"pal":{"icon":"megadrive_eu"}, "japan":{"icon":"megadrive_eu"},
		"ntsc":{"name":"Genesis", "short":"GEN", "icon":"megadrive"}},
	"mastersystem": {"japan":{"name":"Mark III", "short":"Mark III", "icon":"mastersystem_jp"}},
	"pcengine": {"pal":{"name":"PC Engine"}, "japan":{"name":"PC Engine"},
		"ntsc":{"name":"TurboGrafx-16", "short":"TG-16", "icon":"turbografx"}},
	"segacd": {"pal":{"name":"Mega-CD", "short":"Mega-CD", "icon":"megacd"}, "japan":{"name":"Mega-CD", "short":"Mega-CD", "icon":"megacd"},
		"ntsc":{"name":"Sega CD", "short":"Sega CD"}},
	"dreamcast": {"pal":{"icon":"dreamcast_blue"}, "ntsc":{"icon":"dreamcast_blue"}}
}
const OLD_ALIASES := {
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
	"dreamcast":"dreamcast","segadreamcast":"dreamcast","dc":"dreamcast",
	"psx":"psx","ps1":"psx","playstation":"psx","playstation1":"psx","sonyplaystation":"psx","psone":"psx",
	"n64":"n64","nintendo64":"n64"}
const OLD_BOX_ART := {
	"nes": "Nintendo - Nintendo Entertainment System",
	"snes": "Nintendo - Super Nintendo Entertainment System",
	"megadrive": "Sega - Mega Drive - Genesis",
	"mastersystem": "Sega - Master System - Mark III",
	"gamegear": "Sega - Game Gear",
	"segacd": "Sega - Mega-CD - Sega CD",
	"gameboy": "Nintendo - Game Boy",
	"gba": "Nintendo - Game Boy Advance",
	"pcengine": "NEC - PC Engine - TurboGrafx 16",
	"psx": "Sony - PlayStation",
	"n64": "Nintendo - Nintendo 64",
	"atari2600": "Atari - 2600",
	"atarilynx": "Atari - Lynx",
	"ngpc": "SNK - Neo Geo Pocket Color",
	"vectrex": "GCE - Vectrex",
	"dreamcast": "Sega - Dreamcast",
	"gamecube": "Nintendo - GameCube",
	"wii": "Nintendo - Wii",
	"ps2": "Sony - PlayStation 2",
	"psp": "Sony - PlayStation Portable",
}
var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func same(system: String, label: String, now, before) -> void:
	check(now == before, "%s %s: %s (was %s)" % [system, label, now, before])

static func old_group(system: String) -> String:
	if system == "wii": return "gamecube"
	return "megadrive" if system in ["mastersystem", "gamegear", "segacd"] else system

static func old_standard(system: String, spec: Dictionary) -> Dictionary:
	if system == "n64": return old_standard_n64()
	if system == "gamecube":
		return {"buttons":{"south":A, "west":B, "east":X, "north":Y, "l2":L2, "r2":R2, "r1":R,
			"start":START, "up":UP, "down":DOWN, "left":LEFT, "right":RIGHT}, "left_stick":"analog", "right_stick":"analog"}
	var buttons := {"south": B, "east": A, "west": Y, "north": X, "l1": L, "r1": R, "back": SELECT, "start": START,
		"up": UP, "down": DOWN, "left": LEFT, "right": RIGHT}
	if spec.get("triggers", false): buttons.merge({"l2": L2, "r2": R2})
	if system == "dreamcast":
		for input in ["l1", "r1", "back"]: buttons.erase(input)
	if system in ["psx", "ps2"]: buttons["l3"] = L3
	var analog: bool = spec.get("analog", false)
	if not analog: buttons.merge({"ls_up": UP, "ls_down": DOWN, "ls_left": LEFT, "ls_right": RIGHT})
	return {"buttons": buttons, "left_stick": "analog" if analog else "buttons", "right_stick": "analog" if analog else "buttons"}

static func old_standard_n64() -> Dictionary:
	return {"buttons": {"south": B, "west": Y, "east": A, "north": X, "l1": SELECT, "back": SELECT, "r1": R2, "r2": R2, "l2": L2,
		"start": START, "up": UP, "down": DOWN, "left": LEFT, "right": RIGHT}, "left_stick": "analog", "right_stick": "analog"}

static func old_presets(system: String, spec: Dictionary) -> Array:
	var result := [["standard", "Standard", "The console's usual layout.", old_standard(system, spec)]]
	match system:
		"n64":
			# Super Smash Bros.: jump on face buttons instead of a flick of the C-stick.
			var smash := old_standard(system, spec)
			smash.buttons.merge({"l1": L2, "back": SELECT}, true)
			smash.right_stick = "buttons"
			result.append(["smash", "Smash Bros.", "A and B on the bottom and left buttons, jump (C-Up, C-Down) on the top and right buttons, shield (Z) on L1 and L2, grab (R) on R1 and R2, taunt (L) on Back. The right stick does nothing.", smash])
			# Twin-stick shooters: the right stick aims as the N64 stick, the left stick moves on the C-buttons.
			var twin := old_standard(system, spec)
			twin.buttons.merge({"r2": L2, "l2": R2, "ls_up": X, "ls_down": A, "ls_left": L, "ls_right": R}, true)
			twin.left_stick = "buttons"
			twin.right_stick = "left"
			result.append(["twin_stick", "Twin-stick shooter", "For GoldenEye 007 and Perfect Dark: the left stick moves and strafes (C-buttons), the right stick aims (the N64 stick), R2 fires (Z) and L2 aims (R).", twin])
		"psx":
			var digital := old_standard(system, spec)
			digital.buttons.merge({"ls_up": UP, "ls_down": DOWN, "ls_left": LEFT, "ls_right": RIGHT})
			digital.left_stick = "buttons"
			digital.right_stick = "buttons"
			result.append(["dpad_stick", "D-pad on left stick", "For games without analog support: the left stick works the D-pad.", digital])
	return result


func run() -> void:
	# The consoles that moved into plugins; the arcade and MAME plugins' are new, not moved.
	var systems: Array = Registry.BASE.keys().filter(func(s): return not str(Registry.BASE[s].get("plugin_id", "")) in ["arcade", "mame"])
	check(systems.size() == 20 and "vectrex" in systems, "Every console is checked, Vectrex from its plugin: %s" % [systems])
	for system in systems:
		var spec: Dictionary = Registry.BASE[system]
		same(system, "speed modes", bool(spec.get("speed", false)), system in SPEED_SYSTEMS)
		same(system, "own thread", bool(spec.get("hardware", false)), system in ASYNC)
		same(system, "button names", Layouts.names(system), OLD_NAMES.get(system, OLD_NAMES.snes) + Layouts.DPAD_NAMES)
		same(system, "standard layout", Layouts.standard(system, spec), old_standard(system, spec))
		same(system, "presets", Layouts.presets(system, spec), old_presets(system, spec))
		same(system, "settings", CoreOptions.definitions(system).map(func(o): return o.slice(0, 5)), OLD_OPTIONS.get(old_group(system), []))
		same(system, "default labels", CoreOptions.definitions(system).map(func(o): return CoreOptions.console_label(system, o)),
			OLD_OPTIONS.get(old_group(system), []).map(func(o): return str(OLD_LABELS.get(o[0], o[2][0]))))
		same(system, "loading card", bool(spec.get("loading", {}).get("card", false)), system in LOADING_CARD_SYSTEMS)
		same(system, "loading hold", int(spec.get("loading", {}).get("hold_ms", 0)), int(LOADING_HOLD_MSEC.get(system, 0)))
		same(system, "wide TV", Prefs.wide_tv(system), system in WIDE_TV_PLATFORMS)
		same(system, "disc playlists", bool(spec.get("discs", false)), system in DISCS)
		same(system, "BIOS folder", str(spec.get("bios_folder", "")), str(BIOS_FOLDERS.get(system, "")))
		var note := ("." + (" " + str(spec.bios_note) if not str(spec.bios_note).is_empty() else "")) if spec.has("bios_note") else ""
		same(system, "BIOS note", note, str(BIOS_NOTES.get(system, "")))
		same(system, "badge", spec.get("badge", ["CONSOLE", "c3cbd9"]), IDENTITY.get(system, ["CONSOLE", "c3cbd9"]))
		for extension in ["x"] + Array(spec.extensions) + ["gbc", "ngp"]:
			var before := str(OLD_BOX_ART.get(system, ""))
			if system == "gameboy" and extension == "gbc": before = "Nintendo - Game Boy Color"
			if system == "ngpc" and extension == "ngp": before = "SNK - Neo Geo Pocket"
			same(system, "box art for ." + extension, Fetch.playlist(system, "game." + extension), before)
		same(system, "game names table", Identity.has_table(system), system in ["atari2600", "atarilynx", "gameboy", "gamegear", "gba", "mastersystem", "megadrive", "n64", "nes", "ngpc", "pcengine", "ps2", "snes", "vectrex"])
		var folder: String = "user://saves" if system == "snes" else "user://saves/" + system + "/" + spec.core
		if Registry.SYSTEMS.has(system): same(system, "save folder", Registry.save_directory(system), folder)
		var base: Dictionary = Registry.DEFINITIONS.get(system, spec)
		for region in Registry.REGIONS:
			Registry.apply_region(region)
			if not Registry.SYSTEMS.has(system): continue
			var expected := {"name": base.name, "short": base.get("short", ""), "icon": base.get("icon", system)}
			for key in OLD_REGIONAL.get(system, {}).get(region, {}): expected[key] = OLD_REGIONAL[system][region][key]
			var now := {"name": Registry.SYSTEMS[system].name, "short": Registry.SYSTEMS[system].get("short", ""), "icon": Registry.SYSTEMS[system].icon}
			same(system, region + " names", now, expected)
		Registry.apply_region("pal")
	for folder in OLD_ALIASES:
		check(Folders.system(folder) == OLD_ALIASES[folder] and not Folders.unsupported(folder), "Folder “%s” still means %s" % [folder, OLD_ALIASES[folder]])
	check(Folders.system("vectrex") == "vectrex", "A Vectrex folder still means Vectrex")
	var listed: Array = systems.filter(func(system): return not CoreOptions.definitions(system).is_empty())
	listed.sort()
	var before: Array = CORE_SYSTEMS.duplicate()
	before.sort()
	check(listed == before, "The consoles with a settings page are unchanged: %s" % [listed])

	# Step 5: console-specific code became named behaviours; who gets which is unchanged.
	const PluginRegistry = preload("res://scripts/plugins/plugin_registry.gd")
	var known: Array = Registry.DETECTORS.map(func(entry): return entry[0]) + Registry.FOLDER_DETECTORS
	check(known == PluginRegistry.DETECTORS, "Plugin manifests accept exactly the host's detectors")
	var identities := {"gamecube": "nintendo_id", "wii": "nintendo_id", "psp": "psp_serial", "ps2": "ps2_serial", "snes": "sha1_skip_copier_header"}
	var names := {"gamecube": "gametdb", "wii": "gametdb", "psp": "redump_csv"}
	for system in systems:
		var spec: Dictionary = Registry.BASE[system]
		same(system, "keeps the core's save tail", spec.get("sram", "") == "keep_tail", spec.core == "genesis_plus_gx")
		same(system, "one memory card per game", spec.get("memory_card", "") == "per_game", system == "psx")
		same(system, "memory-unit screen", bool(spec.get("vmu", false)), system == "dreamcast")
		same(system, "sampled hash of large images", bool(spec.get("sampled_hash", false)), system == "psx")
		same(system, "identity", Identity.identity(system), str(identities.get(system, "sha1")))
		same(system, "serial identity", Identity.by_serial(system), system in ["gamecube", "wii", "psp", "ps2"])
		same(system, "name source", Identity.names_source(system), str(names.get(system, "game_db")))
		same(system, "CHD by folder", "chd_folder" in spec.get("detect", []), system in ["segacd", "psx", "dreamcast", "ps2", "psp"])
		same(system, "playlists", "m3u" in spec.get("detect", []), system in ["psx", "dreamcast", "gamecube", "wii", "ps2"])
		same(system, "zipped discs", "zip_disc" in spec.get("detect", []), system == "psx")
	check(Registry.identify("C:/roms/psx/Game.chd") == "psx" and Registry.identify("C:/roms/segacd/Game.chd") == "segacd", "CHDs are identified by their folder")
	check(Registry.BASE.keys() == ["snes", "nes", "megadrive", "mastersystem", "gamegear", "gameboy", "gba", "pcengine", "segacd", "atari2600", "atarilynx", "ngpc", "vectrex", "psx", "dreamcast", "n64", "gamecube", "wii", "ps2", "psp", "cps1", "cps2", "cps3", "neogeo", "arcade", "mame"], "The library lists consoles in their usual order, Vectrex between Neo Geo Pocket and PlayStation, GameCube, Wii, PS2 and PSP after N64, arcade last: %s" % [Registry.BASE.keys()])
	# Step 6: consoles moved into plugins have exactly the spec they had built in.
	var moved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/moved-console-specs.json"))
	for system in moved:
		var now: Dictionary = Registry.BASE.get(system, {}).duplicate(true)
		for added in ["plugin", "plugin_id", "core_file", "game_db_path", "core_data_dir"]: now.erase(added)
		# Wikidata ids came later, for the game's page.
		if now.has("metadata"): now.metadata.erase("wikidata")
		check(not Registry.DEFINITIONS.has(system) and str(Registry.BASE.get(system, {}).get("plugin", "")) != "", "%s comes from its plugin" % system)
		# Through JSON, as the snapshot was: numbers compare by value (a controller id is an int at run time).
		same(system, "spec after the move", JSON.parse_string(JSON.stringify(now, "", false, true)), moved[system])
	var other_names := {"snes": ["Super Nintendo", "Super NES"], "nes": ["Nintendo Entertainment System"], "megadrive": ["Mega Drive", "Genesis"], "psx": ["PlayStation"], "n64": ["Nintendo 64"], "gameboy": ["Game Boy"], "gba": ["Game Boy Advance"], "pcengine": ["TurboGrafx", "PC Engine"], "mastersystem": ["Master System"], "gamegear": ["Game Gear"], "segacd": ["Sega CD", "Mega-CD"]}
	for system in systems:
		same(system, "other names", Registry.BASE[system].get("other_names", []), other_names.get(system, []))
	# A console that stops listing a check stops being found by it, and nothing else takes its place.
	var psx: Dictionary = Registry.SYSTEMS.psx
	var kept: Array = psx.detect.duplicate()
	psx.detect.erase("chd_folder")
	check(Registry.identify("C:/roms/psx/Game.chd").is_empty(), "Without “chd_folder”, a PlayStation-folder CHD is not identified")
	psx.detect = kept
	check(Registry.identify("C:/roms/psx/Game.chd") == "psx", "With it back, it is")
	quit(1 if failures > 0 else 0)
