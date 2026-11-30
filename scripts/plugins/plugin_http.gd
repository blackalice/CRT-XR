extends Node
## Small HTTP helper for plugins: at most MAX_ACTIVE requests at once, text and
## image fetches as coroutines, and a disk cache for pictures. Nothing blocks
## the main thread.
const MAX_ACTIVE := 4
const IMAGE_CACHE := "user://plugin_data/images"
## Thumbnails are trimmed to this, oldest first, so the cache can't grow forever.
const IMAGE_LIMIT := 500 * 1024 * 1024
## New pictures between trims.
const PRUNE_EVERY := 50
var images_written := 0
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

## Any method with headers and a body: {ok, code, body, text, json, headers}.
## `json` is the parsed body or null. ok is false for transport errors and codes
## of 400 and up; the body is still returned so a plugin can read the server's reason.
func send(method: int, url: String, headers: PackedStringArray = PackedStringArray(), body := "", timeout := 20.0) -> Dictionary:
	while active >= MAX_ACTIVE: await get_tree().process_frame
	active += 1
	var request := HTTPRequest.new()
	request.timeout = timeout
	request.use_threads = true
	request.max_redirects = 5
	add_child(request)
	var all := PackedStringArray(["User-Agent: CRT-XR"])
	all.append_array(headers)
	var error := request.request(url, all, method, body)
	var result := {"ok": false, "code": 0, "body": PackedByteArray(), "text": "", "json": null, "headers": PackedStringArray()}
	if error == OK:
		var done: Array = await request.request_completed
		var bytes: PackedByteArray = done[3]
		var text := bytes.get_string_from_utf8()
		result = {"ok": done[0] == HTTPRequest.RESULT_SUCCESS and int(done[1]) > 0 and int(done[1]) < 400, "code": int(done[1]), "body": bytes, "text": text,
			"json": JSON.parse_string(text) if not text.is_empty() else null, "headers": done[2]}
	request.queue_free()
	active -= 1
	return result

## Downloads currently running, by destination: {request, cancelled}.
var downloads: Dictionary = {}

## Streams `url` to disk (never held in memory, so multi-gigabyte discs are fine):
## writes `dest`.part and renames it to `dest` when the whole body arrived.
## {ok, code, path, message, kind}. Downloads run outside the MAX_ACTIVE pool so a
## long one never blocks pages. cancel_download(dest) ends one early.
func download(url: String, dest: String, headers: PackedStringArray = PackedStringArray()) -> Dictionary:
	var part := dest + ".part"
	DirAccess.make_dir_recursive_absolute(dest.get_base_dir())
	if FileAccess.file_exists(part): DirAccess.remove_absolute(part)
	var request := HTTPRequest.new()
	request.use_threads = true
	request.max_redirects = 5
	request.download_file = part
	request.download_chunk_size = 1 << 20
	add_child(request)
	var entry := {"request": request, "cancelled": false}
	downloads[dest] = entry
	var all := PackedStringArray(["User-Agent: CRT-XR"])
	all.append_array(headers)
	# kind: "ok", "cancelled", "storage" (the file could not be written: a full or
	# missing drive), "network" (the connection failed or dropped) or "server".
	var result := {"ok": false, "code": 0, "path": dest, "message": "", "kind": "server"}
	var error := request.request(url, all)
	if error != OK: result.message = "Could not start the download (error %d)" % error
	else:
		var done: Array = await request.request_completed
		result.code = int(done[1])
		var outcome := int(done[0])
		if entry.cancelled:
			result.message = "Cancelled"
			result.kind = "cancelled"
		elif outcome in [HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR]:
			result.message = "Could not write %s (is the drive full or missing?)" % dest.get_file()
			result.kind = "storage"
		elif outcome != HTTPRequest.RESULT_SUCCESS:
			result.message = "The connection failed (error %d)" % outcome
			result.kind = "network"
		elif result.code >= 400 or result.code == 0: result.message = "The server answered %d" % result.code
		else:
			result.ok = true
			result.kind = "ok"
	downloads.erase(dest)
	request.queue_free()
	if result.ok:
		if FileAccess.file_exists(dest): DirAccess.remove_absolute(dest)
		if DirAccess.rename_absolute(part, dest) != OK:
			result.ok = false
			result.kind = "storage"
			result.message = "Could not save %s" % dest.get_file()
	if not result.ok and FileAccess.file_exists(part): DirAccess.remove_absolute(part)
	return result

## Waits until a downloaded file is really on the disk, not just in memory. Linux
## keeps written data in memory and writes it out in the background; an SD card
## takes about a minute for 1.5 GB, and anything else reading the card meanwhile
## can stall for seconds. Flushing here (on a worker thread) means a game is
## only "done" once it is safely written, before anyone plays it or pulls the
## card. Windows writes through on its own: nothing to wait for there.
func flush_to_disk(path: String) -> void:
	if OS.get_name() == "Windows" or not FileAccess.file_exists(path): return
	var task := WorkerThreadPool.add_task(func(): OS.execute("sync", [path]))
	while not WorkerThreadPool.is_task_completed(task): await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)

## [received, total] bytes of a running download; total is -1 while unknown.
func download_progress(dest: String) -> Array:
	var entry: Dictionary = downloads.get(dest, {})
	if entry.is_empty(): return [0, -1]
	var request: HTTPRequest = entry.request
	return [request.get_downloaded_bytes(), request.get_body_size()]

func cancel_download(dest: String) -> void:
	var entry: Dictionary = downloads.get(dest, {})
	if entry.is_empty(): return
	entry.cancelled = true
	var request: HTTPRequest = entry.request
	request.cancel_request()
	# cancel_request() emits nothing: finish the waiting coroutine ourselves.
	request.request_completed.emit(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray())

## Pictures are fetched in the order they were asked for (a list asks top to bottom, so
## the newest comes first), with their own pool so text fetches never hold them up.
const MAX_IMAGES := 6
var image_active := 0
var image_queue: Array = []
var image_batch := 0

## A new page is on screen: pictures still waiting for an older page are dropped.
func new_image_batch() -> void:
	image_batch += 1
	for request in image_queue.duplicate():
		if request.batch != image_batch:
			image_queue.erase(request)
			request.signal_done.emit(null)

func image_cached(url: String) -> bool:
	return FileAccess.file_exists(IMAGE_CACHE.path_join(url.md5_text() + ".img"))

## A picture from the cache or the network, or null (also when its page was left first).
func fetch_image(url: String) -> Texture2D:
	var cached := IMAGE_CACHE.path_join(url.md5_text() + ".img")
	if not FileAccess.file_exists(cached):
		var request := ImageRequest.new()
		request.batch = image_batch
		image_queue.append(request)
		pump_images()
		var turn = await request.go_or_drop
		if turn == null: return null
		var result := await fetch(url)
		image_active -= 1
		pump_images()
		if not result.ok: return null
		# Only a real picture is kept (a captive portal answers with a web page),
		# written beside then swapped in.
		if decoded(result.body) == null: return null
		DirAccess.make_dir_recursive_absolute(IMAGE_CACHE)
		var file := FileAccess.open(cached + ".part", FileAccess.WRITE)
		if file != null:
			file.store_buffer(result.body)
			file.close()
			DirAccess.rename_absolute(cached + ".part", cached)
			images_written += 1
			var owner_host: Node = get_parent()
			if images_written % PRUNE_EVERY == 0 and owner_host != null and owner_host.get("storage") != null: owner_host.storage.prune_later(IMAGE_CACHE, IMAGE_LIMIT)
	var image := decoded(FileAccess.get_file_as_bytes(cached))
	if image == null:
		# A file that won't decode (from before this check) is fetched again next time.
		DirAccess.remove_absolute(cached)
		return null
	return ImageTexture.create_from_image(image)

static func decoded(bytes: PackedByteArray) -> Image:
	if bytes.is_empty(): return null
	var image := Image.new()
	if image.load_jpg_from_buffer(bytes) != OK and image.load_png_from_buffer(bytes) != OK and image.load_webp_from_buffer(bytes) != OK: return null
	return image

class ImageRequest extends RefCounted:
	signal go_or_drop(turn)
	signal signal_done(turn)
	var batch := 0
	func _init() -> void:
		signal_done.connect(func(turn): go_or_drop.emit(turn))

func pump_images() -> void:
	while image_active < MAX_IMAGES and not image_queue.is_empty():
		var request: ImageRequest = image_queue.pop_front()
		image_active += 1
		request.go_or_drop.emit.call_deferred(true)
