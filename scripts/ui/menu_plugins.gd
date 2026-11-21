extends RefCounted
## Plugin pages in the menu. Plugins describe a page as data (see
## plugin_base.gd); this draws it with the usual rows, keeps a back stack so B
## returns to the same row, asks for text with the on-screen keys, and starts
## playback through the plugin host.
var host: Node
var menu: Control
## Pages from the entry row down: {plugin, page, args}.
var stack: Array = []
var origin := {}
var text_prompt := {}
var loading_title := ""
var thumbnails: Dictionary = {}
var thumbnail_requested: Dictionary = {}
var connected := false

func plugins() -> Node:
	return host.plugin_host

## One Videos row per installed video source.
func entry_rows(section: String) -> Array:
	var result: Array = []
	if plugins() == null: return result
	for record in plugins().providers():
		var id: String = record.id
		var detail := str(record.summary)
		result.append(menu.entry(menu.catalog.action("plugin.open:" + id, str(record.name), func(): open(id), detail if not detail.is_empty() else "Opens this plugin.", false, "›"), section, "video", "primary", detail))
	return result

func available() -> bool:
	return plugins() != null and not plugins().providers().is_empty()

func connect_host() -> void:
	if connected: return
	connected = true
	var hub := plugins()
	hub.changed.connect(func(): if menu.mode == "plugin" and menu.visible: menu.refresh())
	hub.loading.connect(func(title: String): loading_title = title; if menu.mode == "plugin" and menu.visible: menu.refresh())
	hub.load_finished.connect(finished_loading)

func open(plugin_id: String) -> void:
	connect_host()
	var object: RefCounted = plugins().plugin(plugin_id)
	if object == null: menu.show_error("This plugin could not be loaded."); return
	var problem: String = object.unavailable_reason()
	if not problem.is_empty(): menu.show_error(problem); return
	menu.remember()
	if menu.mode not in ["plugin", "plugin_text"]: origin = menu.snapshot()
	stack = [{"plugin": plugin_id, "page": "root", "args": {}}]
	enter()

func enter() -> void:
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
	return str(page_data(top).get("title", "Plugin"))

func subtitle_text() -> String:
	var top := current()
	if top.is_empty(): return ""
	var plugin_title := str(plugins().registry.plugins[top.plugin].name)
	var sub := str(page_data(top).get("subtitle", ""))
	return plugin_title + (" · " + sub if not sub.is_empty() else "")

func page_data(top: Dictionary) -> Dictionary:
	var object: RefCounted = plugins().plugin(top.plugin)
	return object.page(top.page, top.args) if object != null else {"rows": [], "message": "Plugin unavailable"}

func info_row(id: String, text: String, section: String) -> Dictionary:
	return menu.entry(menu.catalog.unavailable(menu.catalog.action(id, text, func(): pass, "", true), ""), section)

func items() -> Array:
	var top := current()
	var result: Array = []
	if top.is_empty(): return result
	var data := page_data(top)
	var section := str(data.get("section", "CONTENTS"))
	var queue: Array = []
	for row in data.get("rows", []):
		if row is Dictionary and row.get("go", {}).has("play"): queue.append(row.go.play)
	if not loading_title.is_empty():
		var object: RefCounted = plugins().plugin(top.plugin)
		var progress: String = object.progress() if object != null else ""
		result.append(info_row("plugin.loading", "Loading “%s”%s… B cancels" % [loading_title, " · " + progress if not progress.is_empty() else ""], "NOW LOADING"))
	if bool(data.get("loading", false)): result.append(info_row("plugin.page_loading", "Loading…", section))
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
		elif go.has("call"):
			callback = func(): call_plugin(str(go.call), go.get("args", {}))
			if go.has("confirm"):
				var question: Dictionary = go.confirm
				var run := callback
				callback = func(): menu.ask(str(question.get("title", "Are you sure?")), str(question.get("detail", "")), run)
		elif go.has("play"):
			var index := play_index
			play_index += 1
			callback = func(): host.plugin_host.play.call_deferred(top.plugin, go.play, queue, index)
		var arrow := "" if go.has("play") else "›"
		var item: Dictionary = menu.entry(menu.catalog.action(id, label, callback, str(row.get("help", "")), false, arrow), row_section, str(row.get("icon", "")), str(row.get("emphasis", "")))
		if not detail.is_empty() or row.has("thumbnail_url"):
			item["layout"] = "game"; item["detail"] = detail
		if row.has("thumbnail_url"):
			var url := str(row.thumbnail_url)
			item["thumbnail_path"] = url
			item["thumbnail"] = thumbnails.get(url)
			fetch_thumbnail(url)
		result.append(item)
	if result.is_empty(): result.append(info_row("plugin.empty", str(data.get("message", "Nothing here.")), section))
	elif data.has("message") and data.rows.is_empty(): result.append(info_row("plugin.note", str(data.message), section))
	return result

func push(page: String, args: Dictionary) -> void:
	menu.remember()
	stack.append({"plugin": current().plugin, "page": page, "args": args})
	enter()

func call_plugin(name: String, args: Dictionary) -> void:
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
	thumbnails[url] = texture
	if texture != null: menu.thumbnail_arrived(url, texture)

## Text entry with the on-screen keys (controller) or the keyboard.
func open_text(prompt: Dictionary) -> void:
	text_prompt = prompt
	menu.remember(); menu.clear_input(); menu.mode = "plugin_text"; menu.render()
	menu.rename_field.text = str(prompt.get("initial", "")); menu.keys.focus_entry()

func text_items() -> Array:
	return menu.keys.text_keys() + [menu.catalog.action("plugin_text.go", str(text_prompt.get("button", "Search")), submit_text, "Continue with this text."),
		menu.catalog.action("plugin_text.cancel", "Cancel", menu.back, "Back.")]

func submit_text() -> void:
	var text: String = menu.rename_field.text.strip_edges()
	if text.is_empty(): menu.mode = "plugin"; menu.render(); return
	var args: Dictionary = (text_prompt.get("args", {}) as Dictionary).duplicate()
	args[str(text_prompt.get("arg", "text"))] = text
	menu.clear_input()
	push(str(text_prompt.page), args)

func finished_loading(ok: bool, message: String) -> void:
	loading_title = ""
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
	if plugins().is_loading(): plugins().cancel_pending(); loading_title = ""; menu.render(); return
	if stack.size() > 1:
		stack.pop_back(); menu.mode = "plugin"; menu.render(); return
	stack.clear()
	menu.restore(origin if not origin.is_empty() else {"mode": "videos", "category": menu.category, "subsection": menu.subsection})

## Pause-menu tiles while a queue plays.
func queue_tiles() -> Array:
	var hub := plugins()
	if hub == null or not hub.has_queue(): return []
	var result: Array = []
	var position: String = hub.queue_position()
	if hub.can_step(-1): result.append(menu.play.top_tile(menu.catalog.action("plugin.previous", "Previous", func(): hub.step.call_deferred(-1); host.close_settings(), "Previous in the list · " + position), "refresh"))
	if hub.can_step(1): result.append(menu.play.top_tile(menu.catalog.action("plugin.next", "Next", func(): hub.step.call_deferred(1); host.close_settings(), "Next in the list · " + position), "play"))
	return result
