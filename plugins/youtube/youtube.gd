extends "res://scripts/plugins/video_source_base.gd"
## YouTube for the virtual TV: import a subscriptions file, read the feed of
## your channels, browse a channel's uploads and playlists, search, and watch.
## Catalogue data comes from public channel feeds (no helper) and yt-dlp (deep
## listings, search and playback). A video plays after yt-dlp has fetched a
## 480p copy into the plugin's cache, so the VCR's pause, seek and subtitles all
## work as they do for local files.
const PAGE_SIZE := 25
const CHANNEL_PAGE := 50
const FEED_MAX_AGE := 1800
const FEED_LIMIT := 400
## Bumped when the saved feed's contents change shape; older files are ignored.
const FEED_VERSION := 2
const CACHE_LIMIT_BYTES := 4 * 1024 * 1024 * 1024
const VIDEO_ID := "^[A-Za-z0-9_-]{11}$"
const FORMAT := "bv*[height<=480][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=480][vcodec^=avc1]+ba/bv*[height<=480]+ba/b[height<=480]/b"
const IMPORT_PICKER := {"title": "Import subscriptions", "hint": "subscriptions.csv (Google Takeout) or a NewPipe/PipePipe export", "extensions": ["csv", "json"], "call": "import", "arg": "path", "confirm": {"title": "Use this subscription list?", "detail": "It replaces the channels you have saved here. Your YouTube account is not touched."}}
var Csv
var Feed
var YtDlp
var ytdlp
var channels: Array = []
## Videos kept to watch across sessions, newest first: [{id, title, channel, duration}].
var saved: Array = []
var generation := 0
## key -> {state: "loading" | "ready" | "error", items, more, message}
var lists: Dictionary = {}
var feed_items: Array = []
var feed_time := 0
var feed_state := {"loading": false, "done": 0, "total": 0, "failed": 0}
var feed_workers := 0
var download: RefCounted
var progress_text := ""
var progress_redraw := 0
var tool_status := ""
var busy_tool := false
var probing := false
var probed := false

func setup(plugin_api) -> void:
	super.setup(plugin_api)
	Csv = api.load_script("csv_import.gd")
	Feed = api.load_script("feed_parser.gd")
	YtDlp = api.load_script("ytdlp.gd")
	ytdlp = YtDlp.new(api.data_dir())
	# Leftovers from downloads cancelled last time go now, not only after the next one finishes.
	if DirAccess.dir_exists_absolute(cache_dir()): prune_cache("")
	var saved = read_json(data_path("subscriptions.json"))
	if saved is Dictionary: channels = saved.get("channels", [])
	var kept = read_json(data_path("saved.json"))
	if kept is Dictionary: saved = kept.get("videos", [])
	var feed = read_json(data_path("feed.json"))
	if feed is Dictionary and int(feed.get("version", 1)) == FEED_VERSION:
		feed_items = feed.get("items", [])
		feed_time = int(feed.get("time", 0))

func unavailable_reason() -> String:
	return api.playback_problem()

func entry_detail() -> String:
	return "%d channels" % channels.size() if not channels.is_empty() else "Subscriptions, channels, playlists and search"

# --- storage ---------------------------------------------------------------

func data_path(name: String) -> String:
	return api.data_dir().path_join(name)

func cache_dir() -> String:
	var path := data_path("cache")
	DirAccess.make_dir_recursive_absolute(path)
	return path

static func read_json(path: String):
	if not FileAccess.file_exists(path): return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

static func write_json(path: String, value) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(value)); file.close()

func set_channels(list: Array) -> void:
	channels = list
	generation += 1
	lists.clear()
	feed_items = []
	feed_time = 0
	feed_state = {"loading": false, "done": 0, "total": 0, "failed": 0}
	write_json(data_path("subscriptions.json"), {"channels": channels})
	DirAccess.remove_absolute(data_path("feed.json"))

# --- pages -----------------------------------------------------------------

func page(page_id: String, args: Dictionary) -> Dictionary:
	match page_id:
		"root": return root_page()
		"feed": return feed_page(int(args.get("page", 0)))
		"channels": return channels_page(int(args.get("page", 0)))
		"channel": return channel_page(args)
		"channel_videos": return video_listing(args, "https://www.youtube.com/channel/%s/videos" % args.id, "Uploads", "channel_videos")
		"channel_playlists": return playlist_listing(args)
		"playlist": return video_listing(args, "https://www.youtube.com/playlist?list=%s" % args.id, str(args.get("title", "Playlist")), "playlist")
		"search": return video_listing(args, "ytsearch%d:%s" % [PAGE_SIZE * 4, args.query], "Search: " + str(args.query), "search")
		"saved": return saved_page()
		"tools": return tools_page()
	return {"title": "YouTube", "rows": [], "message": "Unknown page"}

func root_page() -> Dictionary:
	if not probed and not probing: probe_ytdlp()
	var rows: Array = []
	if probed and ytdlp.binary.is_empty():
		rows.append({"id": "need-ytdlp", "label": "yt-dlp is needed to play videos", "detail": "Open Tools to download it", "emphasis": "primary", "go": {"page": "tools"}})
	if channels.is_empty():
		rows.append({"id": "import", "label": "Import subscriptions…", "detail": "subscriptions.csv from Google Takeout, or a NewPipe/PipePipe export", "emphasis": "primary", "go": {"pick_file": IMPORT_PICKER}})
	else:
		rows.append({"id": "feed", "label": "Subscriptions feed", "detail": "Newest from your %d channels" % channels.size(), "emphasis": "primary", "go": {"page": "feed", "args": {}}})
		rows.append({"id": "channels", "label": "Channels", "detail": "%d subscribed" % channels.size(), "go": {"page": "channels", "args": {}}})
	rows.append({"id": "saved", "label": "Saved videos", "detail": ("%d to watch" % saved.size()) if not saved.is_empty() else "Press Y on any video to keep it here", "go": {"page": "saved"}})
	rows.append({"id": "search", "label": "Search YouTube…", "go": {"text": {"title": "Search YouTube", "prompt": "Search", "page": "search", "arg": "query", "button": "Search", "placeholder": "What to watch", "hint": "On-screen keys or keyboard"}}})
	if not channels.is_empty(): rows.append({"id": "import", "label": "Replace subscriptions…", "go": {"pick_file": IMPORT_PICKER}})
	rows.append({"id": "tools", "label": "Tools and storage", "detail": "yt-dlp, cache", "go": {"page": "tools"}})
	return {"title": "YouTube", "section": "YOUTUBE", "rows": rows}

func probe_ytdlp() -> void:
	if probing: return
	probing = true
	await ytdlp.locate()
	probing = false
	probed = true
	api.redraw()

## `index` keeps rows unique where a video can repeat (playlists); the feed passes -1 so a
## video keeps its row id however the list is re-sorted, and the menu keeps it selected.
func video_row(video: Dictionary, index: int, show_channel := true) -> Dictionary:
	var parts: PackedStringArray = []
	if show_channel and not str(video.get("channel", "")).is_empty(): parts.append(str(video.channel))
	if float(video.get("duration", 0)) > 0: parts.append(clock(float(video.duration)))
	var age: String = Feed.age(int(video.get("published", 0)))
	if not age.is_empty(): parts.append(age)
	var id := str(video.id)
	if is_saved(id): parts.insert(0, "★ Saved")
	var item := {"id": "yt:" + id, "video_id": id, "title": str(video.get("title", id)), "channel": str(video.get("channel", "")), "duration": float(video.get("duration", 0))}
	return {"id": ("v:" + id) if index < 0 else ("v%d:%s" % [index, id]), "label": str(video.get("title", id)), "detail": " · ".join(parts),
		"thumbnail_url": "https://i.ytimg.com/vi/%s/mqdefault.jpg" % id,
		"alt": alt_for(item), "go": {"play": item}}

# Saved videos ----------------------------------------------------------------

func is_saved(id: String) -> bool:
	for video in saved:
		if str(video.id) == id: return true
	return false

## Y on a video (or the pause menu's tile): keep it for later, or take it off the list.
func alt_for(item: Dictionary) -> Dictionary:
	var id := str(item.get("video_id", ""))
	if id.is_empty(): return {}
	return {"label": "Remove from saved" if is_saved(id) else "Save for later", "call": "toggle_saved",
		"args": {"video": {"id": id, "title": str(item.get("title", id)), "channel": str(item.get("channel", "")), "duration": float(item.get("duration", 0))}}}

func toggle_saved(video: Dictionary) -> Dictionary:
	var id := str(video.id)
	if is_saved(id):
		saved = saved.filter(func(entry): return str(entry.id) != id)
		write_json(data_path("saved.json"), {"videos": saved})
		return {"ok": true, "message": "Removed from saved videos"}
	saved.insert(0, video)
	write_json(data_path("saved.json"), {"videos": saved})
	return {"ok": true, "message": "Saved · find it under Saved videos"}

func saved_page() -> Dictionary:
	var rows: Array = []
	for video in saved: rows.append(video_row(video, -1))
	return {"title": "Saved videos", "section": "TO WATCH", "subtitle": "%d saved · Y removes" % saved.size(), "rows": rows,
		"message": "Nothing saved yet. Press Y on any video to keep it here for later."}

static func clock(seconds: float) -> String:
	var whole := maxi(0, int(seconds))
	if whole >= 3600: return "%d:%02d:%02d" % [whole / 3600, whole / 60 % 60, whole % 60]
	return "%d:%02d" % [whole / 60, whole % 60]

func pager(rows: Array, page_id: String, args: Dictionary, current: int, more: bool) -> void:
	if current > 0:
		var previous := args.duplicate(); previous["page"] = current - 1
		rows.insert(0, {"id": "previous", "label": "Previous page", "go": {"page": page_id, "args": previous}})
	if more:
		var next := args.duplicate(); next["page"] = current + 1
		rows.append({"id": "next", "label": "Next page", "go": {"page": page_id, "args": next}})

# Subscriptions feed ----------------------------------------------------------

## When the last refresh had every channel fail; and how long to wait after one.
var feed_failed_at := 0
const FEED_RETRY_SECONDS := 180

func feed_page(current: int) -> Dictionary:
	var now := int(Time.get_unix_time_from_system())
	var stale := now - feed_time > FEED_MAX_AGE
	# After a refresh where every channel failed (offline, or YouTube limiting),
	# wait before asking again: the page redraws when it ends, and would ask at once.
	if stale and not feed_state.loading and now - feed_failed_at >= FEED_RETRY_SECONDS: refresh_feed()
	var start := current * PAGE_SIZE
	var rows: Array = []
	for index in range(start, mini(start + PAGE_SIZE, feed_items.size())): rows.append(video_row(feed_items[index], -1))
	pager(rows, "feed", {}, current, start + PAGE_SIZE < feed_items.size())
	var data := {"title": "Subscriptions feed", "section": "NEWEST", "rows": rows}
	if feed_state.loading:
		data["subtitle"] = "Updating %d of %d channels" % [feed_state.done, feed_state.total]
		data["loading"] = feed_items.is_empty()
	elif feed_state.failed > 0: data["subtitle"] = "%d channels did not load" % feed_state.failed
	if rows.is_empty() and not feed_state.loading: data["message"] = "No videos yet."
	return data

func refresh_feed() -> void:
	if feed_state.loading or channels.is_empty(): return
	feed_state = {"loading": true, "done": 0, "total": channels.size(), "failed": 0}
	var mine := generation
	var pending: Array = channels.duplicate()
	var collected: Array = []
	feed_workers = 4
	for worker in 4: feed_worker(mine, pending, collected)

func feed_worker(mine: int, pending: Array, collected: Array) -> void:
	while not pending.is_empty() and mine == generation:
		var channel: Dictionary = pending.pop_front()
		var result: Dictionary = await api.http().fetch_text("https://www.youtube.com/feeds/videos.xml?channel_id=" + str(channel.id), 15.0)
		if mine != generation: return
		if result.ok: collected.append_array(Feed.parse(str(result.text), str(channel.title)))
		else: feed_state.failed += 1
		feed_state.done += 1
		# Only the line under the heading moves while channels arrive; the list stays put.
		if feed_state.done % 4 == 0 or feed_state.done == feed_state.total: api.status("Updating %d of %d channels" % [feed_state.done, feed_state.total], "feed")
	feed_workers -= 1
	if feed_workers == 0 and mine == generation:
		feed_state.loading = false
		if collected.is_empty() and feed_state.failed > 0: feed_failed_at = int(Time.get_unix_time_from_system())
		if not collected.is_empty() or feed_state.failed == 0:
			feed_items = merge_feed(collected)
			feed_time = int(Time.get_unix_time_from_system())
			write_json(data_path("feed.json"), {"version": FEED_VERSION, "time": feed_time, "items": feed_items})
		api.status("", "feed")
		api.redraw()

func merge_feed(collected: Array) -> Array:
	var seen := {}
	var merged: Array = []
	for item in collected:
		if seen.has(item.id) or bool(item.get("short", false)): continue
		seen[item.id] = true
		merged.append(item)
	merged.sort_custom(func(a, b): return int(a.published) > int(b.published))
	return merged.slice(0, FEED_LIMIT)

# Channels --------------------------------------------------------------------

func channels_page(current: int) -> Dictionary:
	var sorted := channels.duplicate()
	sorted.sort_custom(func(a, b): return str(a.title).naturalnocasecmp_to(str(b.title)) < 0)
	var start := current * CHANNEL_PAGE
	var rows: Array = []
	for index in range(start, mini(start + CHANNEL_PAGE, sorted.size())):
		var channel: Dictionary = sorted[index]
		rows.append({"id": "c:" + str(channel.id), "label": str(channel.title), "go": {"page": "channel", "args": {"id": channel.id, "title": channel.title}}})
	pager(rows, "channels", {}, current, start + CHANNEL_PAGE < sorted.size())
	return {"title": "Channels", "section": "SUBSCRIBED", "subtitle": "%d channels" % channels.size(), "rows": rows}

func channel_page(args: Dictionary) -> Dictionary:
	var info := {"id": args.id, "title": args.title}
	return {"title": str(args.title), "section": "CHANNEL", "rows": [
		{"id": "uploads", "label": "Uploads", "detail": "Everything this channel has posted", "emphasis": "primary", "go": {"page": "channel_videos", "args": info}},
		{"id": "playlists", "label": "Playlists", "go": {"page": "channel_playlists", "args": info}}]}

# yt-dlp listings -------------------------------------------------------------

func list_key(kind: String, source: String, current: int) -> String:
	return "%s|%s|%d" % [kind, source, current]

func video_listing(args: Dictionary, source: String, title: String, kind: String) -> Dictionary:
	var current := int(args.get("page", 0))
	var key := list_key(kind, source, current)
	var entry := listing(key, source, current, "videos")
	var data := {"title": str(args.get("title", title)), "section": "VIDEOS"}
	if kind == "search": data["title"] = title
	elif kind == "channel_videos": data["subtitle"] = "Uploads"
	return finish_listing(data, entry, key, func(items: Array):
		var rows: Array = []
		for index in items.size(): rows.append(video_row(items[index], current * PAGE_SIZE + index, kind != "channel_videos"))
		pager(rows, kind, args, current, bool(entry.more))
		return rows)

func playlist_listing(args: Dictionary) -> Dictionary:
	var current := int(args.get("page", 0))
	var source := "https://www.youtube.com/channel/%s/playlists" % args.id
	var key := list_key("playlists", source, current)
	var entry := listing(key, source, current, "playlists")
	var data := {"title": str(args.title), "subtitle": "Playlists", "section": "PLAYLISTS"}
	return finish_listing(data, entry, key, func(items: Array):
		var rows: Array = []
		for item in items:
			var row := {"id": "p:" + str(item.id), "label": str(item.title), "go": {"page": "playlist", "args": {"id": item.id, "title": item.title}}}
			if not str(item.get("thumbnail", "")).is_empty(): row["thumbnail_url"] = str(item.thumbnail)
			rows.append(row)
		pager(rows, "channel_playlists", args, current, bool(entry.more))
		return rows)

func finish_listing(data: Dictionary, entry: Dictionary, key: String, build: Callable) -> Dictionary:
	match entry.state:
		"loading": data["loading"] = true; data["rows"] = []
		"error":
			data["rows"] = []
			data["error"] = {"message": str(entry.message), "call": "retry", "args": {"key": key}}
		_:
			data["rows"] = build.call(entry.items)
			if data.rows.is_empty(): data["message"] = "Nothing found."
	return data

func listing(key: String, source: String, current: int, kind: String) -> Dictionary:
	if not lists.has(key):
		lists[key] = {"state": "loading", "items": [], "more": false, "message": ""}
		load_listing(key, source, current, kind)
	return lists[key]

func load_listing(key: String, source: String, current: int, kind: String) -> void:
	var mine := generation
	var entry: Dictionary = lists[key]
	if not await ytdlp.locate():
		entry.state = "error"; entry.message = "yt-dlp is needed to browse this. Open Tools and download it."
		api.redraw(); return
	var start := current * PAGE_SIZE + 1
	var job = ytdlp.run(["--no-update", "--no-warnings", "--flat-playlist", "-J", "--playlist-items", "%d:%d" % [start, start + PAGE_SIZE], source])
	await job.finished
	if mine != generation or lists.get(key) != entry: return
	var parsed = JSON.parse_string(job.output()) if job.exit_code == 0 else null
	if not parsed is Dictionary:
		entry.state = "error"; entry.message = short_error(job, "Could not load this list. Check the connection.")
		api.redraw(); return
	var found: Array = []
	for raw in parsed.get("entries", []):
		if not raw is Dictionary or str(raw.get("id", "")).is_empty(): continue
		if kind == "videos":
			found.append({"id": str(raw.id), "title": str(raw.get("title", raw.id)), "duration": float(raw.get("duration", 0) if raw.get("duration") != null else 0), "channel": str(raw.get("channel", raw.get("uploader", "")) if raw.get("channel", raw.get("uploader")) != null else "")})
		else:
			var thumbs = raw.get("thumbnails", [])
			found.append({"id": str(raw.id), "title": str(raw.get("title", raw.id)), "thumbnail": str(thumbs[0].get("url", "")) if thumbs is Array and not thumbs.is_empty() else ""})
	entry.more = found.size() > PAGE_SIZE
	entry.items = found.slice(0, PAGE_SIZE)
	entry.state = "ready"
	api.redraw()

func short_error(job: RefCounted, fallback: String) -> String:
	var lines: PackedStringArray = str(job.errors).split("\n", false)
	for index in range(lines.size() - 1, -1, -1):
		if lines[index].begins_with("ERROR"):
			return lines[index].trim_prefix("ERROR:").strip_edges().left(160)
	return fallback

# Tools -----------------------------------------------------------------------

func tools_page() -> Dictionary:
	var rows: Array = []
	var status: String = "Checking…" if not probed else ("Not found" if ytdlp.binary.is_empty() else "Version " + ytdlp.version)
	rows.append({"id": "ytdlp", "label": "yt-dlp: " + status, "detail": ytdlp.binary if not ytdlp.binary.is_empty() else "Fetches video lists and downloads what you watch", "go": {"info": true}})
	if not YtDlp.asset_name().is_empty():
		var local: bool = FileAccess.file_exists(ytdlp.local_path())
		rows.append({"id": "install", "label": ("Update yt-dlp" if local else "Download yt-dlp"), "detail": tool_status if not tool_status.is_empty() else "From github.com/yt-dlp/yt-dlp, checked against its published SHA-256", "emphasis": "" if local else "primary",
			"go": {"call": "install", "confirm": {"title": "Download yt-dlp?", "detail": "CRT XR downloads the standalone yt-dlp program from github.com/yt-dlp/yt-dlp, checks it against the checksum the project publishes, and keeps it in this plugin's folder. Nothing else on this computer changes."}}})
	rows.append({"id": "clear-cache", "label": "Clear downloaded videos", "detail": "%s used · played videos stay here so they start instantly" % size_text(cache_size()), "go": {"call": "clear_cache", "confirm": {"title": "Clear downloaded videos?", "detail": "Videos you have watched will download again next time. Your place in them is kept."}}})
	rows.append({"id": "forget", "label": "Remove subscriptions", "detail": "%d channels saved here" % channels.size(), "go": {"call": "forget", "confirm": {"title": "Remove your subscriptions?", "detail": "Only the list saved in CRT XR goes. Your YouTube account is unchanged."}}})
	return {"title": "Tools and storage", "section": "YOUTUBE", "rows": rows}

func cache_size() -> int:
	var total := 0
	for name in DirAccess.get_files_at(cache_dir()): total += file_size(cache_dir().path_join(name))
	return total

static func file_size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return 0
	var length := file.get_length()
	file.close()
	return length

static func size_text(bytes: int) -> String:
	return "%.0f MB" % (bytes / 1048576.0) if bytes >= 1048576 else "%.0f KB" % (bytes / 1024.0)

func run(name: String, args: Dictionary) -> Dictionary:
	match name:
		"import":
			var result: Dictionary = Csv.parse_file(str(args.path))
			if not bool(result.ok): return {"ok": false, "message": result.message}
			set_channels(result.channels)
			return {"ok": true, "message": "Imported %d channels" % result.channels.size(), "root": true}
		"toggle_saved":
			return toggle_saved(args.video)
		"retry":
			lists.erase(str(args.key))
			return {"ok": true}
		"install":
			if busy_tool: return {"ok": true}
			install_ytdlp()
			return {"ok": true, "message": "Downloading yt-dlp…"}
		"clear_cache":
			for file in DirAccess.get_files_at(cache_dir()): DirAccess.remove_absolute(cache_dir().path_join(file))
			return {"ok": true, "message": "Downloaded videos cleared"}
		"forget":
			set_channels([])
			return {"ok": true, "message": "Subscriptions removed", "root": true}
	return {"ok": false, "message": "Not supported"}

func install_ytdlp() -> void:
	busy_tool = true
	tool_status = "Downloading…"
	api.redraw()
	var job = api.jobs().start({"title": "yt-dlp", "source": "YouTube", "kind": "wanted", "state": "running", "detail": "Downloading from github.com/yt-dlp"}) if api.has_method("jobs") else null
	var result: Dictionary = await ytdlp.install(api.http())
	busy_tool = false
	tool_status = str(result.message)
	if job != null:
		if bool(result.get("ok", false)): job.done(tool_status)
		else: job.failed(tool_status, install_ytdlp)
	api.redraw()

# Playback --------------------------------------------------------------------

func resolve(item: Dictionary) -> Dictionary:
	var id := str(item.get("video_id", ""))
	var expression := RegEx.new()
	expression.compile(VIDEO_ID)
	if expression.search(id) == null: return {"ok": false, "message": "That is not a YouTube video."}
	var path := cache_dir().path_join(id + ".mp4")
	if file_size(path) > 0: return {"ok": true, "path": path}
	if not await ytdlp.locate():
		return {"ok": false, "message": "yt-dlp is needed to play videos. Open YouTube → Tools and Download yt-dlp."}
	progress_text = "starting"
	var absolute := ProjectSettings.globalize_path(cache_dir()).path_join("%(id)s.%(ext)s")
	download = ytdlp.run(["--no-update", "--no-warnings", "--no-playlist", "-f", FORMAT, "--merge-output-format", "mp4",
		"--write-subs", "--sub-langs", "en.*,en", "--convert-subs", "srt", "--newline", "--progress-template", "download:%(progress._percent_str)s",
		"-o", absolute, "https://www.youtube.com/watch?v=" + id])
	var job = download
	job.line.connect(func(text: String):
		if text.begins_with("download:"):
			progress_text = text.trim_prefix("download:").strip_edges()
			if Time.get_ticks_msec() - progress_redraw > 250:
				progress_redraw = Time.get_ticks_msec()
				api.progress_changed())
	await job.finished
	download = null
	progress_text = ""
	if job.cancelled: return {"ok": false, "message": "Cancelled"}
	if job.exit_code != 0 or file_size(path) == 0:
		return {"ok": false, "message": short_error(job, "This video could not be downloaded.")}
	prune_cache(path)
	return {"ok": true, "path": path}

func progress() -> String:
	return progress_text

func shutdown() -> void:
	if ytdlp != null: ytdlp.cancel_all()

func cancel() -> void:
	if download != null: download.cancel()

## Pieces a cancelled or failed download leaves behind: partial files and the
## separate audio and video streams yt-dlp merges ("id.f135.mp4").
static func leftover(name: String) -> bool:
	return name.get_extension() in ["part", "ytdl", "m4a", "webm", "temp"] or RegEx.create_from_string(r"\.f\d+\.").search(name) != null

func prune_cache(keep: String) -> void:
	var files: Array = []
	var total := 0
	var day_ago := int(Time.get_unix_time_from_system()) - 86400
	for name in DirAccess.get_files_at(cache_dir()):
		var path := cache_dir().path_join(name)
		# A day-old leftover is from a download that will never finish (a newer
		# one may still be under way): delete it, don't count it.
		if leftover(name):
			if FileAccess.get_modified_time(path) < day_ago: DirAccess.remove_absolute(path)
			continue
		var size := file_size(path)
		total += size
		if path != keep and name.get_extension() in ["mp4", "srt"]: files.append({"path": path, "size": size, "time": FileAccess.get_modified_time(path)})
	files.sort_custom(func(a, b): return a.time < b.time)
	while total > CACHE_LIMIT_BYTES and not files.is_empty():
		var oldest: Dictionary = files.pop_front()
		DirAccess.remove_absolute(oldest.path)
		total -= int(oldest.size)
