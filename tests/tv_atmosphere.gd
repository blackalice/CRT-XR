extends SceneTree
## Atmosphere: the playing game's cover on the table box, the channel change,
## degauss and power-off on the tube, room sound, the time-of-day room and the
## bloom around the tube in the dark.
## With a screen (not --headless) it also saves pictures to build/tv-atmosphere.
const World = preload("res://scripts/rendering/crt_world.gd")
var failures := 0
var app

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func _initialize() -> void: call_deferred("run")

func settle(frames := 6) -> void:
	for i in range(frames): await process_frame

func capture(title: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await settle(4)
	RenderingServer.force_draw(false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/tv-atmosphere"))
	root.get_texture().get_image().save_png("res://build/tv-atmosphere/" + title + ".png")

## A cover whose orientation can be read: red top, blue bottom, green left edge.
func cover_picture(path: String, size: Vector2i) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	image.fill(Color("e8d8b0"))
	image.fill_rect(Rect2i(0, 0, size.x, size.y / 4), Color("c0392b"))
	image.fill_rect(Rect2i(0, size.y * 3 / 4, size.x, size.y / 4), Color("2c5fb8"))
	image.fill_rect(Rect2i(0, 0, size.x / 8, size.y), Color("27ae60"))
	image.save_png(path)

func run() -> void:
	var base := ProjectSettings.globalize_path("user://atmosphere-test/Emulation")
	var roms := base.path_join("roms")
	var probe := FileAccess.get_file_as_bytes("res://build/crt-xr-probe.sfc")
	for game in ["snes/Covered Game.sfc", "snes/Screenshot Only.sfc", "snes/Fetched Game.sfc"]:
		DirAccess.make_dir_recursive_absolute(roms.path_join(game).get_base_dir())
		var file := FileAccess.open(roms.path_join(game), FileAccess.WRITE); file.store_buffer(probe); file.close()
	cover_picture(base.path_join("tools/downloaded_media/snes/covers/Covered Game.png"), Vector2i(600, 840))
	cover_picture(base.path_join("tools/downloaded_media/snes/screenshots/Screenshot Only.png"), Vector2i(640, 480))
	# Box art from Get box art lives in CRT XR's own folder (box_art_fetch.gd), landscape like a US SNES box.
	cover_picture(ProjectSettings.globalize_path("user://boxart/snes/Fetched Game.png"), Vector2i(740, 540))

	app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.use_tracking(false)
	await settle()
	app.default_rom_dir = roms
	app.box_art.set_root(roms)
	var world = app.world
	var own_case: MeshInstance3D = world.own_box.get_child(0)
	var boxes: ShaderMaterial = own_case.material_override

	# 1. The playing game's cover on its own box, standing up facing you.
	check(app.box_art.find(roms.path_join("snes/Screenshot Only.sfc"), app.box_art.COVER_TYPES, app.box_art.COVER_BESIDE).is_empty(), "A screenshot is never printed on the box")
	check(not app.box_art.find(roms.path_join("snes/Screenshot Only.sfc")).is_empty(), "The menu still shows the screenshot")
	check(app.load_game(roms.path_join("snes/Covered Game.sfc")), "A game with a scraped cover loads")
	for i in range(120):
		if world.own_box.visible: break
		await process_frame
	check(world.own_box.visible, "The game's box stands on the table")
	var cover: Texture2D = boxes.get_shader_parameter("game_cover")
	check(cover != null and cover.get_height() == app.box_art.COVER_HEIGHT, "The table cover loads larger than the menu's art")
	var case_size: Vector3 = own_case.mesh.get_aabb().size / World.RoomExtras.SET_SCALE
	check(absf(case_size.y - 0.19) < 0.01 and absf(case_size.x - 0.19 * 600.0 / 840.0) < 0.01 and absf(case_size.z - 0.035) < 0.01, "A portrait SNES cover makes a tall SNES carton")
	check(world.game_boxes.position.z < world.stack_home.z - 0.2 and world.own_box.position.z > world.game_boxes.position.z, "The pile moves back and the game's box stands in front of it")
	var tint: Color = boxes.get_shader_parameter("game_cover_tint")
	check(tint.r > 0.4 and tint.r < 0.9, "The box's spine takes the cover's average colour")
	var RoomExtras = World.RoomExtras
	var cd: Vector3 = RoomExtras.box_size("psx", 1.1)[0]
	var dvd: Vector3 = RoomExtras.box_size("ps2", 0.7)[0]
	var wide_snes: Vector3 = RoomExtras.box_size("snes", 1.37)[0]
	check(cd.x < 0.15 and cd.z < 0.015 and dvd.y > 0.18 and dvd.z < 0.02 and wide_snes.x > wide_snes.y, "Boxes follow the console: CD jewel case, DVD case, and a landscape US SNES carton")
	app.close_settings()
	await capture("cover-on-box")
	world.show_game_cover = false; world.apply_room_settings()
	check(not world.own_box.visible and world.game_boxes.position.is_equal_approx(world.stack_home), "Switching the cover off puts the pile back as it was")
	world.show_game_cover = true; world.apply_room_settings()
	check(app.load_game(roms.path_join("snes/Screenshot Only.sfc")) and not world.own_box.visible, "A game without a cover stands no box")
	check(app.load_game(roms.path_join("snes/Fetched Game.sfc")), "A game with downloaded box art loads")
	for i in range(120):
		if world.own_box.visible: break
		await process_frame
	var fetched_size: Vector3 = own_case.mesh.get_aabb().size / World.RoomExtras.SET_SCALE
	check(world.own_box.visible and fetched_size.x > fetched_size.y, "Downloaded box art stands on the table too, as a landscape carton")
	# Reduced animation (Menu & access) holds the dust and the rain on the glass still.
	app.menu_reduced_motion = true; app.menu.apply_accessibility()
	check(float(world.glass_material.get_shader_parameter("motion")) == 0.0 and float((world.dust.material_override as ShaderMaterial).get_shader_parameter("motion")) == 0.0, "Reduced animation holds the dust and the rain still")
	app.menu_reduced_motion = false; app.menu.apply_accessibility()
	check(float(world.glass_material.get_shader_parameter("motion")) == 1.0, "Turning it off lets them move again")
	check(is_equal_approx(world.dust_scale, 0.5) and is_equal_approx(float((world.dust.material_override as ShaderMaterial).get_shader_parameter("speck_size")), World.RoomExtras.DUST_SPECK * 0.5), "Dust size starts at 50%, half the old size")
	app.set_room_value("dust_scale", 1.0)
	check(is_equal_approx(float((world.dust.material_override as ShaderMaterial).get_shader_parameter("speck_size")), World.RoomExtras.DUST_SPECK), "Dust size sets how big the specks are (100% the largest)")
	app.set_room_value("dust_scale", 0.0)
	check(float((world.dust.material_override as ShaderMaterial).get_shader_parameter("speck_size")) > 0.0, "At 0% the specks are tiny, not gone")
	app.menu.open_settings(); app.menu.category = 3
	world.show_dust = false
	var dust_row: Dictionary = app.menu.catalog.pages(3)[1].rows.filter(func(row): return row.id == "room.dust_scale").front()
	check(dust_row.get("disabled", false), "Dust size waits for the dust to be on")
	world.show_dust = true; app.set_room_value("dust_scale", 0.5); app.close_settings()

	# 2-3. Channel change, degauss and power-off on the tube.
	var effects = app.tv_effects
	var screen: ShaderMaterial = world.screen_material
	check(effects.play("channel") and float(screen.get_shader_parameter("channel_static")) > 0.9, "A channel change starts on static")
	check(float(screen.get_shader_parameter("picture_roll")) > 0.3, "The picture rolls as it settles")
	effects.set_process(false); effects._process(0.25)
	await capture("channel-change")
	effects._process(0.25)
	check(float(screen.get_shader_parameter("channel_static")) == 0.0 and float(screen.get_shader_parameter("picture_roll")) == 0.0 and not effects.is_processing(), "The channel change clears in under half a second")
	effects.channel_change = false
	check(not effects.play("channel"), "The channel change can be switched off")
	effects.channel_change = true
	app.toggle_settings(); app.degauss()
	check(not app.settings_panel.visible and effects.effect == "degauss" and float(screen.get_shader_parameter("degauss")) > 0.9, "Degauss closes the menu and starts on the picture")
	effects.set_process(false); effects._process(0.3)
	await capture("degauss")
	effects._process(2.0)
	check(float(screen.get_shader_parameter("degauss")) == 0.0, "The degauss fades out completely")
	effects.reduced_motion = true; effects.play("degauss")
	check(screen.get_shader_parameter("degauss_wobble") == false and float(screen.get_shader_parameter("degauss")) <= 0.5, "Reduced motion keeps the colour, without the wobble")
	effects.clear(); effects.reduced_motion = false
	if DisplayServer.get_name() == "headless":
		check(not effects.play("power_off"), "Without a screen, closing skips the power-off")
	else:
		check(effects.play("power_off"), "The power-off plays as CRT XR closes")
		effects.set_process(false)
		for step in [0.2, 0.45, 0.66, 0.72]:
			effects.elapsed = 0.0; effects._process(step * 0.75)
			await capture("power-off-%d" % int(step * 100))
		effects.clear()

	# 4. Room sound.
	check(world.room_sound.ambience == 0 and not world.crt_whine, "Room sound and the tube whine are off by default")
	world.ambience = 3; world.ambience_level = 0.3; world.crt_whine = true; world.apply_room_settings()
	check(world.room_sound.ambience == 3 and is_equal_approx(world.room_sound.level, 0.3) and world.room_sound.whine, "Room sound follows the room settings")
	check(world.room_sound.bed.playing == (DisplayServer.get_name() != "headless"), "The rain plays when there is sound to hear")

	# 5. Time of day.
	var noon: Array = World.time_of_day(13.0)
	var small_hours: Array = World.time_of_day(3.0)
	var evening: Array = World.time_of_day(20.0)
	check(noon[0] > evening[0] and evening[0] > small_hours[0], "Brighter by day than in the evening, dimmest in the small hours")
	check(noon[2] < 0.0 and evening[2] > 0.0, "Cooler by day, warmer in the evening")
	check(is_equal_approx(World.time_of_day(0.0)[0], World.time_of_day(24.0)[0]), "Midnight is the same either side")
	world.follow_clock = false; world.apply_room_settings()
	check(is_equal_approx(world.screen_light.room_energy, world.ambient), "Off, the room uses your lighting exactly")
	world.follow_clock = true; world.apply_room_settings()
	var now := Time.get_time_dict_from_system()
	var mood: Array = World.time_of_day(float(now.hour) + float(now.minute) / 60.0)
	check(is_equal_approx(world.screen_light.room_energy, world.ambient * mood[0]), "On, the room shifts around your lighting by the hour")

	world.follow_clock = false

	# 6. Bloom around the tube, only in a dark room.
	var light = world.screen_light
	app.room_preset("dark")
	check(is_equal_approx(light.bloom, world.screen_bloom) and light.halo != null, "Lights off shows the full bloom")
	app.room_preset("bright")
	check(light.bloom == 0.0, "A lit room has no bloom")
	app.room_preset("late")
	check(light.bloom > 0.4 * world.screen_bloom, "Late night keeps most of it")
	world.screen_bloom = 0.0; world.apply_room_settings()
	check(light.bloom == 0.0 and not light.halo.visible, "Bloom can be switched off")
	world.screen_bloom = 0.5; world.set_spill_strength(0.0); world.apply_room_settings()
	check(light.is_processing() and light.lights[0].light_energy == 0.0, "With the glow off the bloom still follows the picture")
	world.set_spill_strength(0.5)
	# The picture's bounce: a faint fill in its colour, on top of the room's own.
	var white := Image.create(64, 48, false, Image.FORMAT_RGB8); white.fill(Color.WHITE)
	light.set_image(white); light.power_level = 1.0 # the TV is on
	for i in range(30): light._process(1.0 / 30.0)
	check(world.room_environment.ambient_light_energy > light.room_energy + 0.1, "A bright picture adds its bounce to the room's ambient light")
	var board: GeometryInstance3D = world.television.find_child("TableOccluder", true, false)
	check(board != null and board.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and light.lights.all(func(l): return not l.shadow_enabled), "Screen glow avoids live shadow maps; the tabletop occluder is dormant")
	check(not world.key_light.shadow_enabled or world.has_shadow_casters(), "The unseen tabletop board does not switch on the lamp's shadow map")
	for part in ["LowerShelf", "VideoRecorder"]:
		var node: Node = world.television.find_child(part, true, false)
		check(node != null and not (node.layers & light.RECEIVER_LAYER), part + " under the tabletop is not lit through it")
	world.follow_clock = true

	# The room's lighting follows the mood: glass reflections, rim light, dust, lamp.
	var glass: ShaderMaterial = world.glass_material
	world.follow_clock = false # the real hour would change the window
	app.room_preset("dark")
	check(float(glass.get_shader_parameter("window_light")) == 0.0 and not world.rim.visible and Vector3(glass.get_shader_parameter("lamp_glint")).is_zero_approx(), "Lights off: no window or lamp in the glass, and no rim light")
	check(light.dust_strength > 0.5 or not world.show_dust, "Lights off: the dust shows in the screen's light")
	app.room_preset("bright")
	check(float(glass.get_shader_parameter("window_light")) > 0.8 and world.rim.visible and light.dust_strength < 0.05, "A bright room: the window shows in the glass, the rim light is on and the dust is gone")
	world.follow_clock = true; world.hour_override = 2.0; world.apply_room_settings()
	var night_window := float(glass.get_shader_parameter("window_light"))
	check(float(world.floor_material.get_shader_parameter("daylight")) == 0.0, "No sun on the floor at night")
	world.hour_override = 13.0; world.apply_room_settings()
	check(float(glass.get_shader_parameter("window_light")) > night_window + 0.5 and float(world.floor_material.get_shader_parameter("daylight")) > 0.5, "By day the window brightens and the sun comes through the blinds")
	world.hour_override = -1.0
	world.show_table_lamp = true; world.apply_room_settings()
	var lamp_light: OmniLight3D = world.table_lamp.get_node("TableLampLight")
	check(world.table_lamp.visible and not world.key_light.visible and lamp_light.visible and lamp_light.light_energy > 0.0 and not lamp_light.shadow_enabled, "The table lamp carries the room's warm light, without shadows")
	app.room_preset("dark")
	check(not lamp_light.visible and float((world.table_lamp.material_override as ShaderMaterial).get_shader_parameter("glow")) == 0.0, "With the lights off the lamp is off too")
	world.show_table_lamp = false; world.apply_room_settings()
	check(world.key_light.visible and not world.table_lamp.visible, "Without the table lamp the unseen lamp lights the room again")
	world.ambience = 2; world.lightning = true; world.apply_room_settings()
	check(float(glass.get_shader_parameter("rain")) == 1.0, "Rain runs down the window with a rain room sound")
	world.flash_wait = 0.0
	world._update_lightning(0.016)
	world._update_lightning(0.03)
	check(float(glass.get_shader_parameter("lightning")) > 0.3 and world.flash_time >= 0.0, "Lightning flashes in the window")
	for i in range(80): world._update_lightning(0.016)
	check(float(glass.get_shader_parameter("lightning")) == 0.0 and world.flash_time < 0.0, "The flash fades away")
	world.lightning = false; world.ambience = 3; world.apply_room_settings()
	check(world.room_environment.fog_enabled and is_equal_approx(world.room_environment.fog_depth_end, world.fade_end), "The room fades to black through depth fog, not a second blended draw")

	# Settings round-trip, and they belong to the room (presets save them).
	world.show_game_cover = false; world.screen_bloom = 0.8
	world.rim_light = 0.3; world.show_table_lamp = true; world.show_dust = false; world.lightning = true; world.dust_scale = 0.7
	var config: ConfigFile = app.capture_settings()
	world.screen_bloom = 0.5
	world.rim_light = 0.5; world.show_table_lamp = false; world.show_dust = true; world.lightning = false; world.dust_scale = 0.5
	world.ambience = 0; world.ambience_level = 0.5; world.crt_whine = false; world.follow_clock = false; world.show_game_cover = true
	effects.channel_change = false; effects.power_off_effect = false
	app.apply_settings(config)
	check(world.ambience == 3 and is_equal_approx(world.ambience_level, 0.3) and world.crt_whine and world.follow_clock and not world.show_game_cover, "Room sound, whine, time of day and the cover setting are saved")
	check(is_equal_approx(world.screen_bloom, 0.8), "Screen bloom is saved")
	check(is_equal_approx(world.rim_light, 0.3) and world.show_table_lamp and not world.show_dust and world.lightning and is_equal_approx(world.dust_scale, 0.7), "Rim light, table lamp, dust, dust size and lightning are saved")
	check(effects.channel_change and effects.power_off_effect, "The channel change and power-off settings are saved")
	check(app.rooms.room_only().get_value("room", "ambience") == 3, "Room presets include the room sound")
	# A long game title with the battery beside it must not widen the menu.
	app.menu.heading.text = "Donkey Kong Country (Europe) (En,Fr,De) (Rev 1) - an even longer title"
	app.menu.status_line.label.text = "76% · 14:04"
	var header: Control = app.menu.heading.get_parent()
	check(header.get_combined_minimum_size().x <= app.menu.size.x, "A long title shortens instead of widening the menu")
	app.menu.open_settings(); app.menu.category = 3
	var titles: Array = app.menu.catalog.pages(3).map(func(page): return page.title)
	check("TV moments" in titles and app.menu.catalog.pages(2)[0].rows.any(func(row): return row.id == "room.ambience"), "Room has TV moments; the room sound sits with the other volumes")
	app.free()
	await settle()
	print("TV ATMOSPHERE CHECKS COMPLETE: ", failures, " failures")
	quit(1 if failures else 0)
