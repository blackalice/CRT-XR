extends "res://scripts/plugins/plugin_base.gd"
## A plugin with pages in the menu: video sources and ROM sources both extend
## this (through their own bases). Pages are plain Dictionaries, so the host owns
## all UI and focus (menu_plugins.gd draws them):
##   {title, subtitle, section, loading, message, error, rows: [row]}
## A row is {id, label, detail, thumbnail_url, icon, emphasis, section, help, alt, go}
## where `go` is one of
##   {"page": id, "args": {}}         open another page
##   {"text": {"prompt", "page", "arg", "initial"}}  ask for text, open `page` with args[arg]
##                                    (or "call" in place of "page": run(call, args) and stay)
##   {"call": name, "args": {}, "confirm": {title, detail}}  run a plugin method, then redraw
##   {"pick_file": {title, extensions, call, arg}}  choose a file with the controller
##   {"info": true}                   a label with no action
## (video sources add {"play": item}.)
## A page that couldn't load returns "error": {message, call, args}: the host shows
## the reason and a Try again row (run(call, args)) the same way in every plugin.
## api.redraw() rebuilds the page (data really changed); api.status(text, page) and
## api.progress_changed() only update text in place. Use the latter for progress.

func page(_page_id: String, _args: Dictionary) -> Dictionary:
	return {"title": entry_label(), "rows": []}

## Called for {"call": name} rows. Return {"ok": bool, "message": String}; "root",
## "pop" or "go_page" (with "args") move between pages afterwards.
func run(_name: String, _args: Dictionary) -> Dictionary:
	return {"ok": false, "message": "Not supported"}

## Short progress text shown beside the loading item ("Downloading 40%").
func progress() -> String:
	return ""

## The host stopped waiting for this plugin; end any work behind it.
func cancel() -> void:
	pass
