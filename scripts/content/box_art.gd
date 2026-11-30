extends Node
## Box art from scrapes the player already has: ES-DE / EmuDeck / RetroDECK
## "downloaded_media" folders, and media folders beside the ROMs, then any art
## downloaded on request (box_art_fetch.gd, user://boxart). Images load on a
## background thread; art_ready announces each.
signal art_ready(rom_path: String, texture: Texture2D)
## A printed front cover for the box on the table (see cover()).
signal cover_ready(rom_path: String, texture: Texture2D)
## The game's marquee, for the arcade cabinet's lit badge (see marquee()).
signal marquee_ready(rom_path: String, texture: Texture2D)
const MEDIA_TYPES := ["covers", "box2dfront", "3dboxes", "miximages", "screenshots"]
## Folders some scrapers put beside the ROMs, best first.
const BESIDE := ["media/box2dfront", "media/covers", "media/boxart", "media/images", "boxart", "covers", "images"]
## Only flat front covers can be printed on a box: no 3D renders or screenshots.
const COVER_TYPES := ["covers", "box2dfront"]
const COVER_BESIDE := ["media/box2dfront", "media/covers", "media/boxart", "boxart", "covers"]
## Marquee art (the lit header over an arcade screen), as ES-DE scrapes it.
const MARQUEE_TYPES := ["marquees"]
const MARQUEE_BESIDE := ["media/marquees", "marquees", "media/marquee"]
const MARQUEE_HEIGHT := 256
const EXTENSIONS := ["png", "jpg", "jpeg", "webp"]
const MAX_HEIGHT := 160
## The box on the table is seen up close, so its cover loads larger.
const COVER_HEIGHT := 512

var rom_root := ""
var found: Dictionary = {}
var textures: Dictionary = {}
## Images kept in memory, oldest first: past MAX_TEXTURES the oldest are let go
## (a list on screen still holds its own; scrolling back loads them again).
var texture_order: Array = []
const MAX_TEXTURES := 400
var listings: Dictionary = {}
## Loads waiting for the thread: [cache key, ROM path, file, height].
var queue: Array = []
var thread: Thread

## Starts again for a (new) ROM folder.
## Forgets what was found, so newly downloaded art is picked up.
func refresh() -> void:
	found.clear(); listings.clear()
	# Art downloaded since: games that had none are looked up again. (Pictures
	# already shown stay, so lists don't flicker during a download.)
	if queue.is_empty() and (thread == null or not thread.is_alive()):
		for key in textures.keys():
			if textures[key] == null: textures.erase(key); texture_order.erase(key)

func set_root(path: String) -> void:
	if path == rom_root: return
	rom_root = path
	found.clear(); listings.clear()

## Where ES-DE style scrapes keep their media, most likely first.
func media_roots() -> Array[String]:
	var roots: Array[String] = []
	var home := OS.get_environment("HOME") if OS.get_name() != "Windows" else OS.get_environment("USERPROFILE")
	if not rom_root.is_empty():
		roots.append(rom_root.get_base_dir().path_join("tools/downloaded_media")) # EmuDeck: Emulation/roms → Emulation/tools
		roots.append(rom_root.get_base_dir().path_join("ES-DE/downloaded_media"))
		roots.append(rom_root.path_join("downloaded_media"))
	if not home.is_empty():
		for relative in ["ES-DE/downloaded_media", "retrodeck/ES-DE/downloaded_media", ".emulationstation/downloaded_media"]:
			roots.append(home.path_join(relative))
	return roots

## Lower-case file name without extension → real file name, for one folder.
func listing(folder: String) -> Dictionary:
	if listings.has(folder): return listings[folder]
	var names := {}
	if DirAccess.dir_exists_absolute(folder):
		for file in DirAccess.get_files_at(folder):
			if file.get_extension().to_lower() in EXTENSIONS: names[file.get_basename().to_lower()] = file
	listings[folder] = names
	return names

func match_in(folder: String, base: String) -> String:
	var names := listing(folder)
	return folder.path_join(names[base]) if names.has(base) else ""

## The console folder a ROM sits in (its name, as scrapes and downloads use).
func console_folder(rom_path: String) -> String:
	var folder := rom_path.get_base_dir()
	if not rom_root.is_empty() and folder.begins_with(rom_root):
		var parts := folder.substr(rom_root.length()).trim_prefix("/").trim_prefix("\\").replace("\\", "/").split("/", false)
		if not parts.is_empty(): return parts[0]
	return folder.get_file()

## The box art file for a ROM, or "" when the player has none. `kinds` and
## `beside` narrow the search, as cover() does for printable front covers.
func find(rom_path: String, kinds: Array = MEDIA_TYPES, beside_folders: Array = BESIDE) -> String:
	var cache_key := rom_path if kinds == MEDIA_TYPES else rom_path + ("|marquee" if kinds == MARQUEE_TYPES else "|cover")
	if found.has(cache_key): return found[cache_key]
	var result := ""
	var base := rom_path.get_file().get_basename().to_lower()
	var folder := rom_path.get_base_dir()
	# The console folder and any subfolders below it, as ES-DE mirrors them.
	var relative := ""
	var system_folder := folder
	if not rom_root.is_empty() and folder.begins_with(rom_root):
		var inside := folder.substr(rom_root.length()).trim_prefix("/").trim_prefix("\\")
		var parts := inside.replace("\\", "/").split("/", false)
		if not parts.is_empty():
			system_folder = rom_root.path_join(parts[0])
			relative = "/".join(parts.slice(1))
	var system := system_folder.get_file()
	for root in media_roots():
		for kind in kinds:
			result = match_in(root.path_join(system).path_join(kind).path_join(relative), base)
			if result.is_empty() and not relative.is_empty(): result = match_in(root.path_join(system).path_join(kind), base)
			if not result.is_empty(): break
		if not result.is_empty(): break
	if result.is_empty() and kinds != MARQUEE_TYPES:
		# Art downloaded on request is a flat front cover, fine for both uses (not a marquee).
		result = match_in(ProjectSettings.globalize_path("user://boxart").path_join(system), base)
	elif result.is_empty():
		# A downloaded logo (arcade games) lights the cabinet's marquee.
		result = match_in(ProjectSettings.globalize_path("user://boxart").path_join(system).path_join("marquees"), base)
	if result.is_empty():
		for beside in beside_folders:
			result = match_in(folder.path_join(beside), base)
			if result.is_empty(): result = match_in(folder.path_join(beside), base + "-image")
			if not result.is_empty(): break
	found[cache_key] = result
	return result

## The art as a texture, or null until it has loaded (art_ready follows).
func texture(rom_path: String) -> Texture2D:
	return _request(rom_path, rom_path, find(rom_path), MAX_HEIGHT)

## A flat front cover, larger, for the box on the table; null until it has
## loaded (cover_ready follows) or when the scrapes have none.
func cover(rom_path: String) -> Texture2D:
	return _request(rom_path + "|cover", rom_path, find(rom_path, COVER_TYPES, COVER_BESIDE), COVER_HEIGHT)

## The game's marquee from the scrapes; null until it has loaded (marquee_ready
## follows) or when there is none. Downloaded box art has no marquees.
func marquee(rom_path: String) -> Texture2D:
	return _request(rom_path + "|marquee", rom_path, find(rom_path, MARQUEE_TYPES, MARQUEE_BESIDE), MARQUEE_HEIGHT)

func _request(key: String, rom_path: String, file: String, height: int) -> Texture2D:
	if textures.has(key): return textures[key]
	if file.is_empty(): return null
	textures[key] = null
	queue.append([key, rom_path, file, height])
	_next()
	return null

func _next() -> void:
	if queue.is_empty() or (thread != null and thread.is_alive()): return
	if thread != null: thread.wait_to_finish()
	thread = Thread.new()
	var job: Array = queue.pop_front()
	thread.start(_load.bind(job))

## On the loading thread: decode and shrink one image, with mipmaps for the
## table cover, which is seen at an angle.
func _load(job: Array) -> void:
	var height: int = job[3]
	var image := Image.load_from_file(job[2])
	if image != null and image.get_height() > height:
		image.resize(maxi(1, image.get_width() * height / image.get_height()), height, Image.INTERPOLATE_BILINEAR)
	if image != null and height in [COVER_HEIGHT, MARQUEE_HEIGHT]: image.generate_mipmaps()
	_loaded.call_deferred(job, image)

func _loaded(job: Array, image: Image) -> void:
	var art: Texture2D = ImageTexture.create_from_image(image) if image != null and not image.is_empty() else null
	textures[job[0]] = art
	texture_order.append(job[0])
	while texture_order.size() > MAX_TEXTURES: textures.erase(texture_order.pop_front())
	if str(job[0]).ends_with("|cover"): cover_ready.emit(job[1], art)
	elif str(job[0]).ends_with("|marquee"): marquee_ready.emit(job[1], art)
	else: art_ready.emit(job[1], art)
	_next()

func _exit_tree() -> void:
	queue.clear()
	if thread != null: thread.wait_to_finish()
