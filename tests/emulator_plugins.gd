extends SceneTree
## Emulator plugins (docs/EMULATOR-PLUGINS-PLAN.md, step 1): a data-only plugin
## adds a console to the core registry, its folder names and its own core; it
## never replaces a built-in console, extension or folder; a switched-off or
## malformed plugin adds nothing; removing the folder removes the console.
const Registry = preload("res://scripts/emulation/core_registry.gd")
const PluginRegistry = preload("res://scripts/plugins/plugin_registry.gd")
const Folders = preload("res://scripts/content/console_folders.gd")
var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func plugin(root: String, id: String, systems: Dictionary, extra := {}) -> void:
	var data := {"id": id, "name": id.capitalize(), "version": "1.0.0", "api": 1, "capabilities": ["emulator"], "systems": systems}
	data.merge(extra, true)
	write(root.path_join(id).path_join("plugin.json"), JSON.stringify(data))

func run() -> void:
	var base := "user://emulator_plugins_test"
	if DirAccess.dir_exists_absolute(base): OS.move_to_trash(ProjectSettings.globalize_path(base))
	var root := base + "/plugins"
	var library := ProjectSettings.globalize_path(base + "/library")
	var built_in_snes: Dictionary = Registry.SYSTEMS.snes.duplicate(true)

	# Vectrex ships as plugins/vectrex, read from the default folders at start-up.
	check(Registry.SYSTEMS.has("vectrex") and not Registry.DEFINITIONS.has("vectrex") and Registry.SYSTEMS.vectrex.get("plugin") == "Vectrex", "Vectrex comes from its plugin, not the built-in list")
	check(Registry.SYSTEMS.vectrex.name == "Vectrex" and Registry.SYSTEMS.vectrex.core == "vecx" and is_equal_approx(Registry.SYSTEMS.vectrex.aspect, 4.0 / 3.0), "Its name, core and 4:3 picture are as before")
	check(Registry.identify(library + "/game.vec") == "vectrex" and Folders.system("Vectrex") == "vectrex", ".vec files and a Vectrex folder still mean Vectrex")
	check(Registry.save_directory("vectrex") == "user://saves/vectrex/vecx", "Vectrex saves stay where they were")
	check(Registry.core_path("vectrex").replace("\\", "/").contains("cores/vecx_libretro."), "In a source checkout the plugin uses the repository's vecx core")
	check(Registry.plugin_diagnostics.is_empty(), "The bundled plugins raise no clashes: %s" % [Registry.plugin_diagnostics])
	# What a player gets: the Linux-only plugins (Dolphin, PS2, PSP, MAME) appear only on Linux and the Deck.
	var all_platforms := OS.get_environment("CRT_XR_TEST_ALL_PLATFORMS")
	OS.set_environment("CRT_XR_TEST_ALL_PLATFORMS", "")
	Registry.reload_systems([{"path": "res://plugins", "origin": "bundled"}])
	var linux := PluginRegistry.platform_key() == "linuxbsd"
	var linux_only: Array = ["gamecube", "wii", "ps2", "psp", "mame"].filter(func(system): return Registry.SYSTEMS.has(system))
	check(linux_only.size() == (5 if linux else 0) and Registry.SYSTEMS.size() == (26 if linux else 21), "On %s a player has %d consoles; GameCube, Wii, PS2, PSP and MAME only on Linux: %s" % [PluginRegistry.platform_key(), Registry.SYSTEMS.size(), linux_only])
	OS.set_environment("CRT_XR_TEST_ALL_PLATFORMS", all_platforms)
	Registry.reload_systems([{"path": "res://plugins", "origin": "bundled"}])

	plugin(root, "toaster", {"toaster": {"name": "Toaster", "short": "TST", "core": "toastcore", "extensions": ["tst", "tsx"],
		"aspect": 1.25, "controller": 517, "folders": ["Bread Box", "3DO"]}},
		{"cores": {"toastcore": {"windows": "toastcore_libretro.dll", "linuxbsd": "toastcore_libretro.so"}}})
	write(root + "/toaster/toastcore_libretro.dll", "not a real core")
	write(root + "/toaster/toastcore_libretro.so", "not a real core")
	plugin(root, "borrowed", {"borrowed": {"name": "Borrowed", "core": "snes9x", "extensions": ["brw"], "aspect": 4.0 / 3.0}})
	plugin(root, "clash", {"snes": {"name": "Not SNES", "core": "other", "extensions": ["xxx"], "aspect": 1},
		"n64": {"name": "Not N64", "core": "other", "extensions": ["xxy"], "aspect": 1},
		"clashy": {"name": "Clashy", "core": "clashcore", "extensions": ["sfc", "cly"], "aspect": 1, "folders": ["megadrive", "gamecube"]}})
	plugin(root, "switchedoff", {"offsys": {"name": "Off", "core": "offcore", "extensions": ["off"], "aspect": 1}})
	plugin(root, "nocore", {"nocoresys": {"name": "No core", "extensions": ["ncs"], "aspect": 1}})
	plugin(root, "badcore", {"badsys": {"name": "Bad", "core": "../evil", "extensions": ["bad"], "aspect": 1}})
	plugin(root, "badfile", {"badfilesys": {"name": "Bad file", "core": "fine", "extensions": ["bdf"], "aspect": 1}},
		{"cores": {"fine": {"windows": "../../evil.dll"}}})
	plugin(root, "typo", {"typosys": {"name": "Typo", "core": "typo", "extensions": ["typ"], "aspect": 1, "extentions": ["x"]}})
	plugin(root, "badtraits", {"badtraitsys": {"name": "Bad traits", "core": "bt", "extensions": ["btr"], "aspect": 1, "buttons": [["zz", "1"]]}})
	plugin(root, "badsave", {"badsavesys": {"name": "Bad save", "core": "bs", "extensions": ["bsv"], "aspect": 1, "save_folder": "user://elsewhere"}})
	plugin(root, "dotted", {"dottedsys": {"name": "Dotted", "core": "dotted", "extensions": [".dot"], "aspect": 1}})
	write(PluginRegistry.STATE_PATH, JSON.stringify({"disabled": ["switchedoff"]}))

	var scan := PluginRegistry.new([{"path": root, "origin": "user"}])
	scan.scan(true)
	var manifest_report := "\n".join(scan.diagnostics)
	check(scan.plugins.has("toaster") and scan.plugins.toaster.entry == "", "An emulator plugin needs no entry script: it runs no code")
	check(scan.instance("toaster", RefCounted.new()) == null, "A data-only plugin has nothing to instance")
	check(manifest_report.contains("badcore") and manifest_report.contains("needs a “core”"), "A core name that is not a plain name is refused")
	check(manifest_report.contains("badfile") and manifest_report.contains("inside the plugin folder"), "A core file outside the plugin folder is refused")
	check(manifest_report.contains("typo") and manifest_report.contains("unknown key “extentions”"), "A misspelt console key is reported")
	check(manifest_report.contains("nocore") and manifest_report.contains("needs a “core”"), "A console without a core is refused")
	check(manifest_report.contains("dotted") and manifest_report.contains("extensions"), "Extensions with dots are refused")
	check(manifest_report.contains("badtraits") and manifest_report.contains("“buttons” must list"), "A button name the host does not know is refused")
	check(manifest_report.contains("badsave") and manifest_report.contains("inside user://saves"), "A console cannot save outside the saves folder")
	check(PluginRegistry.disabled_ids().has("switchedoff"), "Switched-off plugins are readable without the plugin host")

	# A plugin that ships with CRT XR keeps its folder names from one the player added, whatever their ids.
	var shipped := base + "/shipped"
	plugin(shipped, "zeta", {"zetasys": {"name": "Zeta", "core": "zetacore", "extensions": ["zet"], "aspect": 1, "folders": ["shared folder"]}})
	plugin(root, "alpha", {"alphasys": {"name": "Alpha", "core": "alphacore", "extensions": ["alp"], "aspect": 1, "folders": ["shared folder"]}})
	# The bundled plugins (SNES, Sega...) are there too, as for a player.
	var bundled := {"path": "res://plugins", "origin": "bundled"}
	Registry.reload_systems([bundled, {"path": shipped, "origin": "installed"}, {"path": root, "origin": "user"}])
	var report := "\n".join(Registry.plugin_diagnostics)
	check(Folders.system("shared folder") == "zetasys" and report.contains("Alpha: a “shared folder” folder already means Zeta"), "A shipped plugin keeps a folder name a player's plugin also claims: %s" % Folders.system("shared folder"))
	check(Registry.SYSTEMS.has("toaster") and Registry.SYSTEMS.toaster.name == "Toaster" and Registry.SYSTEMS.toaster.short == "TST", "A plugin console joins the registry")
	check(Registry.SYSTEMS.toaster.aspect == 1.25 and Registry.SYSTEMS.toaster.controller is int and Registry.SYSTEMS.toaster.controller == 517, "Numbers from JSON keep the types the session expects")
	check(Registry.identify(library + "/anything/game.tst") == "toaster" and Registry.identify(library + "/game.TSX") == "toaster", "Its extensions identify its games")
	check(Folders.system("Bread Box") == "toaster" and Folders.system("toaster") == "toaster", "Its folder names, and its id, mean the console")
	check(Folders.system("3do") == "toaster" and not Folders.unsupported("3DO"), "A folder name listed as unsupported becomes supported when a plugin claims it")
	var core := Registry.core_path("toaster")
	check(core.is_absolute_path() and core.get_base_dir().ends_with("emulator_plugins_test/plugins/toaster") and core.get_file().begins_with("toastcore_libretro."), "The core loads from the plugin folder, as an absolute path: %s" % core)
	check(Registry.core_path("borrowed").replace("\\", "/").contains("cores/snes9x_libretro."), "A plugin without its own binary uses the application's core")
	check(Registry.save_directory("toaster") == "user://saves/toaster/toastcore", "A plugin console saves under its id and core, like built-in consoles")
	check(Registry.save_directory("snes") == "user://saves" and Registry.save_directory("megadrive") == "user://saves/megadrive/genesis_plus_gx", "Built-in save folders are unchanged")
	check(Registry.SYSTEMS.snes.name == built_in_snes.name and Registry.SYSTEMS.snes.core == "snes9x" and Registry.SYSTEMS.n64.core == "mupen64plus_next", "A plugin cannot replace a console CRT XR or a shipped plugin provides")
	check(report.contains("“snes” is already provided by SNES") and report.contains("“n64” is already provided by Nintendo 64"), "Replacing one is reported, naming who provides it")
	check(Registry.SYSTEMS.has("clashy") and Registry.SYSTEMS.clashy.extensions == ["cly"] and Registry.extension_system("sfc") == "snes", "A claimed extension stays with its console; the rest are kept")
	check(report.contains(".sfc files already mean SNES"), "A claimed extension is reported")
	check(Folders.system("megadrive") == "megadrive" and report.contains("“megadrive” folder already means Mega Drive"), "A built-in folder name stays with its console, and says so")
	check(report.contains("“gamecube” folder"), "An experimental console's folder names are not claimable either")
	check(not Registry.SYSTEMS.has("offsys") and not Registry.BASE.has("offsys"), "A switched-off plugin adds no console")
	for missing in ["badsys", "badfilesys", "typosys", "nocoresys", "dottedsys", "badtraitsys", "badsavesys"]:
		check(not Registry.SYSTEMS.has(missing), "A malformed plugin adds no console: " + missing)

	# Switched off while its game plays: the console stays for that game only.
	write(PluginRegistry.STATE_PATH, JSON.stringify({"disabled": ["switchedoff", "toaster"]}))
	Registry.reload_systems(null, "toaster")
	check(Registry.is_switched_off("toaster") and Registry.has_switched_off() and Registry.SYSTEMS.toaster.core == "toastcore", "The playing game's console stays, marked switched off, so that game runs on")
	check(Registry.identify(library + "/other.tst").is_empty() and Folders.system("Bread Box").is_empty(), "Nothing new is identified for it, so it leaves the library and folders")
	check(Registry.switched_off_console(library + "/other.tst") == {"name": "Toaster", "plugin": "Toaster"} and Registry.switched_off_console(library + "/x.off").get("name") == "Off", "Its games are known to belong to a switched-off plugin")
	check(Registry.save_directory("toaster") == "user://saves/toaster/toastcore", "The playing game still saves in its own folder")
	Registry.reload_systems(null, "")
	check(not Registry.SYSTEMS.has("toaster") and not Registry.has_switched_off(), "When the game closes, the console goes")
	write(PluginRegistry.STATE_PATH, JSON.stringify({"disabled": ["switchedoff"]}))
	Registry.reload_systems(null, "")
	check(Registry.SYSTEMS.has("toaster") and Registry.switched_off_console(library + "/x.tst").is_empty(), "Switching it on again brings it straight back")

	Registry.apply_region("ntsc")
	check(Registry.SYSTEMS.toaster.name == "Toaster" and Registry.SYSTEMS.toaster.icon == "toaster" and Registry.SYSTEMS.megadrive.name == "Genesis", "Switching region keeps plugin consoles and still renames built-in ones")
	Registry.apply_region("pal")

	OS.move_to_trash(ProjectSettings.globalize_path(root))
	DirAccess.make_dir_recursive_absolute(root)
	Registry.reload_systems([bundled, {"path": root, "origin": "user"}])
	check(not Registry.SYSTEMS.has("toaster") and Folders.system("Bread Box").is_empty() and Registry.identify(library + "/game.tst").is_empty(), "Removing the plugin folder removes the console")
	check(Registry.SYSTEMS.keys().size() == Registry.available_systems().size() and Registry.SYSTEMS.has("snes"), "Built-in consoles are all still there")

	OS.move_to_trash(ProjectSettings.globalize_path(base))
	DirAccess.remove_absolute(PluginRegistry.STATE_PATH)
	quit(1 if failures > 0 else 0)
