extends "res://scripts/plugins/paged_plugin_base.gd"
## What a "video_source" plugin implements. Subclass this in the plugin's entry
## script. Pages work as paged_plugin_base.gd describes, plus play rows:
##   {"play": {...}}                  a playable item; the host calls resolve(item)
## A play item carries {id, title, duration?, thumbnail_url?} and whatever else
## resolve() needs. Playable rows listed on one page become the queue.

## Turns a play item into a local video file. May await. Return {"ok": true,
## "path": "user://…"} or {"ok": false, "message": "why"}.
func resolve(_item: Dictionary) -> Dictionary:
	return {"ok": false, "message": "This plugin cannot play items"}

## The alternate action (Y, or a pause-menu tile) for a play item: {label, call, args}, or {}.
func alt_for(_item: Dictionary) -> Dictionary:
	return {}
