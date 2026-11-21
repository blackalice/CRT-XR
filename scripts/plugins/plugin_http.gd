extends Node
## Small HTTP helper for plugins: at most MAX_ACTIVE requests at once, text and
## image fetches as coroutines, and a disk cache for pictures. Nothing blocks
## the main thread.
const MAX_ACTIVE := 4
const IMAGE_CACHE := "user://plugin_data/images"
var active := 0

func fetch_text(url: String, timeout := 20.0) -> Dictionary:
	var result := await fetch(url, timeout)
	if result.ok: result["text"] = (result.body as PackedByteArray).get_string_from_utf8()
	return result

## {ok, code, body: PackedByteArray}. Redirects are followed.
func fetch(url: String, timeout := 20.0) -> Dictionary:
	while active >= MAX_ACTIVE: await get_tree().process_frame
	active += 1
	var request := HTTPRequest.new()
	request.timeout = timeout
	# Connections and TLS run off the main thread: hundreds of feed requests must not stall frames.
	request.use_threads = true
	request.max_redirects = 5
	add_child(request)
	var error := request.request(url, PackedStringArray(["User-Agent: Mozilla/5.0 CRT-XR"]))
	var result := {"ok": false, "code": 0, "body": PackedByteArray()}
	if error == OK:
		var done: Array = await request.request_completed
		result = {"ok": done[0] == HTTPRequest.RESULT_SUCCESS and int(done[1]) < 400, "code": int(done[1]), "body": done[3]}
	request.queue_free()
	active -= 1
	return result

## A picture from the cache or the network, or null.
func fetch_image(url: String) -> Texture2D:
	var cached := IMAGE_CACHE.path_join(url.md5_text() + ".img")
	var bytes := PackedByteArray()
	if FileAccess.file_exists(cached): bytes = FileAccess.get_file_as_bytes(cached)
	else:
		var result := await fetch(url)
		if not result.ok: return null
		bytes = result.body
		DirAccess.make_dir_recursive_absolute(IMAGE_CACHE)
		var file := FileAccess.open(cached, FileAccess.WRITE)
		if file != null: file.store_buffer(bytes); file.close()
	var image := Image.new()
	if image.load_jpg_from_buffer(bytes) != OK and image.load_png_from_buffer(bytes) != OK and image.load_webp_from_buffer(bytes) != OK: return null
	return ImageTexture.create_from_image(image)
