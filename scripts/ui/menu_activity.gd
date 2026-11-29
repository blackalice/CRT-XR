extends RefCounted
## The Activity page: every job (jobs.gd) in one list, grouped by what needs you.
## Needs you (failed, until retried or dismissed), Now (running), Waiting (queued
## or held, with why), Done (the last 20, across restarts). Every row looks the
## same whatever made it: a source icon, the title, one detail line and a value.
## A opens what a finished job made, or retries a failed one; Y stops a job
## under way or dismisses a failed one. Opened from the chip beside the clock
## (Up from the top of Home or the pause menu) or Settings → Scenes & help → System.
const Jobs = preload("res://scripts/activity/jobs.gd")
## Icons by job source; others get the drive icon.
const SOURCE_ICONS := {"RomM": "network", "YouTube": "video", "Library": "search", "Videos": "video", "Updates": "refresh"}
var host: Node
var menu: Control
var origin := {}
var connected := false

func jobs() -> Node:
	return menu.jobs()

func open() -> void:
	connect_jobs()
	menu.remember()
	if menu.mode != "activity": origin = menu.snapshot()
	menu.clear_input(); menu.error_label.hide()
	menu.mode = "activity"; menu.render()

func back() -> void:
	menu.restore(origin if not origin.is_empty() else {"mode": "pause", "category": menu.category, "subsection": menu.subsection})

## Structure changes rebuild the page; progress only rewrites rows in place.
func connect_jobs() -> void:
	if connected or jobs() == null: return
	connected = true
	jobs().changed.connect(func(): if menu.mode == "activity" and menu.visible: menu.refresh())
	jobs().moved.connect(func(job):
		if menu.mode != "activity" or not menu.visible: return
		for row in menu.rows:
			if not is_instance_valid(row) or str(row.item.get("id", "")) != "activity.job:%d" % job.id: continue
			if row.get("detail_label") != null: row.detail_label.text = detail_for(job)
			if row.get("value_label") != null: row.value_label.text = value_for(job)
		menu.refresh_subtitle_only())

func subtitle_text() -> String:
	var registry := jobs()
	if registry == null: return ""
	var going: int = registry.under_way().filter(func(job): return job.kind != "quiet").size()
	var problems: int = registry.attention().size()
	var parts: Array = []
	if problems > 0: parts.append("%d need%s you" % [problems, "s" if problems == 1 else ""])
	if going > 0: parts.append("%d under way" % going + (" · paused while a game is open" if registry.busy() else ""))
	if parts.is_empty(): parts.append("Nothing under way")
	return " · ".join(parts)

func items() -> Array:
	var registry := jobs()
	var result: Array = []
	if registry == null: return result
	for job in registry.attention(): result.append(job_row(job, "NEEDS YOU"))
	var now: Array = []
	var waiting: Array = []
	for job in registry.visible_jobs():
		if job.state == "running": now.append(job)
		elif job.state in ["queued", "waiting"]: waiting.append(job)
	if registry.busy() and not (now + waiting).filter(func(job): return job.kind != "wanted").is_empty():
		result.append(info("activity.paused", "Background downloads wait while a game is open, and carry on when you close it.", "NOW" if not now.is_empty() else "WAITING"))
	for job in now: result.append(job_row(job, "NOW"))
	for job in waiting: result.append(job_row(job, "WAITING"))
	var history: Array = registry.history
	for index in history.size(): result.append(history_row(history[index], index))
	if not history.is_empty():
		result.append(menu.entry(menu.catalog.action("activity.clear", "Clear this list", func(): registry.clear_history(),
			"Removes finished items from this list. Your games, videos and files stay.", false, ""), "DONE", "clear"))
	if result.is_empty():
		result.append(info("activity.empty", "Nothing is on its way. Games from RomM, YouTube videos, box art and updates show here while they download.", "ACTIVITY"))
	return result

func info(id: String, text: String, section: String) -> Dictionary:
	return menu.entry(menu.catalog.unavailable(menu.catalog.action(id, text, func(): pass, "", true, ""), ""), section)

static func icon_for(source: String) -> String:
	return str(SOURCE_ICONS.get(source, "drive"))

static func detail_for(job) -> String:
	var parts: Array = []
	if not job.source.is_empty(): parts.append(job.source)
	if job.state in ["waiting", "failed"] and not job.reason.is_empty(): parts.append(job.reason)
	elif not job.detail.is_empty(): parts.append(job.detail)
	return " · ".join(parts)

static func value_for(job) -> String:
	match job.state:
		"failed": return "Retry" if job.retry_handler.is_valid() else "Failed"
		"waiting": return "Waiting"
		"queued": return "Next"
	var share: float = job.fraction()
	return "%d%%" % int(share * 100.0) if share >= 0.0 else "…"

func job_row(job, section: String) -> Dictionary:
	var registry := jobs()
	var help := ""
	var activate := func(): pass
	if job.state == "failed":
		if job.retry_handler.is_valid():
			activate = func(): registry.retry(job)
			help = "{A} tries again. {Y} dismisses it."
		else:
			activate = func(): registry.dismiss(job)
			var why: String = job.reason.strip_edges()
			if not why.is_empty() and not why.ends_with("."): why += "."
			help = (why + " " if not why.is_empty() else "") + ("Send it again from %s to retry. " % job.source if job.source == "RomM" else "") + "{A} or {Y} dismisses it."
	elif job.can_stop(): help = "{Y} stops it."
	else: help = "It finishes by itself."
	var item: Dictionary = menu.entry(menu.catalog.action("activity.job:%d" % job.id, job.title, activate, help, false, value_for(job)),
		section, icon_for(job.source), "danger" if job.state == "failed" else "", detail_for(job))
	if job.state == "failed":
		item["alt_label"] = "Dismiss"
		item["alt_run"] = func(): registry.dismiss(job)
	elif job.can_stop():
		item["alt_label"] = "Stop"
		item["alt_run"] = func(): registry.stop(job)
	return item

func history_row(entry: Dictionary, index: int) -> Dictionary:
	var opens: Dictionary = entry.get("opens", {}) if entry.get("opens") is Dictionary else {}
	var state := str(entry.get("state", ""))
	var line := str(entry.get("detail", "")) if state == "done" else str(entry.get("reason", ""))
	var parts: Array = []
	if not str(entry.get("source", "")).is_empty(): parts.append(str(entry.source))
	if not line.is_empty(): parts.append(line)
	parts.append(Jobs.ago(int(entry.get("time", 0))))
	var target := openable(opens)
	var value: String = "Play ›" if target == "game" else ("Open ›" if not target.is_empty() else {"done": "Done", "stopped": "Stopped"}.get(state, "Failed"))
	var help: String = {"game": "{A} opens the game.", "video": "{A} plays it.", "page": "{A} opens it."}.get(target, "")
	return menu.entry(menu.catalog.action("activity.done:%d:%d" % [index, int(entry.get("time", 0))], str(entry.get("title", "")), func(): open_result(opens), help, false, value),
		"DONE", "check" if state == "done" else "clear", "", " · ".join(parts))

## "game", "video" or "page" when a finished job's result can still be opened, else "".
static func openable(opens: Dictionary) -> String:
	if opens.get("game") is String and FileAccess.file_exists(str(opens.game)): return "game"
	if opens.get("video") is String and FileAccess.file_exists(str(opens.video)): return "video"
	if opens.get("page") is String and not str(opens.page).is_empty(): return "page"
	return ""

func open_result(opens: Dictionary) -> void:
	match openable(opens):
		"game": menu.games.select_file(str(opens.game))
		"video": if host.has_method("play_video"): host.play_video(str(opens.video), 0.0)
		"page":
			match str(opens.page):
				"library": menu.games.open_library()
				"videos": menu.videos.open_videos()
				"updates":
					var pages: Array = menu.catalog.pages(6)
					for index in pages.size():
						if pages[index].title == "System": menu.jump_to_setting(6, index, "system.update_check")
