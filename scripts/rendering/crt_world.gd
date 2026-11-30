extends Node3D
const Showcase = preload("res://scripts/presets/showcase.gd")

var television := Node3D.new()
var support_floor_y := -1.25
var screen_material := ShaderMaterial.new()
var glass_material := ShaderMaterial.new()
var curvature := 0.066
var imported_screen: Dictionary = {}
var widescreen := false
## Which cabinet the picture is in: "standard" and "wide" TVs, or the "candy"
## arcade cabinet (CandyCabinet). widescreen stays true only for the wide TV.
const CABINETS := ["standard", "wide", "candy"]
var cabinet := "standard"
const CandyCabinet = preload("res://scripts/rendering/candy_cabinet.gd")
var wide_finish := 0
## The arcade cabinet's finish (CandyCabinet.FINISHES: 0 Cream, 1 Black).
var candy_finish := 0
var cabinet_nodes: Array[Node] = []
var spill_strength: float = Showcase.ROOM.spill_strength
var screen_light := preload("res://scripts/rendering/screen_light.gd").new()
## The soft bloom around the tube; it fades out as the room's own lights come up.
var screen_bloom: float = Showcase.ROOM.screen_bloom
const ImportedCRT = preload("res://scripts/rendering/imported_crt.gd")
const BedroomSet = preload("res://scripts/rendering/bedroom_set.gd")
var ambient: float = Showcase.ROOM.ambient
var key_energy: float = Showcase.ROOM.key_energy
var fill_energy: float = Showcase.ROOM.fill_energy
var warmth: float = Showcase.ROOM.warmth
var lamp_height: float = Showcase.ROOM.lamp_height
var lamp_side: float = Showcase.ROOM.lamp_side
var fade_begin: float = Showcase.ROOM.fade_begin
var fade_end: float = Showcase.ROOM.fade_end
var floor_brightness: float = Showcase.ROOM.floor_brightness
var shadows: bool = Showcase.ROOM.shadows
var shadow_strength: float = Showcase.ROOM.shadow_strength
var cabinet_ao_strength: float = Showcase.ROOM.cabinet_ao_strength
var cabinet_grain_strength: float = Showcase.ROOM.cabinet_grain_strength
const FLOOR_STYLES := ["90s confetti", "Wool carpet", "Floorboards", "Arcade carpet"]
const ARCADE_CARPET := 3
var floor_style: int = Showcase.ROOM.floor_style
## The arcade's own lights, which replace the bedroom's lamp, fill, rim light,
## window and time of day at the arcade cabinet: [name, overhead light, flat
## fill, reflections, how dark the room reads (bloom, blacklight, dust)].
## The overhead light shapes the cabinets (tops lit, undersides dark): the
## Compatibility renderer takes no ambient light from a sky, only reflections.
const ARCADE_LIGHTS := [["Dark", 0.0, 0.008, 0.02, 1.0], ["Dim", 0.12, 0.02, 0.06, 0.85], ["Lit", 0.6, 0.06, 0.18, 0.35]]
var arcade_ceiling: DirectionalLight3D
var arcade_lights: int = Showcase.ROOM.arcade_lights
var show_clock_radio: bool = Showcase.ROOM.show_clock_radio
var clock_24_hour: bool = Showcase.ROOM.clock_24_hour
var show_vcr: bool = Showcase.ROOM.show_vcr
var show_game_boxes: bool = Showcase.ROOM.show_game_boxes
## The playing game's own cover on the top box, when your scrapes have one.
var show_game_cover: bool = Showcase.ROOM.show_game_cover
var game_cover: Texture2D
## The lighting follows the real time of day, around the values above.
var follow_clock: bool = Showcase.ROOM.follow_clock
## Checks and previews: a fixed hour (0..24) instead of the system clock; -1 uses the clock.
var hour_override := -1.0
## Room sound (RoomAmbience.CHOICES), its level, and the tube's whine.
var ambience: int = Showcase.ROOM.ambience
var ambience_level: float = Showcase.ROOM.ambience_level
var crt_whine: bool = Showcase.ROOM.crt_whine
## A cool light behind the TV that picks out its edges, 0 to 1. Off with the lights off.
var rim_light: float = Showcase.ROOM.rim_light
## A lamp on the table that carries the room's warm light instead of the unseen spot.
var show_table_lamp: bool = Showcase.ROOM.show_table_lamp
## Dust drifting in the screen's light, in a dark room.
var show_dust: bool = Showcase.ROOM.show_dust
## How big the specks are, 1 = about 2 cm across at the set's scale.
var dust_scale: float = Showcase.ROOM.dust_scale
## At the arcade cabinet: the arcade carpet and neighbouring cabinets glowing in
## the dark either side, in place of the bedroom floor.
var arcade_room: bool = Showcase.ROOM.arcade_room
## Whether the arcade cabinet's buttons and stick follow the controller (off:
## they stay at rest).
var panel_moves: bool = Showcase.ROOM.panel_moves
var neighbours: Array[Node3D] = []
## Distant lightning now and then, with a rain room sound.
var lightning: bool = Showcase.ROOM.lightning
## The playing game's console, which sizes its box (RoomExtras.BOX_SIZES).
var game_system := ""
const RoomExtras = preload("res://scripts/rendering/room_extras.gd")
var own_box: Node3D
var table_lamp: MeshInstance3D
var rim: OmniLight3D
var dust: MeshInstance3D
## The game box pile's own place, and where your game's box stands in front of it.
var stack_home := Vector3.ZERO
var own_box_spot := Vector3.ZERO
## Lightning: seconds until the next flash, seconds into the current one (-1 when none).
var flash_wait := 40.0
var flash_time := -1.0
var base_ambient_colour := Color.BLACK
var base_ambient_energy := 0.0
## At the arcade cabinet the room's ambient light and reflections come from a
## photographed room (CC0 HDRI, assets/hdri), so the cabinet is shaded by which
## way each surface faces (tops catch the ceiling, undersides stay dark) instead
## of one flat colour, and its plastics reflect a real room. Background stays
## black (glasses see through it); its brightness follows the room's lights.
const ARCADE_HDRI := "res://assets/hdri/billiard_hall_1k.hdr"
const ARCADE_SCREEN_LIGHT_DEPTH := 0.35
const ARCADE_SCREEN_GLOW := 0.7
var room_sound := preload("res://scripts/audio/room_ambience.gd").new()
var clock_radio: MeshInstance3D
var video_recorder: MeshInstance3D
var game_boxes: MeshInstance3D
var clock_elapsed := 1.0
var shown_minute := -1
## Seconds into the playing video, shown on the VCR as its tape counter; -1
## while no video plays, when the VCR shows the time like the clock radio.
var vcr_counter := -1
## The transport icon beside the counter (see VideoSession.transport()).
var vcr_transport := 0
var shown_transport := 0
var shown_counter := -2
var room_environment: Environment
var key_light: SpotLight3D
var fill_light: OmniLight3D
var floor_node: MeshInstance3D
var floor_material := ShaderMaterial.new()
var picture := preload("res://scripts/rendering/picture_pipeline.gd").new()
var last_tv_transform := Transform3D()

func build(signal_texture: Texture2D) -> void:
	# Older callers set widescreen directly before building.
	if widescreen and cabinet == "standard": cabinet = "wide"
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	room_environment = environment.environment
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color.BLACK
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("b1c3db")
	environment.environment.ambient_light_energy = ambient
	# The room fades to black with distance through depth fog, worked out inside
	# each surface's own draw (no second blended pass). Black stays black, so
	# glasses keep seeing through it. The picture, its halo, the floor (its own
	# fade) and contact shading opt out with fog_disabled.
	room_environment.fog_enabled = true
	room_environment.fog_mode = Environment.FOG_MODE_DEPTH
	room_environment.fog_light_color = Color.BLACK
	room_environment.fog_light_energy = 1.0
	room_environment.fog_density = 1.0
	room_environment.fog_depth_curve = 1.0
	room_environment.fog_sky_affect = 0.0
	add_child(environment)
	floor_node = MeshInstance3D.new()
	floor_node.name = "RoomFloor"
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(10, 8)
	floor_node.mesh = floor_mesh
	floor_node.position = Vector3(0, -0.01, -3)
	# The floor sits under everything; it has nothing to shadow.
	floor_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	floor_material.shader = load("res://shaders/room_floor.gdshader")
	floor_material.set_shader_parameter("carpet_colour",load("res://assets/carpet/colour.jpg"))
	floor_material.set_shader_parameter("carpet_normal",load("res://assets/carpet/normal.jpg"))
	floor_material.set_shader_parameter("carpet_roughness",load("res://assets/carpet/roughness.jpg"))
	floor_node.material_override = floor_material
	add_child(floor_node)
	add_child(television)
	add_child(room_sound)
	television.name = "StationaryTelevision"
	_build_geometry()
	_build_lighting()

	screen_material.shader = load("res://shaders/crt.gdshader")
	add_child(picture)
	picture.configure(screen_material, signal_texture,
		ImportedCRT.safe_picture_rect(imported_screen) if not imported_screen.is_empty() else Rect2(0.03, 0.03, 0.94, 0.94),
		float(imported_screen.width)/float(imported_screen.height) if not imported_screen.is_empty() else 4.0/3.0)
	_build_surfaces()
	apply_room_settings()

func _build_geometry() -> void:
	var existing := television.get_children()
	if cabinet == CandyCabinet.ID:
		imported_screen = CandyCabinet.load_cabinet(television, candy_finish)
		if not imported_screen.is_empty():
			var cab := _candy_mesh()
			if cab != null: CandyCabinet.set_reflection(cab, arcade_reflection)
			_build_arcade_floor()
			_finish_geometry(existing)
			return
		push_warning("The arcade cabinet isn't installed (build/candy-cab); showing the standard TV.")
		cabinet = "standard"
	imported_screen = ImportedCRT.load_cabinet(television, widescreen, wide_finish)
	if imported_screen.is_empty():
		_build_procedural_cabinet()
	var support := BedroomSet.build_stand(television,
		float(imported_screen.bottom) if not imported_screen.is_empty() else -0.635,
		imported_screen.cabinet_bounds if not imported_screen.is_empty()
		else AABB(Vector3(-0.85, -0.635, -0.78), Vector3(1.70, 1.27, 0.8325)), widescreen)
	# Console prop is parked for launch; keep its source/preparation tools for later.
	support_floor_y=float(support.get_meta("floor_y",-1.25))
	if not widescreen: preload("res://scripts/rendering/room_contacts.gd").apply(self,support)
	_build_props(support)
	_build_table_occluder(support)
	_finish_geometry(existing)

## The arcade cabinet stands on the floor by itself: no table or table props.
## A cabinet either side of it, a little apart, glows in attract mode.
func _build_arcade_floor() -> void:
	support_floor_y = float(imported_screen.bottom)
	neighbours.clear()
	var holder := television.get_node_or_null("ImportedCabinet") as Node3D
	if holder == null: return
	for side in [[-0.80, 0.21], [0.80, 0.67]]:
		neighbours.append(RoomExtras.neighbour(holder, side[0], side[1]))
	# A rebuilt cabinet shows what's playing again.
	_show_marquee.call_deferred()
	_show_now_playing.call_deferred()

## Lights and receivers shared by every cabinet, once its own parts are built.
func _finish_geometry(existing: Array) -> void:
	_build_extras()
	television.add_child(screen_light)
	# Only the cabinet, furniture and floor receive these lights. Picture/glass
	# are built afterwards and keep their self-lit appearance.
	# Not what sits under the tabletop: the screen light has no shadows, so it
	# would shine through the table onto the lower shelf and the VCR.
	for part in television.find_children("*", "MeshInstance3D", true, false):
		if not part.has_meta("contact_patch") and part.name not in ["LowerShelf", "VideoRecorder", "TableLamp"]: part.layers |= screen_light.RECEIVER_LAYER
	floor_node.layers |= screen_light.RECEIVER_LAYER
	screen_light.set_strength(spill_strength)
	# At the cabinet the screen is the main light: near its face, so its glow
	# falls off across the bezel and control panel instead of lighting all evenly.
	screen_light.set_light_depth(ARCADE_SCREEN_LIGHT_DEPTH if cabinet == CandyCabinet.ID else screen_light.LIGHT_DEPTH)
	screen_light.dust = dust
	for child in television.get_children():
		if child not in existing and child != screen_light and child != rim: cabinet_nodes.append(child)

func _build_surfaces() -> void:
	var existing := television.get_children()
	var screen := MeshInstance3D.new()
	screen.name = "PhosphorSurface"
	screen.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.mesh = curved_screen()
	screen.material_override = screen_material
	# The arcade cabinet's screen leans back; the TVs' face the viewer.
	screen.transform = Transform3D(screen_basis(), ImportedCRT.SCREEN_ANCHOR)
	television.add_child(screen)
	# Separate faceplate, 6 mm in front of the phosphor surface.
	var glass := MeshInstance3D.new()
	glass.name = "GlassFaceplate"
	glass.mesh = screen.mesh
	glass_material.shader = load("res://shaders/crt_glass.gdshader")
	glass.material_override = glass_material
	glass.transform = Transform3D(screen.basis, screen.position + screen.basis * Vector3(0, 0, 0.006))
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	television.add_child(glass)
	_build_halo()
	for child in television.get_children():
		if child not in existing: cabinet_nodes.append(child)


func set_wide_finish(value: int) -> void:
	wide_finish = clampi(value, 0, 1)
	var cabinet := television.get_node_or_null("ImportedCabinet")
	if widescreen and cabinet != null: ImportedCRT.WideFinish.apply(cabinet, wide_finish)

func set_candy_finish(value: int) -> void:
	candy_finish = clampi(value, 0, CandyCabinet.FINISHES.size() - 1)
	var cab := _candy_mesh()
	if cab != null: CandyCabinet.apply_finish(cab, candy_finish)

## The tilt of the screen: the arcade cabinet's leans back, the TVs' don't.
func screen_basis() -> Basis:
	return Basis(Vector3.RIGHT, -float(imported_screen.get("tilt", 0.0)))

func set_widescreen(value: bool) -> void:
	set_cabinet("wide" if value else "standard")

## Switches between the standard TV, the wide TV and the arcade cabinet.
func set_cabinet(value: String) -> void:
	if value not in CABINETS: value = "standard"
	if value == CandyCabinet.ID and not CandyCabinet.available(): value = "standard"
	if cabinet == value: return
	cabinet = value
	widescreen = value == "wide"
	_rebuild_cabinet()

## Rebuilds the arcade cabinet, picking up edited art (CandyCabinet.art_folder()).
func reload_cabinet() -> void:
	_rebuild_cabinet()

## What's playing, for the arcade cabinet's topper card and lit badge.
var now_playing := ["", ""]
var game_marquee: Texture2D
var topper_rendering := false
## A title arrived while one was rendering: render again when it ends.
var topper_pending := false

## The topper card says what's playing (its title, then maker and year).
func set_now_playing(title: String, detail := "") -> void:
	now_playing = [title, detail]
	_show_now_playing()

## The game's marquee art on the lit badge; null puts CRT XR's badge back.
func set_game_marquee(texture: Texture2D) -> void:
	game_marquee = texture
	_show_marquee()

func _candy_mesh() -> MeshInstance3D:
	if cabinet != CandyCabinet.ID: return null
	var holder := television.get_node_or_null("ImportedCabinet")
	return holder.get_child(0) as MeshInstance3D if holder != null and holder.get_child_count() > 0 else null

func _show_marquee() -> void:
	var cab := _candy_mesh()
	if cab == null or CandyCabinet.own_art("marquee_badge.png"): return
	var material := CandyCabinet.art_material(cab, "ACMarqueeBadge")
	if material == null: return
	var texture: Texture2D = CandyCabinet.marquee_texture(game_marquee) if game_marquee != null else CandyCabinet.art_texture("marquee_badge.png")
	material.albedo_texture = texture
	if material.emission_enabled: material.emission_texture = texture

## Draws the title over the topper card once, into a mipmapped texture (no
## viewport left running). The player's own topper print is left as it is.
func _show_now_playing() -> void:
	var cab := _candy_mesh()
	if cab == null or CandyCabinet.own_art("topper.png"): return
	# A title asked for mid-render is drawn once that render ends, never dropped.
	if topper_rendering:
		topper_pending = true
		return
	var material := CandyCabinet.art_material(cab, "ACTopperHeaderCard")
	if material == null: return
	var base := CandyCabinet.art_texture("topper.png")
	if str(now_playing[0]).is_empty():
		material.albedo_texture = base
		return
	topper_rendering = true
	topper_pending = false
	var drawn: Array = now_playing.duplicate()
	var view := SubViewport.new()
	view.size = Vector2i(1024, 512)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	var back := TextureRect.new(); back.texture = base; back.size = Vector2(view.size); view.add_child(back)
	var band := ColorRect.new(); band.color = Color(0.95, 0.925, 0.87); band.position = Vector2(16, 16); band.size = Vector2(992, 300); view.add_child(band)
	var font := load("res://assets/fonts/DotGothic16.ttf") as Font
	# Only the card's upper half shows above the cabinet's hood: a small heading,
	# the title (up to two lines), then maker and year.
	# Each box is taller than its lines: a box shorter than one line draws nothing.
	for line in [["NOW PLAYING", 38, Color(0.85, 0.24, 0.28), 14.0, 62.0], [drawn[0], 52, Color(0.09, 0.1, 0.13), 74.0, 176.0], [drawn[1], 40, Color(0.16, 0.17, 0.21), 250.0, 62.0]]:
		var label := Label.new()
		label.text = str(line[0])
		label.add_theme_font_override("font", font)
		label.add_theme_font_size_override("font_size", line[1])
		label.add_theme_color_override("font_color", line[2])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		view.add_child(label)
		label.position = Vector2(40, line[3]); label.size = Vector2(944, line[4])
	# Let the labels lay out (wrapping) before the one render.
	await get_tree().process_frame
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	view.queue_free()
	topper_rendering = false
	# The title changed while this one drew: draw the latest instead.
	if topper_pending or now_playing != drawn:
		topper_pending = false
		_show_now_playing.call_deferred()
		return
	if not is_instance_valid(cab) or _candy_mesh() != cab or image == null or image.is_empty(): return
	image.generate_mipmaps()
	material.albedo_texture = ImageTexture.create_from_image(image)

## The arcade cabinet's control panel follows the player's controller: the
## buttons they press go down and player 1's stick leans (main calls this every
## frame with the pad's Libretro button bits and left stick; uniforms are only
## written when something changes).
var panel_shown := {}

func update_panel(mask: int, analog: PackedInt32Array) -> void:
	if cabinet != CandyCabinet.ID: return
	if not panel_moves: mask = 0; analog = PackedInt32Array([0, 0, 0, 0])
	var holder := television.get_node_or_null("ImportedCabinet")
	if holder == null or holder.get_child_count() == 0: return
	var cab := holder.get_child(0)
	if not cab.has_meta("panel"): return
	var state := CandyCabinet.panel_state(cab.get_meta("controls"), mask, analog)
	if state == panel_shown: return
	panel_shown = state
	var material := cab.get_meta("panel") as ShaderMaterial
	material.set_shader_parameter("pressed", state.pressed)
	material.set_shader_parameter("stick_turn_1", state.stick)

## How many times the cabinet has been rebuilt (checks: a programme change
## should rebuild it at most once, never flick through another).
var cabinet_builds := 0

func _rebuild_cabinet() -> void:
	if picture.screen == null: return
	cabinet_builds += 1
	panel_shown = {}
	# Keep the live pipeline, playback, materials and TV transform intact.
	television.remove_child(screen_light)
	television.remove_child(key_light)
	television.remove_child(fill_light)
	television.remove_child(rim)
	screen_light.halo = null
	screen_light.dust = null
	for child in cabinet_nodes:
		if is_instance_valid(child): child.free()
	cabinet_nodes.clear()
	clock_radio = null; game_boxes = null; video_recorder = null
	own_box = null; table_lamp = null; dust = null
	neighbours.clear()
	_build_geometry()
	television.add_child(key_light)
	television.add_child(fill_light)
	television.add_child(rim)
	picture.safe_rect = ImportedCRT.safe_picture_rect(imported_screen) if not imported_screen.is_empty() else Rect2(.03,.03,.94,.94)
	picture.tube_aspect = float(imported_screen.width)/float(imported_screen.height) if not imported_screen.is_empty() else 4.0/3.0
	_build_surfaces()
	picture.refresh()
	apply_room_settings()
	last_tv_transform = Transform3D() # refresh floor placement

func _build_halo() -> void:
	var size := Vector2(float(imported_screen.width), float(imported_screen.height)) if not imported_screen.is_empty() else Vector2(1.32, 0.99)
	var cabinet: AABB = imported_screen.cabinet_bounds if not imported_screen.is_empty() else AABB(Vector3(-0.85, -0.635, -0.78), Vector3(1.70, 1.27, 0.8325))
	# The arcade cabinet's bloom stays within the screen's own surround.
	if imported_screen.has("halo_bounds"): cabinet = imported_screen.halo_bounds
	var anchor := Vector2(ImportedCRT.SCREEN_ANCHOR.x, ImportedCRT.SCREEN_ANCHOR.y)
	var casing_centre := Vector2(cabinet.get_center().x, cabinet.get_center().y) - anchor
	var casing_half := Vector2(cabinet.size.x, cabinet.size.y) * 0.5
	# The quad covers the casing's face, centred on the picture.
	var quad_half := casing_centre.abs() + casing_half
	var halo := MeshInstance3D.new()
	halo.name = "ScreenHalo"
	var quad := QuadMesh.new()
	quad.size = quad_half * 2.0
	halo.mesh = quad
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/screen_halo.gdshader")
	material.set_shader_parameter("screen_half", size * 0.5)
	material.set_shader_parameter("quad_half", quad_half)
	material.set_shader_parameter("casing_centre", casing_centre)
	material.set_shader_parameter("casing_half", casing_half)
	# After the glass, so the bloom adds over everything around the tube.
	material.render_priority = 2
	halo.material_override = material
	# Just in front of the casing's face, so its own bezel lip never hides it.
	var front := float(imported_screen.cabinet_bounds.end.z) if not imported_screen.is_empty() else 0.015
	halo.position = Vector3(ImportedCRT.SCREEN_ANCHOR.x, ImportedCRT.SCREEN_ANCHOR.y, maxf(front, ImportedCRT.SCREEN_ANCHOR.z + 0.008) + 0.004)
	if imported_screen.has("halo_bounds"):
		# Just in front of the tilted screen's bulge, leaning with it.
		halo.transform = Transform3D(screen_basis(), ImportedCRT.SCREEN_ANCHOR + screen_basis() * Vector3(0, 0, float(imported_screen.depth) + 0.012))
	halo.visible = false
	television.add_child(halo)
	screen_light.halo = halo

func _build_props(support: Node3D) -> void:
	# Free tabletop either side of the TV: clock radio left, where the music's
	# default "Radio position" puts its sound; game boxes right. A full-size VCR
	# sits on a lower shelf under the TV, resting on the table's rails.
	var Props := preload("res://scripts/rendering/room_props.gd")
	var cabinet: AABB = imported_screen.cabinet_bounds if not imported_screen.is_empty() else AABB(Vector3(-0.85, -0.635, -0.78), Vector3(1.70, 1.27, 0.8325))
	var top := float(imported_screen.bottom) if not imported_screen.is_empty() else -0.635
	var table := AABB(cabinet.position - Vector3(0.4, 0, 0.1), cabinet.size + Vector3(0.8, 0, 0.2))
	if support.has_node("TopShelf"):
		var shelf := support.get_node("TopShelf") as MeshInstance3D
		table = television.global_transform.affine_inverse() * (shelf.global_transform * shelf.get_aabb())
	var front := table.end.z
	clock_radio = Props.clock_radio(television, top, (table.position.x + cabinet.position.x) * 0.5, front - 0.32)
	game_boxes = Props.game_boxes(television, top, (cabinet.end.x + table.end.x) * 0.5, front - 0.47)
	var shelf_top := support_floor_y + 0.155 # the procedural fallback stand's own bottom shelf
	if support.has_node("TopShelf") and support.has_meta("source"):
		# The imported table's lower front/back rails, measured in its proportions:
		# rail tops at 33.7% of the height, legs' inner faces at 85.5% of the
		# half-width, rails 7.3% in from the front and 7.5% from the back.
		var board := AABB(Vector3(table.get_center().x - table.size.x * 0.4275, table.position.y + table.size.y * 0.3368, table.position.z + table.size.z * 0.075),
			Vector3(table.size.x * 0.855, 0.05, table.size.z * 0.852))
		var shelf_material := (support.get_node("TopShelf") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
		Props.shelf(television, board, Props.average_colour(shelf_material.albedo_texture if shelf_material != null else null))
		shelf_top = board.end.y
	video_recorder = Props.vcr(television, shelf_top, cabinet.get_center().x, front - 0.1 - Props.VCR_SIZE.z * Props.SET_SCALE * 0.5)
	# Your game's box stands in front of the pile, facing you; the pile moves
	# back for it to lean on (see place_own_box).
	stack_home = game_boxes.position
	# The pile moves (place_own_box), so a rebake must not fix its shadow in place.
	game_boxes.set_meta("bake_contact", false)
	own_box_spot = Vector3(stack_home.x, top, front - 0.12)
	own_box = RoomExtras.own_box(television)
	# A lamp at the back of the table on the clock radio's side.
	table_lamp = RoomExtras.table_lamp(television, top, clock_radio.position.x + 0.04, table.position.z + table.size.z * 0.27)

## The dust in the screen's light and the rim light behind the TV.
func _build_extras() -> void:
	var cabinet: AABB = imported_screen.cabinet_bounds if not imported_screen.is_empty() else AABB(Vector3(-0.85, -0.635, -0.78), Vector3(1.70, 1.27, 0.8325))
	var half := Vector2(float(imported_screen.width), float(imported_screen.height)) * 0.5 if not imported_screen.is_empty() else Vector2(0.66, 0.495)
	var centre: Vector3 = ImportedCRT.SCREEN_ANCHOR
	var dust_box := AABB(Vector3(centre.x - half.x * 1.1, centre.y - half.y - 0.1, centre.z + 0.06), Vector3(half.x * 2.2, half.y * 2.0 + 0.25, 1.3))
	dust = RoomExtras.dust(television, dust_box)
	var dust_material := dust.material_override as ShaderMaterial
	dust_material.set_shader_parameter("screen_centre", centre)
	dust_material.set_shader_parameter("screen_half", half)
	if rim == null: rim = RoomExtras.rim_light(television)
	# Above and to the right, a little behind the front: from a seated view the
	# TV's top and back can't be seen, so a light straight behind lit nothing
	# visible. Here it catches the bezel's right and top edges.
	rim.position = Vector3(cabinet.end.x + 0.5, cabinet.end.y + 0.5, cabinet.end.z - 0.6)

## Your game's box: sized for its console and cover, standing in front of the
## pile, which moves back for it to lean on. Hidden without a cover.
func place_own_box() -> void:
	if own_box == null or game_boxes == null: return
	var Props := RoomExtras.Props
	var case := own_box.get_child(0) as MeshInstance3D
	var material := case.material_override as ShaderMaterial
	var shown := show_game_boxes and show_game_cover and game_cover != null and game_boxes.visible
	own_box.visible = shown
	game_boxes.position = stack_home + (Vector3(0, 0, -0.34) if shown else Vector3.ZERO)
	if not shown: return
	var image_size := game_cover.get_size()
	var fitted: Array = RoomExtras.box_size(game_system, image_size.x / maxf(1.0, image_size.y))
	var size: Vector3 = fitted[0]
	case.mesh = RoomExtras.box_mesh(size, fitted[1])
	var scaled := size * RoomExtras.SET_SCALE
	# A box lower than the pile has nothing to lean on: it stands upright.
	var pile_height := Props.STACK_HEIGHT * Props.SET_SCALE
	var lean := deg_to_rad(RoomExtras.BOX_LEAN) if scaled.y > pile_height + 0.03 else 0.0
	# The back face meets the pile's front edge at its top (0.23 up) as it leans.
	var pile_front := game_boxes.position.z + Props.CLAMSHELL_SIZE.z * Props.SET_SCALE * 0.5
	var foot_z := minf(own_box_spot.z, pile_front + pile_height * tan(lean) + scaled.z * 0.5 + 0.01)
	own_box.position = Vector3(own_box_spot.x, own_box_spot.y, foot_z)
	# Turned a little towards the middle of the room.
	own_box.rotation = Vector3(0, -deg_to_rad(12.0) * signf(own_box_spot.x), 0)
	case.rotation = Vector3(-lean, 0, 0)
	for child in own_box.get_children():
		if child.has_meta("contact_patch"): child.free()
	Props.contact_patch(own_box, Vector2(scaled.x, scaled.z + 0.04), 0.0)
	material.set_shader_parameter("game_cover", game_cover)

## An unseen board the size of the tabletop that only casts shadows: the screen
## light has no other casters, so without it the light shone through the table
## onto the floor, legs and rails beneath. It is left out of the lamp's casters
## (has_shadow_casters), so the lamp's own shadow map stays off.
func _build_table_occluder(support: Node3D) -> void:
	if not support.has_node("TopShelf"): return
	var shelf := support.get_node("TopShelf") as MeshInstance3D
	var bounds: AABB = television.global_transform.affine_inverse() * (shelf.global_transform * shelf.get_aabb())
	var board := MeshInstance3D.new()
	board.name = "TableOccluder"
	var box := BoxMesh.new()
	box.size = bounds.size
	board.mesh = box
	board.position = bounds.get_center()
	board.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	board.layers = screen_light.RECEIVER_LAYER
	board.set_meta("screen_occluder", true)
	television.add_child(board)

func _update_prop_clocks(delta: float) -> void:
	if video_recorder != null and vcr_transport != shown_transport:
		shown_transport = vcr_transport
		(video_recorder.material_override as ShaderMaterial).set_shader_parameter("transport", vcr_transport)
	if video_recorder != null and vcr_counter != shown_counter:
		shown_counter = vcr_counter
		if vcr_counter >= 0: _show_tape_counter(vcr_counter)
		else: shown_minute = -1 # back to the time of day straight away
	clock_elapsed += delta
	if clock_elapsed < 1.0: return
	clock_elapsed = 0.0
	var now := Time.get_time_dict_from_system()
	var minute := int(now.hour) * 60 + int(now.minute)
	if minute == shown_minute: return
	shown_minute = minute
	if follow_clock: _apply_lighting()
	for prop in [clock_radio, video_recorder]:
		if prop == video_recorder and vcr_counter >= 0: continue
		var material := prop.material_override as ShaderMaterial
		material.set_shader_parameter("hours", int(now.hour))
		material.set_shader_parameter("minutes", int(now.minute))
		material.set_shader_parameter("pm", int(now.hour) >= 12)
		material.set_shader_parameter("twelve_hour", not clock_24_hour)

## Like a VCR's tape counter: minutes and seconds, then hours and minutes past an hour.
func _show_tape_counter(seconds: int) -> void:
	var material := video_recorder.material_override as ShaderMaterial
	var long := seconds >= 3600
	material.set_shader_parameter("hours", seconds / 3600 if long else seconds / 60)
	material.set_shader_parameter("minutes", seconds / 60 % 60 if long else seconds % 60)
	material.set_shader_parameter("twelve_hour", false)

func _process(_delta: float) -> void:
	if (show_clock_radio or show_vcr or follow_clock) and clock_radio != null: _update_prop_clocks(_delta)
	# A small floor island follows the virtual set, including its scale control.
	# Transforms are only written on change: each write dirties the render server.
	if television.transform != last_tv_transform:
		last_tv_transform = television.transform
		floor_node.scale = television.scale
		floor_node.position = television.position + Vector3(0, (support_floor_y-.01) * television.scale.y, 0)
	screen_light.grading = picture.values
	screen_light.picture_area = picture.picture_rect().get_area()
	_update_lightning(_delta)

## The rain sounds: the menu's Reduced animation also stops the rain running
## down the glass and the lightning.
func rain_falling() -> bool:
	return ambience in [2, 3] and ambience_level > 0.0

## The menu's Reduced animation (main.menu_reduced_motion), passed in by main.
var reduced_motion := false

func set_reduced_motion(value: bool) -> void:
	reduced_motion = value
	var motion := 0.0 if reduced_motion else 1.0
	glass_material.set_shader_parameter("motion", motion)
	if dust != null: (dust.material_override as ShaderMaterial).set_shader_parameter("motion", motion)

## Distant lightning every half a minute or so: a double flicker in the window's
## reflection and a cool lift of the room's ambient light, thunder following.
func _update_lightning(delta: float) -> void:
	if flash_time < 0.0:
		if not lightning or not rain_falling() or reduced_motion or cabinet == CandyCabinet.ID: return
		flash_wait -= delta
		if flash_wait > 0.0: return
		flash_time = 0.0
		flash_wait = randf_range(25.0, 70.0)
		room_sound.thunder(randf_range(1.2, 3.5))
	flash_time += delta
	var t := flash_time
	var flash := exp(-t * 16.0) + (0.7 * exp(-(t - 0.2) * 12.0) if t > 0.2 else 0.0)
	if t > 0.9 or reduced_motion:
		flash_time = -1.0
		flash = 0.0
	glass_material.set_shader_parameter("lightning", flash)
	screen_light.set_room_ambient(base_ambient_colour.lerp(Color("c9d8ff"), clampf(flash, 0.0, 1.0) * 0.7), base_ambient_energy + flash * 0.45)

func has_shadow_casters() -> bool:
	for part in television.find_children("*", "GeometryInstance3D", true, false):
		if part.has_meta("screen_occluder"): continue
		if part.visible and part.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: return true
	return false

func set_spill_strength(value: float) -> void:
	spill_strength = clampf(value, 0.0, 1.0)
	screen_light.set_strength(spill_strength)

func apply_room_settings() -> void:
	set_spill_strength(spill_strength)
	ImportedCRT.Plastic.set_detail_strengths(television, cabinet_ao_strength, cabinet_grain_strength)
	fade_end = maxf(fade_end, fade_begin + 0.5)
	key_light.position = Vector3(lamp_side, lamp_height, 2.5)
	key_light.look_at(television.global_position + Vector3(0, -0.1, -0.2))
	# Baked contact shading turns off casting on the cabinet and furniture; a shadow
	# map with no casters still costs an atlas and a pass in each eye.
	key_light.shadow_enabled = shadows and has_shadow_casters()
	key_light.shadow_opacity = shadow_strength
	var at_arcade := cabinet == CandyCabinet.ID and arcade_room
	floor_material.set_shader_parameter("style", ARCADE_CARPET if at_arcade else clampi(floor_style, 0, FLOOR_STYLES.size() - 1))
	for neighbour in neighbours:
		if is_instance_valid(neighbour): neighbour.visible = at_arcade
	if clock_radio != null:
		clock_radio.visible = show_clock_radio
		video_recorder.visible = show_vcr
		game_boxes.visible = show_game_boxes
		table_lamp.visible = show_table_lamp
		_show_game_cover()
		shown_minute = -1; clock_elapsed = 1.0 # apply a 12/24-hour change at once
	_apply_lighting()
	floor_material.set_shader_parameter("fade_begin", fade_begin)
	floor_material.set_shader_parameter("fade_end", fade_end)
	room_environment.fog_depth_begin = fade_begin
	room_environment.fog_depth_end = fade_end
	floor_material.set_shader_parameter("brightness", floor_brightness)
	room_sound.ambience = ambience
	room_sound.level = ambience_level
	room_sound.whine = crt_whine
	room_sound.apply()
	glass_material.set_shader_parameter("rain", 1.0 if rain_falling() else 0.0)
	set_reduced_motion(reduced_motion)
	for neighbour in neighbours:
		if is_instance_valid(neighbour): (neighbour.get_meta("glow") as ShaderMaterial).set_shader_parameter("motion", 0.0 if reduced_motion else 1.0)
	if dust != null: (dust.material_override as ShaderMaterial).set_shader_parameter("speck_size", RoomExtras.dust_speck(dust_scale))

## How the time of day shifts the room: [hour, ambient x, lamp x, warmth +].
## Brighter and cooler by day, warm in the evening, dim in the small hours.
const DAYLIGHT := [[0.0, 0.6, 0.75, 0.10], [6.0, 0.7, 0.85, 0.0], [9.0, 1.6, 1.15, -0.25], [13.0, 1.8, 1.2, -0.3],
	[17.0, 1.2, 1.05, -0.05], [20.0, 1.0, 1.0, 0.10], [22.0, 0.75, 0.85, 0.12], [24.0, 0.6, 0.75, 0.10]]

## [ambient x, lamp x, warmth +] for an hour of the day (0..24, fractional).
static func time_of_day(hour: float) -> Array:
	for i in range(DAYLIGHT.size() - 1):
		var a: Array = DAYLIGHT[i]
		var b: Array = DAYLIGHT[i + 1]
		if hour >= a[0] and hour <= b[0]:
			var t: float = (hour - a[0]) / (b[0] - a[0])
			return [lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t)]
	return [1.0, 1.0, 0.0]

## How much daylight comes through the window at an hour: 0 at night, 1 by day.
static func daylight(hour: float) -> float:
	return smoothstep(6.0, 9.0, hour) * (1.0 - smoothstep(17.0, 20.0, hour))

## Your room values, shifted by the time of day when the room follows the clock.
func _apply_lighting() -> void:
	var mood := [1.0, 1.0, 0.0]
	var hour := 12.0
	if follow_clock:
		var now := Time.get_time_dict_from_system()
		hour = float(now.hour) + float(now.minute) / 60.0 if hour_override < 0.0 else hour_override
		mood = time_of_day(hour)
	var warm := clampf(warmth + mood[2], 0.0, 1.0)
	var room_ambient: float = ambient * mood[0]
	var lamp: float = key_energy * mood[1]
	var fill: float = fill_energy * mood[1]
	base_ambient_colour = Color("b1c3db").lerp(Color("e9d6b6"), warm)
	base_ambient_energy = room_ambient
	screen_light.room = room_environment
	if cabinet == CandyCabinet.ID:
		_apply_arcade_lighting()
		return
	room_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	room_environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	room_environment.sky = null
	room_environment.background_energy_multiplier = 1.0
	screen_light.bounce_scale = 1.0
	screen_light.energy_scale = 1.0
	arcade_ceiling.visible = false
	fill_light.visible = true
	if table_lamp == null: key_light.visible = true
	screen_light.set_room_ambient(base_ambient_colour, base_ambient_energy)
	var lamp_colour := Color.WHITE.lerp(Color("ffd29b"), warm)
	key_light.light_energy = lamp
	fill_light.light_energy = fill
	key_light.light_color = lamp_colour
	fill_light.light_color = Color("c8dfff").lerp(Color("fff0d6"), warm * 0.6)
	var darkness := room_darkness(room_ambient, lamp, fill)
	screen_light.set_bloom(screen_bloom * darkness)
	# The arcade carpet fluoresces under blacklight, most in a dark room.
	floor_material.set_shader_parameter("blacklight", 0.25 + 0.75 * darkness)
	# Any room light at all (Lights off has none): the rim light, the window.
	var lit := smoothstep(0.0, 0.1, room_ambient + lamp * 0.1 + fill * 0.2)
	if rim != null: rim.light_energy = rim_light * 3.0 * lit; rim.visible = rim.light_energy > 0.001
	# The lamp on the table takes over the unseen spot's light and colour.
	var lamp_at := key_light.position
	if table_lamp != null:
		var lamp_light := table_lamp.get_node("TableLampLight") as OmniLight3D
		var on := show_table_lamp and lamp > 0.0
		key_light.visible = not show_table_lamp
		lamp_light.visible = on
		lamp_light.light_energy = lamp * 0.75
		lamp_light.light_color = lamp_colour
		var glow := clampf(lamp / 4.0, 0.1, 0.6) if on else 0.0
		var lamp_material := table_lamp.material_override as ShaderMaterial
		lamp_material.set_shader_parameter("glow", glow)
		lamp_material.set_shader_parameter("glow_colour", Color(1.0, 0.86, 0.66).lerp(Color(1.0, 0.72, 0.42), warm))
		if show_table_lamp: lamp_at = table_lamp.position + lamp_light.position
	screen_light.set_dust((0.9 * darkness) if show_dust else 0.0)
	# What the glass reflects follows the room: no window with the lights off, a
	# dim one at night, a bright one by day; the lamp's glint in its own place.
	var day := daylight(hour) if follow_clock else 0.0
	var window := 0.0
	if lit > 0.0: window = lerpf(0.1, 1.0, day) if follow_clock else 0.2 + 0.8 * (1.0 - darkness)
	glass_material.set_shader_parameter("window_light", window)
	glass_material.set_shader_parameter("ceiling_light", 1.0 - darkness)
	glass_material.set_shader_parameter("room_light", 0.25 + 0.75 * (1.0 - darkness))
	var glint := clampf(lamp / 3.0, 0.0, 1.5) * (0.0 if show_table_lamp and lamp <= 0.0 else 1.0)
	glass_material.set_shader_parameter("lamp_glint", Vector3(lamp_colour.r, lamp_colour.g, lamp_colour.b) * glint)
	var glass_at := ImportedCRT.SCREEN_ANCHOR
	glass_material.set_shader_parameter("lamp_direction", (television.global_transform.basis * (lamp_at - glass_at)).normalized())
	# Sun through the blinds on the floor, by day.
	var progress := clampf((hour - 7.0) / 12.0, 0.0, 1.0)
	floor_material.set_shader_parameter("daylight", day * 0.9 * lit)
	floor_material.set_shader_parameter("sun_progress", progress)
	floor_material.set_shader_parameter("daylight_colour", Color(1.0, 0.72, 0.48).lerp(Color(1.0, 0.95, 0.86), sin(PI * progress)))

## The arcade: no lamp, window or time of day. Its cabinet's own screen is the
## main light (the screen light's lamps); the room's light comes from the HDRI
## at the chosen Arcade lights level, measured against the HDRI's own average so
## a level means the same light as the TV room's ambient; reflections follow it.
## The picture adds no flat tint here. Black stays black.
func _apply_arcade_lighting() -> void:
	var setting: Array = ARCADE_LIGHTS[clampi(arcade_lights, 0, ARCADE_LIGHTS.size() - 1)]
	var darkness: float = setting[4]
	if arcade_hdri_average < 0.0: arcade_hdri_average = average_radiance(load(ARCADE_HDRI) as Texture2D)
	# No sky: the Compatibility renderer would draw it as the background too.
	# The cabinet samples the HDRI itself, levelled by its average brightness.
	room_environment.sky = null
	room_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	room_environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	room_environment.background_energy_multiplier = 1.0
	arcade_reflection = float(setting[3]) / maxf(arcade_hdri_average, 0.001)
	var cab := _candy_mesh()
	if cab != null: CandyCabinet.set_reflection(cab, arcade_reflection)
	screen_light.bounce_scale = 0.0
	screen_light.energy_scale = ARCADE_SCREEN_GLOW
	base_ambient_energy = setting[2]
	screen_light.set_room_ambient(Color("c8d0dc"), base_ambient_energy)
	arcade_ceiling.light_energy = setting[1]
	arcade_ceiling.visible = float(setting[1]) > 0.0
	key_light.visible = false
	fill_light.visible = false
	if rim != null: rim.visible = false
	screen_light.set_bloom(screen_bloom * darkness)
	floor_material.set_shader_parameter("blacklight", 0.25 + 0.75 * darkness)
	screen_light.set_dust((0.9 * darkness) if show_dust else 0.0)
	floor_material.set_shader_parameter("daylight", 0.0)
	glass_material.set_shader_parameter("window_light", 0.0)
	glass_material.set_shader_parameter("ceiling_light", 1.0 - darkness)
	glass_material.set_shader_parameter("room_light", 0.25 + 0.75 * (1.0 - darkness))
	glass_material.set_shader_parameter("lamp_glint", Vector3.ZERO)

## The HDRI's average radiance (a coarse grid of samples), to level it.
var arcade_hdri_average := -1.0
var arcade_reflection := 0.0
static func average_radiance(texture: Texture2D) -> float:
	var image := texture.get_image() if texture != null else null
	if image == null or image.is_empty(): return 1.0
	if image.is_compressed(): image.decompress()
	var total := 0.0; var count := 0
	for y in range(0, image.get_height(), maxi(1, image.get_height() / 32)):
		# Rows nearer the poles cover less of the sphere.
		var weight := sin(PI * (float(y) + 0.5) / image.get_height())
		for x in range(0, image.get_width(), maxi(1, image.get_width() / 64)):
			var c := image.get_pixel(x, y)
			total += (c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722) * weight; count += 1
	return total / maxf(count * 2.0 / PI, 1.0)

## 1 in a room lit by the TV alone, falling to 0 once the room's own lights are
## up (about Dim XR); the eye only sees a bloom around a bright tube in the dark.
static func room_darkness(ambient_energy: float, lamp: float, fill: float) -> float:
	return 1.0 - smoothstep(0.0, 0.8, ambient_energy + lamp * 0.1 + fill * 0.2)

## The playing game's cover on its own box, standing on the table; `system`
## (the console) sizes the box. No cover puts the pile back as it was.
func set_game_cover(texture: Texture2D, system := "") -> void:
	game_cover = texture
	game_system = system
	_show_game_cover()

func _show_game_cover() -> void:
	if own_box == null: return
	var material := (own_box.get_child(0) as MeshInstance3D).material_override as ShaderMaterial
	if game_cover != null and (not material.has_meta("tint_for") or material.get_meta("tint_for") != game_cover):
		# The box tint is the cover's average colour, for its spine and edges.
		var average := game_cover.get_image().duplicate() as Image
		if average.is_compressed(): average.decompress()
		average.clear_mipmaps()
		# Halving step by step averages every pixel; one jump to 1x1 samples the centre.
		while average.get_width() > 1 or average.get_height() > 1:
			average.resize(maxi(1, average.get_width() / 2), maxi(1, average.get_height() / 2), Image.INTERPOLATE_BILINEAR)
		material.set_shader_parameter("game_cover_tint", average.get_pixel(0, 0))
		material.set_meta("tint_for", game_cover)
	place_own_box()

func _build_lighting() -> void:
	# Local lights move with the TV distance control and leave the far room dark.
	var key := SpotLight3D.new()
	key_light = key
	key.name = "WarmKeyLight"
	key.position = Vector3(-1.8, 2.6, 2.5)
	key.light_color = Color("ffe1b8")
	key.light_energy = 3.0
	key.spot_range = 7.0
	key.spot_angle = 34.0
	key.spot_angle_attenuation = 0.8
	key.shadow_enabled = true
	# A modest normal offset suppresses self-shadowing on the curved base.
	key.shadow_normal_bias = 1.5
	television.add_child(key)
	key.look_at(television.global_position + Vector3(0, -0.1, -0.2))
	var fill := OmniLight3D.new()
	fill_light = fill
	fill.name = "CoolFillLight"
	fill.position = Vector3(1.8, 1.2, 1.0)
	fill.light_color = Color("b9d5ff")
	fill.light_energy = 0.7
	fill.omni_range = 4.5
	television.add_child(fill)
	# The arcade's overhead lighting (only at the arcade cabinet): a soft light
	# from above and in front, no shadows, cool like fluorescent tubes.
	arcade_ceiling = DirectionalLight3D.new()
	arcade_ceiling.name = "ArcadeCeilingLight"
	arcade_ceiling.rotation_degrees = Vector3(-62.0, 12.0, 0.0)
	arcade_ceiling.light_color = Color("e4ecff")
	arcade_ceiling.shadow_enabled = false
	arcade_ceiling.light_specular = 0.4
	arcade_ceiling.visible = false
	add_child(arcade_ceiling)

func box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.82
	node.material_override = material
	node.position = at
	parent.add_child(node)
	return node

func set_curvature(value: float) -> void:
	curvature = clampf(value, 0.0, 1.0) * 0.12
	var mesh := curved_screen()
	television.get_node("PhosphorSurface").mesh = mesh
	television.get_node("GlassFaceplate").mesh = mesh

func curved_screen() -> ArrayMesh:
	if not imported_screen.is_empty():
		return ImportedCRT.screen_mesh(imported_screen, curvature)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 32
	for y in range(steps):
		for x in range(steps):
			for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
				var uv: Vector2 = (Vector2(x, y) + corner) / float(steps)
				var p: Vector2 = uv * 2.0 - Vector2.ONE
				surface.set_uv(uv)
				# Analytic normals avoid faceted reflections across mesh triangles.
				surface.set_normal(Vector3(2.0 * curvature * p.x * (1.0 - p.y * p.y) / 0.66,
					-2.0 * curvature * p.y * (1.0 - p.x * p.x) / 0.495, 1.0).normalized())
				surface.add_vertex(Vector3(p.x * 0.66, -p.y * 0.495, curvature * (1.0 - p.x * p.x) * (1.0 - p.y * p.y)))
	return surface.commit()

func _build_procedural_cabinet() -> void:
	box(television, Vector3(1.62, 1.20, 0.76), Vector3(0, 0, -0.40), Color("333944"))
	box(television, Vector3(1.70, 1.26, 0.15), Vector3(0, 0, -0.06), Color("525762"))
	box(television, Vector3(1.42, 1.08, 0.04), Vector3(0, 0.035, 0.031), Color("10141b"))
	for i in range(12):
		box(television, Vector3(0.085, 0.016, 0.014), Vector3(0.755, 0.40 - i * 0.043, 0.026), Color("1b222c"))
	for i in range(3):
		box(television, Vector3(0.06, 0.04, 0.025), Vector3(0.755, -0.25 - i * 0.065, 0.04), Color("89909a"))
	box(television, Vector3(0.016, 0.012, 0.01), Vector3(0.755, -0.49, 0.045), Color("7de8b9"))
	var badge := Label3D.new()
	badge.text = "RETRO  /  STEREO"
	badge.font_size = 32
	badge.pixel_size = 0.00065
	badge.position = Vector3(0, -0.55, 0.035)
	television.add_child(badge)
