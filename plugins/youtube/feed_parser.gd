extends RefCounted
## Reads a channel's public Atom feed
## (youtube.com/feeds/videos.xml?channel_id=…) into [{id, title, channel,
## published, short}] where published is a Unix time (0 when unreadable).

static func parse(xml: String, fallback_channel := "") -> Array:
	var parser := XMLParser.new()
	if parser.open_buffer(xml.to_utf8_buffer()) != OK: return []
	var result: Array = []
	var feed_title := ""
	var entry := {}
	var current := ""
	var in_author := false
	var text := ""
	while parser.read() == OK:
		match parser.get_node_type():
			XMLParser.NODE_ELEMENT:
				current = parser.get_node_name()
				text = ""
				if current == "entry": entry = {"id": "", "title": "", "channel": "", "published": 0, "short": false}
				elif current == "link" and not entry.is_empty() and parser.get_named_attribute_value_safe("rel") == "alternate":
					# A Short is listed with a /shorts/ address instead of /watch.
					entry["short"] = parser.get_named_attribute_value_safe("href").contains("/shorts/")
				elif current == "author": in_author = true
			XMLParser.NODE_TEXT:
				text += parser.get_node_data()
			XMLParser.NODE_ELEMENT_END:
				var name := parser.get_node_name()
				var value := text.strip_edges()
				if name == "entry":
					if not str(entry.get("id", "")).is_empty(): result.append(entry)
					entry = {}
				elif name == "author": in_author = false
				elif entry.is_empty():
					if name == "title" and feed_title.is_empty(): feed_title = value
				elif name == "yt:videoId": entry["id"] = value
				elif name == "title": entry["title"] = value
				elif name == "name" and in_author: entry["channel"] = value
				elif name == "published": entry["published"] = unix(value)
				text = ""
	for item in result:
		if str(item.channel).is_empty(): item["channel"] = feed_title if not feed_title.is_empty() else fallback_channel
	return result

static func unix(stamp: String) -> int:
	if stamp.is_empty(): return 0
	return int(Time.get_unix_time_from_datetime_string(stamp))

## "3 days ago" style age for a Unix time.
static func age(published: int, now := 0) -> String:
	if published <= 0: return ""
	if now <= 0: now = int(Time.get_unix_time_from_system())
	var seconds := maxi(0, now - published)
	if seconds < 3600: return "%d min ago" % maxi(1, seconds / 60)
	if seconds < 86400: return "%d h ago" % (seconds / 3600)
	if seconds < 86400 * 30: return "%d d ago" % (seconds / 86400)
	if seconds < 86400 * 365: return "%d mo ago" % (seconds / (86400 * 30))
	return "%d y ago" % (seconds / (86400 * 365))
