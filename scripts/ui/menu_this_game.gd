extends RefCounted
## The This game page (docs/SETTINGS-SIMPLIFICATION-PLAN.md, phase 3): what one
## game does differently from your setup (its own picture values, TV, look,
## emulator options and controls), each line leading to the setting while the
## game plays, and Reset this game. Opened from the pause menu's Settings during
## play, and from a game's page in the library without starting it.
const GameTitle = preload("res://scripts/content/game_title.gd")
const CoreOptions = preload("res://scripts/emulation/core_options.gd")
const Layouts = preload("res://scripts/emulation/controller_layouts.gd")
const TVS := ["standard", "wide"]
var host: Node
var menu: Control
var path := ""
var system := ""
var hash := ""
var origin: Dictionary = {}

func Registry():
	return host.emulator.Registry

func open_playing() -> void:
	var emulator = host.emulator
	open_game(emulator.rom_path, emulator.system_id, emulator.rom_hash)

## A game in the library, playing or not.
func open_file(file: String) -> void:
	var registry = Registry()
	open_game(file, registry.identify(file), registry.content_hash(file))

func open_game(file: String, console: String, content: String) -> void:
	menu.remember(); menu.clear_input()
	path = file; system = console; hash = content
	# Opened again from here (after a reset, say), B still goes back to where it came from.
	if menu.mode != "this_game": origin = menu.snapshot()
	menu.mode = "this_game"
	menu.render()

func back() -> void:
	menu.restore(origin if not origin.is_empty() else {"mode": "pause", "category": menu.category, "subsection": menu.subsection})

## True while this game is the one playing: then its lines lead to the settings.
func playing() -> bool:
	return host.emulator.loaded and host.emulator.rom_hash == hash and not hash.is_empty()

func console_name() -> String:
	var spec: Dictionary = Registry().SYSTEMS.get(system, {})
	return str(spec.get("short", spec.get("name", "its console")))

func heading() -> String:
	return GameTitle.of(path)

func subtitle() -> String:
	var count := differences().size()
	var spec: Dictionary = Registry().SYSTEMS.get(system, {})
	return "%s · %s" % [spec.get("name", "Game"), ("%d %s from your setup" % [count, "difference" if count == 1 else "differences"]) if count > 0 else "Same as your setup"]

## The picture field each Picture row edits, with its label (read from the rows).
func picture_labels() -> Dictionary:
	var labels := {}
	for page in menu.catalog.pages(1):
		for row in page.rows:
			if row is Dictionary and row.has("picture_field"): labels[str(row.picture_field)] = [str(row.label), str(row.id)]
	return labels

## What this game does differently: [{label, value, detail, go}], go being [category, tab, row id] or [].
func differences() -> Array:
	return differences_of(path, system, hash)

func differences_of(path: String, system: String, hash: String) -> Array:
	if hash.is_empty(): return []
	var prefs = host.display_settings
	var result: Array = []
	var labels := picture_labels()
	for tv in TVS:
		var patch = prefs.data.pictures.get("game.%s.content.%s" % [tv, hash], {})
		if not patch is Dictionary: continue
		var fields: Array = patch.keys()
		fields.sort()
		for field in fields:
			var named: Array = labels.get(field, [str(field).get_slice(".", 1).capitalize(), ""])
			result.append({"label": str(named[0]), "value": value_text(patch[field]), "detail": "Picture, on the %s TV" % tv, "go": setting_place(str(named[1]))})
	var screen := str(prefs.entry("games", hash).get("screen", ""))
	if not screen.is_empty(): result.append({"label": "TV", "value": "Wide" if screen == "wide" else "Standard", "detail": "Picture → Fit & TV", "go": setting_place("picture.cabinet")})
	var look: String = prefs.look_for_game(hash, path)
	if not look.is_empty(): result.append({"label": "Look", "value": prefs.look_name(look), "detail": "Picture → Looks", "go": [1, 0, ""]})
	for definition in CoreOptions.definitions(system):
		var own := CoreOptions.read_value(system, hash, str(definition[0]))
		if own.is_empty(): continue
		var index: int = definition[3].find(own)
		result.append({"label": str(definition[1]), "value": str(definition[2][index]) if index >= 0 else own, "detail": "Emulator option", "go": [10, 0, "core.%s.%s.%s" % [system, hash, definition[0]]]})
	if Layouts.has_game_layout(hash): result.append({"label": "Controls", "value": "Its own layout", "detail": "Games → Controls", "go": [10, 2, "controls.preset"]})
	return result

static func value_text(value) -> String:
	if value is float: return str(snappedf(value, 0.01))
	if value is bool: return "On" if value else "Off"
	return str(value)

## Where a row is in Settings: [category, tab, id], or [] when not found.
func setting_place(id: String) -> Array:
	if id.is_empty(): return []
	for category in [1, 10]:
		var pages: Array = menu.catalog.pages(category)
		for tab in range(pages.size()):
			if pages[tab].rows.any(func(row): return row is Dictionary and str(row.get("id", "")) == id): return [category, tab, id]
	return []

func items() -> Array:
	var catalog = menu.catalog
	var rows: Array = []
	var found := differences()
	var live := playing()
	for index in range(found.size()):
		var item: Dictionary = found[index]
		var go: Array = item.go
		var row: Dictionary = catalog.action("this_game.diff.%d" % index, str(item.label), func(): open_setting(go),
			("%s. Select to change it." % item.detail) if live and not go.is_empty() else ("%s. Start the game to change it." % item.detail if not live else str(item.detail)), false, str(item.value))
		if index == 0:
			row["section"] = "Different from your setup"
			row["section_detail"] = "Everything else follows your %s and all-games settings." % console_name()
		rows.append(row)
	if found.is_empty():
		rows.append(catalog.unavailable(catalog.action("this_game.same", "Nothing different", func(): pass, "", true, ""),
			"This game follows your %s and all-games settings. Changes you make while it plays are kept for it." % console_name()))
		rows[0]["section"] = "Different from your setup"
	var reset: Dictionary = catalog.unavailable(catalog.action("this_game.reset", "Reset this game…", confirm_reset,
		"Its picture, TV, look, emulator options and controls go back to your %s and all-games settings. Saves and its resume point are kept." % console_name(), found.is_empty(), ""),
		"Nothing to reset: it already follows your setup.")
	reset["emphasis"] = "danger"
	rows.append(reset)
	var registry = Registry()
	var plugin_id := str(registry.SYSTEMS.get(system, {}).get("plugin_id", ""))
	var change: Array = []
	if live:
		change.append(catalog.action("this_game.picture", "Picture", func(): open_setting([1, 0, ""]), "This game's look, tube, colour and fit. Y on a changed setting says where else it applies.", false, "›"))
		change.append(catalog.action("this_game.options", "Emulator options", func(): open_setting([10, 0, ""]), "This game's emulator options.", false, "›"))
		change.append(catalog.action("this_game.controls", "Controls", func(): open_setting([10, 2, "controls.preset"]), "This game's controller layout.", false, "›"))
	if not plugin_id.is_empty():
		change.append(catalog.action("this_game.console", "All %s games" % console_name(), func(): menu.plugin_settings.open(plugin_id, "core.tv." + system),
			"The %s page: the TV, emulator options, BIOS and controls every %s game starts with." % [console_name(), console_name()], false, "›"))
	if live: change.append(catalog.action("this_game.all", "All settings", func(): menu.open_settings_for_game(), "View, room, sound, menus and the rest.", false, "›"))
	if not change.is_empty():
		change[0]["section"] = "Change"
		rows.append_array(change)
	return rows

## Opens a setting (or a tab); B comes back here.
func open_setting(go: Array) -> void:
	if go.is_empty(): return
	var back_to := {"mode": "this_game", "category": menu.category, "subsection": menu.subsection}
	menu.remember()
	menu.jump_to_setting(int(go[0]), int(go[1]), str(go[2]))
	menu.settings_origin = back_to

func confirm_reset() -> void:
	menu.ask("Reset this game's settings?", "%s goes back to your %s and all-games picture, TV, look, emulator options and controls. Its saves and resume point are kept." % [heading(), console_name()], reset, "", "Reset")

## What a console's games do differently from all games: its own picture values on
## each TV, TV, look, emulator options and controls. go: [category, tab, id], or
## ["page", plugin id, row id] for the console's page.
func console_differences(console: String) -> Array:
	var registry = Registry()
	var spec: Dictionary = registry.SYSTEMS.get(console, {})
	if spec.is_empty(): return []
	var prefs = host.display_settings
	var plugin_id := str(spec.get("plugin_id", ""))
	var page := func(row: String) -> Array: return ["page", plugin_id, row] if not plugin_id.is_empty() else []
	var result: Array = []
	var labels := picture_labels()
	for tv in TVS:
		var patch = prefs.data.pictures.get("game.%s.platform.%s" % [tv, console], {})
		if not patch is Dictionary: continue
		var fields: Array = patch.keys()
		fields.sort()
		for field in fields:
			var named: Array = labels.get(field, [str(field).get_slice(".", 1).capitalize(), ""])
			result.append({"label": str(named[0]), "value": value_text(patch[field]), "detail": "Picture, on the %s TV" % tv, "go": setting_place(str(named[1])) if host.emulator.loaded and host.emulator.system_id == console else []})
	var screen := str(prefs.entry("platforms", console).get("screen", ""))
	if not screen.is_empty(): result.append({"label": "TV", "value": "Wide" if screen == "wide" else "Standard", "detail": "On its page", "go": page.call("core.tv." + console)})
	var look: String = prefs.look_for_console(console)
	if not look.is_empty(): result.append({"label": "Look", "value": prefs.look_name(look), "detail": "Picture → Looks", "go": []})
	for definition in CoreOptions.definitions(console):
		var value := CoreOptions.read_value(console, "", str(definition[0]))
		if value.is_empty(): continue
		var index: int = definition[3].find(value)
		result.append({"label": str(definition[1]), "value": str(definition[2][index]) if index >= 0 else value, "detail": "Emulator option, on its page", "go": page.call("core.%s..%s" % [console, definition[0]])})
	if Layouts.resolve(console, spec, "") != Layouts.standard(console, spec):
		result.append({"label": "Controls", "value": "Its own layout", "detail": "On its page", "go": page.call("plugin_page.controls:" + console)})
	return result

## Opens where a difference is changed: a setting, or a row on the console's page.
func open_place(go: Array) -> void:
	if go.is_empty(): return
	if str(go[0]) == "page": menu.plugin_settings.open(str(go[1]), str(go[2])); return
	open_setting(go)

func confirm_reset_console(console: String) -> void:
	var spec: Dictionary = Registry().SYSTEMS.get(console, {})
	var short := str(spec.get("short", spec.get("name", console)))
	menu.ask("Reset all %s games?" % short, "%s games go back to the picture, TV, look, emulator options and controls you use for all games. Games with their own settings keep them." % short,
		func(): reset_console(console), "", "Reset")

## Clears what a console's games share; they then follow all games (each game keeps its own).
func reset_console(console: String) -> void:
	var prefs = host.display_settings
	prefs.commit()
	for tv in TVS: prefs.data.pictures.erase("game.%s.platform.%s" % [tv, console])
	prefs.data.platforms.erase(console)
	prefs.look_links().erase("platform." + console)
	for definition in CoreOptions.definitions(console): CoreOptions.write_value(console, "", str(definition[0]), "")
	Layouts.save("console", console, null)
	if host.emulator.loaded and host.emulator.system_id == console:
		prefs.applied.clear()
		prefs.refresh_screen()
		host.emulator.reload_controls()
	host.settings_dirty = true
	menu.notify("All %s games follow your setup again" % console_name_of(console))
	menu.refresh()

func console_name_of(console: String) -> String:
	var spec: Dictionary = Registry().SYSTEMS.get(console, {})
	return str(spec.get("short", spec.get("name", console)))

## Clears everything this game keeps for itself; it then follows its console and all games.
func reset() -> void:
	var prefs = host.display_settings
	var live := playing()
	if live: prefs.commit()
	for tv in TVS: prefs.data.pictures.erase("game.%s.content.%s" % [tv, hash])
	prefs.data.games.erase(hash)
	prefs.look_links().erase("game." + hash)
	prefs.look_links().erase("path." + path)
	for definition in CoreOptions.definitions(system): CoreOptions.write_value(system, hash, str(definition[0]), "")
	Layouts.save("game", hash, null)
	if live:
		prefs.applied.clear()
		prefs.refresh_screen()
		host.emulator.reload_controls()
	host.settings_dirty = true
	menu.notify("%s follows your setup again" % heading())
	menu.refresh()
