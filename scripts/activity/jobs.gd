extends Node
## Everything CRT XR is fetching or making, in one list: RomM games, YouTube
## videos, box art, FFmpeg, yt-dlp, update checks. Features and plugins keep
## their own logic and report a job here (start(), then the job's methods); the
## menu draws every job the same way: the Activity page, the chip beside the
## clock, and "While you played" on a game's pause menu.
##
## Rules every job follows:
## - Background jobs give way to a game (busy()); their owners hold their work.
##   Videos are light enough that nothing waits for them.
## - Nothing appears over a game: notify() holds notices until the pause menu.
## - Finished jobs are kept (the last HISTORY_LIMIT, across restarts); failed
##   ones stay listed under "Needs you" until retried or dismissed.
signal changed
## A job's progress or detail moved; rows update in place, nothing is rebuilt.
signal moved(job)
const Job = preload("res://scripts/activity/job.gd")
const HISTORY_PATH := "user://activity.json"
## Games a source added (path -> time) until they are first played: Recently added, and NEW.
const ARRIVALS_PATH := "user://arrivals.json"
const ARRIVALS_LIMIT := 50
const HISTORY_LIMIT := 20
## The main scene (for busy() and notices); null in tests that don't need it.
var host: Node
## Jobs that are queued, running, waiting or failed.
var active: Array = []
## Ended jobs, newest first: [Job.record()].
var history: Array = []
## Notices kept while a game played: [{text, time}], shown on its pause menu.
var held: Array = []
var serial := 0
var loaded := false
var arrivals: Dictionary = {}

func _ready() -> void:
	load_history()

## A new job. spec: {title, source, kind?, detail?, stop?: Callable, opens?}.
func start(spec: Dictionary) -> Job:
	serial += 1
	var job := Job.new()
	job.registry = self
	job.id = serial
	job.title = str(spec.get("title", "Working"))
	job.source = str(spec.get("source", ""))
	job.kind = str(spec.get("kind", "background"))
	job.detail = str(spec.get("detail", ""))
	job.state = str(spec.get("state", "queued"))
	job.started = int(Time.get_unix_time_from_system())
	if spec.get("stop") is Callable: job.stop_handler = spec.stop
	if spec.get("opens") is Dictionary: job.opens = spec.opens
	active.append(job)
	changed.emit()
	return job

func updated(job: Job) -> void:
	if job.finished() and job in active:
		active.erase(job)
		if job.kind != "quiet" or job.keep: remember(job.record())
	changed.emit()

func report_progress(job: Job) -> void:
	moved.emit(job)

## The player stopped a job (Y on its row).
func stop(job: Job) -> bool:
	if not job.can_stop(): return false
	job.stop_handler.call()
	return true

## The player retried a failed job (A on its row). Its owner runs it again.
func retry(job: Job) -> bool:
	if job.state != "failed" or not job.retry_handler.is_valid(): return false
	active.erase(job)
	changed.emit()
	job.retry_handler.call()
	return true

## Drops a job without a trace: its owner will start it again (a plugin switched
## off, a pairing forgotten), so it is neither finished nor failed.
func discard(job: Job) -> void:
	if not job in active: return
	active.erase(job)
	changed.emit()

## Ended jobs from one source, newest first (a plugin's own page lists these).
func history_of(source: String) -> Array:
	return history.filter(func(entry): return str(entry.get("source", "")) == source)

func forget_source(source: String) -> void:
	history = history.filter(func(entry): return str(entry.get("source", "")) != source)
	save_history()
	changed.emit()

## A failed job the player has seen: it leaves "Needs you" for the history.
func dismiss(job: Job) -> void:
	if not job in active: return
	active.erase(job)
	remember(job.record())
	changed.emit()

func remember(record: Dictionary) -> void:
	history.push_front(record)
	if history.size() > HISTORY_LIMIT: history.resize(HISTORY_LIMIT)
	save_history()

func clear_history() -> void:
	history.clear()
	save_history()
	changed.emit()

## Jobs needing the player: failed and not yet dismissed.
func attention() -> Array:
	return active.filter(func(job): return job.state == "failed")

## Jobs still under way: queued, running or waiting.
func under_way() -> Array:
	return active.filter(func(job): return job.state in ["queued", "running", "waiting"])

## Jobs to show in the chip and lists, leaving quiet upkeep out unless it failed.
func visible_jobs() -> Array:
	return active.filter(func(job): return job.kind != "quiet" or job.state == "failed")

## The chip beside the clock: "" when there's nothing to show.
func chip_text() -> String:
	var problems := attention().size()
	if problems > 0: return "! %d" % problems
	var going: Array = under_way().filter(func(job): return job.kind != "quiet")
	if going.is_empty(): return ""
	var lead: Job = null
	for job in going:
		if job.state == "running": lead = job; break
	if busy() and going.all(func(job): return job.kind != "wanted"): return "▼ %d · paused" % going.size()
	if lead != null and lead.fraction() >= 0.0: return "▼ %d · %d%%" % [going.size(), int(lead.fraction() * 100.0)]
	return "▼ %d" % going.size()

## A game is loaded (playing, or paused under the menu): background work waits.
## Videos don't count: decoding is far lighter than emulation.
func busy() -> bool:
	if host == null: return false
	var emulator = host.get("emulator")
	return emulator != null and bool(emulator.get("loaded"))

## A notice from a job: shown now, or kept for the pause menu while a game is loaded.
func notify(text: String) -> void:
	if text.is_empty(): return
	if busy():
		held.append({"text": text, "time": int(Time.get_unix_time_from_system())})
		changed.emit()
		return
	if host != null and host.has_method("show_notice"): host.show_notice(text)

## The pause menu showed "While you played": those notices have been seen.
func clear_held() -> void:
	if held.is_empty(): return
	held.clear()
	changed.emit()

## A source added a game to the library (not one already there).
func arrived(path: String) -> void:
	if path.is_empty(): return
	arrivals[path] = int(Time.get_unix_time_from_system())
	if arrivals.size() > ARRIVALS_LIMIT:
		var oldest: Array = arrivals.keys()
		oldest.sort_custom(func(a, b): return int(arrivals[a]) < int(arrivals[b]))
		for key in oldest.slice(0, arrivals.size() - ARRIVALS_LIMIT): arrivals.erase(key)
	save_arrivals()

## The game was started: it isn't new any more.
func played(path: String) -> void:
	if arrivals.erase(path): save_arrivals()

func is_new(path: String) -> bool:
	return arrivals.has(path)

## Arrived games that still exist, newest first.
func recently_added() -> Array:
	var paths: Array = arrivals.keys().filter(func(path): return FileAccess.file_exists(str(path)))
	paths.sort_custom(func(a, b): return int(arrivals[a]) > int(arrivals[b]))
	return paths

func save_arrivals() -> void:
	var file := FileAccess.open(ARRIVALS_PATH, FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(arrivals))
	file.close()

func load_history() -> void:
	if loaded: return
	loaded = true
	if FileAccess.file_exists(ARRIVALS_PATH):
		var kept = JSON.parse_string(FileAccess.get_file_as_string(ARRIVALS_PATH))
		if kept is Dictionary: arrivals = kept
	if not FileAccess.file_exists(HISTORY_PATH): return
	var saved = JSON.parse_string(FileAccess.get_file_as_string(HISTORY_PATH))
	if saved is Array: history = saved.filter(func(entry): return entry is Dictionary).slice(0, HISTORY_LIMIT)

func save_history() -> void:
	var file := FileAccess.open(HISTORY_PATH + ".new", FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(history, "\t"))
	file.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(HISTORY_PATH + ".new"), ProjectSettings.globalize_path(HISTORY_PATH))

## "2 min ago", "Yesterday", "3 days ago" for a history entry.
static func ago(time: int) -> String:
	var seconds := int(Time.get_unix_time_from_system()) - time
	if seconds < 90: return "Just now"
	if seconds < 3600: return "%d min ago" % (seconds / 60)
	if seconds < 86400: return "%d h ago" % (seconds / 3600)
	if seconds < 172800: return "Yesterday"
	return "%d days ago" % (seconds / 86400)
