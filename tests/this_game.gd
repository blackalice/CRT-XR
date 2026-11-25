extends SceneTree
## The This game page (docs/SETTINGS-SIMPLIFICATION-PLAN.md, phase 3): what a game
## does differently from your setup, lines that lead to each setting while it
## plays, Reset this game, the same summary from the library without playing,
## and a console's page from its library card.
const Options = preload("res://scripts/emulation/core_options.gd")
const Layouts = preload("res://scripts/emulation/controller_layouts.gd")
var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func settle():
	for i in range(4): await process_frame

func labels(menu) -> Array:
	return menu.items.map(func(row): return str(row.get("label", "")))

func run():
	var app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	await settle()
	app.use_tracking(false)
	var rom := ProjectSettings.globalize_path("res://build/crt-xr-probe.sfc")
	if not FileAccess.file_exists(rom):
		print("CHECKS SKIPPED: build/crt-xr-probe.sfc is missing")
		quit(0); return
	check(app.load_game(rom), "The probe game loads")
	await settle()
	var menu = app.menu
	var hash: String = app.emulator.rom_hash
	if not menu.visible: app.toggle_settings()
	menu.open_pause(); await settle()

	# Nothing of its own yet.
	var tile: Array = menu.items.filter(func(row): return row.id == "settings")
	check(tile.size() == 1 and str(tile[0].help).begins_with("This game"), "The pause menu's Settings says it opens this game")
	tile[0].action.call(); await settle()
	check(menu.mode == "this_game" and menu.heading.text != "" and menu.subtitle.text.ends_with("Same as your setup"), "During play, Settings opens This game: %s" % menu.subtitle.text)
	check(menu.items.any(func(row): return row.id == "this_game.same") and menu.items.filter(func(row): return row.id == "this_game.reset")[0].get("disabled", false), "Nothing different yet, so nothing to reset")
	check(["Picture", "Emulator options", "Controls", "All SNES games", "All settings"].all(func(name): return name in labels(menu)), "It leads to this game's picture, options and controls, the console's page and all settings: %s" % [labels(menu)])

	# Give it its own picture value, emulator option and layout.
	app.display_settings.scope = 0
	app.world.picture.values.gamma = 1.8
	app.display_settings.commit()
	Options.write_value("snes", hash, "snes9x_region", "pal")
	menu.controls.apply(Layouts.standard("snes", app.emulator.Registry.SYSTEMS.snes))
	menu.this_game.open_playing(); await settle()
	var found: Array = menu.this_game.differences()
	var names: Array = found.map(func(item): return item.label)
	check(found.size() >= 3 and "Region" in names and "Controls" in names and names.any(func(name): return str(name).to_lower().contains("gamma")), "It lists what this game does differently: %s" % [names])
	check(menu.subtitle.text.contains("%d differences" % found.size()), "The heading counts them: %s" % menu.subtitle.text)
	var region: Array = menu.items.filter(func(row): return row.label == "Region")
	check(region.size() == 1 and region[0].value == "PAL", "Each line shows this game's value")
	region[0].action.call(); await settle()
	check(menu.mode == "settings" and menu.category == 10 and menu.memory.get(menu.state_key(), {}).get("id", "") == "core.snes.%s.snes9x_region" % hash, "A line opens its setting")
	menu.back(); await settle()
	check(menu.mode == "this_game", "B comes back to This game")

	# Reset this game.
	var reset: Array = menu.items.filter(func(row): return row.id == "this_game.reset")
	check(reset.size() == 1 and not reset[0].get("disabled", false), "Reset this game is offered")
	reset[0].action.call(); await settle()
	check(menu.mode == "confirm", "Reset this game asks first")
	menu.confirmed(); await settle()
	check(menu.this_game.differences().is_empty() and Options.read_value("snes", hash, "snes9x_region") == "" and not Layouts.has_game_layout(hash), "Reset clears its picture, options and layout")
	check(menu.mode == "this_game" and menu.subtitle.text.ends_with("Same as your setup"), "And it says so")
	menu.back(); await settle()
	check(menu.mode == "pause", "B goes back to the pause menu")

	# From the library, without playing: the same summary, and Reset.
	Options.write_value("snes", hash, "snes9x_region", "ntsc")
	app.emulator.stop(); await settle()
	menu.this_game.open_file(rom); await settle()
	check(menu.mode == "this_game" and not menu.this_game.playing() and "Region" in menu.this_game.differences().map(func(item): return item.label), "The library shows a game's differences without starting it")
	var line: Array = menu.items.filter(func(row): return row.label == "Region")
	check(line.size() == 1 and str(line[0].help).contains("Start the game to change it") and not "Picture" in labels(menu), "Not playing, its lines say to start it, and only the console's page and Reset are offered")
	menu.this_game.reset()
	check(Options.read_value("snes", hash, "snes9x_region") == "", "Reset works from the library too")

	# A console's card in the library opens its page.
	menu.games.open_console_page("snes"); await settle()
	check(menu.mode == "plugin_settings" and menu.plugin_settings.plugin_id == "snes", "A console's library card opens its page")
	app.queue_free(); await settle()
	print("THIS GAME: %d failures" % failures)
	quit(1 if failures else 0)
