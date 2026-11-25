extends SceneTree
const UI=preload("res://tests/menu_test_helpers.gd")
var failures:=0
func _initialize(): call_deferred("run")
func check(ok: bool,message: String):
	print("PASS: " if ok else "FAIL: ",message)
	if not ok: failures+=1
func shot(app,name: String):
	if DisplayServer.get_name()=="headless": return
	for i in range(6): await process_frame
	await RenderingServer.frame_post_draw
	app.menu_view.get_texture().get_image().save_png("res://build/display-menu-"+name+".png")
func run():
	var app=load("res://scenes/main.tscn").instantiate();root.add_child(app)
	await process_frame;await process_frame
	app.use_tracking(false);app.close_settings()
	check(app.load_game(ProjectSettings.globalize_path("res://build/crt-xr-probe.sfc")),"Original diagnostic game opens")
	UI.set_value(app,"picture.cabinet",2)
	check(app.world.widescreen,"TV menu creates a wide override for this game")
	check(not app.menu.items.any(func(row): return row.id == "picture.tv_policy" or row.id == "picture.video_policy"), "Editing one game does not mix in global TV policies")
	await shot(app,"game")
	# During play a change is this game's; Y says where else it applies (no scope strip).
	for section in range(4):
		UI.page(app,1,section)
		for i in range(6): await process_frame
		check(not app.menu.scope_strip.visible and app.display_settings.scope == 0, "No scope strip on picture page %d during play" % section)
	var prefs = app.display_settings
	var base_gamma: float = app.world.picture.values.gamma
	UI.set_value(app,"picture.gamma",1.75)
	check(prefs.field_reach("picture.gamma") == 0, "A change during play is this game's")
	UI.reset(app,"picture.gamma")
	var labels: Array = app.menu.items.map(func(row): return str(row.label))
	check(app.menu.mode == "confirm" and labels.slice(0, 3) == ["Use for all SNES games", "Use for all games", "Back to the SNES setting"], "Y on a changed setting asks where it applies: %s" % [labels])
	await shot(app,"apply_to")
	app.menu.items[0].action.call()
	check(prefs.field_reach("picture.gamma") == 1 and not prefs.reach_has(0, "picture.gamma") and is_equal_approx(app.world.picture.values.gamma,1.75), "Use for all SNES games keeps it for the console, and this game follows")
	UI.reset(app,"picture.gamma")
	labels = app.menu.items.map(func(row): return str(row.label))
	check(labels.slice(0, 2) == ["Use for all games", "Clear the SNES setting"], "Y on the console's value offers all games, or clearing it: %s" % [labels])
	app.menu.items[1].action.call()
	check(prefs.field_reach("picture.gamma") == -1 and is_equal_approx(app.world.picture.values.gamma, base_gamma), "Clearing the SNES setting brings back the setting for all games")
	app.menu.catalog.console_tv_row("snes").setter.call(1)
	for i in range(3): await process_frame
	# Stored for every SNES game; this game's own TV choice (set above) still wins on screen.
	check(app.display_settings.entry("platforms","snes").get("screen","") == "standard","The console's TV is saved from its page")
	app.close_settings()
	check(app.world.widescreen and app.display_settings.scope==0,"Closing settings restores this game's TV and scope")
	UI.select(app,"view.distance");await shot(app,"placement")
	app.emulator.stop()
	if app.video.available():
		check(app.play_video(ProjectSettings.globalize_path("res://build/video-fixtures/h264_aac_25.mp4")),"Widescreen video opens")
		UI.select(app,"picture.cabinet")
		check(app.display_settings.kind=="video" and app.world.widescreen,"Video TV preferences have a separate context")
		await shot(app,"video")
		app.stop_video()
	UI.page(app,1,0)
	UI.set_value(app,"picture.kind.looks",1)
	check(app.display_settings.kind=="video","Video defaults can be edited without playback, with Picture for")
	app.close_settings()
	check(app.display_settings.kind=="game","Closing idle video-default editing restores the test-signal context")
	app.queue_free();await process_frame;quit(1 if failures else 0)
