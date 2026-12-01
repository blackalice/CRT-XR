extends RefCounted
## A dated log of play, kept only on this device: what was played on which day.
## The play history keeps one running total per game; the diary keeps the
## sessions, so weeks, months and years can be told apart.
##
## One file per year, `user://diary/<year>.jsonl`, appended to and never
## rewritten. A session's first line names the game; each later flush of the
## play clock adds a short line with its seconds:
##   {"id":"1796400000-3fa2c1d0","start":1796400000,"off":60,"hash":"…","system":"snes","path":"…","title":"…","s":60}
##   {"id":"1796400000-3fa2c1d0","s":60}
## A crash loses only what the play clock had not flushed. Read once into
## memory; the menus read the sessions, never the files.

const DAY := 86400
const MONTHS := ["January","February","March","April","May","June","July","August","September","October","November","December"]
var dir := "user://diary"
## id → {start, off, hash, system, path, title, seconds}
var sessions: Dictionary = {}
var loaded := false
## The session the play clock is adding to, until the game changes.
var open_id := ""
var open_file := ""

func read() -> void:
	sessions = {}
	open_id = ""; open_file = ""
	loaded = true
	var folder := DirAccess.open(dir)
	if folder == null: return
	for name in folder.get_files():
		if not name.ends_with(".jsonl"): continue
		var file := FileAccess.open(dir.path_join(name), FileAccess.READ)
		if file == null: continue
		var parser := JSON.new()
		while not file.eof_reached():
			var line := file.get_line().strip_edges()
			# A line cut short by a crash is skipped quietly.
			if line.is_empty() or parser.parse(line) != OK: continue
			if parser.data is Dictionary: take(parser.data)

## Folds one line into the sessions; lines that make no sense are skipped.
func take(row: Dictionary) -> void:
	var id := str(row.get("id", ""))
	var seconds := int(row.get("s", 0)) if (row.get("s") is float or row.get("s") is int) else 0
	if id.is_empty() or seconds <= 0: return
	if row.has("hash"):
		if sessions.has(id): sessions[id].seconds += seconds; return
		sessions[id] = {"start": int(row.get("start", 0)), "off": int(row.get("off", 0)), "hash": str(row.hash),
			"system": str(row.get("system", "")), "path": str(row.get("path", "")), "title": str(row.get("title", "")), "seconds": seconds}
	elif sessions.has(id): sessions[id].seconds += seconds

## Adds play to the game's open session, starting one for a new game.
## `game` holds hash, system, path and title. Kept in memory when the file
## can't be written.
func record(game: Dictionary, seconds: int, now := 0) -> bool:
	if seconds <= 0 or str(game.get("hash", "")).is_empty(): return true
	if not loaded: read()
	if now <= 0: now = int(Time.get_unix_time_from_system())
	if not open_id.is_empty() and sessions.has(open_id) and sessions[open_id].hash == str(game.hash):
		sessions[open_id].seconds += seconds
		return append(open_file, {"id": open_id, "s": seconds})
	var start := now - seconds
	var off := local_offset()
	open_id = "%d-%s" % [start, str(game.hash).sha256_text().left(8)]
	open_file = dir.path_join("%d.jsonl" % int(Time.get_datetime_dict_from_unix_time(start + off * 60).year))
	var row := {"id": open_id, "start": start, "off": off, "hash": str(game.hash), "system": str(game.get("system", "")),
		"path": str(game.get("path", "")), "title": str(game.get("title", "")), "s": seconds}
	take(row)
	return append(open_file, row)

## The next play starts a new session.
func end() -> void:
	open_id = ""; open_file = ""

func append(file: String, row: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var handle := FileAccess.open(file, FileAccess.READ_WRITE) if FileAccess.file_exists(file) else FileAccess.open(file, FileAccess.WRITE)
	if handle == null: return false
	handle.seek_end()
	handle.store_line(JSON.stringify(row))
	handle.close()
	return true

## Deletes the diary. Play totals, Recent and Favourites are kept.
func clear() -> bool:
	var ok := true
	var folder := DirAccess.open(dir)
	if folder != null:
		for name in folder.get_files():
			if name.ends_with(".jsonl") and DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(name))) != OK: ok = false
	sessions = {}
	end()
	return ok

## A renamed file keeps its diary (it's keyed by content, not by name).
func move_path(from: String, to: String) -> void:
	for id in sessions:
		if sessions[id].path == from: sessions[id].path = to

func is_empty() -> bool:
	if not loaded: read()
	return sessions.is_empty()

## Minutes ahead of UTC on this device now.
static func local_offset() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0))

## A local day number: days since 1 January 1970 where the session was played.
static func day_of(unix: int, offset_minutes: int) -> int:
	return floori(float(unix + offset_minutes * 60) / DAY)

static func today(now := 0) -> int:
	if now <= 0: now = int(Time.get_unix_time_from_system())
	return day_of(now, local_offset())

static func date_of(day: int) -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(day * DAY)

static func day_of_date(year: int, month: int, date: int) -> int:
	return int(Time.get_unix_time_from_datetime_dict({"year": year, "month": month, "day": date, "hour": 0, "minute": 0, "second": 0})) / DAY

## Monday is 0. 1 January 1970 was a Thursday.
static func weekday(day: int) -> int:
	return posmod(day + 3, 7)

## A stretch of days: view is "week", "month" or "year"; step 0 is the one
## holding `on`, -1 the one before. Returns {first, last, label}.
static func period(view: String, step: int, on: int) -> Dictionary:
	match view:
		"month":
			var date := date_of(on)
			var months: int = int(date.year) * 12 + int(date.month) - 1 + step
			var year := months / 12; var month := months % 12 + 1
			var first := day_of_date(year, month, 1)
			var next := day_of_date(year + (1 if month == 12 else 0), 1 if month == 12 else month + 1, 1)
			return {"first": first, "last": next - 1, "label": "%s %d" % [MONTHS[month - 1], year]}
		"year":
			var year: int = int(date_of(on).year) + step
			return {"first": day_of_date(year, 1, 1), "last": day_of_date(year + 1, 1, 1) - 1, "label": str(year)}
	var monday := on - weekday(on) + step * 7
	var date := date_of(monday)
	return {"first": monday, "last": monday + 6, "label": "Week of %d %s" % [int(date.day), MONTHS[int(date.month) - 1]]}

## Play between two local days, inclusive: total seconds, seconds per day,
## and per game (by hash) its seconds, sessions, latest path, title and system.
func summary(first: int, last: int) -> Dictionary:
	if not loaded: read()
	var result := {"seconds": 0, "days": {}, "games": {}, "sessions": 0}
	for id in sessions:
		var session: Dictionary = sessions[id]
		var day := day_of(int(session.start), int(session.off))
		if day < first or day > last: continue
		result.seconds += int(session.seconds)
		result.sessions += 1
		result.days[day] = int(result.days.get(day, 0)) + int(session.seconds)
		var game: Dictionary = result.games.get(session.hash, {"seconds": 0, "sessions": 0, "start": 0})
		game.seconds = int(game.seconds) + int(session.seconds)
		game.sessions = int(game.sessions) + 1
		if int(session.start) >= int(game.start):
			game.start = int(session.start); game.path = session.path; game.title = session.title; game.system = session.system
		result.games[session.hash] = game
	return result

## The games of a summary, longest played first.
static func ranked(summary: Dictionary) -> Array:
	var keys: Array = summary.games.keys()
	keys.sort_custom(func(a, b): return int(summary.games[a].seconds) > int(summary.games[b].seconds) if int(summary.games[a].seconds) != int(summary.games[b].seconds) else str(a) < str(b))
	return keys

## Days in a row with play, ending today (or yesterday, when today has none yet).
func streak(on := 0) -> int:
	if not loaded: read()
	if on == 0: on = today()
	var played := {}
	for id in sessions: played[day_of(int(sessions[id].start), int(sessions[id].off))] = true
	var day := on if played.has(on) else on - 1
	var count := 0
	while played.has(day): count += 1; day -= 1
	return count

## The diary's record of one game, found by its latest path:
## {hash, first (unix), sessions, seconds}, or {} when it has none.
func game_record(path: String) -> Dictionary:
	if not loaded: read()
	var hash := ""
	var latest := -1
	for id in sessions:
		if sessions[id].path == path and int(sessions[id].start) > latest: latest = int(sessions[id].start); hash = sessions[id].hash
	if hash.is_empty(): return {}
	var record := {"hash": hash, "first": 0, "sessions": 0, "seconds": 0}
	for id in sessions:
		var session: Dictionary = sessions[id]
		if session.hash != hash: continue
		record.sessions += 1; record.seconds += int(session.seconds)
		if record.first == 0 or int(session.start) < record.first: record.first = int(session.start)
	return record
