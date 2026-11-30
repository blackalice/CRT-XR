extends SceneTree
## Prepares the candy arcade cabinet (docs/license-evidence/candy-cab.json) for
## CRT XR: build/candy-cab/cabinet.scn and manifest.json.
##
## - Drops every part carrying third-party art it can't ship: character vinyls,
##   rear serial plates, the screen's game screenshot, and the model's own glass
##   (CRT XR draws its picture and glass on the screen rectangle it records).
## - Leaves the marquee, side stripes, control panel overlay, topper card,
##   instruction strip and caution seal blank for CRT XR's own art, which the app
##   applies when it builds the cabinet (scripts/rendering/candy_cabinet.gd), so
##   the PNGs in artwork/candy-cab can be edited and overridden. Where a face's
##   UVs would show its image upside down, they are turned (upright_art), so every
##   PNG is drawn the right way up.
## - Draws UV guides (artwork/candy-cab/guides/) showing where each face lands.
## - Drops the underside's screws, which can never be seen.
## - Merges the source meshes: every plain-coloured opaque material becomes
##   one surface (colour in vertex colour, roughness/metal in UV2) and each
##   textured, emissive or see-through material keeps one surface, so the whole
##   cabinet is a dozen or so draws per eye instead of hundreds.
## - Bakes ambient occlusion per vertex (short rays against the whole cabinet), so
##   creases, the bezel's recess and the space under the control panel are
##   shaded and the white body reads as solid: in UV for the plain parts
##   (cab_solid), in vertex colour for the body and other larger surfaces.
## - Writes neighbour.res: the whole cabinet as one simplified plain-coloured
##   mesh (occlusion included) for the cabinets either side at the arcade.
## - Nudges the chrome screws 0.6 mm off the shell they're fixed to, so they
##   don't flicker against it.
## - Textures get mipmaps and BC7 compression.
## - Tags the control panel's moving parts (button domes and plungers, stick
##   shafts and balls) with an ID in vertex colour alpha, and records the press
##   direction, the sticks' pivots and which pad button each button is, so the
##   cabinet's shader can press them as the player does (manifest "controls").
##
## Run with the Godot editor/console executable:
##   Godot --headless --path . --script scripts/prepare-candy-cab.gd
## The downloaded model as edited for CRT XR in Blender:
## the control panel's body remodelled by hand and the step under it rebuilt (its
## slivers streaked when seen from afar), the hood's top corners rebuilt (its bevel poked through), the shell
## cleaned up, the instruction strip's glass refitted, and hidden details removed
## (casters, rear service parts, louvres, vents, small screws).
const SOURCE := "res://artwork/candy-cab-model/candycab-fixed.glb"
const OUT := "res://build/candy-cab"
const ART := "res://artwork/candy-cab/"
const DROP := ["ACCharVinylBubBob", "ACCharVinylLockNChase", "ACCharVinylMKII", "ACCharVinylGauntlet",
	"ACCharVinylTerraCresta", "ACCharVinylRyu", "ACRearDecalAtlas", "ACCRTScreenPlay", "ACCRTGlassShield"]
const CandyCabinet = preload("res://scripts/rendering/candy_cabinet.gd")
const SOLID := "solid"
## Parts that share a plane with another, moved along their normals (metres)
## so the depth buffer can tell them apart. The chrome screws come off the shell
## (the speaker panels' flickered). The control panel's instruction card lay
## exactly in the underside of its acrylic cover, a quarter of a millimetre above
## the tray: it rises 0.5 mm into the cover, and the acrylic stops writing depth
## (SEE_THROUGH) so the card shows through it. Not plates or seams: a thin backing plate pushed
## along its averaged normals came out in front of the marquee badge.
const NUDGED := {"ACChromeHardware": 0.0006, "ACInstrSpaceArt": 0.0005}
## Clear covers drawn without a depth pre-pass: with one, they hide whatever
## lies beneath them (the instruction and topper cards).
const SEE_THROUGH := ["ACClearAcrylic"]
## Plain-part materials painted the body's colour.
const BODY_PAINT := ["ACWhiteDoorSteel"]
## Moving control parts: 1-6 player 1's buttons, 7-12 player 2's, 13-14 the
## start buttons, 20/21 the sticks. Collars and rims stay put.
static var _button := RegEx.create_from_string(r"^AC_P([12])Btn_(\d)_(Dome|Wall|Pivot)$")
static var _start := RegEx.create_from_string(r"^AC_StartBtn_(\d)_(Dome|Wall|Pivot)$")
static var _stick := RegEx.create_from_string(r"^AC_P([12])Stick_(Ball|Shaft)$")

static func control_id(name: String) -> int:
	var m := _button.search(name)
	if m: return (int(m.get_string(1)) - 1) * 6 + int(m.get_string(2)) + 1
	m = _start.search(name)
	if m: return 13 + int(m.get_string(1))
	m = _stick.search(name)
	if m: return 19 + int(m.get_string(1))
	return 0

func _initialize() -> void: call_deferred("run")

func is_solid(material: StandardMaterial3D) -> bool:
	return material.albedo_texture == null and material.normal_texture == null and not material.emission_enabled \
		and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED

func ready_texture(texture: Texture2D, normal := false) -> ImageTexture:
	var image := texture.get_image()
	if image.is_compressed(): image.decompress()
	image.clear_mipmaps(); image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps(normal)
	assert(image.compress(Image.COMPRESS_BPTC) == OK)
	return ImageTexture.create_from_image(image)

func run() -> void:
	var document := GLTFDocument.new(); var state := GLTFState.new()
	assert(document.append_from_file(ProjectSettings.globalize_path(SOURCE), state) == OK)
	var scene := document.generate_scene(state); root.add_child(scene)
	# Group key -> {material, vertices, normals, uvs, colours, uv2, indices}
	var groups := {}
	var dropped := {}
	var screen := {}
	# Centres of control parts, for the panel's axes and the button layout.
	var parts := {}
	var source_triangles := 0
	for part in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		var transform: Transform3D = part.global_transform
		if str(part.name) == "AC_CRTScreen": screen = describe_screen(mesh, transform)
		var part_name := str(part.name)
		var id := control_id(part_name)
		if part_name.begins_with("AC_P") or part_name.begins_with("AC_StartBtn"):
			parts[part_name] = (transform * part.get_aabb()).get_center()
		for s in mesh.get_surface_count():
			var material := mesh.surface_get_material(s) as StandardMaterial3D
			var arrays := mesh.surface_get_arrays(s)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			source_triangles += indices.size() / 3
			var name: String = material.resource_name if material else "none"
			if name in DROP or str(part.name).contains("BottomScrew"):
				var reason := name if name in DROP else "underside screws"
				dropped[reason] = dropped.get(reason, 0) + indices.size() / 3
				continue
			var key := SOLID if material and is_solid(material) else name
			if not groups.has(key):
				groups[key] = {"material": material, "vertices": PackedVector3Array(), "normals": PackedVector3Array(),
					"uvs": PackedVector2Array(), "colours": PackedColorArray(), "uv2": PackedVector2Array(), "indices": PackedInt32Array()}
			var group: Dictionary = groups[key]
			var base: int = group.vertices.size()
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var uvs = arrays[Mesh.ARRAY_TEX_UV]
			var basis := transform.basis.inverse().transposed()
			# Screws sit within a hair of the shell (some sunk into it), and the
			# instruction card in its acrylic, which the depth buffer can't separate:
			# they flicker. Move them along their position-averaged normals (no cracks).
			var nudge: float = NUDGED.get(material.resource_name, 0.0) if material else 0.0
			var pushed := {}
			if nudge != 0.0:
				for i in vertices.size():
					var cell := Vector3i((vertices[i] * 20000.0).round())
					pushed[cell] = pushed.get(cell, Vector3.ZERO) + normals[i]
			var colour := material.albedo_color if material else Color.WHITE
			# The body's paint in the plain parts (the coin doors' white steel):
			# repainted with the resin for the cabinet's finish (cab_solid BODY_ID).
			var surface_id := CandyCabinet.BODY_ID if id == 0 and name in BODY_PAINT else id
			colour.a = float(surface_id) / 255.0
			var finish := Vector2(material.roughness, material.metallic) if material else Vector2(0.8, 0.0)
			for i in vertices.size():
				var at := vertices[i]
				if nudge != 0.0: at += (pushed[Vector3i((at * 20000.0).round())] as Vector3).normalized() * nudge / maxf(transform.basis.get_scale().x, 0.0001)
				group.vertices.append(transform * at)
				group.normals.append((basis * normals[i]).normalized())
				group.uvs.append(uvs[i] if uvs != null else Vector2.ZERO)
				group.colours.append(colour)
				group.uv2.append(finish)
			for index in indices: group.indices.append(base + index)
	# Centre on the floor, front facing +z (the model already faces +z).
	var bounds := AABB(); var first := true
	for key in groups:
		for v in groups[key].vertices:
			if first: bounds = AABB(v, Vector3.ZERO); first = false
			else: bounds = bounds.expand(v)
	var offset := Vector3(-bounds.get_center().x, -bounds.position.y, -bounds.get_center().z)
	var controls := describe_controls(parts, offset)
	for key in groups:
		var g: Dictionary = groups[key]
		for i in g.vertices.size(): g.vertices[i] += offset
	smooth_normals(groups[SOLID])
	mend_normals(groups["ACWhiteResin"])
	await bake_occlusion(groups)
	var turned := {}
	for key in groups:
		if CandyCabinet.ART.has(key): turned[key] = upright_art(groups[key])
	var solid_shader := load("res://shaders/cab_solid.gdshader")
	var mesh := ArrayMesh.new()
	var surfaces: Array = []
	var cache := {}
	var gpu_bytes := 0
	for key in groups:
		var group: Dictionary = groups[key]
		var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = group.vertices; arrays[Mesh.ARRAY_NORMAL] = group.normals
		arrays[Mesh.ARRAY_TEX_UV] = group.uvs; arrays[Mesh.ARRAY_INDEX] = group.indices
		var material: Material
		if key == SOLID:
			arrays[Mesh.ARRAY_COLOR] = group.colours; arrays[Mesh.ARRAY_TEX_UV2] = group.uv2
			# The plain parts have no texture: their UV carries the occlusion.
			var occlusion_uv := PackedVector2Array()
			for a in group.ao: occlusion_uv.append(Vector2(a, 0.0))
			arrays[Mesh.ARRAY_TEX_UV] = occlusion_uv
			var solid := ShaderMaterial.new(); solid.shader = solid_shader; material = solid
		else:
			var standard: StandardMaterial3D = (group.material as StandardMaterial3D).duplicate()
			if key in SEE_THROUGH: standard.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			if CandyCabinet.ART.has(key):
				# Applied at runtime from artwork/candy-cab (or the player's own copy).
				standard.albedo_texture = null; standard.emission_texture = null
				draw_guide(key, group)
			standard.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			# Larger surfaces (the white body) carry their occlusion in vertex colour.
			if group.vertices.size() >= OCCLUDED_MIN_VERTICES and standard.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
				var shade := PackedColorArray()
				for a in group.ao: shade.append(Color(a, a, a))
				arrays[Mesh.ARRAY_COLOR] = shade
				standard.vertex_color_use_as_albedo = true
			for channel in range(BaseMaterial3D.TEXTURE_MAX):
				var texture := standard.get_texture(channel)
				if texture == null: continue
				var id := texture.get_instance_id()
				if not cache.has(id):
					cache[id] = ready_texture(texture, channel == BaseMaterial3D.TEXTURE_NORMAL)
					gpu_bytes += (cache[id] as ImageTexture).get_image().get_data_size()
				standard.set_texture(channel, cache[id])
			material = standard
		if key != SOLID and (group.material as StandardMaterial3D).normal_texture != null:
			var tool := SurfaceTool.new(); tool.create_from_arrays(arrays); tool.generate_tangents()
			arrays = tool.commit_to_arrays()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
		mesh.surface_set_name(mesh.get_surface_count() - 1, key)
		surfaces.append({"name": key, "triangles": group.indices.size() / 3, "art": CandyCabinet.ART.get(key, "")})
	var neighbour_triangles := save_neighbour(groups)
	var cabinet := MeshInstance3D.new(); cabinet.name = "CandyCabinet"; cabinet.mesh = mesh
	var packed := PackedScene.new(); assert(packed.pack(cabinet) == OK)
	DirAccess.make_dir_recursive_absolute(OUT)
	assert(ResourceSaver.save(packed, OUT + "/cabinet.scn", ResourceSaver.FLAG_COMPRESS) == OK)
	if not screen.is_empty():
		screen.centre = vec(Vector3(screen.centre[0], screen.centre[1], screen.centre[2]) + offset)
	var triangles := 0
	for s in surfaces: triangles += s.triangles
	var manifest := {"source_sha256": FileAccess.get_sha256(SOURCE), "source_triangles": source_triangles, "triangles": triangles,
		"surfaces": surfaces, "neighbour_triangles": neighbour_triangles, "dropped": dropped, "art_uvs_turned": turned, "controls": controls, "size_m": vec(bounds.size), "screen": screen, "texture_count": cache.size(),
		"gpu_texture_bytes_with_mips": gpu_bytes, "author": "MATT (hendanagugar)", "license": "CC-BY-4.0",
		"source_url": "https://sketchfab.com/3d-models/astro-city-1b3d3548ef9e4e3aa0fffb43f5b0df93",
		"modifications": "Third-party artwork removed; marquee, side, control panel, topper, instruction and caution art replaced with CRT XR originals; control panel body remodelled, hood corners rebuilt, shell cleaned up and hidden details removed in Blender; underside screws removed; meshes merged by material; textures mipmapped and BC7-compressed."}
	var file := FileAccess.open(OUT + "/manifest.json", FileAccess.WRITE); file.store_string(JSON.stringify(manifest, "  ")); file.close()
	print("CANDY CAB PREPARED ", JSON.stringify(manifest))
	cabinet.free(); scene.free(); quit.call_deferred()

## The source's plain parts carry normals that disagree slightly across long thin
## triangles (the bezel's slopes are fans of them), so a highlight sliding over
## them picks out every triangle as a streak. Each vertex's normal is rebuilt
## from the faces meeting at its position whose facing is within SMOOTH_ANGLE of
## its own face: smooth across a curve, sharp at a crease.
const SMOOTH_ANGLE := 40.0
func smooth_normals(g: Dictionary) -> void:
	var limit := cos(deg_to_rad(SMOOTH_ANGLE))
	var faces_at := {}
	var face_normal := PackedVector3Array()
	var weighted := PackedVector3Array()
	for t in range(0, g.indices.size(), 3):
		var a: Vector3 = g.vertices[g.indices[t]]; var b: Vector3 = g.vertices[g.indices[t + 1]]; var c: Vector3 = g.vertices[g.indices[t + 2]]
		var cross := (b - a).cross(c - a)
		var n := cross.normalized()
		# Keep the source's winding sense: face the way its vertex normals do.
		if n.dot(g.normals[g.indices[t]] + g.normals[g.indices[t + 1]] + g.normals[g.indices[t + 2]]) < 0.0: n = -n; cross = -cross
		face_normal.append(n); weighted.append(cross)
		for k in range(3):
			var key := Vector3i((g.vertices[g.indices[t + k]] * 20000.0).round())
			if not faces_at.has(key): faces_at[key] = PackedInt32Array()
			faces_at[key].append(t / 3)
	var started := Time.get_ticks_msec()
	var changed := 0
	for t in range(0, g.indices.size(), 3):
		var own: Vector3 = face_normal[t / 3]
		for k in range(3):
			var index: int = g.indices[t + k]
			var key := Vector3i((g.vertices[index] * 20000.0).round())
			var sum := Vector3.ZERO
			for f in faces_at[key]:
				if face_normal[f].dot(own) >= limit: sum += weighted[f]
			if sum.length_squared() > 0.0:
				g.normals[index] = sum.normalized(); changed += 1
	print("NORMALS SMOOTHED: %d corners in %d ms" % [changed, Time.get_ticks_msec() - started])

## The resin shell keeps its own (good) normals, except at a few corners whose
## normal is far off its face: under the control panel a fan of long triangles
## faces up but carries the front's normals, and the light picks them out as
## bright streaks. Those corners get a normal of their own, rebuilt as in
## smooth_normals, on a copy of the vertex so the faces sharing it keep theirs.
## The same fan steps up and down between the body and the panel in slivers that
## alternately face up and down: too thin to show their own facing, the upward
## ones caught the overhead light as speckled lines from a distance. Slivers are
## shaded like everything meeting at their corners instead.
const MEND_BELOW := 0.5
const SLIVER_THIN := 0.06
const SLIVER_LONG := 0.1
func mend_normals(g: Dictionary) -> void:
	var limit := cos(deg_to_rad(SMOOTH_ANGLE))
	var faces_at := {}
	var face_normal := PackedVector3Array()
	var weighted := PackedVector3Array()
	var sliver := PackedByteArray()
	for t in range(0, g.indices.size(), 3):
		var a: Vector3 = g.vertices[g.indices[t]]; var b: Vector3 = g.vertices[g.indices[t + 1]]; var c: Vector3 = g.vertices[g.indices[t + 2]]
		var cross := (b - a).cross(c - a)
		var longest := maxf((b - a).length(), maxf((c - b).length(), (a - c).length()))
		sliver.append(1 if longest > SLIVER_LONG and cross.length() < SLIVER_THIN * longest * longest else 0)
		if cross.dot(g.normals[g.indices[t]] + g.normals[g.indices[t + 1]] + g.normals[g.indices[t + 2]]) < 0.0: cross = -cross
		face_normal.append(cross.normalized()); weighted.append(cross)
		for k in range(3):
			var key := Vector3i((g.vertices[g.indices[t + k]] * 20000.0).round())
			if not faces_at.has(key): faces_at[key] = PackedInt32Array()
			faces_at[key].append(t / 3)
	var mended := 0
	for t in range(0, g.indices.size(), 3):
		var own: Vector3 = face_normal[t / 3]
		if own == Vector3.ZERO: continue
		for k in range(3):
			var index: int = g.indices[t + k]
			var thin := sliver[t / 3] == 1
			if not thin and (g.normals[index] as Vector3).dot(own) >= MEND_BELOW: continue
			var sum := Vector3.ZERO
			for f in faces_at[Vector3i((g.vertices[index] * 20000.0).round())]:
				if thin or face_normal[f].dot(own) >= limit: sum += weighted[f]
			g.vertices.append(g.vertices[index]); g.normals.append(sum.normalized() if sum.length_squared() > 0.0 else own)
			g.uvs.append(g.uvs[index]); g.colours.append(g.colours[index]); g.uv2.append(g.uv2[index])
			g.indices[t + k] = g.vertices.size() - 1
			mended += 1
	print("NORMALS MENDED: %d resin corners" % mended)

## Occlusion: for each vertex, the share of its hemisphere that the cabinet
## closes off within REACH, weighted by angle; 1 open, 0 enclosed. Softened by
## OCCLUSION_STRENGTH so direct light isn't darkened too much.
const REACH := 0.22
const OCCLUSION_STRENGTH := 0.75
const OCCLUDED_MIN_VERTICES := 200
func bake_occlusion(groups: Dictionary) -> void:
	var faces := PackedVector3Array()
	for key in groups:
		var g: Dictionary = groups[key]
		var m := g.material as StandardMaterial3D
		if m != null and m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED: continue
		for index in g.indices: faces.append(g.vertices[index])
	var shape := ConcavePolygonShape3D.new(); shape.backface_collision = true; shape.set_faces(faces)
	var body := StaticBody3D.new(); var collider := CollisionShape3D.new(); collider.shape = shape
	body.add_child(collider); root.add_child(body)
	for i in range(3): await physics_frame
	var space := root.get_world_3d().direct_space_state
	# Directions spread evenly over the sphere (Fibonacci), fixed for every vertex.
	var directions: Array[Vector3] = []
	var count := 48
	for i in count:
		var y := 1.0 - (float(i) + 0.5) / count * 2.0
		var r := sqrt(1.0 - y * y)
		var phi := float(i) * PI * (3.0 - sqrt(5.0))
		directions.append(Vector3(cos(phi) * r, y, sin(phi) * r))
	var query := PhysicsRayQueryParameters3D.new()
	query.hit_back_faces = true
	var started := Time.get_ticks_msec()
	var rays := 0
	for key in groups:
		var g: Dictionary = groups[key]
		var ao := PackedFloat32Array(); ao.resize(g.vertices.size())
		var known := {}
		for i in g.vertices.size():
			var n: Vector3 = g.normals[i]
			var at: Vector3 = g.vertices[i]
			var seen_key := [Vector3i((at * 2000.0).round()), Vector3i((n * 8.0).round())]
			if known.has(seen_key): ao[i] = known[seen_key]; continue
			var open := 0.0; var total := 0.0
			var start := at + n * 0.002
			for d in directions:
				var c := d.dot(n)
				if c <= 0.05: continue
				total += c
				query.from = start; query.to = start + d * REACH
				rays += 1
				var hit := space.intersect_ray(query)
				if hit.is_empty(): open += c
				else: open += c * clampf(start.distance_to(hit.position) / REACH, 0.0, 1.0) * 0.5
			var value := lerpf(1.0, open / maxf(total, 0.0001), OCCLUSION_STRENGTH)
			ao[i] = value; known[seen_key] = value
		g["ao"] = ao
	body.free()
	print("OCCLUSION BAKED: %d rays in %d ms" % [rays, Time.get_ticks_msec() - started])

## The cabinets either side: every opaque part merged into one plain-coloured
## surface (a print's average colour, occlusion multiplied in), simplified with
## the importer's LODs, saved as OUT/neighbour.res. Returns its triangles.
const NEIGHBOUR_TRIANGLES := 24000
func save_neighbour(groups: Dictionary) -> int:
	var vertices := PackedVector3Array(); var normals := PackedVector3Array(); var colours := PackedColorArray(); var indices := PackedInt32Array()
	for key in groups:
		var g: Dictionary = groups[key]
		var material := g.material as StandardMaterial3D
		if material != null and material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and not CandyCabinet.ART.has(key): continue
		var flat := Color.WHITE
		if key != SOLID:
			flat = material.albedo_color if material else Color.WHITE
			var texture: Texture2D = load(ART + CandyCabinet.ART[key]) if CandyCabinet.ART.has(key) else material.albedo_texture
			if texture != null: flat *= average_colour(texture)
		var base := vertices.size()
		for i in g.vertices.size():
			vertices.append(g.vertices[i]); normals.append(g.normals[i])
			var c: Color = g.colours[i] if key == SOLID else flat
			var a: float = g.ao[i]
			colours.append(Color(c.r * a, c.g * a, c.b * a, 1.0))
		for index in g.indices: indices.append(base + index)
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices; arrays[Mesh.ARRAY_NORMAL] = normals; arrays[Mesh.ARRAY_COLOR] = colours; arrays[Mesh.ARRAY_INDEX] = indices
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	importer.generate_lods(25.0, 60.0, [])
	var chosen := indices
	for lod in importer.get_surface_lod_count(0):
		var lod_indices := importer.get_surface_lod_indices(0, lod)
		chosen = lod_indices
		if lod_indices.size() / 3 <= NEIGHBOUR_TRIANGLES: break
	arrays[Mesh.ARRAY_INDEX] = chosen
	var simple := ArrayMesh.new()
	simple.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	assert(ResourceSaver.save(simple, OUT + "/neighbour.res", ResourceSaver.FLAG_COMPRESS) == OK)
	print("NEIGHBOUR: %d -> %d triangles" % [indices.size() / 3, chosen.size() / 3])
	return chosen.size() / 3

func average_colour(texture: Texture2D) -> Color:
	var image := texture.get_image()
	if image.is_compressed(): image.decompress()
	image.clear_mipmaps(); image.convert(Image.FORMAT_RGBA8); image.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
	return image.get_pixel(0, 0)

## The screen's rectangle: centre, the plane's facing (average normal) and its
## width/height along the cabinet's across axis and the tilted up axis.
func describe_screen(mesh: ArrayMesh, transform: Transform3D) -> Dictionary:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var basis := transform.basis.inverse().transposed()
	var facing := Vector3.ZERO; var centre := Vector3.ZERO
	var points: Array[Vector3] = []
	for i in vertices.size():
		var p := transform * vertices[i]; points.append(p); centre += p
		facing += (basis * normals[i]).normalized()
	centre /= maxf(1.0, vertices.size()); facing = facing.normalized()
	# The source screen's normals point into the cabinet; the picture faces the player (+z).
	if facing.z < 0.0: facing = -facing
	var across := Vector3.RIGHT
	var up := facing.cross(across).normalized()
	if up.y < 0.0: up = -up
	var extent := Vector2.ZERO
	var nearest := INF; var farthest := -INF
	for p in points:
		var d := p - centre
		extent.x = maxf(extent.x, absf(d.dot(across))); extent.y = maxf(extent.y, absf(d.dot(up)))
		nearest = minf(nearest, d.dot(facing)); farthest = maxf(farthest, d.dot(facing))
	# rim: where the tube's edges sit along its facing, from the centre point (the
	# picture is anchored there, so it stays inside the bezel); bulge: edge to crown.
	return {"centre": [centre.x, centre.y, centre.z], "facing": vec(facing), "up": vec(up), "width": extent.x * 2.0,
		"height": extent.y * 2.0, "tilt_degrees": rad_to_deg(acos(clampf(facing.dot(Vector3.BACK), -1.0, 1.0))),
		"rim": nearest, "bulge": farthest - nearest}

## The panel's frame (press direction: from a button's rim to its dome; across;
## up the panel, away from the player), the sticks' pivots, and which pad button
## each button is: player 1's two rows of three are, far row left to right,
## Y X L (punches) and near row B A R (kicks), as FinalBurn Neo lays out six
## buttons; player 1's start button is Start. Positions are in the prepared mesh.
func describe_controls(parts: Dictionary, offset: Vector3) -> Dictionary:
	if not parts.has("AC_P1Btn_0_Dome") or not parts.has("AC_P1Btn_0_Rim"): return {}
	var press: Vector3 = (parts["AC_P1Btn_0_Dome"] - parts["AC_P1Btn_0_Rim"]).normalized()
	var right := (Vector3.RIGHT - press * press.dot(Vector3.RIGHT)).normalized()
	var forward := press.cross(right).normalized()
	if forward.z > 0.0: forward = -forward
	var buttons: Array = []
	var p1: Array = []
	for i in range(6):
		var key := "AC_P1Btn_%d_Dome" % i
		if parts.has(key): p1.append([i + 1, (parts[key] as Vector3).dot(right), (parts[key] as Vector3).dot(forward)])
	if p1.size() == 6:
		p1.sort_custom(func(a, b): return a[2] > b[2])
		var far := p1.slice(0, 3); var near := p1.slice(3, 6)
		far.sort_custom(func(a, b): return a[1] < b[1]); near.sort_custom(func(a, b): return a[1] < b[1])
		for pair in [[far, [1, 9, 10]], [near, [0, 8, 11]]]:
			for k in range(3): buttons.append([pair[0][k][0], pair[1][k]])
	if parts.has("AC_StartBtn_0_Dome"): buttons.append([13, 3])
	var pivots: Array = []
	for player in [1, 2]:
		# The stick turns about where it passes through the panel: its dust washer.
		var key := "AC_P%dStick_Washer" % player
		pivots.append(vec(parts[key] + offset) if parts.has(key) else [0, 0, 0])
	return {"press": vec(press), "right": vec(right), "forward": vec(forward), "stick_pivots": pivots, "buttons": buttons}

## Image rows run top to bottom (v grows downwards). If v grows towards "up"
## on the face (world up, laid onto the face's plane: up the slope for the
## control panel), the image would show upside down, so its v is turned.
## Returns whether it was turned.
func upright_art(group: Dictionary) -> bool:
	var normal := Vector3.ZERO
	for n in group.normals: normal += n
	normal = normal.normalized()
	var up := (Vector3.UP - normal * normal.dot(Vector3.UP))
	if up.length() < 0.2: up = Vector3.FORWARD - normal * normal.dot(Vector3.FORWARD) # a face lying flat: up is away from the player
	up = up.normalized()
	var count: int = group.uvs.size()
	var mean_v := 0.0; var mean_h := 0.0
	for i in count: mean_v += group.uvs[i].y; mean_h += group.vertices[i].dot(up)
	mean_v /= count; mean_h /= count
	var covariance := 0.0
	for i in count: covariance += (group.uvs[i].y - mean_v) * (group.vertices[i].dot(up) - mean_h)
	if covariance <= 0.0: return false
	for i in count: group.uvs[i] = Vector2(group.uvs[i].x, 1.0 - group.uvs[i].y)
	return true

## A guide image the size of the art file: each face's outline where it lands,
## for drawing new art over (artwork/candy-cab/guides/).
func draw_guide(key: String, group: Dictionary) -> void:
	var file: String = CandyCabinet.ART[key]
	var art := Image.load_from_file(ProjectSettings.globalize_path(ART + file))
	if art == null: return
	var guide := Image.create(art.get_width(), art.get_height(), false, Image.FORMAT_RGBA8)
	guide.fill(Color(0, 0, 0, 0))
	var size := Vector2(art.get_width() - 1, art.get_height() - 1)
	var indices: PackedInt32Array = group.indices
	for t in range(0, indices.size(), 3):
		for e in range(3):
			var a: Vector2 = group.uvs[indices[t + e]] * size
			var b: Vector2 = group.uvs[indices[t + (e + 1) % 3]] * size
			var steps := int(maxf(absf(b.x - a.x), absf(b.y - a.y))) + 1
			for s in range(steps + 1):
				var p := a.lerp(b, float(s) / steps)
				for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]:
					var q: Vector2i = Vector2i(int(clampf(p.x, 0, size.x)), int(clampf(p.y, 0, size.y))) + d
					if q.x < guide.get_width() and q.y < guide.get_height(): guide.set_pixelv(q, Color(1, 0, 1, 1))
	DirAccess.make_dir_recursive_absolute(ART + "guides")
	guide.save_png(ART + "guides/" + file)

func vec(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]
