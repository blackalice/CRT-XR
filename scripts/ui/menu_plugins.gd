extends RefCounted
## Plugin pages in the menu. Plugins describe a page as data (see
## video_source_base.gd); this draws it with the usual rows, keeps a back stack so B
## returns to the same row, asks for text with the on-screen keys, and starts
## playback through the plugin host.
var host: Node
var menu: Control
## Pages from the entry row down: {plugin, page, args}.
var stack: Array = []
var origin := {}
var text_prompt := {}
var loading_title := ""
## The row that was activated, so its detail line can show the progress in place.
var loading_row := ""
var loading_detail := ""
var status_text := ""
var status_page := ""
var thumbnails: Dictionary = {}
var thumbnail_requested: Dictionary = {}
var connected := false
## The current page, built once per redraw (the heading, subtitle and rows all read it).
var page_key := ""
var page_cache: Dictionary = {}
## Folder listings for the file picker, kept while one picker is open.
var listings: Dictionary = {}
const PICKER_PAGE := 50
const PICKER_PAGE_ID := "__pick"

func plugins() -> Node:
	return host.plugin_host

## Playing items and the queue (video_sources.gd).
func videos() -> Node:
	return host.plugin_host.videos if host.plugin_host != null else null

## One Videos row per installed video source.
func entry_rows(section: String) -> Array:
	var result: Array = []
	if plugins() == null: return result
	for record in videos().providers():
		var id: String = record.id
		var detail := str(record.summary)
		result.append(menu.entry(menu.catalog.action("plugin.open:" + id, str(record.name), func(): open(id), detail if not detail.is_empty() else "Opens this plugin.", false, "›"), section, "video", "primary", detail))
	return result

func available() -> bool:
	return plugins() != null and not videos().providers().is_empty()

func connect_host() -> void:
	if connected: return
	connected = true
	var hub := plugins()
	hub.changed.connect(func():
		invalidate()
		if menu.mode == "plugin" and menu.visible: menu.refresh())
	videos().loading.connect(func(title: String):
		loading_title = title
		show_loading())
	hub.progress_changed.connect(show_loading)
	hub.status_changed.connect(func(text: String, page: String):
		status_text = text
		status_page = page
		refresh_subtitle())
	videos().load_finished.connect(finished_loading)

## Opens a plugin at its first page, or at `start_page` (its settings, from its page in Settings).
func open(plugin_id: String, start_page := "root") -> void:
	connect_host()
	var object: RefCounted = plugins().plugin(plugin_id)
	if object == null: menu.show_error("This plugin could not be loaded."); return
	# Its settings stay reachable when it cannot play: that is when they are needed.
	var problem: String = object.unavailable_reason()
	if not problem.is_empty() and start_page == "root": menu.show_error(problem); return
	menu.remember()
	if menu.mode not in ["plugin", "plugin_text"]: origin = menu.snapshot()
	stack = [{"plugin": plugin_id, "page": start_page, "args": {}}]
	enter()

func invalidate() -> void:
	page_key = ""

func refresh_subtitle() -> void:
	if menu.mode == "plugin" and menu.visible and is_instance_valid(menu.subtitle): menu.subtitle.text = subtitle_text()

func loading_line() -> String:
	var object: RefCounted = plugins().plugin(current().plugin) if not stack.is_empty() else null
	var progress: String = object.progress() if object != null else ""
	return "Loading%s… B cancels" % [" " + progress if not progress.is_empty() else ""]

## The loading item says so on its own row (and under the heading), whatever the
## list's length or scroll position; nothing is rebuilt.
func show_loading() -> void:
	refresh_subtitle()
	if not (menu.mode == "plugin" and menu.visible): return
	var row = row_for(loading_row)
	if row != null and row.get("detail_label") != null: row.detail_label.text = loading_line()

func row_for(id: String):
	if id.is_empty(): return null
	for row in menu.rows:
		if is_instance_valid(row) and row.item.get("id", "") == id: return row
	return null

func restore_loading_row() -> void:
	var row = row_for(loading_row)
	if row != null and row.get("detail_label") != null: row.detail_label.text = loading_detail
	loading_row = ""
	loading_detail = ""

func enter() -> void:
	plugins().http.new_image_batch()
	invalidate()
	status_text = ""
	menu.clear_input(); menu.error_label.hide()
	menu.mode = "plugin"; menu.render()

func state_key() -> String:
	if stack.is_empty(): return "plugin"
	var top: Dictionary = stack.back()
	return "plugin:%s:%s:%s" % [top.plugin, top.page, JSON.stringify(top.args).md5_text().left(8)]

func current() -> Dictionary:
	return stack.back() if not stack.is_empty() else {}

func title_text() -> String:
	var top := current()
	if top.is_empty(): return "Plugin"
	if top.page == PICKER_PAGE_ID: return str(top.args.spec.get("title", "Choose a file"))
	return str(page_data(top).get("title", "Plugin"))

func subtitle_text() -> String:
	var top := current()
	if top.is_empty(): return ""
	if top.page == PICKER_PAGE_ID: return str(top.args.get("dir", "")) if not str(top.args.get("dir", "")).is_empty() else str(top.args.spec.get("hint", "Choose where the file is"))
	if not loading_title.is_empty(): return "“%s” · %s" % [loading_title, loading_line()]
	var plugin_title := str(plugins().registry.plugins[top.plugin].name)
	var sub := str(page_data(top).get("subtitle", ""))
	if not status_text.is_empty() and (status_page.is_empty() or status_page == str(top.page)): sub = status_text
	return plugin_title + (" · " + sub if not sub.is_empty() else "")

func page_data(top: Dictionary) -> Dictionary:
	var key := state_key()
	if page_key == key: return page_cache
	var object: RefCounted = plugins().plugin(top.plugin)
	page_cache = object.page(top.page, top.args) if object != null else {"rows": [], "message": "Plugin unavailable"}
	page_key = key
	return page_cache

func info_row(id: String, text: String, section: String) -> Dictionary:
	return menu.entry(menu.catalog.unavailable(menu.catalog.action(id, text, func(): pass, "", true), ""), section)

func items() -> Array:
	var top := current()
	var result: Array = []
	if top.is_empty(): return result
	if top.page == PICKER_PAGE_ID: return picker_items(top)
	var data := page_data(top)
	var section := str(data.get("section", "CONTENTS"))
	var queue: Array = []
	for row in data.get("rows", []):
		if row is Dictionary and row.get("go", {}).has("play"): queue.append(row.go.play)
	if bool(data.get("loading", false)): result.append(info_row("plugin.page_loading", "Loading…", section))
	# A page that couldn't load gets the same two rows in every plugin: why, and Try again.
	if data.get("error") is Dictionary:
		var problem: Dictionary = data.error
		var why: Dictionary = info_row("plugin.error", str(problem.get("message", "This didn't load.")), section)
		why["emphasis"] = "danger"
		result.append(why)
		var retry_call := str(problem.get("call", ""))
		if not retry_call.is_empty():
			var retry_args: Dictionary = problem.get("args", {})
			result.append(menu.entry(menu.catalog.action("plugin.retry", "Try again", func(): call_plugin(retry_call, retry_args), "Asks again. If it keeps failing, check the network or the address in this plugin's settings.", false, ""), section, "refresh"))
	var play_index := 0
	for row in data.get("rows", []):
		var go: Dictionary = row.get("go", {})
		var label := str(row.get("label", ""))
		var id := "plugin.row:" + str(row.get("id", label))
		var detail := str(row.get("detail", ""))
		var row_section := str(row.get("section", section))
		if go.has("info") or go.is_empty():
			result.append(info_row(id, label, row_section)); continue
		var callback: Callable
		if go.has("page"): callback = func(): push(str(go.page), go.get("args", {}))
		elif go.has("text"): callback = func(): open_text(go.text)
		elif go.has("pick_file"): callback = func(): push(PICKER_PAGE_ID, {"spec": go.pick_file, "dir": "", "page": 0})
		elif go.has("call"):
			callback = func(): call_plugin(str(go.call), go.get("args", {}))
			if go.has("confirm"):
				var question: Dictionary = go.confirm
				var run := callback
				callback = func(): menu.ask(str(question.get("title", "Are you sure?")), str(question.get("detail", "")), run)
		elif go.has("play"):
			var index := play_index
			play_index += 1
			var item_id := id
			callback = func():
				restore_loading_row()
				loading_row = item_id
				var target = row_for(item_id)
				loading_detail = str(target.item.get("detail", "")) if target != null else ""
				videos().play.call_deferred(top.plugin, go.play, queue, index)
		var arrow := "" if go.has("play") else "›"
		var item: Dictionary = menu.entry(menu.catalog.action(id, label, callback, row_help(row, go), false, arrow), row_section, str(row.get("icon", "")), str(row.get("emphasis", "")))
		if row.has("alt"):
			item["alt_label"] = str(row.alt.get("label", ""))
			item["alt_call"] = row.alt
		if not detail.is_empty() or row.has("thumbnail_url"):
			item["layout"] = "game"; item["detail"] = detail
		# A rebuild during a download must not wipe the progress off the loading row.
		if id == loading_row and videos().is_loading():
			item["layout"] = "game"; item["detail"] = loading_line()
		if row.has("thumbnail_url"):
			var url := str(row.thumbnail_url)
			item["thumbnail_path"] = url
			item["thumbnail"] = thumbnails.get(url)
			fetch_thumbnail(url)
		result.append(item)
	if result.is_empty(): result.append(info_row("plugin.empty", str(data.get("message", "Nothing here.")), section))
	elif data.has("message") and data.rows.is_empty(): result.append(info_row("plugin.note", str(data.message), section))
	return result

## What the help strip says for a row: the plugin's own words, else what A does there.
func row_help(row: Dictionary, go: Dictionary) -> String:
	var help := str(row.get("help", ""))
	if not help.is_empty(): return help
	var alt := " {Y} %s." % str(row.alt.get("label", "")) if row.has("alt") else ""
	if go.has("play"): return "Plays on the TV." + alt
	if go.has("page"): return "Opens this." + alt
	if go.has("text"): return "Type it with the on-screen keys, or a keyboard."
	if go.has("pick_file"): return "Browse for the file."
	if go.has("call"): return "Do this now." + alt
	return ""

## Y on a row with an alternate action (Save, Remove…).
func run_alt(item: Dictionary) -> void:
	var alt: Dictionary = item.get("alt_call", {})
	if alt.is_empty(): return
	call_plugin(str(alt.get("call", "")), alt.get("args", {}))

func push(page: String, args: Dictionary) -> void:
	menu.remember()
	stack.append({"plugin": current().plugin, "page": page, "args": args})
	enter()

func call_plugin(name: String, args: Dictionary) -> void:
	invalidate()
	var object: RefCounted = plugins().plugin(current().plugin)
	var result: Dictionary = object.run(name, args)
	if result.has("message") and not str(result.message).is_empty():
		if bool(result.get("ok", true)): menu.notify(str(result.message))
		else: menu.show_error(str(result.message))
	if result.has("go_page"): push(str(result.go_page), result.get("args", {})); return
	if result.has("root"): stack.resize(1); enter(); return
	if result.has("pop"): stack.pop_back()
	menu.refresh()

func fetch_thumbnail(url: String) -> void:
	if thumbnails.has(url) or thumbnail_requested.has(url): return
	thumbnail_requested[url] = true
	var texture: Texture2D = await plugins().http.fetch_image(url)
	if texture == null:
		thumbnail_requested.erase(url)
		return
	thumbnails[url] = texture
	menu.thumbnail_arrived(url, texture)

## Text entry with the on-screen keys (controller) or the keyboard.
func open_text(prompt: Dictionary) -> void:
	text_prompt = prompt
	menu.remember(); menu.clear_input(); menu.mode = "plugin_text"; menu.render()
	menu.rename_field.text = str(prompt.get("initial", "")); menu.keys.focus_entry()

func text_items() -> Array:
	return menu.keys.text_keys() + [menu.catalog.action("plugin_text.go", str(text_prompt.get("button", "Search")), submit_text, "Continue with this text."),
		menu.catalog.action("plugin_text.cancel", "Cancel", menu.back, "Back.")]

## Back from text entry: a built-in prompt returns where it was opened from.
func cancel_text() -> void:
	if text_prompt.has("origin"):
		var origin: Dictionary = text_prompt.origin
		forget_prompt()
		menu.restore(origin)
		return
	menu.mode = "plugin"; menu.render()

## Empties the field and the prompt, so a typed password never lingers.
func forget_prompt() -> void:
	menu.rename_field.text = ""
	menu.rename_field.secret = false
	text_prompt = {}

func submit_text() -> void:
	# Built-in prompts ({"callback": …, "origin": menu.snapshot()}), such as
	# RetroAchievements' sign-in: the text goes straight to the callback.
	if text_prompt.has("callback"):
		var secret := bool(text_prompt.get("secret", false))
		var typed: String = menu.rename_field.text if secret else menu.rename_field.text.strip_edges()
		var callback: Callable = text_prompt.callback
		var origin: Dictionary = text_prompt.get("origin", {})
		forget_prompt()
		menu.clear_input()
		if not origin.is_empty(): menu.restore(origin)
		if not typed.is_empty(): callback.call(typed)
		return
	invalidate()
	var text: String = menu.rename_field.text.strip_edges()
	if text.is_empty(): menu.mode = "plugin"; menu.render(); return
	var args: Dictionary = (text_prompt.get("args", {}) as Dictionary).duplicate()
	args[str(text_prompt.get("arg", "text"))] = text
	menu.clear_input()
	# {"call": name} instead of {"page": id}: the text is a setting (an address), so stay on this page.
	if text_prompt.has("call"):
		menu.mode = "plugin"
		call_plugin(str(text_prompt.call), args)
		return
	push(str(text_prompt.page), args)

func finished_loading(ok: bool, message: String) -> void:
	loading_title = ""
	restore_loading_row()
	refresh_subtitle()
	if ok:
		host.video_was_paused_before_menu = false
		if host.settings_panel.visible: host.close_settings()
		return
	if message != "Cancelled" and not message.is_empty():
		if menu.visible: menu.show_error(message)
		else: host.show_notice(message)
	if menu.mode == "plugin" and menu.visible: menu.refresh()

## B: cancel loading first; then up one page; then out of the plugin.
func back() -> void:
	invalidate()
	if videos().is_loading():
		videos().cancel_pending()
		loading_title = ""
		restore_loading_row()
		refresh_subtitle()
		return
	if stack.size() > 1:
		stack.pop_back(); menu.mode = "plugin"; menu.render(); return
	stack.clear()
	menu.restore(origin if not origin.is_empty() else {"mode": "videos", "category": menu.category, "subsection": menu.subsection})

## Pause-menu tiles while a queue plays.
func queue_tiles() -> Array:
	var hub := videos()
	if hub == null or not hub.has_queue(): return []
	var result: Array = []
	var position: String = hub.queue_position()
	var playing: Dictionary = hub.queue.items[int(hub.queue.index)]
	var object: RefCounted = plugins().plugin(hub.queue.plugin)
	var alt: Dictionary = object.alt_for(playing) if object != null else {}
	if not alt.is_empty():
		result.append(menu.play.top_tile(menu.catalog.action("plugin.alt", str(alt.label), func():
			var outcome: Dictionary = object.run(str(alt.call), alt.get("args", {}))
			menu.notify(str(outcome.get("message", ""))); menu.refresh(), "Keep this to watch across sessions, or take it off the list."), "check"))
	if hub.can_step(-1): result.append(menu.play.top_tile(menu.catalog.action("plugin.previous", "Previous", func(): hub.step.call_deferred(-1); host.close_settings(), "Previous in the list · " + position), "refresh"))
	if hub.can_step(1): result.append(menu.play.top_tile(menu.catalog.action("plugin.next", "Next", func(): hub.step.call_deferred(1); host.close_settings(), "Next in the list · " + position), "play"))
	return result

## A file picker for plugins, drawn with the same pieces as the game, music and
## video-folder browsers (Up row, folders, Go to places, SD cards, drives) and
## paged like them. The plugin names the extensions and the call to run.
func open_dir(path: String) -> void:
	menu.remember()
	var top: Dictionary = stack.back()
	top.args = {"spec": top.args.spec, "dir": path, "page": 0}
	invalidate()
	menu.clear_input(); menu.render()

func turn_page(step: int) -> void:
	menu.remember()
	var top: Dictionary = stack.back()
	top.args = {"spec": top.args.spec, "dir": top.args.dir, "page": int(top.args.page) + step}
	invalidate()
	menu.clear_input(); menu.render()

## Folders and matching files of one folder, sorted once and kept for the picker.
func picker_listing(dir: String, spec: Dictionary) -> Dictionary:
	if listings.has(dir): return listings[dir]
	var wanted: Array = Array(spec.get("extensions", [])).map(func(extension): return str(extension).to_lower())
	var folders: Array = Array(DirAccess.get_directories_at(dir)).filter(func(name): return not str(name).begins_with(".") and not str(name).begins_with("$"))
	var files: Array = Array(DirAccess.get_files_at(dir)).filter(func(name): return wanted.is_empty() or str(name).get_extension().to_lower() in wanted)
	var natural := func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0
	folders.sort_custom(natural)
	files.sort_custom(natural)
	listings[dir] = {"folders": folders, "files": files}
	return listings[dir]

func picker_items(top: Dictionary) -> Array:
	var spec: Dictionary = top.args.spec
	var dir := str(top.args.get("dir", ""))
	if dir.is_empty():
		listings.clear()
		var extra: Array = []
		for pair in [[OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS), "Downloads", "folder"], [OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS), "Documents", "folder"], [OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP), "Desktop", "folder"]]:
			if not str(pair[0]).is_empty() and DirAccess.dir_exists_absolute(pair[0]): extra.append(pair)
		return menu.place_entries("plugin_pick", open_dir, func(): pass, extra, false)
	var result: Array = menu.up_entry("plugin_pick.up", dir, open_dir)
	var listing := picker_listing(dir, spec)
	var page := clampi(int(top.args.get("page", 0)), 0, maxi(0, (listing.folders.size() + listing.files.size() - 1) / PICKER_PAGE))
	var start := page * PICKER_PAGE
	var end := start + PICKER_PAGE
	var index := 0
	var rows: Array = []
	for name in listing.folders:
		if index >= start and index < end:
			var path: String = dir.path_join(name)
			rows.append(menu.entry(menu.catalog.action("plugin_pick.folder:" + path, str(name), func(): open_dir(path), path), menu.SECTION_INSIDE, "folder"))
		index += 1
	for name in listing.files:
		if index >= start and index < end:
			var path: String = dir.path_join(name)
			rows.append(menu.entry(menu.catalog.action("plugin_pick.file:" + path, str(name), func(): choose_file(spec, path), path, false, ""), menu.SECTION_INSIDE, str(spec.get("icon", "check")), "primary"))
		index += 1
	if page > 0: result.append(menu.entry(menu.catalog.action("plugin_pick.previous", "Previous page", func(): turn_page(-1), "", false, ""), menu.SECTION_INSIDE, "up"))
	result.append_array(rows)
	if end < index: result.append(menu.entry(menu.catalog.action("plugin_pick.next", "Next page", func(): turn_page(1), "", false, ""), menu.SECTION_INSIDE, "page"))
	if index == 0:
		var kinds := ", ".join(Array(spec.get("extensions", [])).map(func(extension): return "." + str(extension)))
		result.append(info_row("plugin_pick.empty", "No folders or %s files here" % kinds if not kinds.is_empty() else "Nothing here", menu.SECTION_INSIDE))
	return result + menu.place_entries("plugin_pick", open_dir, func(): pass, [], false)

func choose_file(spec: Dictionary, path: String) -> void:
	var run := func(): call_plugin(str(spec.get("call", "picked")), {str(spec.get("arg", "path")): path})
	if spec.has("confirm"):
		var question: Dictionary = spec.confirm
		menu.ask(str(question.get("title", "Use this file?")), str(question.get("detail", path.get_file())), run)
	else: run.call()
