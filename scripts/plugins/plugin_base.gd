extends RefCounted
## What a "video_source" plugin implements. Subclass this in the plugin's entry
## script. Pages are plain Dictionaries so the host owns all UI and focus:
##   {title, subtitle, loading, message, rows: [row]}
## A row is {id, label, detail, thumbnail_url, icon, go} where `go` is one of
##   {"page": id, "args": {}}         open another page
##   {"text": {"prompt", "page", "arg", "initial"}}  ask for text, open `page` with args[arg]
##   {"play": {...}}                  a playable item; host calls resolve(item)
##   {"call": name, "args": {}}       run a plugin method, then redraw
##   {"info": true}                   a label with no action
## A play item carries {id, title, duration?, thumbnail_url?} and whatever else
## resolve() needs. Playable rows listed on one page become the queue.
## api.redraw() rebuilds the page (data really changed); api.status(text, page) and
## api.progress_changed() only update text in place. Use the latter for progress.
var api
var dir := ""
var manifest: Dictionary = {}

func setup(plugin_api) -> void:
	api = plugin_api

## "" when the plugin can work, else a short reason shown in the menu.
func unavailable_reason() -> String:
	return ""

## Label and one-line description of the entry shown in Videos.
func entry_label() -> String:
	return str(manifest.get("name", "Plugin"))

func entry_detail() -> String:
	return str(manifest.get("summary", ""))

func page(_page_id: String, _args: Dictionary) -> Dictionary:
	return {"title": entry_label(), "rows": []}

## Called for {"call": name} rows. Return {"ok": bool, "message": String}.
func run(_name: String, _args: Dictionary) -> Dictionary:
	return {"ok": false, "message": "Not supported"}

## Turns a play item into a local video file. May await. Return {"ok": true,
## "path": "user://…"} or {"ok": false, "message": "why"}.
func resolve(_item: Dictionary) -> Dictionary:
	return {"ok": false, "message": "This plugin cannot play items"}

## Short progress text shown beside the loading item ("Downloading 40%").
func progress() -> String:
	return ""

## The alternate action (Y, or a pause-menu tile) for a play item: {label, call, args}, or {}.
func alt_for(_item: Dictionary) -> Dictionary:
	return {}

## CRT XR is closing: end any process the plugin started.
func shutdown() -> void:
	pass

## The host stopped waiting for resolve(); end any work behind it.
func cancel() -> void:
	pass
