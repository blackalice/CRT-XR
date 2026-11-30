extends RefCounted
## One page per plugin (Settings → Menu & access → Plugins → a plugin): its
## switch, what it is and where it lives, and every setting it brings, in one
## place. For an emulator plugin: each console's TV, its emulator options (the
## same rows as Emulation → Console settings), its BIOS and its controls. For a
## video source: opening it, and its own settings page. B returns to the list.
const CoreOptions = preload("res://scripts/emulation/core_options.gd")
## Settings → Controls, where a console's layout is changed while it plays.
const CONTROLS_CATEGORY := 4
var host: Node
var menu: Control
var plugin_id := ""
## Where the page was opened from (the Game Library, This game, the Changed
## list, Settings…): B goes back there.
var origin: Dictionary = {}

func hub() -> Node:
	return host.plugin_host

func record() -> Dictionary:
	return hub().registry.plugins.get(plugin_id, {}) if hub() != null else {}

## Opens a plugin's page; `focus` selects a row on it (a console's TV, for Sega's four consoles).
func open(id: String, focus := "") -> void:
	menu.remember(); menu.clear_input()
	plugin_id = id
	if menu.mode != "plugin_settings": origin = menu.snapshot()
	menu.mode = "plugin_settings"
	if not focus.is_empty(): menu.memory[menu.state_key()] = {"id": focus, "scroll": 0}
	menu.render()

func back() -> void:
	var to: Dictionary = origin if not origin.is_empty() else {"mode": "settings", "category": menu.category, "subsection": menu.subsection}
	origin = {}
	menu.restore(to)

func heading() -> String:
	return str(record().get("name", "Plugin"))

func subtitle() -> String:
	var found := record()
	if found.is_empty(): return ""
	return "Version %s · %s · %s" % [found.version, "On" if hub().is_enabled(plugin_id) else "Off", hub().origin_text(str(found.origin))]

## The Plugins list: one row per plugin, opening its page.
func list_rows() -> Array:
	var rows: Array = []
	if hub() == null: return rows
	for found in hub().installed():
		var id: String = found.id
		var summary := str(found.summary)
		var row: Dictionary = menu.catalog.action("plugins.open:" + id, str(found.name), func(): open(id),
			(summary + ". " if not summary.is_empty() else "") + "Its switch and all of its settings are on its page.", false, "On" if hub().is_enabled(id) else "Off")
		row["section"] = "INSTALLED"
		rows.append(row)
	return rows

## The consoles this plugin describes, in library order: from its manifest, so a
## switched-off plugin's consoles (absent from the registry) are listed too.
func consoles(found: Dictionary) -> Array:
	var systems: Dictionary = found.manifest.get("systems", {}) if "emulator" in found.capabilities else {}
	var ids: Array = systems.keys()
	ids.sort_custom(func(a, b): return float(systems[a].get("order", 1000)) < float(systems[b].get("order", 1000)))
	return ids

func items() -> Array:
	var found := record()
	var catalog = menu.catalog
	if found.is_empty():
		return [catalog.unavailable(catalog.action("plugin_page.gone", "Plugin not found", func(): pass, "", true, ""), "It was removed. Restart CRT XR to refresh the list.")]
	var enabled: bool = hub().is_enabled(plugin_id)
	var name := str(found.name)
	var rows: Array = []
	var switch := {"id": "plugins.enabled:" + plugin_id, "label": "Use this plugin", "kind": "toggle", "default": true, "visual": false, "section": "PLUGIN",
		"getter": func(): return hub().is_enabled(plugin_id),
		"setter": func(value):
			hub().set_enabled(plugin_id, bool(value))
			var note: String = catalog.plugin_switch_note(found, bool(value))
			if not note.is_empty(): menu.notify(note)
			menu.refresh(),
		"help": catalog.plugin_off_text(found)}
	rows.append(switch)
	rows.append(catalog.action("plugin_page.about", "About this plugin", func(): menu.open_help(name, about_text(found)),
		"Version, where it is installed, what it adds%s, and any problems found." % (", its emulator and licence" if "emulator" in found.capabilities else "")))
	if "video_source" in found.capabilities: rows.append_array(video_rows(found, enabled))
	if "rom_source" in found.capabilities: rows.append_array(rom_rows(found, enabled))
	var systems := consoles(found)
	if not systems.is_empty() and not enabled:
		rows.append(catalog.unavailable(catalog.action("plugin_page.off", "Its consoles' settings", func(): pass, "", true, ""),
			"Switch the plugin on to change its settings. Your settings are kept while it is off."))
		return rows
	var several := systems.size() > 1
	for system in systems: rows.append_array(console_rows(found, system, several))
	return rows

## Opening a ROM source (its pages hold its settings too).
func rom_rows(found: Dictionary, enabled: bool) -> Array:
	var name := str(found.name)
	var open_row: Dictionary = menu.catalog.action("plugin_page.open_rom", "Open " + name, func(): menu.plugins.open(plugin_id), "Opens %s, as Games → Sources → %s does." % [name, name], not enabled)
	open_row["section"] = "GAMES"
	return [menu.catalog.unavailable(open_row, "Switch the plugin on first.")]

## Opening a video source, and its settings page ("settings_page" in its manifest).
func video_rows(found: Dictionary, enabled: bool) -> Array:
	var catalog = menu.catalog
	var name := str(found.name)
	var rows: Array = []
	var open_row: Dictionary = catalog.action("plugin_page.open", "Open " + name, func(): menu.plugins.open(plugin_id), "Opens %s, as Videos → %s does." % [name, name], not enabled)
	open_row["section"] = "VIDEOS"
	rows.append(catalog.unavailable(open_row, "Switch the plugin on first."))
	var settings_page := str(found.manifest.get("settings_page", ""))
	if not settings_page.is_empty():
		var settings: Dictionary = catalog.action("plugin_page.settings", name + " settings", func(): menu.plugins.open(plugin_id, settings_page),
			"%s's own settings: tools, storage and the like." % name, not enabled)
		rows.append(catalog.unavailable(settings, "Switch the plugin on first."))
	return rows

## One console's settings: its TV, emulator options, BIOS and controls.
func console_rows(found: Dictionary, system: String, several: bool) -> Array:
	var catalog = menu.catalog
	var registry = host.emulator.Registry
	var manifest_spec: Dictionary = found.manifest.systems[system]
	var spec: Dictionary = registry.SYSTEMS.get(system, {})
	var title := str(spec.get("name", manifest_spec.name))
	var rows: Array = []
	# A console another plugin or CRT XR itself already provides is not this plugin's.
	if spec.is_empty() or str(spec.get("plugin", "")) != str(found.name):
		var reason := "Not available: CRT XR or another plugin already provides it, or it is not switched on for this console."
		for line in registry.plugin_diagnostics:
			if str(line).begins_with(str(found.name) + ":") and ("“%s”" % system) in str(line): reason = str(line).get_slice(": ", 1)
		var row: Dictionary = catalog.unavailable(catalog.action("plugin_page.console:" + system, title, func(): pass, "", true, ""), reason)
		row["section"] = title.to_upper()
		return [row]
	var prefix := (str(spec.get("short", title)) + " · ") if several else ""
	var tv: Dictionary = catalog.console_tv_row(system)
	tv["label"] = prefix + tv.label
	tv["section"] = title.to_upper()
	tv["section_detail"] = "For all %s games. Emulator options apply next time you load a game." % title
	rows.append(tv)
	for definition in CoreOptions.definitions(system):
		var row: Dictionary = catalog.core_option_row(system, "", definition)
		row["label"] = prefix + str(row.label)
		rows.append(row)
	if spec.has("bios_any") or spec.has("bios_optional"): rows.append(bios_row(system, prefix))
	rows.append(controls_row(system, title, prefix))
	return rows

func bios_row(system: String, prefix: String) -> Dictionary:
	var catalog = menu.catalog
	var registry = host.emulator.Registry
	var spec: Dictionary = registry.SYSTEMS[system]
	var found: Array = catalog.bios_found(system)
	var needed := spec.has("bios_any")
	var value := "Found" if not found.is_empty() else ("Needed" if needed else "Optional")
	var text: String = "\n".join(catalog.bios_lines(system)) + "\n## Where to put it\nThe bios folder next to your roms folder, or " + registry.preferred_bios_folder() + "."
	return catalog.action("plugin_page.bios:" + system, prefix + "BIOS", func(): menu.open_help(str(spec.name) + " BIOS", text),
		bios_help(spec) if needed else "Optional: a real BIOS can improve compatibility. Select for what was found and where to put one.", false, value)

## Names the BIOS files when they are few; otherwise how many, and the article lists them.
func bios_help(spec: Dictionary) -> String:
	var names: Array = spec.bios_any
	if names.size() <= 3: return "%s needs one of: %s." % [spec.name, ", ".join(PackedStringArray(names))]
	return "%s needs a BIOS: any of %d known files. Select for which were found and where to put one." % [spec.name, names.size()]

## The console's layout, with or without one of its games playing (then this game's too).
func controls_row(system: String, title: String, prefix: String) -> Dictionary:
	var emulator = host.emulator
	var playing: bool = emulator.loaded and emulator.system_id == system
	return menu.catalog.action("plugin_page.controls:" + system, prefix + "Controls", func(): open_controls(system),
		("The %s layout and its presets, or this game's own." % title) if playing else ("The layout every %s game starts with, and its presets. A game can have its own while it plays." % title), false, "›")

## Opens Settings → Controls for this console; B comes back to this page.
func open_controls(system: String) -> void:
	var back := {"mode": "plugin_settings", "category": menu.category, "subsection": menu.subsection}
	var emulator = host.emulator
	menu.controls.console_system = "" if emulator.loaded and emulator.system_id == system else system
	menu.remember()
	menu.jump_to_setting(CONTROLS_CATEGORY, 0, "controls.preset")
	menu.settings_origin = back

## Everything about a plugin, for its About article.
func about_text(found: Dictionary) -> String:
	var lines: Array[String] = []
	var summary := str(found.summary)
	if not summary.is_empty(): lines.append(summary + ".")
	lines.append("## The plugin")
	lines.append("Version := " + str(found.version))
	lines.append("Installed := " + hub().origin_text(str(found.origin)))
	var folder := str(found.dir)
	lines.append("Folder := " + (ProjectSettings.globalize_path(folder) if folder.begins_with("res://") or folder.begins_with("user://") else folder))
	lines.append("State := " + ("On" if hub().is_enabled(plugin_id) else "Off"))
	var systems := consoles(found)
	if not systems.is_empty():
		lines.append("## What it adds")
		for system in systems:
			var spec: Dictionary = found.manifest.systems[system]
			lines.append("- %s: %s" % [spec.name, ", ".join(PackedStringArray(Array(spec.get("extensions", [])).map(func(e): return "." + str(e))))])
		var cores: Dictionary = found.manifest.get("cores", {})
		for core in cores:
			lines.append("## Emulator")
			lines.append("Core := " + str(core))
			var licences: Array = cores[core].get("licenses", [])
			if not licences.is_empty(): lines.append("Licence := " + ", ".join(PackedStringArray(licences)) + " (in its folder, with its source and build record)")
	if "video_source" in found.capabilities:
		lines.append("## What it adds")
		lines.append("- Videos → " + str(found.name))
	if "rom_source" in found.capabilities:
		lines.append("## What it adds")
		lines.append("- Games → Sources → " + str(found.name) + ": games it brings in go into your ROM folder")
	var problems: Array = (Array(hub().registry.diagnostics) + Array(host.emulator.Registry.plugin_diagnostics)).filter(func(line): return str(line).begins_with(str(found.name) + ":") or str(line).contains(folder))
	if not problems.is_empty():
		lines.append("## Problems")
		for line in problems: lines.append("- " + str(line))
	lines.append("## Removing it")
	lines.append("Switch it off to hide it and keep its folder, or delete its folder and restart CRT XR. Your saves and settings stay.")
	return "\n".join(lines)
