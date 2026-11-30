extends SceneTree
## The arcade cabinet: chosen like the TVs, picture on its tilted screen, no
## table props, its own seated view, art from artwork/candy-cab or the player's
## own copies, and saved with the room.
const CandyCabinet = preload("res://scripts/rendering/candy_cabinet.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func _initialize() -> void: call_deferred("run")

func settle(frames := 6) -> void:
	for i in range(frames): await process_frame

func run() -> void:
	if not CandyCabinet.available():
		print("CHECKS SKIPPED: the prepared arcade cabinet isn't built (run scripts/prepare-candy-cab.gd)")
		quit(0); return
	var app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	app.close_settings(); app.use_tracking(false)
	await settle()
	var world = app.world
	check(world.cabinet == "standard" and world.clock_radio != null, "Starts on the standard TV with its table props")
	# Nothing playing: choosing the cabinet (the quick TV tile) switches what's
	# showing; it doesn't make it every game's and video's TV.
	app.display_settings.choose_tv("candy")
	await settle()
	check(world.cabinet == "candy" and app.display_settings.data.defaults.game == "standard" and app.display_settings.data.defaults.video != "candy", "With nothing playing, picking the cabinet doesn't change every game's TV")
	# Saved preferences where it did are repaired once.
	var repair := ConfigFile.new()
	var broken: Dictionary = app.display_settings.data.duplicate(true)
	broken.defaults = {"game": "candy", "video": "candy"}; broken.erase("arcade_default_repaired")
	repair.set_value("display_profiles", "data", broken)
	var prefs_check = app.display_settings.get_script().new()
	prefs_check.host = app
	prefs_check.read(repair)
	check(prefs_check.data.defaults.game == "standard" and prefs_check.data.defaults.video == "wide", "Saved defaults of the arcade cabinet for everything are repaired")
	var holder: Node3D = world.television.get_node_or_null("ImportedCabinet")
	check(world.cabinet == "candy" and not world.widescreen and holder != null and holder.get_meta("cabinet", "") == "candy", "The arcade cabinet replaces the TV")
	check(world.television.get_node_or_null("TelevisionSupport") == null and world.clock_radio == null and world.game_boxes == null and world.table_lamp == null, "It stands without the table or table props")
	check(absf(float(world.imported_screen.width) - 1.32) < 0.001 and absf(world.picture.tube_aspect - 4.0 / 3.0) < 0.02, "Its 4:3 screen is as wide as the standard TV's")
	var tilt := float(world.imported_screen.tilt)
	var screen: MeshInstance3D = world.television.get_node("PhosphorSurface")
	var glass: MeshInstance3D = world.television.get_node("GlassFaceplate")
	check(tilt > deg_to_rad(15.0) and tilt < deg_to_rad(28.0) and screen.basis.is_equal_approx(Basis(Vector3.RIGHT, -tilt)) and glass.basis.is_equal_approx(screen.basis), "The picture and glass lean back with the cabinet's screen")
	var cabinet: MeshInstance3D = holder.get_child(0)
	check(cabinet.mesh.get_surface_count() <= 20, "The cabinet draws in %d surfaces" % cabinet.mesh.get_surface_count())
	var art_from_artwork := true
	for i in cabinet.mesh.get_surface_count():
		var name: String = (cabinet.mesh as ArrayMesh).surface_get_name(i)
		if not CandyCabinet.ART.has(name): continue
		var material := cabinet.get_surface_override_material(i) as StandardMaterial3D
		if material == null or material.albedo_texture == null or not material.albedo_texture.resource_path.contains("artwork/candy-cab"): art_from_artwork = false
	check(art_from_artwork, "Every print comes from CRT XR's own art")
	# Nothing playing: going through settings keeps the cabinet you're at.
	app.display_settings.refresh_screen()
	app.rooms.apply("dim"); app.rebuild_settings()
	await settle()
	check(world.cabinet == "candy" and not app.emulator.loaded, "With no game loaded, settings and room changes keep the arcade cabinet")
	# Lit like an arcade, not the bedroom: no lamp, fill or rim light; an overhead
	# light at the Arcade lights level, reflections of the HDRI (the background
	# stays black), no flat tint from the picture; baked occlusion in the plain
	# parts' UV; the cabinets either side are the real cabinet, simplified.
	var room: Environment = world.room_environment
	var shell_material: ShaderMaterial = null
	for i in cabinet.mesh.get_surface_count():
		if (cabinet.mesh as ArrayMesh).surface_get_name(i) == "ACWhiteResin": shell_material = cabinet.get_surface_override_material(i) as ShaderMaterial
	check(room.sky == null and room.background_mode == Environment.BG_COLOR and room.background_color == Color.BLACK and world.arcade_reflection > 0.0 and shell_material != null and float(shell_material.get_shader_parameter("room_reflection")) == world.arcade_reflection and shell_material.get_shader_parameter("room_hdri") != null, "The cabinet reflects the HDRI itself; the room has no sky, so the background stays black")
	check(not world.key_light.visible and not world.fill_light.visible and (world.rim == null or not world.rim.visible) and world.screen_light.bounce_scale == 0.0, "No bedroom lamp, fill or rim light, and no flat tint, at the arcade")
	var levels := []
	for level in range(world.ARCADE_LIGHTS.size()):
		world.arcade_lights = level
		world.apply_room_settings()
		levels.append(world.arcade_ceiling.light_energy if world.arcade_ceiling.visible else 0.0)
	world.arcade_lights = app.Showcase.ROOM.arcade_lights
	world.apply_room_settings()
	check(levels[0] == 0.0 and levels[1] > 0.0 and levels[2] > levels[1], "Arcade lights: Dark leaves the screens to light it, Dim and Lit add the overhead light (%s)" % [levels])
	var solid_uv: PackedVector2Array = (cabinet.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var shaded := 0
	for uv in solid_uv: if uv.x < 0.9: shaded += 1
	check(shaded > solid_uv.size() / 20 and shaded < solid_uv.size(), "Its creases carry baked shading (%d of %d corners)" % [shaded, solid_uv.size()])
	var beside: Node3D = world.neighbours[0] if not world.neighbours.is_empty() else null
	check(beside != null and beside.get_node_or_null("Cabinet") != null and (beside.get_node("Cabinet") as MeshInstance3D).mesh.get_faces().size() / 3 > 5000, "The cabinets either side are the real cabinet, simplified")
	check(is_equal_approx(app.distance, 1.9), "A first visit sits at the cabinet's seated distance")
	# The picture sits inside the bezel: its crown never comes forward of the tube's real bulge.
	var crown := 0.0
	for v in screen.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]: crown = maxf(crown, v.z)
	check(crown <= float(world.imported_screen.depth) + 0.0001 and crown > 0.0, "Curvature keeps the picture within the cabinet's own shallow tube")
	# Quick TV and Fit work on the cabinet and keep it.
	var prefs = app.display_settings
	prefs.choose_fit(2)
	check(world.cabinet == "candy" and not world.picture.keep_aspect, "Quick Fit changes the fit and stays on the cabinet")
	prefs.choose_fit(0)
	world.picture.aspect_override = 2; world.picture.refresh()
	check(world.picture.picture_rect().size.y < 0.8, "A 16:9 game shape letterboxes on the cabinet")
	world.picture.aspect_override = 0; world.picture.refresh()
	prefs.choose_tv("wide")
	await settle()
	check(world.cabinet == "wide" and world.picture.keep_aspect, "Quick TV moves to the wide TV keeping the fit")
	prefs.choose_tv("candy")
	await settle()
	check(world.cabinet == "candy", "and back to the arcade cabinet")
	var tv_rows: Array = app.menu.catalog.pages(app.menu.EVERYDAY)[0].rows.filter(func(row): return row.id == "quick.tv")
	check(not tv_rows.is_empty() and "Arcade" in tv_rows[0].choices and tv_rows[0].getter.call() == 2, "The quick TV tile offers the arcade cabinet and shows it in use")
	check(is_equal_approx(world.screen_light.lights[0].position.z, world.ARCADE_SCREEN_LIGHT_DEPTH) and world.screen_light.energy_scale < 1.0, "The screen is the cabinet's main light: near its face, so its glow falls off across the surround, and softer on the cream plastic")
	# Editing the art: copy it out, repaint one print, reload.
	var copied: int = CandyCabinet.copy_art_for_editing()
	var folder := CandyCabinet.art_folder()
	check(copied == CandyCabinet.ART.size() * 2 and FileAccess.file_exists(folder.path_join("guides/topper.png")), "Copying the art puts every print and its guide in the cabinet-art folder")
	var red := Image.create(1024, 512, false, Image.FORMAT_RGBA8); red.fill(Color(1, 0, 0))
	red.save_png(folder.path_join("topper.png"))
	world.reload_cabinet()
	await settle()
	cabinet = world.television.get_node("ImportedCabinet").get_child(0)
	var topper: Texture2D
	for i in cabinet.mesh.get_surface_count():
		if (cabinet.mesh as ArrayMesh).surface_get_name(i) == "ACTopperHeaderCard": topper = (cabinet.get_surface_override_material(i) as StandardMaterial3D).albedo_texture
	check(topper != null and topper.get_image().get_pixel(10, 10).r > 0.9 and topper.get_image().get_pixel(10, 10).g < 0.1, "Reloading picks up the player's own print")
	check(CandyCabinet.own_art_count() == CandyCabinet.ART.size(), "The copied files count as the player's own")
	for file in CandyCabinet.ART.values(): DirAccess.remove_absolute(folder.path_join(file))
	# Saved with the room; not part of room presets.
	var config: ConfigFile = app.capture_settings()
	check(config.get_value("room", "cabinet") == "candy" and not app.rooms.room_only().has_section_key("room", "cabinet"), "The cabinet is saved, but room presets leave it alone")
	app.set_cabinet("standard")
	await settle()
	check(world.cabinet == "standard" and world.clock_radio != null and world.television.get_node_or_null("TelevisionSupport") != null, "Back on the standard TV the table and props return")
	check(world.television.get_node("PhosphorSurface").basis.is_equal_approx(Basis()), "The TV's screen faces the viewer again")
	check(world.room_environment.sky == null and world.screen_light.bounce_scale == 1.0 and not world.arcade_ceiling.visible and world.fill_light.visible, "The TVs' room keeps its own lights")
	app.apply_settings(config)
	await settle()
	check(world.cabinet == "candy", "Loading the saved settings brings the cabinet back")
	# Arcade surroundings: the arcade carpet and two neighbouring cabinets.
	app.set_cabinet("candy")
	await settle()
	check(int(world.floor_material.get_shader_parameter("style")) == world.ARCADE_CARPET and world.neighbours.size() == 2 and world.neighbours.all(func(n): return n.visible), "At the cabinet: the arcade carpet and a cabinet either side")
	world.arcade_room = false; world.apply_room_settings()
	check(int(world.floor_material.get_shader_parameter("style")) == world.floor_style and world.neighbours.all(func(n): return not n.visible), "Arcade surroundings off: the bedroom floor, no neighbours")
	world.arcade_room = true; world.apply_room_settings()
	# What's playing: the marquee art on the badge, the title on the topper.
	var cab: MeshInstance3D = world.television.get_node("ImportedCabinet").get_child(0)
	var marquee_art := Image.create(600, 150, false, Image.FORMAT_RGBA8); marquee_art.fill(Color(1, 0.5, 0))
	world.set_game_marquee(ImageTexture.create_from_image(marquee_art))
	var badge: Texture2D = CandyCabinet.art_material(cab, "ACMarqueeBadge").albedo_texture
	check(badge is ImageTexture and badge.get_size() == Vector2(1024, 512) and badge.get_image().get_pixel(512, 256).r > 0.9, "The game's marquee goes on the lit badge, fitted to it")
	world.set_game_marquee(null)
	check(CandyCabinet.art_material(cab, "ACMarqueeBadge").albedo_texture.resource_path.contains("artwork/candy-cab"), "No marquee: CRT XR's badge comes back")
	world.set_now_playing("Test Fighter", "Capcom · 1999")
	await settle(6)
	if DisplayServer.get_name() != "headless":
		check(CandyCabinet.art_material(cab, "ACTopperHeaderCard").albedo_texture is ImageTexture, "The topper card says what's playing")
	else: print("CHECK SKIPPED: the topper title needs a renderer (headless run)")
	world.set_now_playing("")
	check(CandyCabinet.art_material(cab, "ACTopperHeaderCard").albedo_texture.resource_path.contains("artwork/candy-cab"), "Nothing playing: the topper's own print")
	# The panel follows the pad.
	world.update_panel((1 << 1) | (1 << 3), PackedInt32Array([32767, 0, 0, 0]))
	var panel: ShaderMaterial = cab.get_meta("panel")
	check(int(panel.get_shader_parameter("pressed")) != 0 and Vector4(panel.get_shader_parameter("stick_turn_1")).w > 0.2, "Pressing buttons and pushing the stick move the cabinet's controls")
	world.update_panel(0, PackedInt32Array([0, 0, 0, 0]))
	check(int(panel.get_shader_parameter("pressed")) == 0 and is_zero_approx(Vector4(panel.get_shader_parameter("stick_turn_1")).w), "Let go: the controls return to rest")
	world.panel_moves = false
	world.update_panel((1 << 1) | (1 << 3), PackedInt32Array([32767, 0, 0, 0]))
	check(int(panel.get_shader_parameter("pressed")) == 0 and is_zero_approx(Vector4(panel.get_shader_parameter("stick_turn_1")).w), "Controls switched off: they stay at rest while the pad is used")
	world.panel_moves = true
	# Loading a game over another that uses the same cabinet never flicks to
	# the default TV and back (the old game's stop keeps the cabinet).
	var probe := FileAccess.get_file_as_bytes("res://build/crt-xr-probe.sfc")
	if probe.is_empty():
		print("CHECK SKIPPED: no build/crt-xr-probe.sfc for the game-load checks")
	else:
		var games := ProjectSettings.globalize_path("user://candy-games")
		DirAccess.make_dir_recursive_absolute(games)
		for name in ["first.sfc", "second.sfc"]:
			# Two different games (one byte apart), so each has its own identity.
			if name == "second.sfc": probe[probe.size() - 1] ^= 0x5a
			var f := FileAccess.open(games.path_join(name), FileAccess.WRITE); f.store_buffer(probe); f.close()
		# The default TV is the standard one; only this console uses the cabinet.
		app.display_settings.choose_tv("standard")
		await settle()
		app.display_settings.set_platform_screen("snes", 3)
		app.load_game(games.path_join("first.sfc"))
		await settle()
		check(world.cabinet == "candy", "A console set to the arcade cabinet starts its games there")
		var builds: int = world.cabinet_builds
		var seen: Array = []
		var watch := func(): seen.append(world.cabinet)
		app.emulator.game_changed.connect(func(_active): watch.call())
		app.load_game(games.path_join("second.sfc"))
		await settle()
		check(world.cabinet == "candy" and world.cabinet_builds == builds and not "standard" in seen, "Loading another game on the cabinet doesn't flick to the TV and back (rebuilds %d, cabinets seen %s)" % [world.cabinet_builds - builds, seen])
		# The menu's own launch, watched every frame: the screen goes straight to
		# the game's and never shows another in between.
		var shown: Array = []
		var watching := [true]
		var poll := func():
			while watching[0]:
				if shown.is_empty() or shown.back() != world.cabinet: shown.append(world.cabinet)
				await process_frame
		poll.call()
		var built := [0]
		var launch := func(file: String) -> void:
			shown.clear()
			if not app.settings_panel.visible: app.toggle_settings()
			await settle(2)
			shown.clear(); shown.append(world.cabinet)
			built[0] = world.cabinet_builds
			app.menu.games.launch_game(games.path_join(file), false)
			for i in range(90):
				await process_frame
				if app.emulator.loaded and app.emulator.rom_path.ends_with(file) and not app.settings_panel.visible and i > 30: break
			await settle(20)
		await launch.call("first.sfc")
		check(shown == ["candy"], "From the menu, a game on the same cabinet keeps it throughout: %s, %d builds" % [shown, world.cabinet_builds - built[0]])
		# This game on the standard TV; the other stays on its console's cabinet.
		app.display_settings.choose_tv("standard")
		await settle()
		await launch.call("second.sfc")
		check(shown == ["standard", "candy"] and world.cabinet_builds - built[0] == 1, "From the menu, a game on another screen changes once: %s, %d builds" % [shown, world.cabinet_builds - built[0]])
		await launch.call("first.sfc")
		check(shown == ["candy", "standard"] and world.cabinet_builds - built[0] == 1, "And back once: %s, %d builds" % [shown, world.cabinet_builds - built[0]])
		app.emulator.stop()
		await settle()
		await launch.call("second.sfc")
		check(shown == ["standard", "candy"] and world.cabinet_builds - built[0] == 1, "From nothing playing, straight to the game's screen: %s, %d builds" % [shown, world.cabinet_builds - built[0]])
		# The same with the menu shown on the TV (the Deck's usual way) and
		# with Continue from the resume point.
		app.menu_on_tv = true
		await launch.call("first.sfc")
		check(shown == ["candy", "standard"] and world.cabinet_builds - built[0] == 1, "Menu on the TV: one change: %s, %d builds" % [shown, world.cabinet_builds - built[0]])
		app.emulator.save_auto()
		await launch.call("second.sfc")
		check(shown == ["standard", "candy"] and world.cabinet_builds - built[0] == 1, "Menu on the TV, back: one change: %s, %d builds" % [shown, world.cabinet_builds - built[0]])
		# Mid-launch the chosen screen holds: a stray switch elsewhere is refused,
		# the starting game's own choice isn't.
		app.launch_screen = world.cabinet
		var held: String = world.cabinet
		app._switch_cabinet("wide")
		var refused: bool = world.cabinet == held
		app.choosing_game_screen = true
		app._switch_cabinet("wide")
		app.choosing_game_screen = false
		check(refused and world.cabinet == "wide", "During a launch only the starting game changes the screen")
		app.launch_screen = ""
		app._switch_cabinet(held)
		check(app.launch_screen.is_empty(), "The hold ends with the launch")
		watching[0] = false
		app.emulator.stop()
		await settle()
		app.set_cabinet("candy")
		await settle()
	app.menu.open_settings(); app.menu.category = 3
	var rows: Array = app.menu.catalog.pages(3)[2].rows
	var ids := rows.map(func(row): return row.id)
	var all_rows := []
	for room_page in app.menu.catalog.pages(3): all_rows.append_array(room_page.rows)
	var all_ids := all_rows.map(func(row): return row.id)
	# The right options at the right time: at the cabinet, its own; the
	# bedroom's lamp, table props, TV finishes and casing shading aren't shown.
	check("room.arcade_lights" in all_ids and not all_ids.any(func(id): return id in ["room.key_energy","room.ambient","room.follow_clock","room.lamp_side","room.lightning"]), "At the cabinet: Arcade lights, and none of the bedroom's lighting")
	check("room.cabinet_art_copy" in ids and "room.cabinet_art_reload" in ids and "room.candy_finish" in ids and not ids.any(func(id): return id in ["room.clock_radio","room.vcr","room.table_lamp","room.wide_finish","room.cabinet_ao_strength","room.floor_style"]), "Furniture shows the cabinet's art and finish, not the table props, TV finishes or the floor the arcade carpet covers")
	var bedroom_rooms := all_rows.filter(func(row): return str(row.id).begins_with("room.look."))
	check(not bedroom_rooms.is_empty() and bedroom_rooms.all(func(row): return row.get("disabled", false)), "The built-in bedroom rooms point to Arcade lights")
	var quick_ids: Array = app.menu.catalog.pages(app.menu.EVERYDAY)[0].rows.map(func(row): return row.id)
	check("quick.arcade_lights" in quick_ids and not "quick.room" in quick_ids, "The quick Room tile is Arcade lights at the cabinet")
	# The black finish: the resin shell and the coin doors (the body's paint).
	var shell: MeshInstance3D = world.television.get_node("ImportedCabinet").get_child(0)
	world.set_candy_finish(1)
	var resin: ShaderMaterial = null
	for i in shell.mesh.get_surface_count():
		if (shell.mesh as ArrayMesh).surface_get_name(i) == "ACWhiteResin": resin = shell.get_surface_override_material(i)
	var body: Color = (shell.get_meta("panel") as ShaderMaterial).get_shader_parameter("body_colour")
	check(resin != null and Color(resin.get_shader_parameter("body_colour")).v < 0.3 and body.a == 1.0 and body.v < 0.3, "A black finish paints the shell and coin doors black")
	world.set_candy_finish(0)
	check(Color(resin.get_shader_parameter("body_colour")).v > 0.8 and (shell.get_meta("panel") as ShaderMaterial).get_shader_parameter("body_colour").a == 0.0, "Cream puts the original back")
	app.close_settings()
	app.set_cabinet("standard")
	await settle()
	app.menu.open_settings(); app.menu.category = 3
	var tv_ids := []
	for room_page in app.menu.catalog.pages(3): tv_ids.append_array(room_page.rows.map(func(row): return row.id))
	check("room.key_energy" in tv_ids and "room.clock_radio" in tv_ids and not tv_ids.any(func(id): return id in ["room.arcade_lights","room.candy_finish","room.arcade_room","room.wide_finish"]), "At the standard TV: the bedroom's lighting and props, no arcade rows and no wide TV finish")
	app.close_settings()
	app.free()
	await settle()
	print("CANDY CABINET CHECKS COMPLETE: ", failures, " failures")
	quit(1 if failures else 0)
