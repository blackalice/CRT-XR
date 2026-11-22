extends SceneTree
## The YouTube plugin without the network: subscription import, feed parsing,
## paging and playback resolution against a fake yt-dlp.
const Host = preload("res://scripts/plugins/plugin_host.gd")
var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

## Stands in for a yt-dlp Job: finishes next frame with canned output.
class FakeJob extends RefCounted:
	signal finished
	signal line(text: String)
	var lines: PackedStringArray = []
	var errors := ""
	var exit_code := 0
	var cancelled := false
	var hold := false
	func output() -> String: return "\n".join(lines)
	func cancel() -> void:
		cancelled = true
		finished.emit()

class FakeYtDlp extends RefCounted:
	var checked := true
	var binary := "fake"
	var version := "test"
	var calls: Array = []
	var playlist_size := 60
	var fail_video := ""
	var hold_video := ""
	var tree: SceneTree
	func local_path() -> String: return "user://none"
	func locate(_force := false) -> bool: return true
	func cancel_all() -> void: pass
	func run(args: Array) -> FakeJob:
		calls.append(args)
		var job := FakeJob.new()
		var last := str(args[-1])
		if "--flat-playlist" in args:
			var range_text: String = args[args.find("--playlist-items") + 1]
			var start := int(range_text.split(":")[0])
			var end := int(range_text.split(":")[1])
			var entries: Array = []
			if last.ends_with("/playlists"):
				for index in range(start, mini(end, 3) + 1): entries.append({"id": "PL%02d" % index, "title": "Playlist %d" % index})
			else:
				for index in range(start, mini(end, playlist_size) + 1): entries.append({"id": "%011d" % index, "title": "Video %d" % index, "duration": 60 + index, "channel": "Fixture"})
			job.lines = PackedStringArray([JSON.stringify({"entries": entries})])
		else:
			var id := last.get_slice("v=", 1)
			if id == hold_video: return job
			if id == fail_video:
				job.exit_code = 1
				job.errors = "ERROR: [youtube] %s: Video unavailable" % id
			else:
				var out: String = args[args.find("-o") + 1]
				var file := FileAccess.open(out.replace("%(id)s", id).replace("%(ext)s", "mp4"), FileAccess.WRITE)
				file.store_string("fake video")
				file.close()
		tree.process_frame.connect(func(): job.finished.emit(), CONNECT_ONE_SHOT)
		return job

## Stands in for the HTTP helper: every channel feed has a video, a Short and a repeat.
class FakeHttp extends Node:
	var tree: SceneTree
	var fetches := 0
	func fetch_text(url: String, _timeout := 20.0) -> Dictionary:
		await tree.process_frame
		fetches += 1
		var id := url.get_slice("channel_id=", 1)
		var entries := ""
		for index in range(3):
			var short := index == 1
			var video := "%s%02d" % [id.substr(id.length() - 9), index]
			entries += "<entry><yt:videoId>%s</yt:videoId><title>%s %d</title><link rel=\"alternate\" href=\"https://www.youtube.com/%s%s\"/><author><name>%s</name></author><published>2026-11-%02dT10:00:00+00:00</published></entry>" % [video, id, index, "shorts/" if short else "watch?v=", video, id, 1 + index + (fetches % 20)]
		return {"ok": true, "text": "<?xml version=\"1.0\"?><feed xmlns:yt=\"u\" xmlns=\"a\"><title>%s</title>%s</feed>" % [id, entries]}

func wait_frames(count := 3) -> void:
	for index in count: await process_frame

func run() -> void:
	# --- subscription files
	var Csv = load("res://plugins/youtube/csv_import.gd")
	var takeout := "﻿Channel ID,Channel URL,Channel title\r\nUC4QobU6STFB0P71PMvOGN5A,http://www.youtube.com/channel/UC4QobU6STFB0P71PMvOGN5A,\"Jawed, the \"\"zoo\"\" guy\"\r\nUC9-y-6csu5WGm29I7JiwpnA,http://www.youtube.com/channel/UC9-y-6csu5WGm29I7JiwpnA,Computerphile\r\nUC4QobU6STFB0P71PMvOGN5A,http://www.youtube.com/channel/UC4QobU6STFB0P71PMvOGN5A,Duplicate\r\n,,\r\n"
	var parsed: Dictionary = Csv.parse_text(takeout)
	check(parsed.ok and parsed.channels.size() == 2, "Takeout CSV: BOM, CRLF, blank and duplicate rows are handled")
	check(parsed.channels[0].title == "Jawed, the \"zoo\" guy", "Quoted commas and doubled quotes survive: %s" % parsed.channels[0].title)
	var reordered: Dictionary = Csv.parse_text("Channel title,Channel URL\nSome Name,https://www.youtube.com/channel/UC9-y-6csu5WGm29I7JiwpnA\n")
	check(reordered.ok and reordered.channels[0].id == "UC9-y-6csu5WGm29I7JiwpnA" and reordered.channels[0].title == "Some Name", "Columns are found by name; the id can come from the URL")
	var newpipe: Dictionary = Csv.parse_text(JSON.stringify({"app_version": "0.27", "subscriptions": [{"service_id": 0, "url": "https://www.youtube.com/channel/UC9-y-6csu5WGm29I7JiwpnA", "name": "Computerphile"}, {"service_id": 3, "url": "https://media.ccc.de/c/x", "name": "Other service"}]}))
	check(newpipe.ok and newpipe.channels.size() == 1 and newpipe.channels[0].title == "Computerphile", "A NewPipe/PipePipe export imports its YouTube channels")
	check(not Csv.parse_text("hello world").ok and not Csv.parse_text("a,b\n1,2").ok, "Files that are not subscription lists are refused with a message")

	# --- feed
	var Feed = load("res://plugins/youtube/feed_parser.gd")
	var xml := "<?xml version=\"1.0\"?><feed xmlns:yt=\"u\" xmlns:media=\"m\" xmlns=\"a\"><title>Fixture Channel</title><entry><id>yt:video:aaaaaaaaaaa</id><yt:videoId>aaaaaaaaaaa</yt:videoId><title>First &amp; best</title><author><name>Fixture Channel</name></author><published>2026-11-01T10:00:00+00:00</published><media:group><media:title>ignored</media:title></media:group></entry><entry><yt:videoId>bbbbbbbbbbb</yt:videoId><title>Second</title><published>2026-11-02T10:00:00+00:00</published></entry></feed>"
	var items: Array = Feed.parse(xml)
	check(items.size() == 2 and items[0].id == "aaaaaaaaaaa" and items[0].title == "First & best" and items[1].channel == "Fixture Channel", "A channel feed gives id, title, channel and date")
	check(items[1].published > items[0].published and Feed.age(items[1].published, items[1].published + 7200) == "2 h ago", "Dates are read and shown as an age")
	check(Feed.parse("not xml at all").is_empty(), "A broken feed gives no videos")
	var mixed := "<feed xmlns:yt=\"u\" xmlns=\"a\"><link rel=\"alternate\" href=\"https://www.youtube.com/channel/X\"/><title>C</title><entry><yt:videoId>sssssssssss</yt:videoId><title>Short</title><link rel=\"alternate\" href=\"https://www.youtube.com/shorts/sssssssssss\"/><published>2026-11-01T10:00:00+00:00</published></entry><entry><yt:videoId>vvvvvvvvvvv</yt:videoId><title>Video</title><link rel=\"alternate\" href=\"https://www.youtube.com/watch?v=vvvvvvvvvvv\"/><published>2026-11-01T11:00:00+00:00</published></entry></feed>"
	var both: Array = Feed.parse(mixed)
	check(both.size() == 2 and both[0].short and not both[1].short, "A /shorts/ link marks a Short; the feed's own link and /watch links do not")

	# --- plugin through the host
	var hub := Host.new([{"path": "res://plugins", "origin": "bundled"}])
	root.add_child(hub)
	await wait_frames(2)
	check(hub.videos.providers().size() == 1 and hub.videos.providers()[0].id == "youtube" and hub.registry.diagnostics.is_empty(), "The bundled YouTube plugin is discovered cleanly")
	var plugin = hub.plugin("youtube")
	check(plugin != null, "It loads when asked")
	for old in ["subscriptions.json", "feed.json"]: DirAccess.remove_absolute(plugin.data_path(old))
	plugin.channels = []
	plugin.feed_items = []
	var fake := FakeYtDlp.new()
	fake.tree = self
	plugin.ytdlp = fake
	plugin.probed = true
	var rows: Array = plugin.page("root", {}).rows.map(func(row): return row.id)
	check(rows == ["import", "saved", "search", "tools"], "Without subscriptions the first row is Import: %s" % [rows])
	var imported: Dictionary = plugin.run("import", {"path": "user://yt_fixture.csv"})
	check(not imported.ok, "Importing a missing file is refused")
	var file := FileAccess.open("user://yt_fixture.csv", FileAccess.WRITE)
	file.store_string(takeout)
	file.close()
	imported = plugin.run("import", {"path": "user://yt_fixture.csv"})
	check(imported.ok and plugin.channels.size() == 2 and imported.has("root"), "Importing saves the channels")
	rows = plugin.page("root", {}).rows.map(func(row): return row.id)
	check(rows.slice(0, 4) == ["feed", "channels", "saved", "search"], "Subscriptions add the feed and channels")
	var channels_page: Dictionary = plugin.page("channels", {})
	check(channels_page.rows.map(func(row): return row.label) == ["Computerphile", "Jawed, the \"zoo\" guy"], "Channels are listed alphabetically")
	check(plugin.page("channel", {"id": "UC9-y-6csu5WGm29I7JiwpnA", "title": "Computerphile"}).rows.size() == 2, "A channel offers uploads and playlists")

	# the feed: Shorts hidden, rows keep their ids, and the page is rebuilt once, not as channels arrive
	var channel_list: Array = []
	for index in range(40): channel_list.append({"id": "UC%022d" % index, "title": "Channel %d" % index})
	plugin.set_channels(channel_list)
	var real_http = hub.http
	var fake_http := FakeHttp.new()
	fake_http.tree = self
	hub.http = fake_http
	var redraws := [0]
	var statuses: Array = []
	hub.changed.connect(func(): redraws[0] += 1)
	hub.videos.status_changed.connect(func(text: String, page: String): statuses.append(text))
	plugin.page("feed", {})
	for step in range(200):
		await process_frame
		if not plugin.feed_state.loading: break
	check(not plugin.feed_state.loading and plugin.feed_items.size() > 0, "The feed loads: %d videos" % plugin.feed_items.size())
	check(not plugin.feed_items.any(func(item): return item.short) and plugin.feed_items.size() == 40 * 2, "Shorts are left out of the feed (%d kept of 120)" % plugin.feed_items.size())
	check(redraws[0] <= 1, "The page is rebuilt once when the feed finishes, not as each channel arrives (%d)" % redraws[0])
	check(statuses.size() >= 5 and statuses.back() == "" and str(statuses[0]).begins_with("Updating "), "Progress went to the heading line in place: %d updates" % statuses.size())
	var feed_rows: Array = plugin.page("feed", {}).rows
	check(feed_rows[0].id == "v:" + str(plugin.feed_items[0].id) and feed_rows[0].id == plugin.video_row(plugin.feed_items[0], -1).id, "Feed rows are named by the video alone, so a re-sort keeps the same video selected")
	var saved_feed = plugin.read_json(plugin.data_path("feed.json"))
	check(saved_feed is Dictionary and int(saved_feed.version) == plugin.FEED_VERSION, "The saved feed is versioned so old copies with Shorts are not reused")
	hub.http = real_http

	# saved videos: kept across sessions, toggled with Y, listed newest first
	for name in ["saved.json"]: DirAccess.remove_absolute(plugin.data_path(name))
	plugin.saved = []
	var first_video := {"id": "aaaaaaaaaaa", "title": "First", "channel": "C", "duration": 90.0}
	var second_video := {"id": "bbbbbbbbbbb", "title": "Second", "channel": "C", "duration": 30.0}
	var alt: Dictionary = plugin.alt_for({"video_id": "aaaaaaaaaaa", "title": "First"})
	check(alt.label == "Save for later" and alt.call == "toggle_saved", "An unsaved video offers Save for later")
	check(plugin.run("toggle_saved", {"video": first_video}).ok and plugin.run("toggle_saved", {"video": second_video}).ok and plugin.saved.size() == 2, "Saving adds videos")
	check(plugin.saved[0].id == "bbbbbbbbbbb" and plugin.alt_for({"video_id": "aaaaaaaaaaa"}).label == "Remove from saved", "Newest first, and a saved video offers Remove")
	var saved_rows: Array = plugin.page("saved", {}).rows
	check(saved_rows.size() == 2 and saved_rows[0].id == "v:bbbbbbbbbbb" and saved_rows[0].detail.begins_with("★ Saved") and saved_rows[0].go.play.title == "Second", "The saved page lists them with stable ids and plays them")
	check(plugin.page("root", {}).rows.any(func(row): return row.id == "saved" and row.detail == "2 to watch"), "The front page counts them")
	var reread = plugin.read_json(plugin.data_path("saved.json"))
	check(reread is Dictionary and reread.videos.size() == 2, "They are written to disk so they last across sessions")
	check(plugin.run("toggle_saved", {"video": first_video}).message.begins_with("Removed") and plugin.saved.size() == 1 and plugin.page("saved", {}).rows.size() == 1, "Y on a saved video takes it off the list")
	check(plugin.page("saved", {}).rows.size() == 1 and plugin.run("toggle_saved", {"video": second_video}).ok and plugin.page("saved", {}).rows.is_empty() and plugin.page("saved", {}).message.contains("Nothing saved"), "An empty list explains how to fill it")
	DirAccess.remove_absolute(plugin.data_path("saved.json"))

	# paging: 60 videos, 25 per page
	var args := {"id": "PLAYLIST1", "title": "Mine", "page": 0}
	var first_page: Dictionary = plugin.page("playlist", args)
	check(first_page.loading and first_page.rows.is_empty(), "A playlist shows loading at first")
	await wait_frames(4)
	first_page = plugin.page("playlist", args)
	var plays: Array = first_page.rows.filter(func(row): return row.go.has("play"))
	check(plays.size() == 25 and first_page.rows.back().id == "next" and not first_page.get("loading", false), "Page one has 25 videos and a Next page row")
	check(fake.calls.size() == 1 and "1:26" in fake.calls[0], "One page, plus one extra to know there is more, is asked for")
	args.page = 2
	plugin.page("playlist", args)
	await wait_frames(4)
	var last_page: Dictionary = plugin.page("playlist", args)
	plays = last_page.rows.filter(func(row): return row.go.has("play"))
	check(plays.size() == 10 and last_page.rows[0].id == "previous" and last_page.rows.back().id != "next", "The last page is short and has no Next page")
	check(plays[0].label == "Video 51" and plays[0].go.play.video_id == "00000000051", "Items beyond page one carry their own ids")
	var channel_args := {"id": "UC9-y-6csu5WGm29I7JiwpnA", "title": "Computerphile"}
	plugin.page("channel_playlists", channel_args)
	await wait_frames(4)
	var lists: Dictionary = plugin.page("channel_playlists", channel_args)
	check(lists.rows.size() == 3 and lists.rows[0].go.page == "playlist" and lists.rows[0].go.args.id == "PL01", "Channel playlists open as playlist pages")

	# a response that arrives after the lists were reset is dropped
	plugin.lists.clear()
	plugin.page("search", {"query": "retro", "page": 0})
	plugin.set_channels([{"id": "UC9-y-6csu5WGm29I7JiwpnA", "title": "Computerphile"}])
	await wait_frames(4)
	check(plugin.lists.is_empty(), "A late response after an import does not refill the lists")

	# an empty result says so
	var empty_source := FakeYtDlp.new()
	empty_source.tree = self
	empty_source.playlist_size = 0
	plugin.ytdlp = empty_source
	plugin.lists.clear()
	plugin.page("search", {"query": "nothing", "page": 0})
	await wait_frames(4)
	var empty: Dictionary = plugin.page("search", {"query": "nothing", "page": 0})
	check(empty.rows.is_empty() and empty.get("message", "") == "Nothing found.", "An empty search says so")
	plugin.ytdlp = fake

	# playback resolution
	var cache: String = plugin.cache_dir()
	var done: Dictionary = await plugin.resolve({"video_id": "aaaaaaaaaaa", "title": "x"})
	check(done.ok and FileAccess.file_exists(done.path) and done.path.begins_with("user://"), "A video is fetched into the cache and its path returned")
	var download_args: Array = fake.calls.back()
	check("--no-playlist" in download_args and "bv*[height<=480][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=480][vcodec^=avc1]+ba/bv*[height<=480]+ba/b[height<=480]/b" in download_args and str(download_args.back()).ends_with("watch?v=aaaaaaaaaaa"), "It asks for 480p H.264 with audio, one video only")
	var calls_before: int = fake.calls.size()
	done = await plugin.resolve({"video_id": "aaaaaaaaaaa", "title": "x"})
	check(done.ok and fake.calls.size() == calls_before, "A cached video starts without downloading again")
	var bad: Dictionary = await plugin.resolve({"video_id": "../../etc/passwd", "title": "x"})
	check(not bad.ok, "An id that is not a video id never reaches yt-dlp")
	fake.fail_video = "zzzzzzzzzzz"
	bad = await plugin.resolve({"video_id": "zzzzzzzzzzz", "title": "x"})
	check(not bad.ok and bad.message == "[youtube] zzzzzzzzzzz: Video unavailable", "An unavailable video reports the reason: %s" % bad.message)
	check(not FileAccess.file_exists(cache.path_join("zzzzzzzzzzz.mp4")), "A failed download leaves nothing in the cache")

	# cancel while downloading
	fake.hold_video = "qqqqqqqqqqq"
	var holder := {}
	(func(): holder["result"] = await plugin.resolve({"video_id": "qqqqqqqqqqq", "title": "q"})).call()
	await wait_frames(2)
	plugin.cancel()
	await wait_frames(2)
	var cancelled: Dictionary = holder.get("result", {})
	check(not cancelled.ok and cancelled.message == "Cancelled", "Cancelling a download stops the wait")

	for name in DirAccess.get_files_at(cache): DirAccess.remove_absolute(cache.path_join(name))
	DirAccess.remove_absolute("user://yt_fixture.csv")
	plugin.set_channels([])
	quit(1 if failures > 0 else 0)
