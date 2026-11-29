extends SceneTree
## The Activity page and the chip beside the clock, in the real menu: jobs from
## any source listed by what needs you, the chip counting them and opening the
## page (Up from the top of Home), Y stopping or dismissing, A retrying or
## opening, the history kept across restarts, and notices held during a game.
const Jobs = preload("res://scripts/activity/jobs.gd")
var failures := 0
var app
var menu

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func ids() -> Array:
	return menu.items.map(func(item): return item.id)

func item(id: String) -> Dictionary:
	for each in menu.items:
		if each.id == id: return each
	return {}

## Y pressed and released, as a controller sends it.
func press_y() -> void:
	for down in [true, false]:
		var key := InputEventJoypadButton.new()
		key.button_index = JOY_BUTTON_Y; key.pressed = down
		menu.handle(key)

func settle(frames := 3) -> void:
	for index in frames: await process_frame

func run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Jobs.HISTORY_PATH))
	app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	for i in range(4): await process_frame
	menu = app.menu
	if not app.settings_panel.visible: app.toggle_settings()
	await settle()
	var jobs = app.jobs
	jobs.history.clear()
	check(menu.jobs() == jobs and app.plugin_host.jobs == jobs, "The app owns the job list; the menu and plugins share it")
	check(not menu.activity_chip.visible, "With nothing under way the chip beside the clock is hidden")

	# --- a job from any source shows in the chip
	var stopped := [false]
	var job = jobs.start({"title": "Disc Saga", "source": "RomM", "detail": "PlayStation", "stop": func(): stopped[0] = true})
	job.progress(45, 100, "PlayStation · 45 of 100 MB")
	await settle()
	check(menu.activity_chip.visible and menu.activity_chip.text.strip_edges() == "▼ 1 · 45%", "The chip counts jobs under way and shows the lead one's progress: %s" % menu.activity_chip.text)
	var queued = jobs.start({"title": "Fixture Quest", "source": "RomM", "detail": "Waiting its turn"})
	await settle()
	check(menu.activity_chip.text.strip_edges().begins_with("▼ 2"), "A second job is counted")

	# --- Up from the top of Home selects the chip; A opens Activity
	menu.mode = "pause"; menu.render()
	await settle()
	var top_id: String = menu.items.filter(func(each): return not each.get("disabled", false))[0].id
	menu.select(top_id, false)
	menu.navigate(Vector2i(0, -1))
	check(menu.chip_selected and menu.selected_row() == null, "Up from the top row of Home selects the chip")
	check(menu.help_label.text.contains("downloading"), "The help line says what the chip is")
	menu.navigate(Vector2i(0, 1))
	check(not menu.chip_selected and menu.selected_id == top_id, "Down goes back to the row it came from")
	menu.navigate(Vector2i(0, -1))
	menu.activate()
	await settle()
	check(menu.mode == "activity" and menu.heading.text == "Activity", "A on the chip opens Activity")
	check(menu.subtitle.text.contains("2 under way"), "The subtitle sums it up: %s" % menu.subtitle.text)
	var running_row := item("activity.job:%d" % job.id)
	check(running_row.get("section") == "NOW" and str(running_row.get("detail", "")).contains("45 of 100 MB") and running_row.get("value") == "45%", "A running job is under Now, with its detail and progress: %s" % [running_row])
	check(item("activity.job:%d" % queued.id).get("section") == "WAITING", "A queued job is under Waiting")

	# --- progress updates the row in place, without rebuilding the page
	var rows_before: int = menu.rows.size()
	job.progress(70, 100, "PlayStation · 70 of 100 MB")
	await settle()
	var live = menu.rows.filter(func(row): return str(row.item.id) == "activity.job:%d" % job.id)
	check(not live.is_empty() and live[0].value_label.text == "70%" and menu.rows.size() == rows_before, "Progress rewrites its row in place")

	# --- Y stops a job under way
	menu.select("activity.job:%d" % job.id, false)
	check(menu.hints.text.contains("Y Stop"), "The footer offers Y Stop: %s" % menu.hints.text)
	press_y()
	check(stopped[0], "Y on its row asks its owner to stop it")
	job.stopped("Stopped on CRT XR")
	await settle()
	check(not ids().has("activity.job:%d" % job.id) and jobs.history[0].title == "Disc Saga" and jobs.history[0].state == "stopped", "A stopped job moves to Done")

	# --- a failed job needs you; A retries it
	var retried := [0]
	queued.failed("The server answered 500", func(): retried[0] += 1)
	await settle()
	var failed_row := item("activity.job:%d" % queued.id)
	check(failed_row.get("section") == "NEEDS YOU" and failed_row.get("value") == "Retry" and failed_row.get("emphasis") == "danger", "A failed job is listed first, under Needs you")
	check(menu.activity_chip.text.strip_edges() == "! 1", "The chip turns to a warning: %s" % menu.activity_chip.text)
	menu.select("activity.job:%d" % queued.id, false)
	menu.activate()
	await settle()
	check(retried[0] == 1 and not jobs.active.has(queued), "A retries it through its owner")

	# --- a failed job without retry: Y dismisses it into the history
	var broken = jobs.start({"title": "Office Game", "source": "RomM"})
	broken.failed("CRT XR does not play win games")
	await settle()
	menu.select("activity.job:%d" % broken.id, false)
	press_y()
	await settle()
	check(jobs.attention().is_empty() and jobs.history[0].title == "Office Game" and jobs.history[0].state == "failed", "Y dismisses a failed job into Done")

	# --- a finished job opens what it made
	DirAccess.make_dir_recursive_absolute("user://activity_fixture")
	var game_path := ProjectSettings.globalize_path("user://activity_fixture/Alleyway (W).gb")
	var file := FileAccess.open(game_path, FileAccess.WRITE); file.store_buffer(PackedByteArray([0, 1, 2, 3])); file.close()
	var arrived = jobs.start({"title": "Alleyway", "source": "RomM"})
	arrived.done("Game Boy", {"game": game_path})
	await settle()
	var done_row: Dictionary = menu.items.filter(func(each): return str(each.id).begins_with("activity.done:") and each.label == "Alleyway")[0]
	check(done_row.get("value") == "Play ›" and str(done_row.get("detail", "")).contains("Game Boy"), "A game that arrived offers Play: %s" % [done_row])
	check(ids().has("activity.clear"), "Done has Clear this list")

	# --- quiet upkeep shows only while it fails
	var check_job = jobs.start({"title": "Update check", "source": "Updates", "kind": "quiet", "state": "running"})
	await settle()
	check(menu.activity_chip.visible == false and not ids().has("activity.job:%d" % check_job.id), "Quiet upkeep doesn't show while it just runs")
	check_job.done("Up to date")
	check(jobs.history[0].title != "Update check", "…and isn't kept once done")

	# --- the history is kept across restarts
	var fresh := Jobs.new()
	fresh.load_history()
	check(fresh.history.size() >= 3 and fresh.history[0].title == "Alleyway" and str(fresh.history[0].opens.get("game", "")) == game_path, "Done is saved and read back next time: %s" % [fresh.history.slice(0, 3)])
	fresh.free()

	# --- notices from jobs wait while a game is loaded, then show once as "While you played"
	app.emulator.loaded = true
	jobs.notify("Box art: 3 downloaded")
	jobs.notify("“Alleyway” is in your library")
	check(jobs.held.size() == 2, "During a game a job's notice is held, not shown over it")
	app.emulator.loaded = false
	var played: Array = menu.play.while_you_played(false)
	check(played.size() == 2 and played[0].label == "“Alleyway” is in your library" and played[0].section == "WHILE YOU PLAYED", "Home lists them under While you played, newest first: %s" % [played.map(func(row): return row.label)])
	check(menu.held_seen, "…and marks them seen")
	menu.mode = "pause"; menu.render()
	await settle()
	check(ids().has("played.notice:0"), "They are on Home after the game")
	app.toggle_settings()
	await settle()
	check(jobs.held.is_empty() and not menu.held_seen, "Closing the menu clears them: shown once")
	if not app.settings_panel.visible: app.toggle_settings()
	await settle()
	check(not ids().has("played.notice:0"), "…so they don't come back")

	# --- a video being made ready shows in the chip while it loads, and goes after
	var videos = app.plugin_host.videos
	videos.resolving_plugin = "youtube"
	videos.announce_loading({"title": "Console teardown"})
	await settle()
	var loading = videos.loading_job
	check(loading != null and loading.kind == "wanted" and loading.source == "YouTube" and menu.activity_chip.visible, "A video being fetched is a job, shown in the chip: %s" % menu.activity_chip.text)
	check(loading.can_stop(), "…which Y can stop")
	videos.cancel_pending(false)
	await settle()
	check(videos.loading_job == null and not jobs.active.has(loading), "Cancelling the load removes it without a trace")

	# --- B goes back to where Activity was opened from
	menu.mode = "pause"; menu.render()
	menu.activity.open()
	await settle()
	menu.back()
	await settle()
	check(menu.mode == "pause", "B returns to Home")

	# --- Settings → Scenes & help → System has Activity
	var system_rows: Array = []
	for page in menu.catalog.pages(6): if page.title == "System": system_rows = page.rows
	check(system_rows.any(func(row): return row.id == "system.activity"), "Settings → Scenes & help → System lists Activity")

	check(system_rows.any(func(row): return row.id == "system.storage"), "…and Storage")

	# --- Storage: caches measured off the main thread, with limits and Clear
	var store = app.storage
	DirAccess.make_dir_recursive_absolute("user://boxart/snes")
	var cover := FileAccess.open("user://boxart/snes/Fixture.png", FileAccess.WRITE); cover.store_buffer(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])); cover.close()
	menu.storage_page.open()
	check(menu.mode == "storage" and menu.heading.text == "Storage", "Settings → System → Storage opens the Storage page: %s / %s / %s" % [menu.mode, menu.heading.text, menu.storage_page.storage()])
	for index in 300:
		if not store.measuring: break
		await process_frame
	await settle()
	check(not store.measuring and store.sizes.get("boxart", 0) == 8, "Cache sizes are measured: %s" % [store.sizes])
	check(ids().has("storage.drive.data") and str(item("storage.drive.data").get("value", "")).ends_with("free"), "The page starts with free space on the drive")
	check(str(item("storage.cache:thumbnails").get("detail", "")).contains("of 500 MB"), "Thumbnails have a limit now: %s" % item("storage.cache:thumbnails").get("detail", ""))
	check(ids().has("storage.cache:youtube:YouTube videos"), "A plugin's cache (YouTube) is listed beside CRT XR's own")
	check(store.clear("boxart") and not FileAccess.file_exists("user://boxart/snes/Fixture.png") and store.sizes.boxart == 0, "Clear empties a cache")
	app.emulator.loaded = true
	check(not store.can_clear(store.find("content")) and not store.clear("content"), "Unpacked discs can't be cleared while a game plays")
	app.emulator.loaded = false
	# Oldest first, down to the limit.
	var folder := ProjectSettings.globalize_path("user://prune_fixture")
	DirAccess.make_dir_recursive_absolute(folder)
	for index in 4:
		var part := FileAccess.open(folder.path_join("%d.img" % index), FileAccess.WRITE)
		var bytes := PackedByteArray(); bytes.resize(100); part.store_buffer(bytes); part.close()
		OS.delay_msec(1100)
	store.prune(folder, 250)
	check(DirAccess.get_files_at(folder).size() == 2 and FileAccess.file_exists(folder.path_join("3.img")) and not FileAccess.file_exists(folder.path_join("0.img")), "Pruning removes the oldest files until it fits")
	store.remove_contents(folder)
	menu.back()
	await settle()

	# --- Sources: each section's folders next to its plugins
	menu.mode = "pause"; menu.render()
	menu.sources.open("videos")
	await settle()
	check(menu.mode == "sources" and menu.heading.text == "Video sources", "Videos → Sources opens Video sources")
	check(ids().has("sources.video_folder") and ids().has("sources.source:youtube"), "It lists the video folder and YouTube: %s" % [ids()])
	app.plugin_host.set_enabled("youtube", false)
	menu.render()
	await settle()
	check(ids().has("sources.add:youtube") and not ids().has("sources.source:youtube"), "A plugin switched off is offered under Add a source")
	app.plugin_host.set_enabled("youtube", true)
	menu.back()
	await settle()
	menu.sources.open("music")
	await settle()
	check(ids().has("sources.music_folder") and ids().has("sources.radio") and ids().has("sources.none"), "Music sources: the folder, the radio stream, and no plugins yet")
	menu.back()
	await settle()
	var game_rows: Array = menu.games.library_tool_items().map(func(row): return row.id)
	check(game_rows.has("library.source:romm"), "Game sources lists RomM under From plugins: %s" % [game_rows])
	menu.mode = "library_tools"; menu.render()
	await settle()
	check(menu.heading.text == "Game sources", "Library locations is now called Game sources")

	# --- games a source added: Recently added and NEW until first played
	jobs.arrivals.clear()
	jobs.arrived(game_path)
	check(menu.games.shelf("added") == [game_path], "A game RomM added is on Recently added")
	var shelf_cards: Array = menu.games.quick_access().map(func(row): return row.id)
	check(shelf_cards.has("library.added"), "The library shows a Recently added shelf")
	var row: Dictionary = menu.games.game_item(game_path, "Alleyway")
	check(str(row.get("detail", "")).begins_with("NEW") and row.get("emphasis") == "primary", "Its row says NEW: %s" % row.get("detail", ""))
	var reread := Jobs.new()
	reread.load_history()
	check(reread.is_new(game_path), "NEW is remembered across restarts")
	reread.free()
	jobs.played(game_path)
	check(menu.games.shelf("added").is_empty() and not str(menu.games.game_item(game_path, "Alleyway").get("detail", "")).contains("NEW"), "Playing it once clears NEW")

	# --- a library scan doesn't run behind a game's pause menu (it touches the SD card)
	app.emulator.loaded = true
	menu.mode = "pause"
	check(not menu.scan_allowed(), "While a game is loaded, the pause menu leaves a library scan waiting")
	menu.mode = "library"
	check(menu.scan_allowed(), "Opening the library during the game lets it run")
	app.emulator.loaded = false
	menu.mode = "pause"
	check(menu.scan_allowed(), "With no game loaded it runs as before")
	menu.render()

	DirAccess.remove_absolute(game_path)
	quit(1 if failures > 0 else 0)
