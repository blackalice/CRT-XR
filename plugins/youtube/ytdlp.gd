extends RefCounted
## Runs yt-dlp without blocking the room. Each run is a Job on its own thread
## that reads the process's output; the main thread awaits `finished` or kills
## the process. Finds yt-dlp in the plugin's data folder first, then the PATH.
const RELEASES := "https://github.com/yt-dlp/yt-dlp/releases/latest/download/"

class Job extends RefCounted:
	signal finished
	signal line(text: String)
	var pid := -1
	var lines: PackedStringArray = []
	var errors := ""
	var exit_code := -1
	var cancelled := false
	var done := false
	var thread: Thread

	func start(binary: String, args: PackedStringArray) -> void:
		thread = Thread.new()
		thread.start(work.bind(binary, args))

	func work(binary: String, args: PackedStringArray) -> void:
		var process := OS.execute_with_pipe(binary, args, true)
		if process.is_empty():
			call_deferred("complete", -2)
			return
		pid = int(process.pid)
		var out: FileAccess = process.stdio
		var err: FileAccess = process.stderr
		while true:
			var text := out.get_line()
			if not text.is_empty():
				lines.append(text)
				call_deferred("emit_line", text)
			elif not OS.is_process_running(pid): break
			else: OS.delay_msec(15)
		errors = err.get_as_text()
		call_deferred("complete", OS.get_process_exit_code(pid))

	func emit_line(text: String) -> void:
		line.emit(text)

	func complete(code: int) -> void:
		exit_code = code
		done = true
		if thread != null: thread.wait_to_finish()
		finished.emit()

	func output() -> String:
		return "\n".join(lines)

	func cancel() -> void:
		cancelled = true
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)

var data_dir := ""
var binary := ""
var version := ""
var checked := false
var jobs: Array = []

func _init(plugin_data_dir: String) -> void:
	data_dir = plugin_data_dir

static func executable_name() -> String:
	return "yt-dlp.exe" if OS.get_name() == "Windows" else "yt-dlp"

func local_path() -> String:
	return ProjectSettings.globalize_path(data_dir.path_join("bin").path_join(executable_name()))

## Runs yt-dlp with `args`; returns the Job (await job.finished).
func run(args: Array) -> Job:
	var job := Job.new()
	jobs.append(job)
	job.finished.connect(func(): jobs.erase(job))
	job.start(binary if not binary.is_empty() else executable_name(), PackedStringArray(args))
	return job

## A look for yt-dlp is under way; callers meanwhile wait for its answer
## rather than being told it's missing.
var locating := false
signal located

## Finds a working yt-dlp and its version (awaitable; cached).
func locate(force := false) -> bool:
	if locating:
		await located
		return not binary.is_empty()
	if checked and not force: return not binary.is_empty()
	checked = true
	locating = true
	var found := await _find()
	locating = false
	located.emit()
	return found

func _find() -> bool:
	binary = ""; version = ""
	var candidates: Array = []
	var override := OS.get_environment("CRT_XR_YTDLP")
	if not override.is_empty(): candidates.append(override)
	if FileAccess.file_exists(local_path()): candidates.append(local_path())
	candidates.append(executable_name())
	for candidate in candidates:
		var job := Job.new()
		job.start(str(candidate), PackedStringArray(["--version"]))
		await job.finished
		if job.exit_code == 0 and not job.lines.is_empty():
			binary = str(candidate); version = job.lines[0].strip_edges()
			return true
	return false

func cancel_all() -> void:
	for job in jobs.duplicate(): job.cancel()

## The standalone build for this system, or "" where none is published.
static func asset_name() -> String:
	match OS.get_name():
		"Windows": return "yt-dlp.exe"
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			return "yt-dlp_linux_aarch64" if Engine.get_architecture_name() == "arm64" else "yt-dlp_linux"
	return ""

## Downloads the standalone yt-dlp into the plugin's folder after checking it
## against the release's published SHA-256 list. {ok, message}.
func install(http: Node) -> Dictionary:
	var asset := asset_name()
	if asset.is_empty(): return {"ok": false, "message": "There is no yt-dlp download for this system. Install yt-dlp with your package manager."}
	var sums: Dictionary = await http.fetch_text(RELEASES + "SHA2-256SUMS", 30.0)
	if not sums.ok: return {"ok": false, "message": "Could not reach github.com to check yt-dlp."}
	var expected := ""
	for text in str(sums.text).split("\n"):
		var parts := text.strip_edges().split(" ", false)
		if parts.size() >= 2 and parts[parts.size() - 1].trim_prefix("*") == asset: expected = parts[0].to_lower()
	if expected.is_empty(): return {"ok": false, "message": "yt-dlp's checksum list has no entry for %s." % asset}
	var download: Dictionary = await http.fetch(RELEASES + asset, 300.0)
	if not download.ok or (download.body as PackedByteArray).size() < 1000000: return {"ok": false, "message": "The yt-dlp download failed. Check the connection and try again."}
	var bytes: PackedByteArray = download.body
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	if context.finish().hex_encode() != expected: return {"ok": false, "message": "The downloaded yt-dlp did not match its published checksum, so it was discarded."}
	DirAccess.make_dir_recursive_absolute(data_dir.path_join("bin"))
	var target := local_path()
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null: return {"ok": false, "message": "Could not save yt-dlp. Check that user storage is writable."}
	file.store_buffer(bytes)
	file.close()
	if OS.get_name() != "Windows": OS.execute("chmod", PackedStringArray(["+x", target]))
	checked = false
	var found: bool = await locate(true)
	return {"ok": found, "message": ("yt-dlp %s ready." % version) if found else "yt-dlp was saved but would not start."}
