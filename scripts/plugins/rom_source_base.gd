extends "res://scripts/plugins/paged_plugin_base.gd"
## What a "rom_source" plugin implements: something that brings games into the
## player's ROM folder (a RomM server, say). Subclass this in the plugin's entry
## script. It runs in the background from start-up while switched on, and has
## pages as paged_plugin_base.gd describes ("play" rows are not offered).
## api is rom_sources.gd's RomApi, on top of the common plugin API:
##   api.rom_root()                     the main ROM folder, "" when none is set
##   api.folder_for(names)              {path, system, problem, wait} for a platform's folder names
##   api.find_in_library(system, piece) awaitable: the same game already in the library, or ""
##   api.library_changed()              a game was added or removed: find the library again
##   api.notify(text)                   a short notice on the TV (held during a game)
##   api.timer(seconds)                 a SceneTreeTimer, for polling
##   api.busy()                         a game is loaded: hold heavy work
##   api.page_open()                    this plugin's page is on screen
##   api.jobs()                         the job list: one job per game, for Activity
## library_changed() asked for during a game waits until it ends.

## The plugin was switched on (or CRT XR started with it on): begin background work.
func start() -> void:
	pass

## The plugin was switched off: stop background work. start() may follow later.
func stop() -> void:
	pass

## A game started (true) or ended (false). Hold downloads and disk work while busy.
func busy_changed(_busy: bool) -> void:
	pass

func shutdown() -> void:
	stop()
