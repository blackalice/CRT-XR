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
	app.set_cabinet("candy")
	await settle()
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
	check(not (world.screen_light.lights[0].position.z < 0.5), "The screen's light sits further out, for the cabinet's wide white surround")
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
	app.apply_settings(config)
	await settle()
	check(world.cabinet == "candy", "Loading the saved settings brings the cabinet back")
	# Loading a game over another that uses the same cabinet never flicks to
	# the default TV and back (the old game's stop keeps the cabinet).
	var probe := FileAccess.get_file_as_bytes("res://build/crt-xr-probe.sfc")
	if probe.is_empty():
		print("CHECK SKIPPED: no build/crt-xr-probe.sfc for the game-load checks")
	else:
		var games := ProjectSettings.globalize_path("user://candy-games")
		DirAccess.make_dir_recursive_absolute(games)
		for name in ["first.sfc", "second.sfc"]:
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
		app.emulator.stop()
		await settle()
		app.set_cabinet("candy")
		await settle()
	app.menu.open_settings(); app.menu.category = 3
	var rows: Array = app.menu.catalog.pages(3)[2].rows
	var ids := rows.map(func(row): return row.id)
	check("room.cabinet_art_copy" in ids and "room.cabinet_art_reload" in ids and rows.filter(func(row): return row.id == "room.clock_radio").front().get("disabled", false), "Room offers the cabinet art and greys out the table props")
	app.close_settings()
	app.free()
	await settle()
	print("CANDY CABINET CHECKS COMPLETE: ", failures, " failures")
	quit(1 if failures else 0)
