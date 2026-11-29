extends RefCounted
## What every plugin sees of CRT XR. Video sources get video_sources.gd's
## VideoApi (playback checks); ROM sources get rom_sources.gd's RomApi (the ROM
## folder and the library).
var owner: Node
var plugin_id := ""

func http() -> Node: return owner.http

## Every job in progress (jobs.gd): start one per thing the player would recognise
## (a game, a video, a tool update) and report its progress; the menu shows it.
func jobs() -> Node: return owner.jobs

## Lists a folder of this plugin's on the Storage page, with its size, `limit`
## (bytes; 0 for none, otherwise trimmed oldest-first) and Clear.
func cache(title: String, path: String, limit := 0, note := "") -> void:
	owner.storage.declare(plugin_id + ":" + title, {"title": title, "path": path, "limit": limit, "note": note, "source": plugin_id})

func data_dir() -> String:
	var path: String = owner.DATA_ROOT.path_join(plugin_id)
	DirAccess.make_dir_recursive_absolute(path)
	return path

func load_script(relative: String) -> GDScript:
	return owner.Registry.load_script(str(owner.registry.plugins[plugin_id].dir).path_join(relative))

## The page's data changed: rebuilds it. Use sparingly; it redraws every row.
func redraw() -> void: owner.changed.emit()
## A progress line for `page` (all pages when empty), written in place. "" clears it.
func status(text: String, page := "") -> void: owner.videos.status_changed.emit(text, page)
## The loading item's progress() changed: updated in place, nothing is rebuilt.
func progress_changed() -> void: owner.videos.progress_changed.emit()
