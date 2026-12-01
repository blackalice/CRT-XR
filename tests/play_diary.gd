extends SceneTree
## The play diary: dated sessions kept beside the play totals, the This week
## card, the Diary page and a renamed game keeping its history.
const Diary = preload("res://scripts/content/play_diary.gd")
const History = preload("res://scripts/content/play_history.gd")
var failures := 0
func check(ok: bool, label: String):
	print("PASS: " if ok else "FAIL: ",label)
	if not ok: failures+=1
func _initialize(): call_deferred("run")
func settle():
	for i in range(4): await process_frame

func run():
	# Calendar arithmetic, independent of this machine's time zone.
	var tuesday := Diary.day_of_date(2026, 11, 24)
	check(Diary.weekday(tuesday) == 1 and Diary.weekday(Diary.day_of_date(2026, 11, 23)) == 0, "Weeks start on Monday")
	var week := Diary.period("week", 0, tuesday)
	check(week.first == Diary.day_of_date(2026, 11, 23) and week.last == week.first + 6 and week.label == "Week of 23 November", "This week runs Monday to Sunday: %s" % [week])
	check(Diary.period("week", -1, tuesday).first == week.first - 7, "The week before")
	var month := Diary.period("month", 0, tuesday)
	check(month.label == "November 2026" and month.last - month.first == 29, "A month: %s" % [month])
	var january := Diary.period("month", -11, tuesday)
	check(january.label == "December 2025" and january.last - january.first == 30, "Months step back across a year: %s" % [january])
	var year := Diary.period("year", 0, tuesday)
	check(year.label == "2026" and year.last - year.first == 364, "A year")
	check(Diary.day_of(Diary.day_of_date(2026, 11, 24) * 86400 + 23 * 3600 + 30 * 60, 60) == tuesday + 1, "A late session an hour ahead of UTC falls on the next local day")

	# Recording and reading back.
	var diary := Diary.new(); diary.dir = "user://diary-test"
	diary.clear()
	var noon := Diary.day_of_date(2026, 11, 24) * 86400 + 12 * 3600 - Diary.local_offset() * 60
	var snes := {"hash": "aaa", "system": "snes", "path": "/roms/snes/Mario.sfc", "title": "Super Mario World"}
	var sonic := {"hash": "bbb", "system": "megadrive", "path": "/roms/md/Sonic.md", "title": "Sonic"}
	diary.record(snes, 60, noon); diary.record(snes, 60, noon + 60); diary.record(snes, 30, noon + 90)
	diary.end()
	diary.record(sonic, 600, noon + 2000)
	diary.end()
	diary.record(snes, 60, noon - 86400)
	diary.end()
	check(diary.sessions.size() == 3, "Each play of a game is one session, however many flushes")
	var copy := Diary.new(); copy.dir = diary.dir; copy.read()
	check(copy.sessions.size() == 3, "Sessions read back from the files")
	var this_week := copy.summary(week.first, week.last)
	check(this_week.seconds == 810 and this_week.games.size() == 2 and this_week.days.size() == 2, "This week's total, games and days: %s" % [this_week])
	check(Diary.ranked(this_week) == ["bbb", "aaa"], "Games ranked by time played")
	check(this_week.games.aaa.seconds == 210 and this_week.games.aaa.sessions == 2, "Per-game time and sessions")
	check(copy.streak(tuesday) == 2 and copy.streak(tuesday + 1) == 2 and copy.streak(tuesday + 2) == 0, "Days in a row count up to today, or yesterday")
	var record := copy.game_record("/roms/snes/Mario.sfc")
	check(record.sessions == 2 and record.first == noon - 86400 - 60, "A game's record: first played and sessions: %s" % [record])
	check(copy.game_record("/roms/nothing.sfc").is_empty(), "Unknown games have no record")
	# Damaged lines are skipped, not fatal.
	var file := FileAccess.open(diary.dir.path_join("2026.jsonl"), FileAccess.READ_WRITE); file.seek_end(); file.store_line("{not json"); file.store_line("[1,2]"); file.store_line("{\"id\":\"lost\",\"s\":40}"); file.close()
	copy.read()
	check(copy.sessions.size() == 3 and copy.summary(week.first, week.last).seconds == 810, "Damaged and orphaned lines are ignored")
	copy.record(snes, 60, noon + 5000)
	check(copy.sessions.size() == 4, "A read diary starts a fresh session")
	copy.move_path("/roms/snes/Mario.sfc", "/roms/snes/Mario (Europe).sfc")
	check(copy.game_record("/roms/snes/Mario (Europe).sfc").sessions == 3, "A renamed game keeps its diary")
	check(copy.clear() and copy.is_empty() and DirAccess.get_files_at(ProjectSettings.globalize_path(diary.dir)).is_empty(), "Clear removes the diary")
	check(diary.record({"hash": ""}, 60) and diary.record(snes, 0), "Nothing to record is not an error")

	# Renaming keeps Recent, Favourites, last played and the total.
	var history := History.new(); history.path = "user://diary-history-test.cfg"
	history.read()
	history.played("a.zip"); history.played("b.zip"); history.toggle("a.zip"); history.add_play_time("a.zip", 300)
	check(history.rename("a.zip", "c.zip"), "Rename saves")
	var reread := History.new(); reread.path = history.path; reread.read()
	check(reread.recent == ["b.zip", "c.zip"] and reread.favourites == ["c.zip"] and reread.play_time("c.zip") == 300 and reread.last_played("c.zip") > 0 and reread.play_time("a.zip") == 0, "A renamed game keeps its place, favourite and play time")

	# In the app: play counts in the diary, the This week card and the Diary page.
	var app = load("res://scenes/main.tscn").instantiate(); root.add_child(app); app.use_tracking(false)
	if is_instance_valid(app.menu.boot): app.menu.boot.finish()
	app.play_diary.clear()
	var rom := ProjectSettings.globalize_path("res://build/crt-xr-probe.sfc")
	check(app.load_game(rom), "Diagnostic cartridge loads")
	await settle()
	app.close_settings(); app.track_play_time(61.5)
	check(app.play_diary.sessions.size() == 1, "A minute of play is in the diary")
	var session: Dictionary = app.play_diary.sessions.values()[0] if not app.play_diary.sessions.is_empty() else {}
	check(session.get("hash", "") == app.emulator.rom_hash and session.get("path", "") == rom and session.get("seconds", 0) == 61, "Keyed by the game's content, like its saves: %s" % [session])
	app.toggle_settings(); app.track_play_time(500.0); app.save_play_clock()
	check(app.play_diary.sessions.values()[0].seconds == 61, "Menus and pauses are not in the diary")
	var menu = app.menu
	var cards: Array = menu.games.quick_access()
	check(cards.any(func(item): return item.id == "library.diary" and str(item.get("value", "")) == "1m"), "The Library shows This week")
	menu.games.open_diary(); await settle()
	check(menu.mode == "diary" and menu.heading.text == "Play diary", "This week opens the Play diary")
	check(menu.subtitle.text.begins_with("Week of ") and menu.subtitle.text.contains("1m · 1 game · 1 day played"), "The subtitle sums up the week: %s" % menu.subtitle.text)
	var games: Array = menu.items.filter(func(item): return item.get("layout", "") == "game")
	check(games.size() == 1 and games[0].rom_path == rom and str(games[0].detail).contains("1 session"), "The game is listed with its time and sessions")
	check(menu.selected_row() != null and menu.selected_row().item.get("rom_path", "") == rom, "The page lands on the first game")
	check(not menu.help_frame.visible, "No help box over the list: the footer names the buttons")
	menu.games.step_diary(1)
	check(menu.games.diary_step == 0, "There's no later week than this one")
	menu.games.step_diary(-1); await settle()
	check(menu.games.diary_step == -1 and not menu.items.any(func(item): return item.get("layout", "") == "game") and menu.help_label.text.begins_with("Nothing played this week"), "Last week is empty and says so")
	check(menu.help_frame.visible, "An empty week shows its note")
	menu.games.step_diary_view(1); await settle()
	check(menu.games.diary_view == "month" and menu.games.diary_step == 0 and menu.subtitle.text.contains("1 game"), "L1/R1 shows the month")
	menu.games.step_diary_view(1); await settle()
	check(menu.games.diary_view == "year", "Then the year")
	menu.games.open_info(rom)
	var facts: Array = menu.games.info_facts().map(func(line): return line[0])
	check(facts.has("Sessions") and (facts.has("First played") or facts.has("In diary since")), "The game's page shows its diary: %s" % [facts])
	menu.games.open_diary(); menu.select("diary.clear")
	menu.games.ask_clear_diary(); menu.confirmed(); await settle()
	check(app.play_diary.is_empty() and app.play_history.play_time(rom) >= 61 and menu.mode == "diary", "Clear diary keeps the play totals")
	check(not menu.games.quick_access().any(func(item): return item.id == "library.diary"), "This week hides with nothing played")
	app.play_diary.record({"hash": "old", "system": "snes", "path": rom, "title": "Old"}, 600, int(Time.get_unix_time_from_system()) - 14 * 86400); app.play_diary.end()
	check(menu.games.quick_access().any(func(item): return item.id == "library.diary" and str(item.get("value", "")) == "Nothing yet"), "In a quiet week the diary is still in reach")
	app.queue_free(); await settle()
	print("PLAY DIARY: %s" % ("passed" if failures == 0 else "%d failed" % failures))
	quit(1 if failures else 0)
