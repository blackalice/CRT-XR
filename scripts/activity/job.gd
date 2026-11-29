extends RefCounted
## One thing CRT XR is fetching or making in the background: a game from RomM,
## a YouTube video, box art, a tool update. Whatever does the work keeps its own
## logic and reports here; jobs.gd lists every job and the menu draws them all
## the same way (Activity, the header chip, the pause menu).
##
## kind: "wanted" (someone is waiting for it: runs even during a game),
##       "background" (gives way to a game), or
##       "quiet" (small upkeep: shown while running or failed, not kept in history
##       unless it made something).
## state: queued, running, waiting (with a reason), done, failed, stopped.

var registry: Node
var id := 0
var title := ""
var source := ""
var kind := "background"
var state := "queued"
## One line under the title: "PlayStation · 312 of 690 MB", "14 games left".
var detail := ""
## Why it waits or failed, in words.
var reason := ""
var received := 0
var total := 0
## What A does once it's done: {"game": path} | {"video": path} | {"page": name}, or {}.
var opens: Dictionary = {}
## Called when the player stops it (Y). Without one it can't be stopped.
var stop_handler := Callable()
## Called when the player retries a failed job (A).
var retry_handler := Callable()
## A quiet job that made something (an update found) is kept in history.
var keep := false
var started := 0

func progress(now: int, of: int = -1, line := "") -> void:
	received = now
	if of >= 0: total = of
	if not line.is_empty(): detail = line
	if state != "running": state = "running"; reason = ""; registry.updated(self)
	else: registry.report_progress(self)

func running(line := "") -> void:
	state = "running"
	reason = ""
	if not line.is_empty(): detail = line
	registry.updated(self)

func describe(line: String) -> void:
	if line == detail: return
	detail = line
	registry.report_progress(self)

func waiting(why: String) -> void:
	state = "waiting"
	reason = why
	registry.updated(self)

func done(line := "", made: Dictionary = {}) -> void:
	state = "done"
	reason = ""
	if not line.is_empty(): detail = line
	if not made.is_empty(): opens = made
	registry.updated(self)

func failed(why: String, retry := Callable()) -> void:
	state = "failed"
	reason = why
	if retry.is_valid(): retry_handler = retry
	registry.updated(self)

func stopped(line := "") -> void:
	state = "stopped"
	if not line.is_empty(): reason = line
	registry.updated(self)

func finished() -> bool:
	return state in ["done", "stopped"]

## 0..1, or -1 when the size isn't known.
func fraction() -> float:
	return clampf(float(received) / float(total), 0.0, 1.0) if total > 0 else -1.0

func can_stop() -> bool:
	return stop_handler.is_valid() and state in ["queued", "running", "waiting"]

## What is kept once it ends: plain data, saved across restarts.
func record() -> Dictionary:
	var kept := {}
	for key in opens:
		if opens[key] is String: kept[key] = opens[key]
	return {"title": title, "source": source, "state": state, "detail": detail, "reason": reason, "opens": kept,
		"time": int(Time.get_unix_time_from_system())}
