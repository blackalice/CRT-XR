extends "res://scripts/plugins/plugin_base.gd"
## What a "video_source" plugin implements. Subclass this in the plugin's entry
## script. Pages are plain Dictionaries so the host owns all UI and focus:
##   {title, subtitle, loading, message, rows: [row]}
## A row is {id, label, detail, thumbnail_url, icon, go} where `go` is one of
##   {"page": id, "args": {}}         open another page
##   {"text": {"prompt", "page", "arg", "initial"}}  ask for text, open `page` with args[arg]
##                                    (or "call" in place of "page": run(call, args) and stay)
##   {"play": {...}}                  a playable item; host calls resolve(item)
##   {"call": name, "args": {}}       run a plugin method, then redraw
##   {"info": true}                   a label with no action
## A page that couldn't load returns "error": {message, call, args}: the host shows
## the reason and a Try again row (run(call, args)) the same way in every plugin.
## A play item carries {id, title, duration?, thumbnail_url?} and whatever else
## resolve() needs. Playable rows listed on one page become the queue.
## api.redraw() rebuilds the page (data really changed); api.status(text, page) and
## api.progress_changed() only update text in place. Use the latter for progress.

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

## The host stopped waiting for resolve(); end any work behind it.
func cancel() -> void:
	pass
