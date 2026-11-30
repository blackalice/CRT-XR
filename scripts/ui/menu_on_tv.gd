extends Node
## Shows the menu on the TV using the current picture settings. Accessibility
## can select a separate reading picture without changing the programme settings.
## The TV eases closer; adjustment preview keeps the floating menu.
const LEAN_SECONDS := 0.35
## The menu's tube: lighter than any picture preset, so small text stays clear.
const TUBE := {"scanlines": 0.18, "mask": 0.08, "glow": 0.08, "glass": 0.06, "curvature": 0.25}
const BEAM := {"beam_softness": 7.0, "vignette": 0.02}
## The tube's half-height for a TV scale of 1, in metres; the lean brings it to
## about 80% of the view's height, leaving the cabinet's edge in sight.
const TUBE_HALF_HEIGHT := 0.42
const FILL := 0.8
## Frames after the menu reaches the tube before the room's light samples it:
## the menu has drawn its first page by then.
const LIGHT_DELAY := 4
var host: Node
var active := false
var clean_feed := false
## 0 at the TV's own place, 1 leaned in for the menu.
var lean := 0.0
var saved := {}
var light_countdown := -1

func wanted() -> bool:
	# TV selection is previewed behind a stationary floating setup page, rather
	# than resizing the interface between the two cabinets' menu canvases.
	var setup_view: bool = host.menu.mode == "welcome" or (host.menu.mode == "help" and host.menu.help_origin.get("mode", "") == "welcome")
	if setup_view and host.menu.welcome.step == "view": return false
	# Flat screen mode has no TV to lean in: the menu floats over the picture, on
	# the 16:9 canvas (sync_canvas).
	return host.menu_on_tv and not host.flat_screen and host.settings_panel.visible and not host.menu.preview and is_instance_valid(host.world)

## Called by main at the start of its frame, before it decides what floats:
## run on its own, this caught up a frame late and the floating menu flashed
## up full size for one frame as the menu opened.
func update(delta: float) -> void:
	var want := wanted()
	var canvas_changed := sync_canvas(want)
	if want and not active: enter()
	elif active and not want: leave()
	elif active and host.world.picture.source_texture != menu_texture(): adopt()
	elif active and canvas_changed: show_menu()
	if active:
		if clean_feed != host.menu_clean_feed: apply_picture()
		apply_tube()
	# At startup the menu can open before the TV's warm-up, which waits for the
	# menu to close: on the TV the menu then sat on a dark tube. Switch the TV on
	# once nothing else is showing: checked every frame, because with glasses
	# the setup screen hands over after the menu is already up.
	if active and not host.power_on.started and not is_instance_valid(host.get("sbs_prompt")): host.power_on.begin()
	if active and light_countdown >= 0:
		light_countdown -= 1
		if light_countdown < 0: light_from_menu()
	var target := 1.0 if active else 0.0
	lean = target if host.menu_reduced_motion else move_toward(lean, target, delta / LEAN_SECONDS)

func menu_texture() -> Texture2D:
	return host.menu_view.get_texture()

## The menu's canvas: 16:9 on the wide TV, 4:3 on the standard TV and while
## floating in the room. In flat view it takes the display's own shape
## (flat_canvas). The placement preview keeps its compact floating strip.
## The standard TV's tube is curved to its edges, so its canvas is a little
## larger than the floating one: the same 888x664 page sits further in from the
## glass, as the wide TV's page does.
const STANDARD_TV_CANVAS := Vector2i(1024, 768)
func sync_canvas(on_tv: bool) -> bool:
	var dimensions:=Vector2i(960,720)
	if on_tv: dimensions = Vector2i(1280,720) if host.world.widescreen else STANDARD_TV_CANVAS
	if host.flat_screen and not host.menu.preview: dimensions = flat_canvas()
	if host.menu_view.size==dimensions: return false
	host.menu_view.size=dimensions
	host.menu.fit_panel()
	if is_instance_valid(host.menu_depth_view):
		for material in host.menu_depth_view.materials: material.set_shader_parameter("tex_size",Vector2(dimensions))
	return true

## Flat view's canvas fills the eye panel with no bars. Displays wider than 16:9
## keep 720 lines and grow sideways; narrower ones (the Deck's 16:10) keep 1280
## columns and grow downwards, so 1280x800 is drawn pixel for pixel and the page
## shows more rows. Shapes are held between 4:3 and 32:9.
func flat_canvas() -> Vector2i:
	var shown: Vector2 = host.panels[0].size if not host.panels.is_empty() else Vector2.ZERO
	var shape := 16.0 / 9.0 if shown.y < 1.0 else clampf(shown.x / shown.y, 4.0 / 3.0, 32.0 / 9.0)
	if shape >= 16.0 / 9.0: return Vector2i(roundi(720.0 * shape / 2.0) * 2, 720)
	return Vector2i(1280, roundi(1280.0 / shape / 2.0) * 2)

## Where the TV sits: at `base`, or eased in and centred while the menu is on it.
func lean_position(base: Vector3) -> Vector3:
	if lean <= 0.0: return base
	var vertical := tan(deg_to_rad(float(host.vertical_fov)) * 0.5)
	var aspect:=float(host.views[0].size.x)/maxf(float(host.views[0].size.y),1.0)
	var half_width: float=.88 if host.world.widescreen else .66
	var near := clampf(maxf(TUBE_HALF_HEIGHT,half_width/aspect) * float(host.tv_scale) / (vertical * FILL), 0.8, -base.z)
	return base.lerp(Vector3(0.0, 1.25, -near), lean * lean * (3.0 - 2.0 * lean))

func enter() -> void:
	active = true
	host.cover_signal(true)
	saved = {"light": host.world.screen_light.source}
	light_countdown = LIGHT_DELAY
	remember_programme()
	apply_picture()
	show_menu()
	apply_tube()
	host.menu.fit_panel() # full-bleed on the tube, a framed card when floating

func apply_picture() -> void:
	clean_feed = host.menu_clean_feed
	var picture: Node = host.world.picture
	picture.menu_fitting = true
	if clean_feed:
		var drawn := BEAM.duplicate()
		drawn.merge({"width": 1.0, "height": 1.0, "shift_x": 0.0, "shift_y": 0.0})
		picture.override = {"mode": 0, "keep_aspect": true, "values": drawn}
	else: picture.override = {}

func apply_tube() -> void:
	if clean_feed:
		tube(TUBE.scanlines, TUBE.mask, TUBE.glow, TUBE.glass, minf(float(host.screen_curvature), TUBE.curvature))
	else: tube(host.scanlines, host.phosphor_mask, host.phosphor_glow, host.glass_reflections, host.screen_curvature)

## A game or video started while the menu was up: return to that instead.
func adopt() -> void:
	remember_programme()
	show_menu()

func remember_programme() -> void:
	var picture: Node = host.world.picture
	saved.texture = picture.source_texture
	saved.driven = picture.frame_driven
	saved.rate = picture.source_rate
	saved.aspect = picture.source_aspect
	saved.raster = picture.raster_size
	saved.rotation = picture.rotation
	# The picture's own values may be the menu's by now; a video knows its own.
	if host.video.loaded:
		saved.rate = host.video.field_rate()
		saved.aspect = host.video.display_aspect()

func show_menu() -> void:
	var picture: Node = host.world.picture
	# Auto composite keeps the programme's PAL/NTSC standard while the menu is shown.
	picture.source_rate = saved.rate
	picture.source_aspect = float(host.menu_view.size.x)/float(host.menu_view.size.y)
	picture.set_source(menu_texture())

func leave() -> void:
	active = false
	host.cover_signal(false)
	host.menu.fit_panel()
	var picture: Node = host.world.picture
	picture.menu_fitting = false
	picture.override = {}
	# Choosing a game loads it (the loading card or its picture takes the tube)
	# and closes the menu in the same frame, before update() can adopt it. Put
	# the old programme back only if nothing has replaced the menu since:
	# restoring it then froze the last game's final frame over the new one.
	if picture.source_texture == menu_texture():
		picture.source_rate = saved.rate
		picture.source_aspect = saved.aspect
		picture.set_source(saved.texture, saved.driven, saved.raster, int(saved.get("rotation", 0)))
		host.world.screen_light.set_image(saved.light)
	else:
		# A programme already replaced the menu: it keeps its own shape, not the menu's
		# (a game's too: a vertical arcade game is 3:4, a PS2 game often 16:9).
		if host.video.loaded:
			picture.source_rate = host.video.field_rate()
			picture.source_aspect = host.video.display_aspect()
		elif host.emulator.loaded:
			picture.source_rate = host.emulator.fps
			picture.source_aspect = host.emulator.shown_aspect()
			picture.rotation = host.emulator.rotation
		picture.refresh()
	tube(host.scanlines, host.phosphor_mask, host.phosphor_glow, host.glass_reflections, host.screen_curvature)

## The room is lit by what the tube shows, so it takes its light from the menu.
## One small snapshot is enough: the menu's colours hardly change between pages,
## and reading the menu back every frame would cost the Deck too much.
func light_from_menu() -> void:
	if DisplayServer.get_name() == "headless": return # no picture to read back
	var image := menu_texture().get_image()
	if image == null: return
	image.resize(48, 36, Image.INTERPOLATE_BILINEAR)
	host.world.screen_light.set_image(image)

## Frames from a game or video light the room only while they are on the tube.
func lights_room() -> bool:
	return not active

func tube(scanlines: float, mask: float, glow: float, glass: float, curvature: float) -> void:
	var world: Node = host.world
	for entry in [["scanlines",scanlines],["mask_strength",mask],["glow_strength",glow]]:
		if not is_equal_approx(float(world.screen_material.get_shader_parameter(entry[0])),float(entry[1])):
			world.screen_material.set_shader_parameter(entry[0],entry[1])
	if not is_equal_approx(float(world.glass_material.get_shader_parameter("reflection_strength")),glass):
		world.glass_material.set_shader_parameter("reflection_strength",glass)
	# set_curvature rebuilds the screen mesh, so only do it when it changes.
	if not is_equal_approx(float(world.curvature),clampf(curvature,0.0,1.0)*0.12): world.set_curvature(curvature)
