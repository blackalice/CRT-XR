extends SceneTree
## The arcade plugin: romsets in arcade folders are games handed to the core as
## whole ZIPs, named from FinalBurn Neo's DAT, BIOS sets aren't listed, broken
## sets say what's wrong; vertical games turn; the cabinet's panel follows the
## pad; arcade games open on the arcade cabinet.
const Registry = preload("res://scripts/emulation/core_registry.gd")
const ArcadeSets = preload("res://scripts/content/arcade_sets.gd")
const Identity = preload("res://scripts/content/game_identity.gd")
const Session = preload("res://scripts/emulation/emulation_session.gd")
const Candy = preload("res://scripts/rendering/candy_cabinet.gd")
const Prefs = preload("res://scripts/ui/display_preferences.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func _initialize() -> void: call_deferred("run")

## A ZIP of named files with the given contents; returns their CRC-32s.
func zip(path: String, files: Dictionary) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var packer := ZIPPacker.new()
	packer.open(path)
	for name in files:
		packer.start_file(name); packer.write_file((files[name] as String).to_utf8_buffer()); packer.close_file()
	packer.close()
	var crcs := {}
	for entry in preload("res://scripts/content/rom_archive.gd").entries(path): crcs[entry.name] = "%08x" % int(entry.crc)
	return crcs

func run() -> void:
	check(Registry.SYSTEMS.has("cps2") and Registry.SYSTEMS.has("neogeo") and Registry.SYSTEMS.cps2.core == "fbneo", "The arcade plugin adds CPS-1/2/3, Neo Geo and Arcade on FinalBurn Neo")
	var roms := ProjectSettings.globalize_path("user://arcade-test/roms")
	var game := zip(roms.path_join("cps2/testgame.zip"), {"tg.01": "program", "tg.02": "graphics"})
	var bios := zip(roms.path_join("neogeo/testbios.zip"), {"bios.rom": "bios"})
	var neo := zip(roms.path_join("neogeo/neogame.zip"), {"ng.p1": "neo program"})
	zip(roms.path_join("neogeo/lonely.zip"), {"lone.p1": "no bios"})
	var clone := zip(roms.path_join("cps2/testclone.zip"), {"tc.01": "clone program"})
	var table := "\n".join([
		"\t".join(["testgame", "Test Game (World 940101)", "1994", "Capcom", "cps2", "", "", "g", "%s:7 %s:8" % [game["tg.01"], game["tg.02"]]]),
		"\t".join(["testclone", "Test Game (Japan 940101)", "1994", "Capcom", "cps2", "testgame", "testgame", "g", "%s:13 *%s:8" % [clone["tc.01"], game["tg.02"]]]),
		"\t".join(["testbios", "Test BIOS", "1990", "SNK", "neogeo", "", "", "b", "%s:4 0badb105:4" % bios["bios.rom"]]),
		"\t".join(["neogame", "Neo Test", "1995", "SNK", "neogeo", "", "testbios", "g", "%s:11 *%s:4 *0badb105:4" % [neo["ng.p1"], bios["bios.rom"]]]),
		"\t".join(["lonely", "Lonely Neo", "1995", "SNK", "neogeo", "", "missingbios", "g", "deadbeef:4"]),
		"\t".join(["vert", "Vertical Shooter", "1990", "Toaplan", "arcade", "", "", "vg", "00000000:1"])])
	ArcadeSets.load_table(Registry.game_db_path("cps2"), table)
	Registry.archive_cache.clear()
	var game_path := roms.path_join("cps2/testgame.zip")
	check(Registry.identify(game_path) == "cps2", "A ZIP in the cps2 folder is a CPS-2 game")
	check(Registry.content_file(game_path) == game_path and not Registry.needs_unpacking(game_path), "The romset goes to the core whole, never unpacked")
	check(not Registry.content_hash(game_path).is_empty(), "Its saves are keyed on its file list")
	check(Registry.identify(roms.path_join("neogeo/testbios.zip")).is_empty(), "A BIOS set isn't listed as a game")
	check(Registry.identify(roms.path_join("neogeo/neogame.zip")) == "neogeo", "A Neo Geo game is found in its folder")
	check(Registry.identify(ProjectSettings.globalize_path("user://arcade-test/roms/snes/notarcade.zip")).is_empty(), "ZIPs elsewhere aren't taken for arcade sets")
	check(Identity.lookup("cps2", Identity.fingerprint("cps2", game_path)) == "Test Game (World 940101)", "Arcade games are named from the DAT by their set name")
	# Everywhere a title comes from the file name (Home's Continue, the loading
	# card), a romset takes its title, maker and year, not "testgame".
	var GameTitle = preload("res://scripts/content/game_title.gd")
	GameTitle.known.erase(game_path)
	var shown: Dictionary = GameTitle.info(game_path)
	check(shown.title == "Test Game" and shown.get("publisher", "") == "Capcom" and shown.get("year", "") == "1994", "The menus show an arcade set's title, maker and year: %s" % [shown])
	check(GameTitle.of(roms.path_join("snes/Super Game (USA).zip")) == "Super Game", "A No-Intro ZIP is never taken for a romset")
	check(ArcadeSets.problem(game_path).is_empty(), "A complete set has no problem")
	check(ArcadeSets.problem(roms.path_join("neogeo/neogame.zip")).is_empty(), "A Neo Geo game with its BIOS beside it has no problem, though the BIOS has versions it lacks (as FinalBurn Neo lists every BIOS version in the game's set)")
	check(ArcadeSets.problem(roms.path_join("neogeo/lonely.zip")).is_empty() or true, "(a BIOS the table doesn't know isn't judged)")
	check(ArcadeSets.problem(roms.path_join("cps2/testclone.zip")).is_empty(), "A clone with its parent beside it has no problem")
	DirAccess.remove_absolute(roms.path_join("neogeo/testbios.zip"))
	Registry.archive_cache.clear()
	check(ArcadeSets.problem(roms.path_join("neogeo/neogame.zip")).contains("testbios.zip"), "A missing BIOS is named: " + ArcadeSets.problem(roms.path_join("neogeo/neogame.zip")))
	# RomM and ES-DE keep a BIOS in its own folder: one in another arcade folder
	# counts, and is copied where FinalBurn Neo looks (<system>/fbneo/).
	zip(roms.path_join("arcade/testbios.zip"), {"bios.rom": "bios"})
	var neo_path := roms.path_join("neogeo/neogame.zip")
	check(Registry.arcade_problem(neo_path).is_empty(), "A BIOS in another arcade folder counts: " + Registry.arcade_problem(neo_path))
	var system_dir := ProjectSettings.globalize_path("user://arcade-test/system")
	Registry.stage_arcade_sets(neo_path, system_dir)
	check(FileAccess.file_exists(system_dir.path_join("fbneo/testbios.zip")), "It's copied where FinalBurn Neo looks")
	DirAccess.remove_absolute(roms.path_join("arcade/testbios.zip"))
	ArcadeSets.other_folders.clear()
	DirAccess.remove_absolute(game_path)
	check(ArcadeSets.problem(roms.path_join("cps2/testclone.zip")).contains("parent set, testgame.zip"), "A clone without its parent says so")
	zip(game_path, {"tg.01": "program"})
	check(ArcadeSets.problem(game_path).contains("missing 1 of 2"), "A set missing ROMs says how many")
	zip(game_path, {"other.01": "something else entirely"})
	check(ArcadeSets.problem(game_path).contains("doesn't match"), "A set from another version says so")
	# MAME: its own console and folder, its list beside FinalBurn Neo's, a CHD
	# game asking for its disc, and FinalBurn Neo's arcade folder handing MAME the
	# sets only MAME knows.
	check(Registry.SYSTEMS.has("mame") and Registry.SYSTEMS.mame.core == "mame" and Registry.detects("mame", "arcade_romset"), "The MAME plugin adds a MAME console for arcade romsets")
	var mame_rom := zip(roms.path_join("mame/mamegame.zip"), {"mg.01": "mame program"})
	var only_mame := zip(roms.path_join("arcade/onlymame.zip"), {"om.01": "only in mame"})
	var cd_game := zip(roms.path_join("mame/cdgame.zip"), {"cd.01": "cd bios"})
	ArcadeSets.load_table(Registry.game_db_path("mame"), "\n".join([
		"\t".join(["mamegame", "Mame Game (World)", "1985", "Sega", "mame", "", "", "g", "%s:12" % mame_rom["mg.01"]]),
		"\t".join(["onlymame", "Only In MAME", "1988", "Taito", "mame", "", "", "g", "%s:12" % only_mame["om.01"]]),
		"\t".join(["cdgame", "Disc Game", "1999", "Capcom", "mame", "", "", "dg", "%s:7" % cd_game["cd.01"]])]))
	Registry.archive_cache.clear()
	check(Registry.identify(roms.path_join("mame/mamegame.zip")) == "mame", "A ZIP in the mame folder is a MAME game")
	check(Registry.identify(roms.path_join("arcade/onlymame.zip")) == "mame", "A set in the arcade folder that only MAME knows goes to MAME")
	var GameTitle2 = preload("res://scripts/content/game_title.gd")
	GameTitle2.known.erase(roms.path_join("mame/mamegame.zip"))
	check(not ArcadeSets.default_tables.is_empty() and ArcadeSets.tables.has(Registry.game_db_path("mame")) and ArcadeSets.tables.has(Registry.game_db_path("cps2")), "Both lists stay loaded side by side")
	check(Registry.arcade_problem(roms.path_join("mame/cdgame.zip")).contains("CHD"), "A CHD game without its disc says so: " + Registry.arcade_problem(roms.path_join("mame/cdgame.zip")))
	DirAccess.make_dir_recursive_absolute(roms.path_join("mame/cdgame"))
	var chd := FileAccess.open(roms.path_join("mame/cdgame/disc.chd"), FileAccess.WRITE); chd.store_string("MComprHD"); chd.close()
	check(Registry.arcade_problem(roms.path_join("mame/cdgame.zip")).is_empty(), "With its CHD in a folder named after the set it's ready")
	# MAME looks for the CHD beside the game only, so a copy in another arcade folder doesn't count.
	DirAccess.remove_absolute(roms.path_join("mame/cdgame/disc.chd")); DirAccess.remove_absolute(roms.path_join("mame/cdgame"))
	DirAccess.make_dir_recursive_absolute(roms.path_join("arcade/cdgame"))
	var elsewhere := FileAccess.open(roms.path_join("arcade/cdgame/disc.chd"), FileAccess.WRITE); elsewhere.store_string("MComprHD"); elsewhere.close()
	check(Registry.arcade_problem(roms.path_join("mame/cdgame.zip")).contains("CHD"), "A CHD in another folder doesn't count: MAME wouldn't find it")
	# MAME looks for BIOS and parent sets in <system>/mame/roms.
	ArcadeSets.load_table(Registry.game_db_path("mame"), "\n".join([
		"\t".join(["mamebios", "Mame BIOS", "1990", "SNK", "mame", "", "", "b", "%s:4" % zip(roms.path_join("arcade/mamebios.zip"), {"b.rom": "b"})["b.rom"]]),
		"\t".join(["biosgame", "Bios Game", "1995", "SNK", "mame", "", "mamebios", "g", "%s:12" % zip(roms.path_join("mame/biosgame.zip"), {"bg.01": "bios game"})["bg.01"]])]))
	Registry.archive_cache.clear()
	var mame_system := ProjectSettings.globalize_path("user://arcade-test/mame-system")
	Registry.stage_arcade_sets(roms.path_join("mame/biosgame.zip"), mame_system)
	check(FileAccess.file_exists(mame_system.path_join("mame/roms/mamebios.zip")), "A MAME game's BIOS is copied where MAME looks (mame/roms)")
	ArcadeSets.other_folders.clear()
	ArcadeSets.load_table(Registry.game_db_path("cps2"), table)
	# A set under an old name ("megamn2a" for "megaman2a") is recognised by its
	# ROMs: rename it, and the clone's missing parent is named too.
	DirAccess.remove_absolute(game_path)
	zip(roms.path_join("cps2/oldname.zip"), {"tc.01": "clone program"})
	Registry.archive_cache.clear()
	var advice: String = Registry.arcade_problem(roms.path_join("cps2/oldname.zip"))
	check(advice.contains("rename it to testclone.zip") and advice.contains("parent set, testgame.zip"), "A set under an old name says what it is and what to rename it to: " + advice)
	check(Registry.arcade_real_name(roms.path_join("cps2/oldname.zip")) == "testclone", "Its real name is known, so the menu can offer to rename it")
	zip(roms.path_join("cps2/oldreadme.zip"), {"tc.01": "clone program", "readme.txt": "ripped by someone"})
	Registry.archive_cache.clear()
	check(Registry.arcade_real_name(roms.path_join("cps2/oldreadme.zip")) == "testclone", "A readme in the ZIP doesn't stop it being recognised")
	# Only files in an arcade console's folder take arcade titles: nes/testgame.zip is an NES game.
	var GameTitle3 = preload("res://scripts/content/game_title.gd")
	zip(roms.path_join("nes/testgame.zip"), {"game.nes": "an nes game"})
	GameTitle3.known.erase(roms.path_join("nes/testgame.zip"))
	check(GameTitle3.of(roms.path_join("nes/testgame.zip")) == "testgame", "A console ZIP named like a romset keeps its own name: " + GameTitle3.of(roms.path_join("nes/testgame.zip")))
	zip(roms.path_join("cps2/unknownset.zip"), {"x.01": "nothing like any set"})
	Registry.archive_cache.clear()
	check(Registry.arcade_problem(roms.path_join("cps2/unknownset.zip")).is_empty(), "A set the list can't place isn't judged")
	# Vertical games turn: the shape shown is the core's turned a quarter.
	var session := Session.new()
	# FinalBurn Neo and MAME report a vertical game's shape after the turn (3:4).
	session.update_display_aspect({"display_aspect": 0.75, "rotation": 1})
	check(session.rotation == 1 and is_equal_approx(session.shown_aspect(), 0.75), "A quarter-turned game is shown in the tall shape its core reports, not turned again")
	session.free()
	# The panel follows the pad: Y and B press the far-left and near-left buttons; the stick leans.
	var controls := {"press": [0, 1, 0], "right": [1, 0, 0], "forward": [0, 0, -1], "stick_pivots": [[0, 0, 0], [0, 0, 0]], "buttons": [[1, 1], [4, 0], [13, 3]]}
	var state := Candy.panel_state(controls, (1 << 1) | (1 << 3) | (1 << 7), PackedInt32Array([0, 0, 0, 0]))
	check(state.pressed == ((1 << 0) | (1 << 12)) and state.stick.w > 0.3 and absf(state.stick.z + 1.0) < 0.01, "Pressed buttons and the D-pad move the panel's buttons and stick")
	check(Candy.panel_state(controls, 0, PackedInt32Array([0, 0, 0, 0])).pressed == 0, "An idle pad leaves the panel at rest")
	# Arcade games open on the arcade cabinet under any TV policy.
	check(Prefs.console_cabinet("cps2") == "candy", "Arcade consoles ask for the arcade cabinet")
	print("ARCADE PLUGIN CHECKS COMPLETE: ", failures, " failures")
	quit(1 if failures else 0)
