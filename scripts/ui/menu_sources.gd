extends RefCounted
## Sources: where a section's content comes from, your folders next to its
## plugins, with one line of status each and "Add a source" for plugins that
## are installed but switched off. Videos and Music each open theirs from a
## Sources row; Games keeps its own page (Game sources, the library_tools mode)
## and uses rows() from here for its plugins.
## kind -> the plugin capability that adds sources to it ("" when none exists yet).
const CAPABILITIES := {"games": "rom_source", "videos": "video_source", "music": ""}
var host: Node
var menu: Control
var kind := "videos"
var origin := {}

func open(which: String) -> void:
	kind = which
	menu.remember()
	if menu.mode != "sources": origin = menu.snapshot()
	menu.clear_input(); menu.error_label.hide()
	menu.mode = "sources"; menu.render()

func back() -> void:
	menu.restore(origin if not origin.is_empty() else {"mode": "pause", "category": menu.category, "subsection": menu.subsection})

func heading() -> String:
	return {"videos": "Video sources", "music": "Music sources"}.get(kind, "Sources")

func subtitle_text() -> String:
	return {"videos": "Where CRT XR finds your videos", "music": "Where CRT XR finds your music"}.get(kind, "")

func items() -> Array:
	var result: Array = []
	var folders := "YOUR FOLDERS"
	match kind:
		"videos":
			var folder := str(host.video_dir)
			result.append(menu.entry(menu.catalog.action("sources.video_folder", "Video folder", func(): menu.videos.open_video_folder_picker(), "Choose the folder holding your videos. Your files stay where they are.", false, "›"),
				folders, "folder", "" if not folder.is_empty() else "primary", menu.short_path(folder) if not folder.is_empty() else "Not chosen yet"))
		"music":
			var folder := str(host.music_folder)
			result.append(menu.entry(menu.catalog.action("sources.music_folder", "Music folder", func(): menu.music.open_music_browser(), "Browse your music; first-run setup or Settings choose where it opens.", false, "›"),
				folders, "folder", "", menu.short_path(folder) if not folder.is_empty() else "Not chosen yet"))
			var station := str(host.music.station_url)
			result.append(menu.entry(menu.catalog.action("sources.radio", "Radio stream", func(): menu.music.edit_radio_url(), "A direct MP3 stream URL to play as radio.", false, "Edit"),
				folders, "network", "", station if not station.is_empty() else "None yet"))
	result.append_array(rows(kind, "FROM PLUGINS", "sources"))
	return result

## The plugins adding sources to `which`: one row each with its status, then
## "Add a source" for those installed but switched off. Used here and by Game sources.
func rows(which: String, section: String, prefix: String) -> Array:
	var result: Array = []
	var capability := str(CAPABILITIES.get(which, ""))
	var hub = host.get("plugin_host")
	if capability.is_empty() or hub == null:
		result.append(info(prefix + ".none", "No plugins add %s yet" % which, section))
		return result
	var installed: Array = hub.registry.with_capability(capability)
	for record in installed:
		if not hub.is_enabled(record.id): continue
		var id: String = record.id
		result.append(menu.entry(menu.catalog.action(prefix + ".source:" + id, str(record.name), func(): menu.plugins.open(id), str(record.summary) + ".", false, "›"),
			section, "network" if capability == "rom_source" else "video", "", status(record)))
	var off: Array = installed.filter(func(record): return not hub.is_enabled(record.id))
	for record in off:
		var id: String = record.id
		result.append(menu.entry(menu.catalog.action(prefix + ".add:" + id, "Add " + str(record.name), func(): menu.plugin_settings.open(id), "Installed but switched off. {A} opens its page to switch it on.", false, "›"),
			"ADD A SOURCE", "check", "", str(record.summary)))
	if installed.is_empty(): result.append(info(prefix + ".none", "No %s plugins installed" % which.trim_suffix("s"), section))
	return result

## One line of status: a running plugin says it itself ("Paired with …"); others give their summary.
func status(record: Dictionary) -> String:
	var hub = host.plugin_host
	var object = hub.instances.get(record.id)
	if object != null and object.has_method("entry_detail"): return str(object.entry_detail())
	return str(record.summary)

func info(id: String, text: String, section: String) -> Dictionary:
	return menu.entry(menu.catalog.unavailable(menu.catalog.action(id, text, func(): pass, "", true, ""), ""), section)
