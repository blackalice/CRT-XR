extends RefCounted
## Reads a subscription list: Google Takeout's subscriptions.csv (Channel ID,
## Channel URL, Channel title), or a NewPipe / PipePipe subscriptions JSON
## export. Returns [{id, title}] without duplicates, in file order.
const CHANNEL_ID := "^UC[0-9A-Za-z_-]{22}$"

static func parse_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {"ok": false, "message": "That file is not there any more."}
	var text := FileAccess.get_file_as_string(path)
	return parse_text(text)

static func parse_text(text: String) -> Dictionary:
	if text.begins_with("﻿"): text = text.substr(1)
	var trimmed := text.strip_edges()
	var channels: Array = parse_json(trimmed) if trimmed.begins_with("{") or trimmed.begins_with("[") else parse_csv(trimmed)
	if channels.is_empty():
		return {"ok": false, "message": "No channels found. Expected a subscriptions.csv from Google Takeout, or a NewPipe/PipePipe subscriptions export."}
	return {"ok": true, "channels": channels}

## One CSV record per entry, honouring quotes, doubled quotes and newlines inside quotes.
static func records(text: String) -> Array:
	var result: Array = []
	var row: PackedStringArray = []
	var field := ""
	var quoted := false
	var index := 0
	var length := text.length()
	while index < length:
		var character := text[index]
		if quoted:
			if character == "\"":
				if index + 1 < length and text[index + 1] == "\"": field += "\""; index += 1
				else: quoted = false
			else: field += character
		elif character == "\"": quoted = true
		elif character == ",": row.append(field); field = ""
		elif character == "\n" or character == "\r":
			if character == "\r" and index + 1 < length and text[index + 1] == "\n": index += 1
			row.append(field); field = ""
			if not (row.size() == 1 and row[0].is_empty()): result.append(row)
			row = []
		else: field += character
		index += 1
	if not field.is_empty() or not row.is_empty():
		row.append(field)
		result.append(row)
	return result

static func parse_csv(text: String) -> Array:
	var rows := records(text)
	if rows.size() < 2: return []
	var header: PackedStringArray = rows[0]
	var id_column := -1
	var url_column := -1
	var title_column := -1
	for column in header.size():
		var name := header[column].strip_edges().to_lower()
		if id_column < 0 and name.contains("id"): id_column = column
		elif url_column < 0 and name.contains("url"): url_column = column
		elif title_column < 0 and (name.contains("title") or name.contains("name")): title_column = column
	if id_column < 0 and url_column < 0: return []
	var found: Array = []
	var seen := {}
	for index in range(1, rows.size()):
		var row: PackedStringArray = rows[index]
		var id := cell(row, id_column).strip_edges()
		if not is_channel_id(id): id = channel_id_from_url(cell(row, url_column))
		if id.is_empty() or seen.has(id): continue
		seen[id] = true
		var title := cell(row, title_column).strip_edges()
		found.append({"id": id, "title": title if not title.is_empty() else id})
	return found

static func parse_json(text: String) -> Array:
	var data = JSON.parse_string(text)
	var list: Array = []
	if data is Dictionary: list = data.get("subscriptions", [])
	elif data is Array: list = data
	var found: Array = []
	var seen := {}
	for entry in list:
		if not entry is Dictionary: continue
		var id := channel_id_from_url(str(entry.get("url", entry.get("channel_url", ""))))
		if id.is_empty() and is_channel_id(str(entry.get("id", ""))): id = str(entry.id)
		if id.is_empty() or seen.has(id): continue
		seen[id] = true
		var title := str(entry.get("name", entry.get("title", ""))).strip_edges()
		found.append({"id": id, "title": title if not title.is_empty() else id})
	return found

static func cell(row: PackedStringArray, column: int) -> String:
	return row[column] if column >= 0 and column < row.size() else ""

static func is_channel_id(value: String) -> bool:
	var expression := RegEx.new()
	expression.compile(CHANNEL_ID)
	return expression.search(value) != null

## https://www.youtube.com/channel/UC… → the id; handles and other URLs give "".
static func channel_id_from_url(url: String) -> String:
	var marker := "/channel/"
	var at := url.find(marker)
	if at < 0: return ""
	var rest := url.substr(at + marker.length())
	var id := rest.split("/")[0].split("?")[0].strip_edges()
	return id if is_channel_id(id) else ""
