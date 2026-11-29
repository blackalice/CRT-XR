extends RefCounted
## The Storage page: free space where your games and CRT XR's own files live,
## then everything CRT XR keeps that it can make again (storage.gd), each with
## its size, its limit and Clear. Clearing never touches games, saves or
## settings. Settings → Scenes & help → System → Storage.
const Storage = preload("res://scripts/activity/storage.gd")
## Below this much free space a drive is shown as a warning.
const LOW_SPACE := 2 * 1024 * 1024 * 1024
var host: Node
var menu: Control
var origin := {}
var connected := false

func storage() -> Node:
	var caches = host.get("storage") if host != null else null
	return caches if caches != null and is_instance_valid(caches) else null

func open() -> void:
	var store := storage()
	if store == null: return
	if not connected:
		connected = true
		store.measured.connect(func(): if menu.mode == "storage" and menu.visible: menu.refresh())
	menu.remember()
	if menu.mode != "storage": origin = menu.snapshot()
	menu.clear_input(); menu.error_label.hide()
	menu.mode = "storage"
	store.measure()
	menu.render()

func back() -> void:
	menu.restore(origin if not origin.is_empty() else {"mode": "pause", "category": menu.category, "subsection": menu.subsection})

func subtitle_text() -> String:
	var store := storage()
	if store == null: return ""
	if store.measuring and store.sizes.is_empty(): return "Measuring…"
	var total := 0
	for cache in store.caches: total += int(store.sizes.get(cache.id, 0))
	return "%s kept by CRT XR that it can make again" % Storage.size_text(total)

func items() -> Array:
	var store := storage()
	var result: Array = []
	if store == null: return result
	var drives := "DRIVES"
	var places: Array = []
	if not str(host.default_rom_dir).is_empty(): places.append(["storage.drive.roms", "Where your games are", str(host.default_rom_dir)])
	places.append(["storage.drive.data", "Where CRT XR keeps its files", ProjectSettings.globalize_path("user://")])
	for place in places:
		var free := Storage.space_left(str(place[2]))
		var low := free >= 0 and free < LOW_SPACE
		var value := "Not available" if free < 0 else "%s free" % Storage.size_text(free)
		var help := ("Free space on the drive with your games." if str(place[0]).ends_with("roms") else "Free space on the drive with CRT XR's own files.") + (" It's running low: clear something below, or free space on the drive." if low else "")
		result.append(menu.entry(menu.catalog.action(str(place[0]), str(place[1]), func(): pass, help, false, value), drives, "drive", "danger" if low else "", menu.short_path(str(place[2]))))
	var section := "KEPT BY CRT XR"
	for cache in store.caches:
		var id: String = cache.id
		var measured: bool = store.sizes.has(id)
		var size: int = int(store.sizes.get(id, 0))
		var parts: Array = []
		if not measured: parts.append("Measuring…")
		elif int(cache.limit) > 0: parts.append("%s of %s" % [Storage.size_text(size), Storage.size_text(int(cache.limit))])
		else: parts.append(Storage.size_text(size))
		if not str(cache.note).is_empty(): parts.append(str(cache.note))
		var in_use: bool = not store.can_clear(cache)
		var empty: bool = measured and size == 0
		var title: String = str(cache.title)
		var item: Dictionary = menu.catalog.action("storage.cache:" + id, title, func():
			menu.ask("Clear %s?" % title.to_lower(), "CRT XR deletes these files and makes them again when they're needed. Your games, saves and settings stay.", func():
				if store.clear(id): menu.notify("%s cleared" % title)
				menu.refresh()), "{A} clears it. " + ("Oldest files go first once it passes its limit." if int(cache.limit) > 0 else ""), in_use or empty, "Clear")
		if in_use: item = menu.catalog.unavailable(item, "In use while a game plays. Close the game to clear it.")
		elif empty:
			item["value"] = "Empty"
			item["help"] = "Nothing kept here yet."
		result.append(menu.entry(item, section, "clear", "", " · ".join(parts)))
	result.append(menu.entry(menu.catalog.unavailable(menu.catalog.action("storage.note", "Games you added, from RomM or anywhere, are never cleared here", func(): pass, "", true, ""), ""), section))
	return result
