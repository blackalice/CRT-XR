extends SceneTree
## Prepares the candy arcade cabinet (docs/license-evidence/candy-cab.json) for
## CRT XR: build/candy-cab/cabinet.scn and manifest.json.
##
## - Drops every part carrying third-party art it can't ship: character vinyls,
##   rear serial plates, the screen's game screenshot, and the model's own glass
##   (CRT XR draws its picture and glass on the screen rectangle it records).
## - Replaces the marquee, side stripes, control panel overlay, topper card,
##   instruction strip and caution seal with CRT XR's own art
##   (scripts/make-candy-cab-art.py) on the model's existing UVs.
## - Drops the underside's screws, which can never be seen.
## - Merges the 310 source meshes: every plain-coloured opaque material becomes
##   one surface (colour in vertex colour, roughness/metal in UV2) and each
##   textured, emissive or see-through material keeps one surface, so the whole
##   cabinet is a dozen or so draws per eye instead of hundreds.
## - Textures get mipmaps and BC7 compression.
##
## Run with the Godot editor/console executable:
##   Godot --headless --path . --script scripts/prepare-candy-cab.gd
const SOURCE := "res://build/candy-cab-source/source/astro-city.glb"
const OUT := "res://build/candy-cab"
const ART := "res://artwork/candy-cab/"
const DROP := ["ACCharVinylBubBob", "ACCharVinylLockNChase", "ACCharVinylMKII", "ACCharVinylGauntlet",
	"ACCharVinylTerraCresta", "ACCharVinylRyu", "ACRearDecalAtlas", "ACCRTScreenPlay", "ACCRTGlassShield"]
const REPLACE := {"ACMarqueeBadge": "marquee_badge.png", "ACMarqueeUpper": "marquee_upper.png",
	"ACSideArtLeft": "side_left.png", "ACSideArtRight": "side_right.png", "ACCPO2L12BArt": "control_panel.png",
	"ACTopperHeaderCard": "topper.png", "ACInstrSpaceArt": "instruction.png", "ACCoinCautionSeal": "caution.png"}
const SOLID := "solid"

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
	var source_triangles := 0
	for part in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		var transform: Transform3D = part.global_transform
		if str(part.name) == "AC_CRTScreen": screen = describe_screen(mesh, transform)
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
			var colour := material.albedo_color if material else Color.WHITE
			var finish := Vector2(material.roughness, material.metallic) if material else Vector2(0.8, 0.0)
			for i in vertices.size():
				group.vertices.append(transform * vertices[i])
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
	var solid_shader := load("res://shaders/cab_solid.gdshader")
	var mesh := ArrayMesh.new()
	var surfaces: Array = []
	var cache := {}
	var gpu_bytes := 0
	for key in groups:
		var group: Dictionary = groups[key]
		for i in group.vertices.size(): group.vertices[i] += offset
		var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = group.vertices; arrays[Mesh.ARRAY_NORMAL] = group.normals
		arrays[Mesh.ARRAY_TEX_UV] = group.uvs; arrays[Mesh.ARRAY_INDEX] = group.indices
		var material: Material
		if key == SOLID:
			arrays[Mesh.ARRAY_COLOR] = group.colours; arrays[Mesh.ARRAY_TEX_UV2] = group.uv2
			var solid := ShaderMaterial.new(); solid.shader = solid_shader; material = solid
		else:
			var standard: StandardMaterial3D = (group.material as StandardMaterial3D).duplicate()
			if REPLACE.has(key): standard.albedo_texture = load(ART + REPLACE[key])
			standard.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			for channel in range(BaseMaterial3D.TEXTURE_MAX):
				var texture := standard.get_texture(channel)
				if texture == null: continue
				var id := texture.get_instance_id()
				if not cache.has(id):
					cache[id] = ready_texture(texture, channel == BaseMaterial3D.TEXTURE_NORMAL)
					gpu_bytes += (cache[id] as ImageTexture).get_image().get_data_size()
				standard.set_texture(channel, cache[id])
			if standard.emission_enabled and REPLACE.has(key): standard.emission_texture = standard.albedo_texture
			material = standard
		if key != SOLID and (group.material as StandardMaterial3D).normal_texture != null:
			var tool := SurfaceTool.new(); tool.create_from_arrays(arrays); tool.generate_tangents()
			arrays = tool.commit_to_arrays()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
		mesh.surface_set_name(mesh.get_surface_count() - 1, key)
		surfaces.append({"name": key, "triangles": group.indices.size() / 3, "replaced_art": REPLACE.get(key, "")})
	var cabinet := MeshInstance3D.new(); cabinet.name = "CandyCabinet"; cabinet.mesh = mesh
	var packed := PackedScene.new(); assert(packed.pack(cabinet) == OK)
	DirAccess.make_dir_recursive_absolute(OUT)
	assert(ResourceSaver.save(packed, OUT + "/cabinet.scn", ResourceSaver.FLAG_COMPRESS) == OK)
	if not screen.is_empty():
		screen.centre = vec(Vector3(screen.centre[0], screen.centre[1], screen.centre[2]) + offset)
	var triangles := 0
	for s in surfaces: triangles += s.triangles
	var manifest := {"source_sha256": FileAccess.get_sha256(SOURCE), "source_triangles": source_triangles, "triangles": triangles,
		"surfaces": surfaces, "dropped": dropped, "size_m": vec(bounds.size), "screen": screen, "texture_count": cache.size(),
		"gpu_texture_bytes_with_mips": gpu_bytes, "author": "MATT (hendanagugar)", "license": "CC-BY-4.0",
		"source_url": "https://sketchfab.com/3d-models/astro-city-1b3d3548ef9e4e3aa0fffb43f5b0df93",
		"modifications": "Third-party artwork removed; marquee, side, control panel, topper, instruction and caution art replaced with CRT XR originals; underside screws removed; meshes merged by material; textures mipmapped and BC7-compressed."}
	var file := FileAccess.open(OUT + "/manifest.json", FileAccess.WRITE); file.store_string(JSON.stringify(manifest, "  ")); file.close()
	print("CANDY CAB PREPARED ", JSON.stringify(manifest))
	cabinet.free(); scene.free(); quit.call_deferred()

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
	var depth := 0.0
	for p in points:
		var d := p - centre
		extent.x = maxf(extent.x, absf(d.dot(across))); extent.y = maxf(extent.y, absf(d.dot(up)))
		depth = maxf(depth, d.dot(facing))
	return {"centre": [centre.x, centre.y, centre.z], "facing": vec(facing), "up": vec(up), "width": extent.x * 2.0,
		"height": extent.y * 2.0, "tilt_degrees": rad_to_deg(acos(clampf(facing.dot(Vector3.BACK), -1.0, 1.0))), "bulge": depth}

func vec(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]
