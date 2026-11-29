extends RefCounted
## The candy arcade cabinet: a Japanese-style sit-down cabinet prepared by
## scripts/prepare-candy-cab.gd from a CC BY 4.0 model (docs/ARCADE-PLAN.md).
##
## It is built at the same oversized scale as the bedroom TV (its screen as wide
## as the standard TV's), so the view, distance and fitting controls work
## unchanged: sitting about 1.9 m away is sitting at the real cabinet. Its
## screen leans back like the real one; CRTWorld tilts the picture to match.
##
## The marquee, side stripes, control panel, topper, instruction strip and
## caution seal come from artwork/candy-cab/*.png. A PNG of the same name in the
## player's cabinet-art folder (art_folder()) replaces it, so the cabinet can be
## repainted without touching the app; see artwork/candy-cab/README.md.
const ImportedCRT = preload("res://scripts/rendering/imported_crt.gd")
## Surface name (from the prepared mesh) -> art file.
const ART := {"ACMarqueeBadge": "marquee_badge.png", "ACMarqueeUpper": "marquee_upper.png",
	"ACSideArtLeft": "side_left.png", "ACSideArtRight": "side_right.png", "ACCPO2L12BArt": "control_panel.png",
	"ACTopperHeaderCard": "topper.png", "ACInstrSpaceArt": "instruction.png", "ACCoinCautionSeal": "caution.png"}
## The screen is as wide as the standard TV's.
const SCREEN_WIDTH := 1.32
const ID := "candy"

static func folder() -> String:
	return ProjectSettings.globalize_path("res://build/candy-cab") if OS.has_feature("editor") \
		else OS.get_executable_path().get_base_dir().path_join("assets/candy-cab")

## Where the player's own art goes: same file names as artwork/candy-cab.
static func art_folder() -> String:
	return ProjectSettings.globalize_path("user://cabinet-art/candy")

static func available() -> bool:
	return FileAccess.file_exists(folder().path_join("cabinet.scn")) and FileAccess.file_exists(folder().path_join("manifest.json"))

## Builds the cabinet under `parent` with its screen centred on SCREEN_ANCHOR.
## Returns the same shape of dictionary as ImportedCRT.load_cabinet, plus the
## screen's tilt, or {} when the prepared cabinet isn't installed.
static func load_cabinet(parent: Node3D) -> Dictionary:
	if not available(): return {}
	var manifest = JSON.parse_string(FileAccess.get_file_as_string(folder().path_join("manifest.json")))
	var packed := load(folder().path_join("cabinet.scn")) as PackedScene
	if not manifest is Dictionary or packed == null or not manifest.has("screen"): return {}
	var screen: Dictionary = manifest.screen
	var cabinet := packed.instantiate() as MeshInstance3D
	apply_art(cabinet)
	add_gloss(cabinet)
	panel_material(cabinet, manifest.get("controls", {}))
	var holder := Node3D.new()
	holder.name = "ImportedCabinet"
	holder.set_meta("cabinet", ID)
	parent.add_child(holder)
	holder.add_child(cabinet)
	var scale := SCREEN_WIDTH / float(screen.width)
	holder.scale = Vector3.ONE * scale
	# Anchor the picture at the tube's edges (not its average point), so it sits
	# inside the bezel like the real screen instead of floating in front of it.
	var facing := Vector3(screen.facing[0], screen.facing[1], screen.facing[2])
	var rim := Vector3(screen.centre[0], screen.centre[1], screen.centre[2]) + facing * float(screen.get("rim", 0.0))
	holder.position = ImportedCRT.SCREEN_ANCHOR - rim * scale
	var width := SCREEN_WIDTH
	var height := float(screen.height) * scale
	var depth := maxf(float(screen.get("bulge", 0.0)) * scale, 0.005)
	var bounds: AABB = holder.transform * cabinet.get_aabb()
	# The surround the bloom may spread over: the screen's own mask, not the whole cabinet.
	var halo_half := Vector2(width, height) * 0.5 + Vector2(0.14, 0.12)
	return {"arrays": screen_arrays(width, height, depth), "width": width, "height": height, "widescreen": false, "bulge_scale": true,
		"depth": depth, "bottom": bounds.position.y, "cabinet_bounds": bounds, "cabinet": ID,
		"tilt": deg_to_rad(float(screen.get("tilt_degrees", 0.0))),
		"halo_bounds": AABB(Vector3(-halo_half.x, ImportedCRT.SCREEN_ANCHOR.y - halo_half.y, 0.0), Vector3(halo_half.x * 2.0, halo_half.y * 2.0, 0.01))}

## A gently bulging 4:3 screen in the anchor's frame, as ImportedCRT.screen_mesh
## expects: `depth` is the real tube's bulge, which the Curvature control scales
## (bulge_scale) rather than replacing with the TV's much deeper curve.
static func screen_arrays(width: float, height: float, depth: float) -> Array:
	var vertices := PackedVector3Array()
	var steps := 24
	for y in range(steps):
		for x in range(steps):
			for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
				var p: Vector2 = (Vector2(x, y) + corner) / float(steps) * 2.0 - Vector2.ONE
				vertices.append(Vector3(p.x * width * 0.5, -p.y * height * 0.5, depth * (1.0 - p.x * p.x) * (1.0 - p.y * p.y)))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array()
	return arrays

## The control panel's material (the plain-coloured surface), set up with the
## panel's frame so CRTWorld.update_panel() can press buttons and tilt sticks.
## Its own copy, so a rebuilt cabinet starts with nothing pressed.
static func panel_material(cabinet: MeshInstance3D, controls: Dictionary) -> void:
	var mesh := cabinet.mesh as ArrayMesh
	for i in mesh.get_surface_count():
		if mesh.surface_get_name(i) != "solid": continue
		var material := (mesh.surface_get_material(i) as ShaderMaterial).duplicate() as ShaderMaterial
		if controls.has("press"):
			material.set_shader_parameter("press", vector(controls.press))
			material.set_shader_parameter("stick_pivot_1", vector(controls.stick_pivots[0]))
			material.set_shader_parameter("stick_pivot_2", vector(controls.stick_pivots[1]))
		cabinet.set_surface_override_material(i, material)
		cabinet.set_meta("panel", material)
		cabinet.set_meta("controls", controls)

static func vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])

## The buttons pressed (bit per moving part) and each stick's turn, for a
## controller's Libretro button bits and left stick (-32768..32767, down positive).
## A stick leans up to `tilt` radians toward where it's pushed; the D-pad leans it fully.
static func panel_state(controls: Dictionary, mask: int, analog: PackedInt32Array, tilt := 0.32) -> Dictionary:
	var pressed := 0
	for pair in controls.get("buttons", []):
		if mask & (1 << int(pair[1])): pressed |= 1 << (int(pair[0]) - 1)
	var push := Vector2(analog[0], analog[1]) / 32767.0 if analog.size() >= 2 else Vector2.ZERO
	var digital := Vector2(float(mask & (1 << 7) != 0) - float(mask & (1 << 6) != 0), float(mask & (1 << 5) != 0) - float(mask & (1 << 4) != 0))
	if digital != Vector2.ZERO: push = digital.normalized()
	var turn := Vector4(1, 0, 0, 0)
	if push.length() > 0.05 and controls.has("press"):
		var lean := vector(controls.right) * push.x + vector(controls.forward) * -push.y
		var axis := vector(controls.press).cross(lean).normalized()
		turn = Vector4(axis.x, axis.y, axis.z, minf(push.length(), 1.0) * tilt)
	return {"pressed": pressed, "stick": turn}

## Puts the art on its surfaces: the player's own PNG when there is one,
## otherwise CRT XR's (artwork/candy-cab).
static func apply_art(cabinet: MeshInstance3D) -> void:
	var mesh := cabinet.mesh as ArrayMesh
	for i in mesh.get_surface_count():
		var name: String = mesh.surface_get_name(i)
		if not ART.has(name): continue
		var texture := art_texture(ART[name])
		if texture == null: continue
		var material := (mesh.surface_get_material(i) as StandardMaterial3D).duplicate() as StandardMaterial3D
		material.albedo_texture = texture
		if material.emission_enabled: material.emission_texture = texture
		cabinet.set_surface_override_material(i, material)

## The large plastic and printed surfaces a real cabinet has glossy: each gets a
## pass over it reflecting the room (shaders/cab_gloss.gdshader). A print with
## clear parts masks the pass by its art, so the body beneath shows its own.
const GLOSSY := ["ACWhiteResin", "ACSideArtLeft", "ACSideArtRight", "ACMarqueeUpper", "ACCQN1206ACPanel", "ACTopperHeaderCard"]
const GLOSS_SHADER := preload("res://shaders/cab_gloss.gdshader")

static func add_gloss(cabinet: MeshInstance3D) -> void:
	var mesh := cabinet.mesh as ArrayMesh
	for i in mesh.get_surface_count():
		if mesh.surface_get_name(i) not in GLOSSY: continue
		var material := cabinet.get_surface_override_material(i) as StandardMaterial3D
		if material == null:
			material = (mesh.surface_get_material(i) as StandardMaterial3D).duplicate() as StandardMaterial3D
			cabinet.set_surface_override_material(i, material)
		var gloss := ShaderMaterial.new()
		gloss.shader = GLOSS_SHADER
		gloss.set_shader_parameter("roughness", material.roughness)
		if material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and material.albedo_texture != null:
			gloss.set_shader_parameter("mask", material.albedo_texture)
		material.next_pass = gloss

## Copies CRT XR's art and its UV guides into the player's cabinet-art folder
## to paint over, keeping any file already there. Returns how many were copied.
static func copy_art_for_editing() -> int:
	var copied := 0
	DirAccess.make_dir_recursive_absolute(art_folder().path_join("guides"))
	for file in ART.values():
		for pair in [["res://artwork/candy-cab/" + file, art_folder().path_join(file)],
				["res://artwork/candy-cab/guides/" + file, art_folder().path_join("guides").path_join(file)]]:
			if FileAccess.file_exists(pair[1]): continue
			var texture := load(pair[0]) as Texture2D
			if texture == null: continue
			var image := texture.get_image()
			if image.is_compressed(): image.decompress()
			image.clear_mipmaps()
			if image.save_png(pair[1]) == OK: copied += 1
	return copied

## How many of the art files the player has replaced.
static func own_art_count() -> int:
	var count := 0
	for file in ART.values():
		if FileAccess.file_exists(art_folder().path_join(file)): count += 1
	return count

## The cabinet's material for an art surface, or null.
static func art_material(cabinet: MeshInstance3D, surface_name: String) -> StandardMaterial3D:
	var mesh := cabinet.mesh as ArrayMesh
	for i in mesh.get_surface_count():
		if mesh.surface_get_name(i) == surface_name: return cabinet.get_surface_override_material(i) as StandardMaterial3D
	return null

## Whether the player has their own print for a file (then the app leaves it alone).
static func own_art(file: String) -> bool:
	return FileAccess.file_exists(art_folder().path_join(file))

## The game's marquee art on the lit badge: fitted onto a black panel the
## badge's shape (2:1), so a long marquee or a logo isn't stretched.
static func marquee_texture(marquee: Texture2D) -> Texture2D:
	var art := marquee.get_image()
	if art.is_compressed(): art.decompress()
	art.clear_mipmaps()
	art.convert(Image.FORMAT_RGBA8)
	var panel := Image.create(1024, 512, false, Image.FORMAT_RGBA8)
	panel.fill(Color(0.02, 0.02, 0.03, 1.0))
	var fit := minf(960.0 / art.get_width(), 440.0 / art.get_height())
	art.resize(maxi(1, int(art.get_width() * fit)), maxi(1, int(art.get_height() * fit)), Image.INTERPOLATE_LANCZOS)
	panel.blend_rect(art, Rect2i(Vector2i.ZERO, art.get_size()), (panel.get_size() - art.get_size()) / 2)
	panel.generate_mipmaps()
	return ImageTexture.create_from_image(panel)

static func art_texture(file: String) -> Texture2D:
	var own := art_folder().path_join(file)
	if FileAccess.file_exists(own):
		var image := Image.load_from_file(own)
		if image != null and not image.is_empty():
			image.generate_mipmaps()
			return ImageTexture.create_from_image(image)
		push_warning("Couldn't read the cabinet art %s; using CRT XR's own." % own)
	return load("res://artwork/candy-cab/" + file) as Texture2D
