extends Node
## RetroAchievements in Casual mode: sign in once with the controller, then
## earn achievements in cartridge games, each unlock shown on the CRT.
##
## The native engine (RetroAchievements, native/emulation/achievements.cpp)
## identifies games, watches their memory and builds every request. This node
## sends those requests one at a time with CRT XR's own user agent, keeps the
## sign-in token (never the password), shows what happens, and keeps unlocks
## that could not be sent until they reach the server, across restarts.
##
## Hardcore is not offered: RetroAchievements must approve a client for it.
signal changed
## A game page's list arrived (or failed): see summary_for().
signal summary_ready(path: String)
## A badge picture is ready (from the cache or downloaded); pages showing it swap it in.
signal badge_loaded(url: String, texture: Texture2D)

const Notice = preload("res://scripts/achievements/achievement_notice.gd")
const Registry = preload("res://scripts/emulation/core_registry.gd")
const FOLDER := "user://retroachievements"
const SETTINGS := FOLDER + "/retroachievements.cfg"
const UNSENT := FOLDER + "/unsent-unlocks.json"
const REPLIES := FOLDER + "/replies"
const BADGES := FOLDER + "/badges"
const SUMMARIES := FOLDER + "/games"
const SITE := "https://retroachievements.org"
## Replies kept for playing offline: the game's achievements, its session and
## signing in with the token. Never a password sign-in.
const OFFLINE_APIS := ["achievementsets", "startsession", "login2"]
## How often unlocks from earlier sessions are sent again.
const RESEND_SECONDS := 300.0
const REQUEST_TIMEOUT := 30.0
## rcheevos error codes (rc_error.h).
const RC_NO_GAME_LOADED := -29
const RC_INVALID_CREDENTIALS := -34
const RC_EXPIRED_TOKEN := -35
const RC_ACCESS_DENIED := -33
## CRT XR's consoles in scope, by system id: cartridge consoles whose cores
## RetroAchievements accepts. NES (Nestopia) and PlayStation (PCSX ReARMed) use
## cores it marks unusable; GameCube, Wii, PS2 and MAME aren't supported by it.
const CONSOLES := ["snes", "gameboy", "gba", "megadrive", "mastersystem", "gamegear", "atari2600", "atarilynx", "ngpc", "vectrex", "pcengine"]

var native: RefCounted
var host: Node
var emulator: Node
var notice: SubViewport
var username := ""
var token := ""
var display_name := ""
var score := 0
## "signed_out", "signing_in", "signed_in", "offline" (signed in from kept
## replies) or "rejected" (the token stopped working: sign in again).
var status := "signed_out"
var status_message := ""
var show_notices := true
var unlock_sound := true
## The playing game: the engine's details once identified.
var game := {}
## "", "identifying", "ready", "empty", "unknown", "offline", "failed" or "unsupported".
var game_status := ""
var unsent: Array = []
var summaries := {}
var hashes := {}
var http: HTTPRequest
var badge_http: HTTPRequest
var queue: Array = []
var sending := {}
var badge_queue: Array = []
var badge_sending := ""
var badges := {}
var resume_at := 0.0
var idle_left := 1.0
var resend_left := 10.0
var replies_used := false
var chime: AudioStreamPlayer
## Achievements unlocked in this run: rcheevos itself retries those.
var unlocked_now := {}
var waiting_progress := PackedByteArray()
## Tests answer requests here instead of the network: func(request) -> [status, body].
var transport := Callable()
## Hashing tasks on the worker pool. Each is collected once done: a finished
## task left uncollected keeps the native engine alive past the extension.
var tasks: Array[int] = []

func setup(main: Node) -> void:
	host = main
	emulator = main.emulator
	if ClassDB.class_exists("RetroAchievements"): native = ClassDB.instantiate("RetroAchievements")
	http = HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT
	http.use_threads = true
	add_child(http)
	http.request_completed.connect(_answered)
	badge_http = HTTPRequest.new()
	badge_http.timeout = REQUEST_TIMEOUT
	add_child(badge_http)
	badge_http.request_completed.connect(_badge_arrived)
	chime = AudioStreamPlayer.new()
	chime.stream = make_chime()
	chime.volume_db = -8.0
	add_child(chime)
	notice = Notice.new()
	notice.name = "AchievementNotice"
	add_child(notice)
	notice.setup(main)
	load_settings()
	load_unsent()
	if emulator != null:
		emulator.achievements = self
		emulator.game_changed.connect(_game_changed)
	if native != null and not username.is_empty() and not token.is_empty():
		status = "signing_in"
		native.login_token(username, token)

func _exit_tree() -> void:
	for task in tasks: WorkerThreadPool.wait_for_task_completion(task)
	tasks.clear()

func available() -> bool:
	return native != null

func signed_in() -> bool:
	return status in ["signed_in", "offline"]

static func supports(system: String) -> bool:
	return system in CONSOLES

## RetroAchievements' number for this game's console, 0 when out of scope.
func console_for(system: String, path: String) -> int:
	if native == null or not supports(system): return 0
	var ids: Dictionary = ClassDB.class_call_static("RetroAchievements", "console_ids")
	if system == "gameboy" and path.get_extension().to_lower() == "gbc": return int(ids.gameboy_color)
	return int(ids.get(system, 0))

# --- User agent ---------------------------------------------------------------

## CRT XR's version as numbers that only ever rise: X.Y.Z.B, where B is the
## beta's number (1-89), 90 + n for release candidate n, and 100 for the
## release itself. 0.1.0-beta.15 is 0.1.0.15 and 0.1.0 is 0.1.0.100, so the
## release counts higher than its betas, and 0.1.1-beta.1 (0.1.1.1) higher still.
static func numeric_version(version: String) -> String:
	var parts := version.split("-", true, 1)
	var numbers := PackedStringArray()
	for piece in parts[0].split("."):
		numbers.append(str(int(piece)) if piece.is_valid_int() else "0")
	while numbers.size() < 3: numbers.append("0")
	numbers.resize(3)
	var build := 100
	if parts.size() > 1:
		var tag := parts[1].to_lower()
		var digits := ""
		for character in tag:
			if character >= "0" and character <= "9": digits += character
			elif not digits.is_empty(): break
		var number := clampi(int(digits) if not digits.is_empty() else 0, 0, 89)
		build = (90 + mini(number, 9)) if tag.begins_with("rc") else number
	return ".".join(numbers) + "." + str(build)

## "Snes9x 1.63 abc" → "Snes9x/1.63": RetroAchievements' core segment.
static func core_segment(identity: String) -> String:
	var words := identity.strip_edges().split(" ", false)
	if words.is_empty(): return ""
	var name := ""
	for character in words[0]:
		if character.is_valid_identifier() or character in ["-", "."] or (character >= "0" and character <= "9"): name += character
	var version := ""
	for word in words.slice(1):
		if not word.is_empty() and word[0] >= "0" and word[0] <= "9":
			for character in word:
				if (character >= "0" and character <= "9") or character == ".": version += character
				else: break
			break
	if name.is_empty(): return ""
	return name + "/" + (version.trim_suffix(".") if not version.is_empty() else "0")

static func os_segment() -> String:
	var version := ""
	for character in OS.get_version():
		if (character >= "0" and character <= "9") or character == ".": version += character
		else: break
	return OS.get_name() + (" " + version.trim_suffix(".") if not version.is_empty() else "")

## "CRT-XR/0.1.0.15 (Linux 6.11) Snes9x/1.63 rcheevos/12.5"
func user_agent() -> String:
	var parts := PackedStringArray(["CRT-XR/" + numeric_version(str(ProjectSettings.get_setting("application/config/version", "0.0.0"))), "(" + os_segment() + ")"])
	if emulator != null and emulator.loaded:
		var core := core_segment(str(emulator.core_identity))
		if not core.is_empty(): parts.append(core)
	if native != null:
		var clause: String = native.user_agent_clause()
		if not clause.is_empty(): parts.append(clause)
	return " ".join(parts)

# --- Account ------------------------------------------------------------------

## The password goes into one sign-in request and nowhere else: not to disk,
## not to the log. Only the token RetroAchievements answers with is kept.
func sign_in(name: String, password: String) -> void:
	if native == null: return
	username = name.strip_edges()
	token = ""
	status = "signing_in"
	status_message = ""
	native.login_password(username, password)
	changed.emit()

func sign_out() -> void:
	if native != null:
		if emulator != null and emulator.core != null and emulator.core.has_method("detach_achievements"): emulator.core.detach_achievements()
		native.logout()
	username = ""
	token = ""
	display_name = ""
	score = 0
	status = "signed_out"
	status_message = ""
	game = {}
	game_status = ""
	summaries.clear()
	save_settings()
	changed.emit()

func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS) != OK: return
	username = str(config.get_value("account", "username", ""))
	token = str(config.get_value("account", "token", ""))
	display_name = str(config.get_value("account", "display_name", username))
	show_notices = bool(config.get_value("options", "show_notices", true))
	unlock_sound = bool(config.get_value("options", "unlock_sound", true))

func save_settings() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var config := ConfigFile.new()
	if not token.is_empty():
		config.set_value("account", "username", username)
		config.set_value("account", "token", token)
		config.set_value("account", "display_name", display_name)
	config.set_value("options", "show_notices", show_notices)
	config.set_value("options", "unlock_sound", unlock_sound)
	config.save(SETTINGS)

# --- Unsent unlocks -------------------------------------------------------------

func load_unsent() -> void:
	var text := FileAccess.get_file_as_string(UNSENT) if FileAccess.file_exists(UNSENT) else ""
	var value = JSON.parse_string(text) if not text.is_empty() else []
	unsent = value if value is Array else []

func save_unsent() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var file := FileAccess.open(UNSENT + ".tmp", FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(unsent, "\t"))
	file.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(UNSENT + ".tmp"), ProjectSettings.globalize_path(UNSENT))

## Written down the moment it unlocks, removed once the server has it.
func remember_unlock(id: int, title: String) -> void:
	for entry in unsent:
		if int(entry.id) == id: return
	unsent.append({"id": id, "hash": str(game.get("hash", "")), "at": int(Time.get_unix_time_from_system()), "title": title, "user": username})
	unlocked_now[id] = true
	save_unsent()

func forget_unlock(id: int) -> void:
	var before := unsent.size()
	unsent = unsent.filter(func(entry): return int(entry.id) != id)
	if unsent.size() != before: save_unsent()

## Unlocks from earlier runs (rcheevos retries this run's own), for this user.
func resend_unsent() -> void:
	if native == null or status != "signed_in": return
	var now := int(Time.get_unix_time_from_system())
	for entry in unsent:
		if unlocked_now.has(int(entry.id)) or str(entry.get("user", username)) != username: continue
		native.resend_award(int(entry.id), str(entry.hash), maxi(0, now - int(entry.at)))

# --- The playing game -----------------------------------------------------------

func _game_changed(active: bool) -> void:
	game = {}
	game_status = ""
	waiting_progress = PackedByteArray()
	notice.clear()
	if active: begin_game()
	changed.emit()

func begin_game() -> void:
	if native == null or emulator == null or not emulator.loaded or not signed_in(): return
	var console := console_for(str(emulator.system_id), str(emulator.content_path))
	if console == 0:
		game_status = "unsupported"
		return
	if emulator.core == null or not emulator.core.has_method("attach_achievements"): return
	emulator.core.attach_achievements(native, console)
	game_status = "identifying"
	var content := str(emulator.content_path)
	var rom := str(emulator.rom_path)
	if hashes.has(rom):
		_hashed(content, rom, str(hashes[rom]))
		return
	# Hashing a large cartridge takes a moment: off the main thread.
	var engine := native
	tasks.append(WorkerThreadPool.add_task(func():
		var hash: String = engine.hash_file(console, content)
		_hashed.call_deferred(content, rom, hash)))

func _hashed(content: String, rom: String, hash: String) -> void:
	if emulator == null or not emulator.loaded or str(emulator.content_path) != content: return
	if hash.is_empty():
		game_status = "failed"
		return
	hashes[rom] = hash
	native.load_game(hash)

## rcheevos' progress for a save state or a rewind step; empty with no game.
func progress() -> PackedByteArray:
	if native == null or game.is_empty(): return PackedByteArray()
	return native.progress()

## After a state loads or rewinds: its progress, or a fresh start when it has
## none. A resume point loads before the game is identified: its progress is
## applied once it is.
func restore_progress(state: PackedByteArray) -> void:
	if native == null: return
	if game.is_empty():
		waiting_progress = state if game_status == "identifying" else PackedByteArray()
		return
	native.restore_progress(state)

func game_reset() -> void:
	if native != null and not game.is_empty(): native.reset()

## The playing game's achievements, live: [{id, title, description, points, unlocked, progress…}].
func playing_list() -> Array:
	if native == null or game.is_empty(): return []
	var value = JSON.parse_string(native.achievements())
	return value if value is Array else []

# --- Any game, for its page -----------------------------------------------------

## {"state": "loading" | "ready" | "unknown" | "failed" | "signed_out" |
## "unsupported", "game", "achievements", "message"} for a game's page.
## Starts a look-up the first time; summary_ready says when it changes.
func summary_for(path: String, system: String) -> Dictionary:
	if native == null: return {"state": "unsupported"}
	if not supports(system): return {"state": "unsupported"}
	if not signed_in(): return {"state": "signed_out"}
	if summaries.has(path): return summaries[path]
	summaries[path] = {"state": "loading"}
	var console := console_for(system, path)
	var engine := native
	if hashes.has(path):
		_summary_hashed(path, str(hashes[path]))
	else:
		# A zipped cartridge is hashed from its unpacked copy, never the ZIP.
		tasks.append(WorkerThreadPool.add_task(func():
			var content: String = Registry.content_file(path) if path.get_extension().to_lower() == "zip" else path
			var hash: String = engine.hash_file(console, content) if not content.is_empty() else ""
			_summary_hashed.call_deferred(path, hash)))
	return summaries[path]

func _summary_hashed(path: String, hash: String) -> void:
	if hash.is_empty():
		summaries[path] = {"state": "failed", "message": "This game's file couldn't be read."}
		summary_ready.emit(path)
		return
	hashes[path] = hash
	native.fetch_summary(hash, path)

func _summary_arrived(event: Dictionary) -> void:
	var path := str(event.get("tag", ""))
	if path.is_empty(): return
	var kept := SUMMARIES.path_join(str(hashes.get(path, "")).md5_text() + ".json")
	if event.get("ok", false):
		var result := {"state": "ready" if event.get("known", false) else "unknown", "game": event.get("game", {}), "achievements": event.get("achievements", [])}
		summaries[path] = result
		if event.get("known", false):
			DirAccess.make_dir_recursive_absolute(SUMMARIES)
			var file := FileAccess.open(kept, FileAccess.WRITE)
			if file != null: file.store_string(JSON.stringify(result))
	else:
		# Offline: the list from last time, if there is one.
		var saved = JSON.parse_string(FileAccess.get_file_as_string(kept)) if FileAccess.file_exists(kept) else null
		if saved is Dictionary:
			saved["offline"] = true
			summaries[path] = saved
		else: summaries[path] = {"state": "failed", "message": str(event.get("message", ""))}
	summary_ready.emit(path)

# --- Network ------------------------------------------------------------------

func _process(delta: float) -> void:
	if native == null: return
	for task in tasks.duplicate():
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			tasks.erase(task)
	for request in native.take_requests(): queue.append(request)
	if sending.is_empty(): _send_next()
	for text in native.take_events():
		var event = JSON.parse_string(text)
		if event is Dictionary: _handle(event)
	# rcheevos keeps retrying and pinging between frames; with no frames
	# running it needs a nudge about once a second.
	idle_left -= delta
	if idle_left <= 0.0:
		idle_left = 1.0
		if emulator == null or not emulator.loaded or emulator.paused: native.idle()
	resend_left -= delta
	if resend_left <= 0.0:
		resend_left = RESEND_SECONDS
		# Never signed in (no connection at start, nothing kept): try again.
		# Signed in from kept replies, rcheevos is signed in already and a
		# real reply moves it on (_finish); signing in again would interrupt it.
		if status == "offline" and not token.is_empty() and not native.signed_in():
			native.login_token(username, token)
		resend_unsent()

static func api_of(request: Dictionary) -> String:
	var body := str(request.get("post_data", ""))
	if body.is_empty(): body = str(request.get("url", "")).get_slice("?", 1)
	return field(body, "r")

static func field(body: String, name: String) -> String:
	for pair in body.split("&"):
		if pair.begins_with(name + "="): return pair.substr(name.length() + 1).uri_decode()
	return ""

## The kept reply for a request, by what it asks for and never by its token.
static func reply_key(request: Dictionary) -> String:
	var body := str(request.get("post_data", ""))
	var api := api_of(request)
	if api == "login2" and field(body, "t").is_empty(): return "" # never a password sign-in
	return "%s|%s|%s|%s" % [api, field(body, "u"), field(body, "m"), field(body, "g")]

func _send_next() -> void:
	if queue.is_empty() or Time.get_ticks_msec() / 1000.0 < resume_at: return
	sending = queue.pop_front()
	if transport.is_valid():
		var answer: Array = transport.call(sending)
		_finish(int(answer[0]), answer[1])
		return
	var headers := PackedStringArray(["User-Agent: " + user_agent()])
	var body := str(sending.get("post_data", ""))
	var method := HTTPClient.METHOD_GET
	if not body.is_empty():
		method = HTTPClient.METHOD_POST
		var kind := str(sending.get("content_type", ""))
		headers.append("Content-Type: " + (kind if not kind.is_empty() else "application/x-www-form-urlencoded"))
	if http.request(str(sending.url), headers, method, body) != OK: _finish(-2, PackedByteArray())

func _answered(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	var status_code := code if result == HTTPRequest.RESULT_SUCCESS else -2
	# Busy or failing: rcheevos tries again later; wait as long as asked.
	if code == 429 or code >= 500:
		var wait := 10.0
		for header in headers:
			if header.to_lower().begins_with("retry-after:"): wait = clampf(float(header.get_slice(":", 1).strip_edges()), 1.0, 600.0)
		resume_at = Time.get_ticks_msec() / 1000.0 + wait
		status_code = -2
	_finish(status_code, body)

func _finish(status_code: int, body: PackedByteArray) -> void:
	var request := sending
	sending = {}
	var key := reply_key(request) if api_of(request) in OFFLINE_APIS else ""
	var kept := REPLIES.path_join(key.sha256_text() + ".json") if not key.is_empty() else ""
	if status_code == 200 and not kept.is_empty() and body.get_string_from_utf8().contains("\"Success\":true"):
		DirAccess.make_dir_recursive_absolute(REPLIES)
		var file := FileAccess.open(kept, FileAccess.WRITE)
		if file != null: file.store_buffer(body)
	elif status_code < 0 and not kept.is_empty() and FileAccess.file_exists(kept):
		# Offline: the reply from last time lets the game's achievements run.
		body = FileAccess.get_file_as_bytes(kept)
		status_code = 200
		replies_used = true
	elif status_code == 200:
		replies_used = false
		if status == "offline" and native.signed_in():
			status = "signed_in"
			status_message = ""
			changed.emit()
	native.finish_request(int(request.id), status_code, body)
	if not queue.is_empty(): _send_next.call_deferred()

# --- Events ---------------------------------------------------------------------

func _handle(event: Dictionary) -> void:
	match str(event.get("type", "")):
		"login": _signed_in(event)
		"game": _game_loaded(event)
		"unlock":
			remember_unlock(int(event.id), str(event.get("title", "")))
			announce({"heading": "ACHIEVEMENT UNLOCKED", "title": str(event.get("title", "")), "detail": "%s · %s" % [points_text(int(event.get("points", 0))), str(event.get("description", ""))], "badge_url": str(event.get("badge_url", ""))}, true)
			if not game.is_empty(): game["unlocked"] = int(game.get("unlocked", 0)) + 1
		"mastered":
			announce({"heading": "GAME MASTERED", "title": str(game.get("title", "")), "detail": "Every achievement unlocked · %s" % points_text(int(game.get("points", 0))), "badge_url": str(game.get("badge_url", ""))}, true)
		"award_sent", "award_rejected":
			forget_unlock(int(event.id))
		"disconnected":
			status_message = "Unlocks are waiting to be sent. They'll go when RetroAchievements can be reached."
		"reconnected":
			status_message = ""
		"summary": _summary_arrived(event)
		"server_error":
			push_warning("RetroAchievements: %s (%s)" % [str(event.get("message", "")), str(event.get("api", ""))])
	changed.emit()

func _signed_in(event: Dictionary) -> void:
	if event.get("ok", false):
		username = str(event.get("username", username))
		display_name = str(event.get("display_name", username))
		if not str(event.get("token", "")).is_empty(): token = str(event.token)
		score = int(event.get("score", 0))
		status = "offline" if replies_used else "signed_in"
		status_message = ""
		save_settings()
		resend_unsent()
		if emulator != null and emulator.loaded and game.is_empty() and game_status in ["", "unsupported"]: begin_game()
		return
	var code := int(event.get("code", 0))
	var refused: bool = code in [RC_INVALID_CREDENTIALS, RC_EXPIRED_TOKEN, RC_ACCESS_DENIED]
	if token.is_empty() or refused:
		# A wrong password, or a token RetroAchievements no longer accepts.
		var had_token := not token.is_empty()
		token = ""
		save_settings()
		status = "rejected" if had_token else "signed_out"
		status_message = "Sign in again: RetroAchievements no longer accepts this device's sign-in." if had_token else (str(event.get("message", "")) if not str(event.get("message", "")).is_empty() else "RetroAchievements didn't accept that username and password.")
	else:
		status = "offline"
		status_message = "RetroAchievements can't be reached. CRT XR will try again."

func _game_loaded(event: Dictionary) -> void:
	if emulator == null or not emulator.loaded: return
	if event.get("ok", false):
		game = event.get("game", {})
		game_status = "ready" if int(game.get("achievements", 0)) > 0 else "empty"
		if not waiting_progress.is_empty(): native.restore_progress(waiting_progress)
		waiting_progress = PackedByteArray()
		if game_status == "ready":
			announce({"heading": "RETROACHIEVEMENTS · CASUAL", "title": str(game.get("title", "")), "detail": "%d of %d achievements%s" % [int(game.get("unlocked", 0)), int(game.get("achievements", 0)), " · offline" if replies_used else ""], "badge_url": str(game.get("badge_url", ""))}, false)
		return
	if bool(event.get("unknown", false)) or int(event.get("code", 0)) == RC_NO_GAME_LOADED: game_status = "unknown"
	else:
		game_status = "offline"
		announce({"heading": "RETROACHIEVEMENTS", "title": "Offline", "detail": "Achievements are off for this game until it's started again online.", "badge_url": ""}, false)

static func points_text(points: int) -> String:
	return "%d point%s" % [points, "" if points == 1 else "s"]

# --- Notices and badges ---------------------------------------------------------

func announce(item: Dictionary, unlock: bool) -> void:
	if not show_notices: return
	var url := str(item.get("badge_url", ""))
	if badges.has(url): item["badge"] = badges[url]
	elif not url.is_empty(): fetch_badge(url)
	notice.add(item)
	if unlock and unlock_sound and chime != null:
		if emulator != null and emulator.tv_audio != null and not str(emulator.tv_audio.bus_name).is_empty(): chime.bus = emulator.tv_audio.bus_name
		chime.play()

func fetch_badge(url: String) -> void:
	var file := BADGES.path_join(url.get_file().get_basename().validate_filename() + ".png")
	if FileAccess.file_exists(file):
		_badge_ready(url, FileAccess.get_file_as_bytes(file))
		return
	if url == badge_sending or url in badge_queue: return
	badge_queue.append(url)
	if badge_sending.is_empty(): _next_badge()

func _next_badge() -> void:
	if badge_queue.is_empty(): return
	badge_sending = badge_queue.pop_front()
	if badge_http.request(badge_sending, PackedStringArray(["User-Agent: " + user_agent()])) != OK:
		badge_sending = ""
		_next_badge.call_deferred()

func _badge_arrived(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var url := badge_sending
	badge_sending = ""
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and not body.is_empty():
		DirAccess.make_dir_recursive_absolute(BADGES)
		var file := FileAccess.open(BADGES.path_join(url.get_file().get_basename().validate_filename() + ".png"), FileAccess.WRITE)
		if file != null: file.store_buffer(body)
		_badge_ready(url, body)
	_next_badge.call_deferred()

func _badge_ready(url: String, bytes: PackedByteArray) -> void:
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK: return
	var texture := ImageTexture.create_from_image(image)
	badges[url] = texture
	notice.badge_arrived(url, texture)
	badge_loaded.emit(url, texture)

## A short two-note chime, made here rather than shipped as a file.
static func make_chime() -> AudioStreamWAV:
	var rate := 22050
	var data := PackedByteArray()
	for note in [[988.0, 0.09], [1319.0, 0.22]]:
		var count := int(rate * note[1])
		for i in range(count):
			var t := float(i) / rate
			var envelope := minf(1.0, t * 200.0) * exp(-t * 9.0)
			var value := int(sin(TAU * note[0] * t) * envelope * 9000.0)
			data.append(value & 0xFF)
			data.append((value >> 8) & 0xFF)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav
