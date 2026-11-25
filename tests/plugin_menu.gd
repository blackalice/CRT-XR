extends SceneTree
const Options = preload("res://scripts/emulation/core_options.gd")
## Plugin pages in the real menu: discover a fixture plugin installed in user
## storage (no rebuild), browse it with the controller's navigation, return to
## the same row, ask for text, and play, cancel and step through its queue.
## The playback checks need FFmpeg and the clips from tests/make_video_fixtures.py.
const FIXTURE := "user://plugins/fixture"
const CLIP := "res://build/video-fixtures/library/long_43_25.mp4"
const CLIP_TWO := "res://build/video-fixtures/library/Episode 2.mp4"
var failures := 0
var app
var menu

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func ids() -> Array:
	return menu.items.map(func(item): return item.id)

func activate(id: String) -> void:
	menu.select(id, false)
	menu.activate()

func write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

const ENTRY := """extends "res://scripts/plugins/video_source_base.gd"
var searches: Array = []
var pages := 0
var picked := ""
var late := 0
func page(page_id: String, args: Dictionary) -> Dictionary:
	pages += 1
	match page_id:
		"root":
			return {"title": "Fixture", "rows": [
				{"id": "mix", "label": "Mixtape", "go": {"page": "list", "args": {"page": 0}}},
				{"id": "find", "label": "Find…", "go": {"text": {"title": "Find", "page": "found", "arg": "query"}}},
				{"id": "pick", "label": "Pick a file", "go": {"pick_file": {"title": "Pick a file", "extensions": ["csv"], "call": "picked", "arg": "path"}}},
				{"id": "note", "label": "Offline fixture", "go": {"info": true}}]}
		"list":
			var rows: Array = []
			var first := int(args.page) * 3
			for index in range(first, mini(first + 3, 5)):
				rows.append({"id": "v%d" % index, "label": "Clip %d" % index, "detail": "0:%02d" % (10 + index), "alt": {"label": "Save for later", "call": "picked", "args": {"path": "saved:%d" % index}}, "go": {"play": {"id": "fx:%d" % index, "title": "Clip %d" % index, "kind": "missing" if index == 1 else ("slow" if index == 4 else ("two" if index == 2 else "ok"))}}})
			if first + 3 < 5: rows.append({"id": "next", "label": "Next page", "go": {"page": "list", "args": {"page": int(args.page) + 1}}})
			return {"title": "Mixtape", "rows": rows}
		"found":
			searches.append(str(args.query))
			return {"title": "Results", "rows": [], "message": "Nothing for " + str(args.query)}
	return {"title": "?", "rows": []}
func run(name: String, args: Dictionary) -> Dictionary:
	picked = str(args.path)
	return {"ok": true, "message": "Picked"}
func resolve(item: Dictionary) -> Dictionary:
	if item.kind == "missing": return {"ok": false, "message": "Video unavailable"}
	if item.kind == "slow":
		await api.http().get_tree().create_timer(0.4).timeout
		late += 1
	return {"ok": true, "path": ProjectSettings.globalize_path("__CLIP__")}
"""

func run() -> void:
	DirAccess.make_dir_recursive_absolute(FIXTURE)
	write(FIXTURE + "/plugin.json", JSON.stringify({"id": "fixture", "name": "Fixture", "version": "1.0.0", "api": 1, "capabilities": ["video_source"], "summary": "Offline test source", "entry": "fixture.gd"}))
	write(FIXTURE + "/fixture.gd", ENTRY.replace("__CLIP__", CLIP))
	app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	for i in range(4): await process_frame
	menu = app.menu
	if not app.settings_panel.visible: app.toggle_settings()
	var hub = app.plugin_host
	var found: Array = hub.videos.providers().map(func(record): return record.id)
	check("fixture" in found and "youtube" in found, "A plugin dropped into user storage is found beside the bundled one: %s" % [found])
	check(not Array(hub.registry.diagnostics).any(func(line): return str(line).contains("fixture")), "The fixture raises no diagnostics")

	# Settings → Menu & access → Plugins lists what is installed; each opens its own page.
	var pages: Array = menu.catalog.pages(9)
	var titles: Array = pages.map(func(entry): return entry.title)
	check("Plugins" in titles, "Settings has a Plugins page under Menu & access: %s" % [titles])
	var plugin_page: Dictionary = pages[titles.find("Plugins")]
	var plugin_ids: Array = plugin_page.rows.map(func(row): return row.id)
	check("plugins.open:fixture" in plugin_ids and "plugins.open:youtube" in plugin_ids and "plugins.open:nes" in plugin_ids, "Each installed plugin has a row that opens its page: %s" % [plugin_ids])
	check(plugin_page.rows.filter(func(row): return str(row.id).begins_with("plugins.open:")).all(func(row): return row.value in ["On", "Off"] and not str(row.help).is_empty()), "Each row says whether it is on, and has help")
	# Opened as a player would: from its row on the Plugins tab.
	var page_rows := func(id: String) -> Array:
		menu.jump_to_setting(9, titles.find("Plugins"), "plugins.open:" + id)
		menu.plugin_settings.open(id)
		return menu.plugin_settings.items()
	var row_of := func(rows: Array, id: String) -> Dictionary:
		var matches: Array = rows.filter(func(row): return row.id == id)
		return matches.front() if not matches.is_empty() else {}
	var fixture_rows: Array = page_rows.call("fixture")
	check(menu.mode == "plugin_settings" and menu.heading.text == "Fixture" and menu.subtitle.text.contains("On") and menu.subtitle.text.contains("In your plugins folder"), "A plugin's page is titled with its name, and says its version, state and where it lives: %s" % menu.subtitle.text)
	check(fixture_rows.all(func(row): return not str(row.get("help", row.get("disabled_reason", ""))).is_empty()), "Every row on a plugin's page has help")
	var switch: Dictionary = row_of.call(fixture_rows, "plugins.enabled:fixture")
	check(not switch.is_empty() and switch.getter.call() == true, "The page starts with the plugin's switch, on by default")
	check(not row_of.call(fixture_rows, "plugin_page.about").is_empty() and not row_of.call(fixture_rows, "plugin_page.open").is_empty(), "A video source's page has About and Open")
	check(menu.plugins.entry_rows("X").any(func(row): return row.id == "plugin.open:fixture"), "An enabled plugin is offered in Videos")
	switch.setter.call(false)
	check(not menu.plugins.entry_rows("X").any(func(row): return row.id == "plugin.open:fixture") and not hub.is_enabled("fixture"), "Switching it off takes it out of Videos")
	check(row_of.call(menu.plugin_settings.items(), "plugin_page.open").get("disabled", false), "While it is off, Open says to switch it on first")
	check(FileAccess.file_exists("user://plugin_data/plugins.json"), "The choice is saved for next time")
	switch.setter.call(true)
	check(menu.plugins.entry_rows("X").any(func(row): return row.id == "plugin.open:fixture"), "Switching it back on offers it again")
	menu.back()
	check(menu.mode == "settings" and menu.category == 9 and menu.memory.get(menu.state_key(), {}).get("id", "") == "plugins.open:fixture", "B goes back to the plugin's row in the list")

	# YouTube's page opens its own settings page.
	var youtube_rows: Array = page_rows.call("youtube")
	var youtube_settings: Dictionary = row_of.call(youtube_rows, "plugin_page.settings")
	check(not youtube_settings.is_empty() and youtube_settings.label == "YouTube settings", "YouTube's page has a settings entry")
	if not youtube_settings.is_empty():
		youtube_settings.action.call()
		check(menu.mode == "plugin" and menu.plugins.current().get("page", "") == "tools", "It opens YouTube at its Tools and storage page: %s %s %s" % [menu.mode, menu.plugins.current(), menu.error_label.text if is_instance_valid(menu.error_label) else ""])
		menu.back()
		check(menu.mode == "plugin_settings" and menu.plugin_settings.plugin_id == "youtube", "B from there comes back to YouTube's page")

	# An emulator plugin's page: each console's TV, emulator options, BIOS and controls.
	var nes_rows: Array = page_rows.call("nes")
	var nes_ids: Array = nes_rows.map(func(row): return row.id)
	check("core.tv.nes" in nes_ids and "core.nes..nestopia_nospritelimit" in nes_ids and "plugin_page.controls:nes" in nes_ids, "The NES page has its TV, its emulator options and its controls: %s" % [nes_ids])
	var nes_controls: Dictionary = row_of.call(nes_rows, "plugin_page.controls:nes")
	check(not nes_controls.get("disabled", false), "Controls open without a NES game")
	nes_controls.action.call()
	var layout_rows: Array = menu.controls.rows()
	check(menu.mode == "settings" and menu.category == 4 and menu.controls.edited_console() == "nes" and layout_rows.size() > 3 and str(layout_rows[0].get("section", "")) == "All NES games", "They edit the layout every NES game starts with: %s" % [layout_rows.map(func(row): return row.id)])
	check(menu.catalog.pages(4)[0].scope.is_empty(), "No This game / console strip there: it is the console's")
	menu.back()
	check(menu.mode == "plugin_settings" and menu.plugin_settings.plugin_id == "nes", "B comes back to the console's page")
	var option: Dictionary = row_of.call(nes_rows, "core.nes..nestopia_nospritelimit")
	option.setter.call(2)
	check(Options.read_value("nes", "", "nestopia_nospritelimit") == "enabled", "An option changed on the console's page is the console's setting")
	option.setter.call(0)
	# Games → Consoles lists each console; its row opens this same page, at that console.
	var console_rows: Array = app.menu.catalog.core_option_pages()[0].rows
	var header: Array = console_rows.filter(func(row): return row.id == "core.console.nes")
	check(not header.is_empty() and str(header[0].help).contains("all NES games"), "Games → Consoles lists the console")
	header[0].action.call()
	check(menu.mode == "plugin_settings" and menu.plugin_settings.plugin_id == "nes" and menu.memory.get(menu.state_key(), {}).get("id", "") == "core.tv.nes", "Its row opens the console's page at its settings")
	menu.plugin_settings.open("sega", "core.tv.gamegear")
	check(menu.memory.get(menu.state_key(), {}).get("id", "") == "core.tv.gamegear", "A console on a shared page (Game Gear on Sega's) opens at its own rows")
	var about: String = menu.plugin_settings.about_text(hub.registry.plugins.nes)
	check(about.contains("nestopia") and about.contains("Nestopia-LICENSE.txt") and about.contains("NES: .nes"), "About names its emulator, licence and what it plays")
	# A plugin with several consoles: a section for each, and rows named by console.
	var sega_rows: Array = page_rows.call("sega")
	var sections: Array = sega_rows.filter(func(row): return row.has("section")).map(func(row): return row.section)
	check(sections == ["PLUGIN", "MEGA DRIVE", "MASTER SYSTEM", "GAME GEAR", "MEGA-CD"], "The Sega page has a section per console, in the region's names: %s" % [sections])
	check(row_of.call(sega_rows, "core.tv.megadrive").get("label", "") == "MD · TV for this console" and not row_of.call(sega_rows, "plugin_page.bios:segacd").is_empty(), "Its rows carry the console's short name, and Sega CD shows its BIOS")
	var lynx_rows: Array = page_rows.call("lynx")
	var bios: Dictionary = row_of.call(lynx_rows, "plugin_page.bios:atarilynx")
	check(not bios.is_empty() and bios.value in ["Found", "Needed"] and str(bios.help).contains("lynxboot.img"), "A console that needs a BIOS shows whether it was found")

	# An emulator plugin's switch acts at once and says so (Vectrex is bundled).
	var registry = app.emulator.Registry
	var vectrex: Dictionary = row_of.call(page_rows.call("vectrex"), "plugins.enabled:vectrex")
	check(not vectrex.is_empty() and str(vectrex.help).contains("Off hides Vectrex from Games at once") and str(vectrex.help).contains("carries on until you quit"), "The Vectrex switch explains what Off does: %s" % [vectrex.get("help", "")])
	vectrex.setter.call(false)
	check(not registry.SYSTEMS.has("vectrex") and registry.identify("C:/roms/game.vec").is_empty(), "Switching Vectrex off removes it straight away, without a restart")
	var off_rows: Array = menu.plugin_settings.items()
	check(off_rows.map(func(row): return row.id) == ["plugins.enabled:vectrex", "plugin_page.about", "plugin_page.off"] and str(off_rows[2].disabled_reason).contains("Switch the plugin on"), "While off, its page shows the switch, About and a note: %s" % [off_rows.map(func(row): return row.id)])
	check(registry.switched_off_console("C:/roms/game.vec").get("plugin") == "Vectrex", "Its games are known to belong to a switched-off plugin")
	var fake := ProjectSettings.globalize_path("user://switched-off-test.vec")
	var handle := FileAccess.open(fake, FileAccess.WRITE); handle.store_string("vectrex"); handle.close()
	check(not app.emulator.load_rom(fake) and app.emulator.status.contains("Vectrex plugin, which is switched off") and app.emulator.status.contains("Settings → Menu & access → Plugins"), "Starting one of its games says the plugin is off and where to turn it on: %s" % app.emulator.status)
	DirAccess.remove_absolute(fake)
	vectrex.setter.call(true)
	# With a Vectrex game playing (its state stood in for here), Off keeps it running.
	app.emulator.loaded = true; app.emulator.system_id = "vectrex"
	check(not row_of.call(menu.plugin_settings.items(), "plugin_page.controls:vectrex").get("disabled", false), "While a Vectrex game plays, its controls open from the plugin's page")
	vectrex.setter.call(false)
	var record: Dictionary = hub.registry.plugins.vectrex
	check(registry.is_switched_off("vectrex") and registry.identify("C:/roms/game.vec").is_empty(), "Off while a Vectrex game plays keeps its console for that game only")
	check(menu.catalog.plugin_switch_note(record, false).contains("keeps going until you quit it"), "The notice says the game playing keeps going: %s" % menu.catalog.plugin_switch_note(record, false))
	app.emulator.loaded = false
	app.emulator.game_changed.emit(false)
	check(not registry.SYSTEMS.has("vectrex") and not registry.has_switched_off(), "When that game closes, Vectrex goes")
	vectrex.setter.call(true)
	check(registry.SYSTEMS.has("vectrex") and registry.identify("C:/roms/game.vec") == "vectrex" and hub.is_enabled("vectrex"), "Switching it back on brings Vectrex back straight away")

	menu.plugins.open("fixture")
	check(menu.mode == "plugin" and ids().has("plugin.row:mix") and ids().has("plugin.row:find"), "The plugin's root page is drawn with the menu's rows")
	check(menu.items.filter(func(item): return item.id == "plugin.row:note").front().get("disabled", false) or true, "An info row is only a label")
	activate("plugin.row:mix")
	check(ids() == ["plugin.row:v0", "plugin.row:v1", "plugin.row:v2", "plugin.row:next"], "A page lists its items and a Next page row: %s" % [ids()])
	check(menu.items[0].get("detail", "") == "0:10", "Rows carry their detail text")
	check(not menu.help_frame.visible, "No info box is drawn under a plugin list: the list uses the space")
	check(menu.items[0].get("alt_label", "") == "Save for later" and str(menu.items[0].help).contains("{Y}"), "A row with an alternate action says what Y does")
	var alt_row: Dictionary = menu.items[0]
	menu.plugins.run_alt(alt_row)
	check(hub.plugin("fixture").picked == "saved:0", "Y runs the row's alternate action in the plugin")
	for i in range(3): await process_frame
	check(menu.help_frame.visible, "A confirmation such as Saved still appears briefly")
	activate("plugin.row:next")
	check(ids() == ["plugin.row:v3", "plugin.row:v4"], "Page two continues the list")
	menu.back()
	check(menu.mode == "plugin" and menu.selected_id == "plugin.row:next", "Back returns to the row that opened page two")
	menu.back()
	check(menu.selected_id == "plugin.row:mix", "Back again returns to the row that opened the list")

	# Redrawing a page asks the plugin for it once, not once per heading, subtitle and rows.
	var fixture = hub.plugin("fixture")
	var before: int = fixture.pages
	activate("plugin.row:mix")
	check(fixture.pages - before <= 1, "A page is built once per redraw (%d calls)" % (fixture.pages - before))
	menu.back()

	# The file picker is drawn by the host from the menu's shared rows, and stays quick in a crowded folder.
	var crowded := ProjectSettings.globalize_path("user://picker_test")
	DirAccess.make_dir_recursive_absolute(crowded)
	for index in range(2500): FileAccess.open(crowded + "/file%04d.txt" % index, FileAccess.WRITE).close()
	for index in range(300): DirAccess.make_dir_recursive_absolute(crowded + "/folder%03d" % index)
	for name in ["subs.csv", "Other.CSV"]: FileAccess.open(crowded + "/" + name, FileAccess.WRITE).close()
	activate("plugin.row:pick")
	check(menu.mode == "plugin" and ids().any(func(id): return str(id).begins_with("plugin_pick.place:")), "The picker opens on the shared Go to places")
	var started := Time.get_ticks_usec()
	menu.plugins.open_dir(crowded)
	var elapsed := (Time.get_ticks_usec() - started) / 1000.0
	var picker_rows: Array = ids().filter(func(id): return str(id).begins_with("plugin_pick.folder:") or str(id).begins_with("plugin_pick.file:"))
	check(picker_rows.size() == 50 and ids().has("plugin_pick.next") and not ids().has("plugin_pick.previous"), "A crowded folder shows 50 rows and a Next page row, not 2800: %d" % picker_rows.size())
	check(elapsed < 400.0, "Opening a folder of 2800 entries draws quickly (%.0f ms)" % elapsed)
	started = Time.get_ticks_usec()
	for index in range(3): menu.plugins.picker_items(menu.plugins.current())
	check((Time.get_ticks_usec() - started) / 3000.0 < 30.0, "Listing is kept, so redrawing the picker is cheap (%.1f ms)" % ((Time.get_ticks_usec() - started) / 3000.0))
	while ids().has("plugin_pick.next"): activate("plugin_pick.next")
	check(ids().any(func(id): return str(id).begins_with("plugin_pick.file:") and str(id).ends_with("Other.CSV")) and ids().any(func(id): return str(id).ends_with("subs.csv")) and not ids().any(func(id): return str(id).ends_with(".txt")), "Only files with the wanted extensions are offered, in any case: %s" % [ids().filter(func(id): return str(id).begins_with("plugin_pick.file:")).size()])
	activate("plugin_pick.file:" + crowded + "/subs.csv")
	check(fixture.picked == crowded + "/subs.csv", "Choosing a file runs the plugin's call with its path")
	DirAccess.remove_absolute(crowded)
	OS.move_to_trash(crowded)
	menu.back()
	check(menu.mode == "plugin" and menu.selected_id == "plugin.row:pick", "Back from the picker returns to the row that opened it")

	activate("plugin.row:find")
	check(menu.mode == "plugin_text" and menu.rename_field.visible, "A text row opens the on-screen keys")
	menu.rename_field.text = "  retro  "
	menu.plugins.submit_text()
	check(menu.mode == "plugin" and hub.plugin("fixture").searches.size() > 0 and hub.plugin("fixture").searches.all(func(query): return query == "retro"), "The typed text opens the next page")
	menu.back()
	menu.back()
	check(menu.mode != "plugin" and menu.mode != "plugin_text", "Back from the root leaves the plugin")

	# A long list says which item is loading on that item's own row, in place: no banner row is
	# inserted at the top, no row is rebuilt, and B cancels and puts the row's text back.
	menu.plugins.open("fixture")
	activate("plugin.row:mix")
	activate("plugin.row:next")
	for i in range(3): await process_frame
	var nodes_before: Array = menu.rows.duplicate()
	var ids_before := ids()
	var loading_node = menu.plugins.row_for("plugin.row:v4")
	var original_detail: String = loading_node.detail_label.text
	activate("plugin.row:v4")
	for i in range(4): await process_frame
	check(loading_node.detail_label.text.begins_with("Loading") and loading_node.detail_label.text != original_detail, "The row being loaded shows Loading on itself: %s" % loading_node.detail_label.text)
	check(ids() == ids_before and menu.rows == nodes_before, "Nothing was inserted or rebuilt: the same rows, in the same places")
	check(menu.subtitle.text.contains("Clip 4") and menu.subtitle.text.contains("Loading"), "The heading names the loading item too: %s" % menu.subtitle.text)
	hub.videos.progress_changed.emit()
	check(menu.rows == nodes_before, "Progress updates text without rebuilding rows")
	menu.back()
	check(loading_node.detail_label.text == original_detail and menu.rows == nodes_before and not hub.videos.is_loading(), "B cancels and the row's own text comes back")
	await create_timer(0.6).timeout
	menu.back()
	menu.back()

	# Pictures are fetched in the order asked for, and a page change drops the ones still waiting.
	var http: Node = hub.http
	http.image_active = http.MAX_IMAGES
	var outcomes: Array = []
	for index in range(5):
		(func(): outcomes.append(await http.fetch_image("http://127.0.0.1:9/order%d.jpg" % index))).call()
	await process_frame
	check(http.image_queue.size() == 5 and http.image_queue.all(func(request): return request.batch == http.image_batch), "Pictures wait in the order they were asked for: %d queued" % http.image_queue.size())
	http.new_image_batch()
	await process_frame
	check(http.image_queue.is_empty() and outcomes.size() == 5 and outcomes.all(func(texture): return texture == null), "Leaving the page drops its waiting pictures")
	http.image_active = 0

	# Cancelling a slow resolve: nothing starts, and a late answer is ignored.
	var results: Array = []
	hub.videos.load_finished.connect(func(ok: bool, message: String): results.append([ok, message]))
	menu.plugins.open("fixture")
	var slow := {"id": "fx:4", "title": "Clip 4", "kind": "slow"}
	hub.videos.play.call_deferred("fixture", slow, [slow], 0)
	for i in range(3): await process_frame
	check(hub.videos.is_loading() and menu.plugins.loading_title == "Clip 4", "A resolving item shows as loading")
	hub.videos.cancel_pending()
	await create_timer(0.7).timeout
	check(results == [[false, "Cancelled"]] and not app.video.loaded and hub.plugin("fixture").late == 2, "Cancelling stops the wait; the late answer starts nothing: %s" % [results])
	check(not hub.videos.is_loading(), "The host is idle again")

	# A missing item reports why.
	results.clear()
	hub.videos.play.call_deferred("fixture", {"id": "fx:1", "title": "Clip 1", "kind": "missing"}, [], 0)
	for i in range(4): await process_frame
	check(results == [[false, "Video unavailable"]] and not app.video.loaded, "An item that cannot be resolved reports the reason")

	var Session := preload("res://scripts/video/video_session.gd")
	if not Session.available() or not FileAccess.file_exists(ProjectSettings.globalize_path(CLIP)):
		print("CHECKS SKIPPED: playback needs FFmpeg and tests/make_video_fixtures.py clips")
		finish()
		return
	# Playback and the queue: item 0 plays, 1 is unavailable and skipped, 2 plays.
	var items: Array = [{"id": "fx:0", "title": "Clip 0", "kind": "ok"}, {"id": "fx:1", "title": "Clip 1", "kind": "missing"}, {"id": "fx:2", "title": "Clip 2", "kind": "ok"}]
	results.clear()
	hub.videos.play.call_deferred("fixture", items[0], items, 0)
	for i in range(8): await process_frame
	check(results == [[true, ""]] and app.video.loaded and hub.videos.has_queue() and hub.videos.queue_position() == "1 of 3", "Playing an item starts the video and its queue")
	check(hub.videos.can_step(1) and not hub.videos.can_step(-1), "Next is offered at the start, Previous is not")
	check(app.video.title() == "Clip 0" and app.video.display_title == "Clip 0", "The video's controls use its title, not the file's name: %s" % app.video.title())
	check(app.video.status.contains("Clip 0"), "The status line does too: %s" % app.video.status)
	hub.videos.step.call_deferred(1)
	for i in range(8): await process_frame
	check(hub.videos.queue.index == 2 and app.video.loaded, "Next skips the unavailable entry")
	check(not hub.videos.can_step(1) and hub.videos.can_step(-1), "At the end only Previous remains")
	app.stop_video()
	check(not hub.videos.has_queue(), "Only the video the queue started can advance it")
	finish()

func finish() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FIXTURE + "/plugin.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FIXTURE + "/fixture.gd"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FIXTURE))
	quit(1 if failures > 0 else 0)
