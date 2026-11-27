extends "res://scripts/plugins/plugin_base.gd"
## What a "rom_source" plugin implements: something that brings games into the
## player's ROM folder (a RomM server, say). Subclass this in the plugin's entry
## script. It runs in the background from start-up while switched on, and has
## pages like a video source's (see video_source_base.gd for the page and row
## format; "play" rows are not offered). api is rom_sources.gd's RomApi:
##   api.rom_root()                     the main ROM folder, "" when none is set
##   api.folder_for(names)              {path, system, problem} for a platform's folder names
##   api.library_changed()              a game was added or removed: find the library again
##   api.notify(text)                   a short notice on the TV
##   api.redraw(), api.status(text, page) as for video sources
##   api.timer(seconds)                 a SceneTreeTimer, for polling
##   api.busy()                         a game or video is playing: hold heavy work
##   api.page_open()                    this plugin's page is on screen
## library_changed() and notify() asked for during play wait until it ends.

## The plugin was switched on (or CRT XR started with it on): begin background work.
func start() -> void:
	pass

## The plugin was switched off: stop background work. start() may follow later.
func stop() -> void:
	pass

## A game or video started (true) or ended (false). Hold downloads and disk work while busy.
func busy_changed(_busy: bool) -> void:
	pass

func page(_page_id: String, _args: Dictionary) -> Dictionary:
	return {"title": entry_label(), "rows": []}

## Called for {"call": name} rows. Return {"ok": bool, "message": String}.
func run(_name: String, _args: Dictionary) -> Dictionary:
	return {"ok": false, "message": "Not supported"}

## Short progress text for the menu's loading line; ROM sources show progress on their own rows.
func progress() -> String:
	return ""

func cancel() -> void:
	pass

func shutdown() -> void:
	stop()
