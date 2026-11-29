extends RefCounted
## Atmosphere pieces for the room, built like room_props.gd: one mesh and one
## material each, no shadows, original procedural geometry.
## - dust drifting in the screen's light (one mesh of billboards)
## - a table lamp that can carry the room's warm light
## - your game's own box, standing up and sized for its console
## - a rim light behind the TV (an unshadowed omni light)
const Props = preload("res://scripts/rendering/room_props.gd")
const SET_SCALE := Props.SET_SCALE

## Real box sizes: [long side of the cover face, thickness, kind] in metres.
## Kind 0 is a cardboard carton, 1 a plastic case, 2 a CD jewel case. The face's
## other side follows the cover's own shape, so a US SNES box lies wide and a
## PAL one stands tall, and a jewel case comes out nearly square.
const BOX_SIZES := {
	"nes": [0.178, 0.035, 0], "snes": [0.19, 0.035, 0], "n64": [0.19, 0.04, 0],
	"gameboy": [0.127, 0.03, 0], "gba": [0.127, 0.03, 0], "ngpc": [0.12, 0.025, 0],
	"atari2600": [0.19, 0.04, 0], "atarilynx": [0.15, 0.035, 0], "vectrex": [0.2, 0.05, 0],
	"megadrive": [0.19, 0.03, 1], "mastersystem": [0.19, 0.03, 1], "gamegear": [0.17, 0.025, 1], "segacd": [0.19, 0.03, 1],
	"ps2": [0.19, 0.014, 1], "gamecube": [0.19, 0.014, 1], "wii": [0.19, 0.014, 1], "psp": [0.174, 0.016, 1],
	"psx": [0.142, 0.012, 2], "pcengine": [0.142, 0.012, 2], "dreamcast": [0.142, 0.012, 2]}
const DEFAULT_BOX := [0.17, 0.03, 0]
## How far the standing box leans back against the pile behind it.
const BOX_LEAN := 9.0

## [face width, face height, thickness] (real metres) and kind for a console and cover shape.
static func box_size(system: String, aspect: float) -> Array:
	var spec: Array = BOX_SIZES.get(system, DEFAULT_BOX)
	var long: float = spec[0]
	var shape := clampf(aspect, 0.55, 1.8)
	var size := Vector3(long, long / shape, spec[1]) if shape >= 1.0 else Vector3(long * shape, long, spec[1])
	return [size, int(spec[2])]

static func box_mesh(size: Vector3, kind: int) -> ArrayMesh:
	# Origin at the middle of the bottom edge, so it can lean about its foot.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var scaled := size * SET_SCALE
	Props.box_into(surface, scaled, Transform3D(Basis(), Vector3(0, scaled.y * 0.5, 0)), Color(float(kind) / 2.0, 0, 0), 0.004 if kind == 0 else 0.008)
	return surface.commit()

## Your game's box: stands on the table and leans back against the pile.
## Hidden until a cover is known; CRTWorld.place_own_box() sizes and places it.
static func own_box(parent: Node3D) -> Node3D:
	var holder := Node3D.new()
	holder.name = "OwnGameBox"
	parent.add_child(holder)
	var node := Props.prop(holder, "OwnGameBoxCase", preload("res://shaders/prop_own_box.gdshader"), box_mesh(Vector3(0.13, 0.18, 0.03), 0))
	node.set_meta("bake_contact", false)
	holder.visible = false
	return holder

## Dust in the light in front of the screen: COUNT camera-facing specks in one
## mesh. They drift in the vertex shader, so the CPU never touches them.
const DUST_COUNT := 72
## A speck's size at Dust size 1 (metres, set scale).
const DUST_SPECK := 0.02
static func dust(parent: Node3D, box: AABB) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var random := RandomNumberGenerator.new()
	random.seed = 1989
	for i in range(DUST_COUNT):
		var speck := Color(random.randf(), random.randf(), random.randf(), random.randf())
		for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			surface.set_color(speck)
			surface.set_uv(corner)
			surface.set_normal(Vector3.BACK)
			surface.add_vertex(box.get_center())
	var node := Props.prop(parent, "ScreenDust", preload("res://shaders/screen_dust.gdshader"), surface.commit())
	# The specks move in the shader; cull against the whole volume they drift in.
	node.custom_aabb = AABB(box.position - Vector3.ONE * 0.1, box.size + Vector3.ONE * 0.2)
	var material := node.material_override as ShaderMaterial
	material.set_shader_parameter("box_position", box.position)
	material.set_shader_parameter("box_size", box.size)
	node.set_meta("contact_patch", true)
	node.set_meta("bake_contact", false)
	node.visible = false
	return node

## A small table lamp: round foot, thin stem and a fabric shade, in real
## proportions times SET_SCALE. Vertex colour r: 0 metal, 1 shade.
static func table_lamp(parent: Node3D, table_top: float, x: float, z: float) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := SET_SCALE
	# Lathe profiles [radius, height] (real metres); each list is one strip.
	_lathe(surface, [[0.0, 0.022], [0.06, 0.022], [0.07, 0.012], [0.07, 0.0]], 0.0, s)
	_lathe(surface, [[0.009, 0.30], [0.009, 0.022]], 0.0, s)
	_lathe(surface, [[0.065, 0.40], [0.12, 0.235]], 1.0, s)
	var node := Props.prop(parent, "TableLamp", preload("res://shaders/prop_lamp.gdshader"), surface.commit())
	node.position = Vector3(x, table_top, z)
	node.set_meta("bake_contact", false)
	Props.contact_patch(node, Vector2(0.14, 0.14) * s, 0.0)
	var light := OmniLight3D.new()
	light.name = "TableLampLight"
	light.position = Vector3(0, 0.30 * s, 0)
	light.omni_range = 3.6
	light.omni_attenuation = 1.3
	light.light_specular = 0.3
	light.shadow_enabled = false # no shadowed light passes (see screen_light.gd)
	node.add_child(light)
	return node

static func _lathe(surface: SurfaceTool, profile: Array, part: float, scale: float) -> void:
	const SIDES := 20
	for i in range(profile.size() - 1):
		var a: Array = profile[i]
		var b: Array = profile[i + 1]
		# Outward normal of the profile segment (profiles run outwards and downwards).
		var slope := Vector2(-(float(b[1]) - float(a[1])), float(b[0]) - float(a[0])).normalized()
		for side in range(SIDES):
			var angles := [TAU * side / SIDES, TAU * (side + 1) / SIDES]
			var quad := [[a, angles[0]], [a, angles[1]], [b, angles[0]], [a, angles[1]], [b, angles[1]], [b, angles[0]]]
			for point in quad:
				var ring: Array = point[0]
				var angle: float = point[1]
				var direction := Vector3(cos(angle), 0, sin(angle))
				surface.set_color(Color(part, 0, 0))
				surface.set_uv(Vector2(angle / TAU, float(ring[1]) / 0.4))
				surface.set_normal((direction * slope.x + Vector3.UP * slope.y).normalized())
				surface.add_vertex(direction * float(ring[0]) * scale + Vector3.UP * float(ring[1]) * scale)

## A cool light behind and above the TV that picks out its top and side edges
## against the dark. No shadows, so no extra shadow passes.
static func rim_light(parent: Node3D) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = "RimLight"
	light.light_color = Color("b8ccff")
	light.omni_range = 3.0
	light.omni_attenuation = 1.0
	light.light_specular = 0.6
	light.shadow_enabled = false
	light.light_energy = 0.0
	parent.add_child(light)
	return light
