extends Node
## Everything CRT XR keeps that can be made again (caches), with a size, an
## optional limit and Clear, for the Storage page. Built-in caches are declared
## by the plugin host; plugins declare theirs with api.cache(). Games, saves and
## settings are never caches. Sizes are measured, and caches over their limit
## pruned oldest-first, on worker threads: a large folder on the Deck's SD card
## must never hold up a frame.
signal measured
## [{id, title, path, limit, note, source, busy_check: Callable, cleared: Callable}]
var caches: Array = []
## id -> bytes, once measured.
var sizes: Dictionary = {}
var measuring := false
## Worker tasks to wait for once they finish (a task must be waited to be freed).
var tasks: Array = []

func declare(id: String, spec: Dictionary) -> void:
	for cache in caches:
		if cache.id == id: return
	var entry := {"id": id, "title": str(spec.get("title", id)), "path": str(spec.get("path", "")), "limit": int(spec.get("limit", 0)),
		"note": str(spec.get("note", "")), "source": str(spec.get("source", ""))}
	if spec.get("busy_check") is Callable: entry["busy_check"] = spec.busy_check
	if spec.get("cleared") is Callable: entry["cleared"] = spec.cleared
	caches.append(entry)

func find(id: String) -> Dictionary:
	for cache in caches:
		if cache.id == id: return cache
	return {}

## Measures every cache on a worker thread; `measured` follows on the main thread.
func measure() -> void:
	if measuring: return
	measuring = true
	var paths: Array = caches.map(func(cache): return [cache.id, ProjectSettings.globalize_path(cache.path)])
	var limits: Array = caches.map(func(cache): return [ProjectSettings.globalize_path(cache.path), int(cache.limit)])
	var result := {}
	tasks.append(WorkerThreadPool.add_task(func():
		# A cache over its limit is trimmed first, so the size shown is the one kept.
		for pair in limits:
			if int(pair[1]) > 0: prune(str(pair[0]), int(pair[1]))
		for pair in paths: result[pair[0]] = folder_size(str(pair[1]))
		finish_measure.call_deferred(result)))

func finish_measure(result: Dictionary) -> void:
	sizes = result
	measuring = false
	measured.emit()

## Trims a folder to `limit` bytes, oldest files first, on a worker thread.
func prune_later(path: String, limit: int) -> void:
	var folder := ProjectSettings.globalize_path(path)
	tasks.append(WorkerThreadPool.add_task(func(): prune(folder, limit)))

func _process(_delta: float) -> void:
	for task in tasks.duplicate():
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			tasks.erase(task)

func _exit_tree() -> void:
	for task in tasks: WorkerThreadPool.wait_for_task_completion(task)
	tasks.clear()

## Empties a cache (its folder stays) and measures again.
func clear(id: String) -> bool:
	var cache := find(id)
	if cache.is_empty() or not can_clear(cache): return false
	remove_contents(ProjectSettings.globalize_path(cache.path))
	sizes[id] = 0
	if cache.get("cleared") is Callable: cache.cleared.call()
	measured.emit()
	return true

## A cache in use (unpacked discs while a game plays from them) can't be cleared now.
func can_clear(cache: Dictionary) -> bool:
	return not (cache.get("busy_check") is Callable and cache.busy_check.call())

static func folder_size(path: String) -> int:
	var dir := DirAccess.open(path)
	if dir == null: return 0
	var total := 0
	dir.include_hidden = true
	for name in dir.get_files():
		var file := FileAccess.open(path.path_join(name), FileAccess.READ)
		if file != null: total += file.get_length()
	for name in dir.get_directories():
		total += folder_size(path.path_join(name))
	return total

static func remove_contents(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null: return
	dir.include_hidden = true
	for name in dir.get_files(): DirAccess.remove_absolute(path.path_join(name))
	for name in dir.get_directories():
		remove_contents(path.path_join(name))
		DirAccess.remove_absolute(path.path_join(name))

## Deletes the oldest files under `path` until it holds at most `limit` bytes.
static func prune(path: String, limit: int) -> void:
	var files: Array = []
	collect(path, files)
	var total := 0
	for entry in files: total += int(entry[2])
	if total <= limit: return
	files.sort_custom(func(a, b): return int(a[1]) < int(b[1]))
	for entry in files:
		if total <= limit: break
		if DirAccess.remove_absolute(str(entry[0])) == OK: total -= int(entry[2])

## [path, modified time, size] for every file under `path`.
static func collect(path: String, into: Array) -> void:
	var dir := DirAccess.open(path)
	if dir == null: return
	for name in dir.get_files():
		var file_path := path.path_join(name)
		var file := FileAccess.open(file_path, FileAccess.READ)
		if file == null: continue
		into.append([file_path, FileAccess.get_modified_time(file_path), file.get_length()])
	for name in dir.get_directories(): collect(path.path_join(name), into)

## "512 KB", "500 MB", "4 GB", "2.1 GB": sizes as people say them.
static func size_text(bytes: int) -> String:
	const KB := 1024
	if bytes < KB: return "%d B" % bytes
	if bytes < KB * KB: return "%d KB" % roundi(bytes / float(KB))
	if bytes < KB * KB * KB: return "%d MB" % roundi(bytes / float(KB * KB))
	var gigabytes := bytes / float(KB * KB * KB)
	return ("%d GB" % roundi(gigabytes)) if absf(gigabytes - roundf(gigabytes)) < 0.05 else ("%.1f GB" % gigabytes)

## Free space where `path` lives, or -1 when it can't be read (a removed card).
static func space_left(path: String) -> int:
	if path.is_empty(): return -1
	var dir := DirAccess.open(path)
	return dir.get_space_left() if dir != null else -1
