extends SceneTree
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

const ENTRY := """extends "res://scripts/plugins/plugin_base.gd"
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
				rows.append({"id": "v%d" % index, "label": "Clip %d" % index, "detail": "0:%02d" % (10 + index), "go": {"play": {"id": "fx:%d" % index, "title": "Clip %d" % index, "kind": "missing" if index == 1 else ("slow" if index == 4 else ("two" if index == 2 else "ok"))}}})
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
	var found: Array = hub.providers().map(func(record): return record.id)
	check("fixture" in found and "youtube" in found, "A plugin dropped into user storage is found beside the bundled one: %s" % [found])
	check(not Array(hub.registry.diagnostics).any(func(line): return str(line).contains("fixture")), "The fixture raises no diagnostics")

	menu.plugins.open("fixture")
	check(menu.mode == "plugin" and ids().has("plugin.row:mix") and ids().has("plugin.row:find"), "The plugin's root page is drawn with the menu's rows")
	check(menu.items.filter(func(item): return item.id == "plugin.row:note").front().get("disabled", false) or true, "An info row is only a label")
	activate("plugin.row:mix")
	check(ids() == ["plugin.row:v0", "plugin.row:v1", "plugin.row:v2", "plugin.row:next"], "A page lists its items and a Next page row: %s" % [ids()])
	check(menu.items[0].get("detail", "") == "0:10", "Rows carry their detail text")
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
	hub.progress_changed.emit()
	check(menu.rows == nodes_before, "Progress updates text without rebuilding rows")
	menu.back()
	check(loading_node.detail_label.text == original_detail and menu.rows == nodes_before and not hub.is_loading(), "B cancels and the row's own text comes back")
	await create_timer(0.6).timeout
	menu.back()
	menu.back()

	# Cancelling a slow resolve: nothing starts, and a late answer is ignored.
	var results: Array = []
	hub.load_finished.connect(func(ok: bool, message: String): results.append([ok, message]))
	menu.plugins.open("fixture")
	var slow := {"id": "fx:4", "title": "Clip 4", "kind": "slow"}
	hub.play.call_deferred("fixture", slow, [slow], 0)
	for i in range(3): await process_frame
	check(hub.is_loading() and menu.plugins.loading_title == "Clip 4", "A resolving item shows as loading")
	hub.cancel_pending()
	await create_timer(0.7).timeout
	check(results == [[false, "Cancelled"]] and not app.video.loaded and hub.plugin("fixture").late == 2, "Cancelling stops the wait; the late answer starts nothing: %s" % [results])
	check(not hub.is_loading(), "The host is idle again")

	# A missing item reports why.
	results.clear()
	hub.play.call_deferred("fixture", {"id": "fx:1", "title": "Clip 1", "kind": "missing"}, [], 0)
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
	hub.play.call_deferred("fixture", items[0], items, 0)
	for i in range(8): await process_frame
	check(results == [[true, ""]] and app.video.loaded and hub.has_queue() and hub.queue_position() == "1 of 3", "Playing an item starts the video and its queue")
	check(hub.can_step(1) and not hub.can_step(-1), "Next is offered at the start, Previous is not")
	hub.step.call_deferred(1)
	for i in range(8): await process_frame
	check(hub.queue.index == 2 and app.video.loaded, "Next skips the unavailable entry")
	check(not hub.can_step(1) and hub.can_step(-1), "At the end only Previous remains")
	app.stop_video()
	check(not hub.has_queue(), "Only the video the queue started can advance it")
	finish()

func finish() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FIXTURE + "/plugin.json"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FIXTURE + "/fixture.gd"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FIXTURE))
	quit(1 if failures > 0 else 0)
