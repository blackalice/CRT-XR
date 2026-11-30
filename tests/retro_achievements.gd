extends SceneTree
## RetroAchievements in the app against a fake server: the user agent, signing
## in (the token kept, never the password), a real game identified and an
## achievement unlocked by its memory, the notice drawn into the TV picture,
## unlocks kept until sent (also across a restart), progress in save states,
## a game's page, starting a game offline, and signing out.
const RA = preload("res://scripts/achievements/retro_achievements.gd")
const MenuAchievements = preload("res://scripts/ui/menu_achievements.gd")
const StateStore = preload("res://scripts/emulation/state_store.gd")
var failures := 0

func check(ok: bool, text: String) -> void:
	print("PASS: " if ok else "FAIL: ", text)
	if not ok: failures += 1

func _initialize() -> void: call_deferred("run")

## Answers like retroachievements.org would, from memory.
class FakeServer extends RefCounted:
	var online := true
	var award_status := 200
	var awarded := {}
	var award_count := 0
	var asked: Array = []
	var login_posts: Array = []
	func game() -> String:
		var achievement := func(id: int, address: String, value: int, points: int) -> String:
			return "{\"ID\":%d,\"Title\":\"Probe %d\",\"Description\":\"Write %d\",\"Flags\":3,\"Points\":%d,\"MemAddr\":\"0xH%s=%d\",\"Author\":\"Test\",\"BadgeName\":\"00001\",\"Created\":1,\"Modified\":1}" % [id, id, value, points, address, value]
		return "{\"Success\":true,\"GameId\":4321,\"Title\":\"Probe Game\",\"ConsoleId\":3,\"ImageIconUrl\":\"\",\"RichPresenceGameId\":4321,\"RichPresencePatch\":\"\",\"Sets\":[{\"AchievementSetId\":1,\"GameId\":4321,\"Title\":null,\"Type\":\"core\",\"ImageIconUrl\":\"\",\"Achievements\":[%s,%s],\"Leaderboards\":[]}]}" % [achievement.call(7001, "020004", 165, 10), achievement.call(7002, "020005", 166, 5)]
	func answer(request: Dictionary) -> Array:
		var api := RA.api_of(request)
		asked.append(api)
		if api == "login2": login_posts.append(str(request.post_data))
		if not online: return [-2, PackedByteArray()]
		var body := "{\"Success\":true}"
		match api:
			"login2": body = "{\"Success\":true,\"User\":\"Tester\",\"DisplayName\":\"Tester\",\"Token\":\"fixture-token\",\"Score\":0,\"SoftcoreScore\":40,\"Messages\":0}"
			"achievementsets": body = game()
			"startsession": body = "{\"Success\":true,\"Unlocks\":[],\"HardcoreUnlocks\":[],\"ServerNow\":1700000000}"
			"awardachievement":
				if award_status != 200: return [award_status, PackedByteArray()]
				awarded[int(RA.field(str(request.post_data), "a"))] = true
				award_count += 1
				body = "{\"Success\":true,\"Score\":0,\"SoftcoreScore\":50,\"AchievementID\":%s,\"AchievementsRemaining\":1}" % RA.field(str(request.post_data), "a")
			"unlocks": body = "{\"Success\":true,\"UserUnlocks\":%s,\"GameID\":4321,\"HardcoreMode\":false}" % JSON.stringify(awarded.keys())
		return [200, body.to_utf8_buffer()]

func wait_for(condition: Callable, frames := 600) -> bool:
	for i in range(frames):
		if condition.call(): return true
		await process_frame
	return condition.call()

func run() -> void:
	# Pure parts first.
	check(RA.numeric_version("0.1.0-beta.15") == "0.1.0.15", "A beta's version is numeric: 0.1.0-beta.15 is 0.1.0.15")
	check(RA.numeric_version("0.1.0") == "0.1.0.100", "The release counts above its betas: 0.1.0 is 0.1.0.100")
	check(RA.numeric_version("0.1.0-rc.2") == "0.1.0.92", "Release candidates sit between the betas and the release")
	check(RA.numeric_version("0.1.1-beta.1") == "0.1.1.1", "The next version's betas count above the last release")
	check(RA.core_segment("Snes9x 1.63 abc") == "Snes9x/1.63" and RA.core_segment("mGBA 0.11-dev") == "mGBA/0.11" and not RA.core_segment("Genesis Plus GX v1.7.4").contains(" "), "A core becomes name/version without spaces")
	check(not RA.os_segment().is_empty() and not RA.os_segment().contains("("), "The system is named")
	for system in ["snes", "gameboy", "gba", "megadrive", "mastersystem", "gamegear", "atari2600", "atarilynx", "ngpc", "vectrex", "pcengine"]:
		check(RA.supports(system), "%s is offered" % system)
	for system in ["nes", "psx", "gamecube", "wii", "ps2", "mame", "segacd", "n64"]:
		check(not RA.supports(system), "%s is not offered in this phase" % system)

	var app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.close_settings()
	app.use_tracking(false)
	await process_frame
	await process_frame
	var ra = app.achievements
	check(ra != null and ra.available(), "RetroAchievements is part of the app")
	if ra == null or not ra.available():
		quit(1)
		return
	check(ra.console_for("gameboy", "a.gbc") != ra.console_for("gameboy", "a.gb") and ra.console_for("nes", "a.nes") == 0, "Game Boy Color is told apart; NES has no console here")
	var agent: String = ra.user_agent()
	check(RegEx.create_from_string("^CRT-XR/\\d+\\.\\d+\\.\\d+\\.\\d+ \\([^()]+\\) rcheevos/\\d").search(agent) != null, "The user agent is CRT XR's own, numeric and rising: " + agent)
	var server := FakeServer.new()
	ra.transport = server.answer

	ra.sign_in("Tester", "pa$$word")
	check(await wait_for(func(): return ra.status == "signed_in"), "Signing in with a username and password")
	var kept := FileAccess.get_file_as_string(RA.SETTINGS)
	check(kept.contains("fixture-token") and not kept.contains("pa$$word"), "Only the token is kept, never the password")
	check(server.login_posts.size() == 1 and str(server.login_posts[0]).contains("p="), "The password went out once, in the sign-in request")
	check(MenuAchievements.new() != null, "The menu helper loads")

	var session = app.emulator
	var rom := ProjectSettings.globalize_path("res://build/crt-xr-probe.sfc")
	check(session.load_rom(rom), "The probe cartridge loads with Snes9x")
	check(await wait_for(func(): return ra.game_status == "ready"), "The game is identified by its hash and its achievements load")
	check(str(ra.game.get("title", "")) == "Probe Game" and int(ra.game.get("achievements", 0)) == 2, "The game's details arrive")
	check(await wait_for(func(): return app.world.picture.source_texture == ra.notice.get_texture()), "The start-of-game note is drawn into the TV picture")
	check(app.world.picture.raster_size == Vector2(session.texture.get_width(), session.texture.get_height()), "The TV keeps the game's own line count under the note")
	check(ra.notice.size.x >= 1024, "The note's text is drawn at a higher resolution than the game")

	var sram: PackedByteArray = session.core.save_ram()
	check(sram.size() >= 8 and sram[4] != 165, "The cartridge's battery RAM is readable")
	sram[4] = 165
	session.core.load_ram(sram)
	check(await wait_for(func(): return server.awarded.has(7001)), "Writing the value unlocks the achievement, and the unlock is sent")
	check(await wait_for(func(): return ra.unsent.is_empty()), "A delivered unlock leaves the unsent list")
	var headings: Array = ra.notice.queue.map(func(item): return str(item.get("heading", "")))
	headings.append(str(ra.notice.current.get("heading", "")))
	check("ACHIEVEMENT UNLOCKED" in headings, "The unlock is announced on the TV")
	ra.notice.clear()
	check(await wait_for(func(): return app.world.picture.source_texture == session.texture), "With no note showing, the game goes straight to the TV again")

	server.award_status = -2
	sram = session.core.save_ram()
	sram[5] = 166
	session.core.load_ram(sram)
	check(await wait_for(func(): return ra.unsent.size() == 1), "An unlock that can't be sent is kept")
	check(FileAccess.get_file_as_string(RA.UNSENT).contains("7002"), "It is written to disk at once")
	server.award_status = 200
	ra.unlocked_now.clear() # as after a restart
	ra.resend_unsent()
	check(await wait_for(func(): return ra.unsent.is_empty() and server.awarded.has(7002)), "It is sent later and then forgotten")

	check(not ra.progress().is_empty(), "Achievement progress is available for save states")
	check(session.save_state(2), "A save state is written")
	check(not StateStore.read_state(session.state_path(2)).get("achievements", PackedByteArray()).is_empty(), "The save state carries the achievement progress")
	check(session.load_state(2), "The save state loads, with its progress")
	var list: Array = ra.playing_list()
	check(list.size() == 2 and list.all(func(entry): return entry.get("unlocked", false)), "The playing game's list shows both unlocked")
	check(MenuAchievements.section_text(list, ra.game).begins_with("2 of 2 unlocked · 15 of 15 points"), "The game page summarises the list")

	session.stop()
	await process_frame
	check(ra.game.is_empty(), "Stopping the game forgets it")
	var summary: Dictionary = ra.summary_for(rom, "snes")
	check(str(summary.get("state", "")) == "loading", "A game's page looks it up")
	check(await wait_for(func(): return str(ra.summaries.get(rom, {}).get("state", "")) == "ready"), "Its list arrives")
	var listed: Array = ra.summaries[rom].get("achievements", [])
	check(listed.size() == 2 and listed.all(func(entry): return entry.get("unlocked", false)), "The page marks what the player has")

	server.online = false
	check(session.load_rom(rom), "The game starts again with no connection")
	check(await wait_for(func(): return ra.game_status in ["ready", "offline"]), "The game is looked up offline")
	check(ra.game_status == "ready" and ra.replies_used, "Achievements still run offline, from the replies kept last time")
	# The connection comes back mid-game: nothing restarts, unlocks still count.
	server.online = true
	ra.resend_left = 0.0
	await process_frame
	ra.native.idle()
	check(ra.game_status == "ready" and ra.native.game_loaded(), "Coming back online doesn't interrupt the game")
	var before: int = server.award_count
	sram = session.core.save_ram()
	sram[4] = 0
	session.core.load_ram(sram)
	for i in range(10): await process_frame
	sram[4] = 165
	session.core.load_ram(sram)
	check(await wait_for(func(): return server.award_count > before), "Unlocks still count after reconnecting")
	check(await wait_for(func(): return ra.status == "signed_in"), "The first real reply brings the account back online")
	session.stop()
	await process_frame

	server.online = true
	ra.sign_out()
	check(ra.status == "signed_out" and not FileAccess.get_file_as_string(RA.SETTINGS).contains("fixture-token"), "Signing out forgets the token")
	print("RETROACHIEVEMENTS: %d failures" % failures)
	quit(1 if failures else 0)
