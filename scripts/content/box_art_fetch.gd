extends Node
## Optional box art download from the libretro-thumbnails collection, for games
## your own scrapes don't cover. Only runs when you ask (Get box art, or the
## automatic option); needs no account. Matching is by No-Intro / Redump name:
## each game offers a few spellings (its file name, the name identified from
## its contents, GoodTools codes written out) and the first the collection has
## is kept. Art is saved in CRT XR's own folder (user://boxart/<console
## folder>/<ROM name>.png), never beside your ROMs. Games the collection
## doesn't have are remembered, so they aren't asked for again every time.
##
## When libretro's server doesn't answer for a file it certainly has (checked
## once per session, before the first request), the same collection is read
## from libretro's GitHub repositories instead (one per list, spaces as "_").
##
## Arcade games also get a logo for the arcade cabinet's lit marquee, from the
## MAME list's Named_Logos ("metadata": {"logos"}), matched by the game's title
## from FinalBurn Neo's list, then its parent's. Saved under
## user://boxart/<console folder>/marquees/. An arcade game the collection has
## no cover (flyer) for gets its title screen (Named_Titles) as its cover.
##
## Politeness towards libretro's server: one request at a time with a short
## gap between them, a User-Agent naming CRT XR, the server's Retry-After obeyed
## on 429 or 503 (and the run stopped if it keeps asking), no other spellings
## tried after a server error, and at most SESSION_LIMIT requests per session,
## so a large first fetch is spread over a few sessions.

signal progress(done: int, total: int, found: int)
signal finished(found: int, missing: int)
## The run is waiting for `hold` (a game is loaded), or carries on again.
signal paused(waiting: bool)

const BASE_URL := "https://thumbnails.libretro.com"
const GITHUB_URL := "https://raw.githubusercontent.com/libretro-thumbnails"
## A file the collection has had for years: if the server won't give it, it's down.
const PROBE := ["Nintendo - Super Nintendo Entertainment System", "Named_Boxarts", "Super Mario World (USA)"]
const FOLDER := "user://boxart"
## A fresh list: the server's outage in November 2026 marked everything missing.
const MISSES := "user://boxart/not-found-2.cfg"
## Where the server stands this session: "" unchecked, "server" or "github".
static var source := ""
const Registry = preload("res://scripts/emulation/core_registry.gd")
## GoodTools region codes, as No-Intro writes them.
const GOOD_REGIONS := {"U": "USA", "E": "Europe", "J": "Japan", "W": "World", "UE": "USA, Europe", "JU": "Japan, USA",
	"JUE": "Japan, USA", "EU": "USA, Europe", "UK": "UK", "F": "France", "G": "Germany", "S": "Spain", "I": "Italy",
	"A": "Australia", "B": "Brazil", "K": "Korea", "C": "China"}

var queue: Array = [] # [[[list, kind, name], …], target, miss key]
var total := 0
var done := 0
var found := 0
## Of a run's pictures not downloaded: those the collection doesn't have, and
## those that failed (no connection, a server error).
var not_found := 0
var failed := 0
var running := false
var request: HTTPRequest
var misses := ConfigFile.new()
var misses_loaded := false
const REQUEST_GAP := 0.25
const DEFAULT_RETRY_AFTER := 30.0
const MAX_RETRY_AFTER := 120.0
const MAX_THROTTLES := 3
const SESSION_LIMIT := 600
## Requests made this session, across runs.
static var session_requests := 0
var throttles := 0
## Why the last run ended early: "", "limit" (the session's share is used) or
## "busy" (the server kept asking us to slow down).
var stopped := ""
## Requests in a row that got no answer at all (no connection).
var unanswered := 0
const MAX_UNANSWERED := 5
## Seconds to wait before the next request (Retry-After), set on 429 / 503.
var wait_before := 0.0
## True while background work must wait (a game is loaded); checked before each request.
var hold := Callable()

## What a finished run did, in plain words: "" for a run with nothing to fetch
## (no message is worth showing then).
func summary(stopping := false) -> String:
	if total == 0: return ""
	var parts: Array[String] = []
	if found > 0: parts.append("%d downloaded" % found)
	if stopping:
		parts.append("stopped")
		return ", ".join(parts)
	match stopped:
		"limit": parts.append("the rest next time (downloads are spread over a few sessions)")
		"busy": parts.append("the server asked to slow down, so the rest will wait: try again later")
		"offline": parts.append("no connection, so the rest will wait: try again when you're online")
	if failed > 0:
		var where := "GitHub" if source == "github" else "libretro's thumbnail server"
		parts.append("%d couldn't be downloaded from %s: check the connection and try again" % [failed, where])
	if not_found > 0:
		parts.append(("%d not in the collection" % not_found) if found + failed > 0 else "none of the %d are in the collection" % not_found)
	if parts.is_empty(): parts.append("nothing new")
	var text := ", ".join(parts)
	return text.substr(0, 1).to_upper() + text.substr(1)

## The libretro playlist a ROM belongs to ("metadata": {"no_intro"}). Some
## extensions have their own ("no_intro_by_extension"): Game Boy Color and Neo
## Geo Pocket (mono), though CRT XR plays them on one console entry.
static func playlist(system: String, rom_path: String) -> String:
	var metadata: Dictionary = Registry.BASE.get(system, {}).get("metadata", {})
	var by_extension: Dictionary = metadata.get("no_intro_by_extension", {})
	return str(by_extension.get(rom_path.get_extension().to_lower(), metadata.get("no_intro", "")))

## libretro-thumbnails replaces these characters in names with "_".
static func thumbnail_name(name: String) -> String:
	var result := name
	for character in ["&", "*", "/", ":", "`", "<", ">", "?", "\\", "|", "\""]: result = result.replace(character, "_")
	return result

static func url_for(system: String, rom_path: String, name: String) -> String:
	var list := playlist(system, rom_path)
	if list.is_empty() or name.is_empty(): return ""
	return address(list, "Named_Boxarts", name)

## A file's address in the collection: on libretro's server, or in its GitHub
## repository for that list.
static func address(list: String, kind: String, name: String, github := false) -> String:
	var file := thumbnail_name(name).uri_encode()
	if github: return "%s/%s/master/%s/%s.png" % [GITHUB_URL, list.replace(" ", "_").uri_encode(), kind, file]
	return "%s/%s/%s/%s.png" % [BASE_URL, list.uri_encode(), kind, file]

## The list holding a console's game logos ("metadata": {"logos"}), or "".
static func logo_list(system: String) -> String:
	return str(Registry.BASE.get(system, {}).get("metadata", {}).get("logos", ""))

## Where a downloaded logo for a ROM is kept (box_art.gd finds it as a marquee).
static func logo_path(folder_name: String, rom_path: String) -> String:
	return ProjectSettings.globalize_path(FOLDER).path_join(folder_name).path_join("marquees").path_join(rom_path.get_file().get_basename() + ".png")

## A GoodTools name ("Kirby's Dream Land (UE) [!]") as No-Intro writes it
## ("Kirby's Dream Land (USA, Europe)"); "" when it has no GoodTools region.
static func from_goodtools(name: String) -> String:
	var title := name
	var bracket := title.find("[")
	if bracket > 0: title = title.substr(0, bracket)
	var parts := title.split("(")
	if parts.size() < 2: return ""
	var base := parts[0].strip_edges()
	for i in range(1, parts.size()):
		var code := parts[i].get_slice(")", 0).strip_edges()
		if GOOD_REGIONS.has(code): return "%s (%s)" % [base, GOOD_REGIONS[code]]
	return ""

## The spellings to try for a ROM, most likely first.
static func names_for(file_name: String, identified: String) -> Array:
	var names: Array = []
	var base := file_name.get_basename()
	for candidate in [base, identified, from_goodtools(base)]:
		var clean := str(candidate).strip_edges()
		if not clean.is_empty() and not clean in names: names.append(clean)
	# Without the extra tags (languages, revisions), as a last try.
	if names.size() > 0:
		var first := str(names[0])
		var at := first.find(") (")
		if at > 0 and not first.substr(0, at + 1) in names: names.append(first.substr(0, at + 1))
	return names

## Where downloaded art for a ROM is kept: its console folder's name, as
## box_art.gd looks it up.
static func save_path(folder_name: String, rom_path: String) -> String:
	return ProjectSettings.globalize_path(FOLDER).path_join(folder_name).path_join(rom_path.get_file().get_basename() + ".png")

func load_misses() -> void:
	if misses_loaded: return
	misses_loaded = true
	misses.load(MISSES)

## True when nothing is left to ask the collection for this ROM: its box art,
## and an arcade game's logo, are each here already or weren't there last time.
## (A cover found with no logo, or a logo found with no cover, is settled too.)
func known_missing(rom_path: String, has_box := false, has_logo := false) -> bool:
	load_misses()
	var box_settled := has_box or misses.has_section_key("missing", cover_key(Registry.identify(rom_path), rom_path))
	var logo_settled := has_logo or logo_list(Registry.identify(rom_path)).is_empty() \
		or misses.has_section_key("missing", (rom_path + "|logo").md5_text())
	return box_settled and logo_settled

## The miss record for a ROM's cover. An arcade game's has its own key: its
## cover falls back to the title screen, so covers once missing are tried again.
static func cover_key(system: String, rom_path: String) -> String:
	return (rom_path + "|cover").md5_text() if not logo_list(system).is_empty() else rom_path.md5_text()

func forget_misses() -> void:
	load_misses()
	misses.clear()
	misses.save(MISSES)

## The downloads for these games: box art, and a logo for an arcade game,
## each skipped when it's already here or the collection didn't have it.
## Each: [[[list, kind, name], …], target, miss key].
func plan(games: Array, retry := false) -> Array:
	load_misses()
	var jobs: Array = []
	for game in games:
		var list := playlist(game[0], game[1])
		var logos := logo_list(game[0])
		for want in [[list, "Named_Boxarts", save_path(game[3], game[1]), cover_key(game[0], game[1])],
				[logos, "Named_Logos", logo_path(game[3], game[1]), (str(game[1]) + "|logo").md5_text()]]:
			if str(want[0]).is_empty() or FileAccess.file_exists(str(want[2])): continue
			if not retry and misses.has_section_key("missing", str(want[3])): continue
			var tries: Array = []
			for name in game[2]:
				var entry := [want[0], want[1], str(name)]
				if not str(name).is_empty() and not entry in tries: tries.append(entry)
			# An arcade game with no flyer in the collection: its title screen instead.
			if want[1] == "Named_Boxarts" and not logos.is_empty():
				for name in game[2]:
					var entry := [want[0], "Named_Titles", str(name)]
					if not str(name).is_empty() and not entry in tries: tries.append(entry)
			if not tries.is_empty(): jobs.append([tries, want[2], want[3]])
	return jobs

## Queues the games that have no art yet. `games` holds [system, rom_path,
## [names…], console folder name]. Known misses are skipped unless `retry`.
func start(games: Array, retry := false) -> int:
	if running: return 0
	queue = plan(games, retry)
	total = queue.size(); done = 0; found = 0; not_found = 0; failed = 0; throttles = 0; stopped = ""; wait_before = 0.0; unanswered = 0
	if total == 0:
		finished.emit(0, 0)
		return 0
	if session_requests >= SESSION_LIMIT:
		stopped = "limit"; queue.clear()
		finished.emit(0, 0)
		return 0
	running = true
	if request == null:
		request = HTTPRequest.new()
		request.timeout = 20.0
		add_child(request)
		request.request_completed.connect(_on_completed)
	if source.is_empty(): _check_server()
	else: _next()
	return total

## Once a session, before the first request: does libretro's server give a
## file it has had for years? If not, this session reads GitHub instead.
func _check_server() -> void:
	var probe := HTTPRequest.new()
	probe.timeout = 15.0
	add_child(probe)
	session_requests += 1
	var answer: Array = [HTTPRequest.RESULT_CANT_CONNECT, 0]
	if probe.request(address(PROBE[0], PROBE[1], PROBE[2]), PackedStringArray(["User-Agent: " + user_agent()])) == OK:
		answer = await probe.request_completed
	probe.queue_free()
	# No answer at all is no connection, not a server that's down: don't move
	# this session to GitHub for it, and don't spend requests on the rest.
	if answer[0] != HTTPRequest.RESULT_SUCCESS:
		if running:
			stopped = "offline"
			_stop()
		return
	source = "server" if answer[1] == 200 else "github"
	if running: _next()

func cancel() -> void:
	if request != null: request.cancel_request()
	if running: _stop()
	queue.clear()

static func user_agent() -> String:
	return "CRT-XR/%s (+https://github.com/blackalice/CRT-XR)" % str(ProjectSettings.get_setting("application/config/version", "dev"))

func _next() -> void:
	if not running: return
	if queue.is_empty() or session_requests >= SESSION_LIMIT:
		if not queue.is_empty(): stopped = "limit"
		_stop()
		return
	# A short gap between requests, or as long as the server asked.
	var gap := maxf(REQUEST_GAP, wait_before)
	wait_before = 0.0
	if is_inside_tree() and gap > 0.0 and done + throttles > 0:
		await get_tree().create_timer(gap).timeout
		if not running or queue.is_empty(): return
	# Background work gives way to a game: wait here, between requests.
	if hold.is_valid() and hold.call():
		paused.emit(true)
		while running and hold.call(): await get_tree().create_timer(1.0).timeout
		if not running or queue.is_empty(): return
		paused.emit(false)
	var job: Array = queue.front()
	DirAccess.make_dir_recursive_absolute(str(job[1]).get_base_dir())
	request.download_file = str(job[1]) + ".part"
	session_requests += 1
	var entry: Array = job[0][0]
	if request.request(address(entry[0], entry[1], entry[2], source == "github"), PackedStringArray(["User-Agent: " + user_agent()])) != OK:
		_finish_job(false)

func _stop() -> void:
	running = false
	queue.clear()
	misses.save(MISSES)
	finished.emit(found, done - found)

## Seconds from a Retry-After header (seconds form), else the default; capped.
static func retry_after(headers: PackedStringArray) -> float:
	for header in headers:
		if header.to_lower().begins_with("retry-after:"):
			var value := header.substr(12).strip_edges()
			if value.is_valid_float(): return clampf(float(value), 1.0, MAX_RETRY_AFTER)
	return DEFAULT_RETRY_AFTER

## A real picture? Read from the bytes: the .part name says nothing of its format.
static func valid_image(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 8: return false
	var image := Image.new()
	return image.load_png_from_buffer(bytes) == OK or image.load_jpg_from_buffer(bytes) == OK or image.load_webp_from_buffer(bytes) == OK

func _on_completed(result: int, code: int, headers: PackedStringArray, _body: PackedByteArray) -> void:
	if queue.is_empty() or not running: return
	var job: Array = queue.front()
	var part := str(job[1]) + ".part"
	# Asked to slow down: wait as told and try the same address again; stop if it keeps asking.
	if result == HTTPRequest.RESULT_SUCCESS and code in [429, 503]:
		if FileAccess.file_exists(part): DirAccess.remove_absolute(part)
		throttles += 1
		if throttles >= MAX_THROTTLES:
			stopped = "busy"
			_stop()
			return
		wait_before = retry_after(headers)
		_next.call_deferred()
		return
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and valid_image(part):
		if FileAccess.file_exists(str(job[1])): DirAccess.remove_absolute(str(job[1]))
		DirAccess.rename_absolute(part, str(job[1]))
		_finish_job(true)
		return
	if FileAccess.file_exists(part): DirAccess.remove_absolute(part)
	# The connection went: after a few in a row with no answer, stop (nothing is
	# recorded as missing) rather than spend the session's requests on it.
	if result != HTTPRequest.RESULT_SUCCESS:
		unanswered += 1
		if unanswered >= MAX_UNANSWERED:
			queue.pop_front()
			done += 1; failed += 1
			stopped = "offline"
			_stop()
			return
	else: unanswered = 0
	# Not under this name: try the next spelling, if any. Only a plain "not
	# found" moves on; a server or network error ends this game's turn.
	var not_found := result == HTTPRequest.RESULT_SUCCESS and code == 404
	var urls: Array = job[0]
	urls.pop_front()
	if not urls.is_empty() and not_found:
		_next.call_deferred()
		return
	_finish_job(false, not_found)

func _finish_job(ok: bool, missing := false) -> void:
	var job: Array = queue.pop_front() if not queue.is_empty() else []
	done += 1
	if ok: found += 1
	elif missing:
		not_found += 1
		if not job.is_empty(): misses.set_value("missing", str(job[2]), true)
	else: failed += 1
	progress.emit(done, total, found)
	_next.call_deferred()
