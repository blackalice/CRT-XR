extends SceneTree
const Options = preload("res://scripts/emulation/core_options.gd")
const Registry = preload("res://scripts/emulation/core_registry.gd")
var failures := 0
func check(ok: bool, label: String):
 print("PASS: " if ok else "FAIL: ", label)
 if not ok: failures += 1
func _initialize() -> void: call_deferred("run")
func run() -> void:
 var app = load("res://scenes/main.tscn").instantiate()
 root.add_child(app)
 await process_frame
 var rom := ProjectSettings.globalize_path("res://build/crt-xr-probe.sfc")
 var hash := Registry.content_hash(rom)
 Options.write_value("snes", "", "snes9x_region", "pal")
 Options.write_value("snes", hash, "snes9x_region", "ntsc")
 check(app.emulator.load_rom(rom) and app.emulator.fps > 59, "Per-game option wins at core startup")
 app.emulator.set_paused(true)
 var catalog = app.menu.catalog
 var pages: Array = catalog.pages(10)
 check(pages.map(func(p): return p.title) == ["Consoles", "Library", "Controls", "Play", "RetroAchievements"], "Consoles lead the navigation")
 check(pages[0].scope.is_empty() and str(pages[0].rows[0].id).begins_with("core.snes." + hash), "A loaded game opens on its own settings, with no scope strip")
 var game_page: Dictionary = pages[0]
 var headers: Array = pages[0].rows.filter(func(r): return str(r.id).begins_with("core.console."))
 check(headers.size() == app.emulator.Registry.SYSTEMS.size() and headers[0].id == "core.console.snes" and headers[0].value == "Playing", "Every console is listed, the playing one first and marked")
 headers[0].action.call()
 check(app.menu.mode == "plugin_settings" and app.menu.plugin_settings.plugin_id == "snes", "A console's row opens its page, the one home for its settings")
 var row: Dictionary = game_page.rows[0]
 check(row.getter.call() == 1 and row.detail_getter.call() == "Game override", "Per-game override has a source label")
 # Y on the game's own value: use it for all SNES games, or go back to theirs.
 var reach: Array = row.reach_actions.call()
 check(reach.map(func(c): return c[0]) == ["Use for all SNES games", "Back to the SNES setting"], "Y offers all SNES games, or the SNES setting")
 reach[0][2].call()
 check(Options.read_value("snes", "", "snes9x_region") == "ntsc" and Options.read_value("snes", hash, "snes9x_region") == "", "Use for all SNES games moves the value to the console")
 check(row.reach_actions.call().is_empty(), "Then the game has nothing of its own to move")
 Options.write_value("snes", "", "snes9x_region", "pal")
 Options.write_value("snes", hash, "snes9x_region", "ntsc")
 row.setter.call(0)
 pages = catalog.pages(10)
 row = pages[0].rows[0]
 check(row.choices[0] == "PAL" and row.detail_getter.call() == "From console", "Inheritance displays the effective console value")
 check(Options.overrides("snes", hash).get("snes9x_region") == "pal", "Returning to console settings removes the override")
 check(pages[0].rows[0].section.contains("crt-xr-probe") and pages[0].rows[0].section.contains("SNES"), "Game page identifies its game and console")
 Options.write_value("snes", "", "snes9x_region", "")
 Options.write_value("snes", hash, "snes9x_region", "")
 var nes := ProjectSettings.globalize_path("res://build/crt-xr-probe.nes")
 check(app.emulator.load_rom(nes), "NES diagnostic game loads")
 app.emulator.set_paused(true)
 pages = catalog.pages(10)
 check(str(pages[0].rows[0].id).begins_with("core.nes."), "A new game opens on its own settings again")
 var consoles: Array = pages[0].rows.filter(func(r): return str(r.id).begins_with("core.console."))
 check(consoles[0].id == "core.console.nes" and consoles[0].value == "Playing", "The new console leads the console list")
 check(pages[0].rows.any(func(row): return row.id == "core.console.snes"), "Other consoles remain listed while playing")
 app.emulator.stop()
 pages = catalog.pages(10)
 check(pages[0].rows[0].id == "core.console.snes" and pages[0].scope.is_empty() and pages[2].title == "Controls" and pages[2].rows[0].has("disabled_reason"), "Without a game, the console list shows with no scope, and Controls explains")
 for i in range(5): await process_frame
 app.free()
 print("Core options integration: ", failures, " failures")
 quit(1 if failures else 0)
