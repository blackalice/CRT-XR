extends RefCounted
## Arcade romsets, from the arcade plugin's table (scripts/build-arcade-db.py,
## read from FinalBurn Neo's DATs): what each set is called, whether it's a game
## (not a BIOS), whether it runs vertically, and whether a ZIP on disk has the
## ROMs the core needs, so a wrong or incomplete set gets a plain message
## instead of a black screen.
const Archive = preload("res://scripts/content/rom_archive.gd")

## set name -> {title, year, maker, system, parent, romof, bios, vertical, status, roms: [[crc, size, shared]]}
static var sets: Dictionary = {}
static var loaded_from := ""

## Reads a table (gzip TSV) once per path; `text` replaces it (checks).
static func load_table(path: String, text := "") -> void:
	if text.is_empty() and loaded_from == path and not sets.is_empty(): return
	if text.is_empty():
		var packed := FileAccess.get_file_as_bytes(path)
		if packed.is_empty(): return
		text = packed.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	sets.clear()
	loaded_from = path
	for line in text.split("\n", false):
		var f := line.split("\t")
		if f.size() < 9: continue
		var roms: Array = []
		for item in f[8].split(" ", false):
			var shared := item.begins_with("*")
			var parts := item.trim_prefix("*").split(":")
			if parts.size() == 2: roms.append([parts[0], int(parts[1]), shared])
		sets[f[0]] = {"title": f[1], "year": f[2], "maker": f[3], "system": f[4], "parent": f[5], "romof": f[6],
			"bios": f[7].contains("b"), "vertical": f[7].contains("v"),
			"status": "good" if f[7].contains("g") else ("imperfect" if f[7].contains("i") else ("preliminary" if f[7].contains("p") else "")),
			"roms": roms}

static func romset_name(path: String) -> String:
	return path.get_file().get_basename().to_lower()

static func info(path: String) -> Dictionary:
	return sets.get(romset_name(path), {})

## A playable game: known to the core and not a BIOS. Unknown sets count as
## games too (a newer set than the table), so the library still lists them.
static func is_game(path: String) -> bool:
	var known := info(path)
	return known.is_empty() or not known.bios

static func title(path: String) -> String:
	return str(info(path).get("title", ""))

## Other folders a BIOS or parent set may be in, after the game's own (the
## registry fills it: the other arcade folders and the BIOS folders, since
## RomM and ES-DE often keep neogeo.zip in neogeo/ or bios/).
static var other_folders: Array[String] = []

## Where a set's ZIP is: beside the game first, then the other folders; "" if nowhere.
static func find_set(set_name: String, folder: String) -> String:
	if set_name.is_empty(): return ""
	var folders: Array[String] = [folder]
	folders.append_array(other_folders)
	for each in folders:
		var candidate := each.path_join(set_name + ".zip")
		if FileAccess.file_exists(candidate): return candidate
	return ""

## The game's parent set and BIOS, by set name ("" for none).
static func companions(path: String) -> Array[String]:
	var known := info(path)
	if known.is_empty(): return ["", ""]
	var parent_name: String = known.parent
	var bios_name: String = known.romof if known.romof != known.parent else (str(sets.get(parent_name, {}).get("romof", "")) if not parent_name.is_empty() else "")
	return [parent_name, bios_name]

## The parent and BIOS ZIPs the game needs that aren't beside it but were
## found elsewhere: the host copies these where the core looks.
static func needed_elsewhere(path: String) -> Array[String]:
	var found: Array[String] = []
	for set_name in companions(path):
		if set_name.is_empty() or FileAccess.file_exists(path.get_base_dir().path_join(set_name + ".zip")): continue
		var where := find_set(set_name, path.get_base_dir())
		if not where.is_empty(): found.append(where)
	return found

## What's wrong with a set, in plain words, or "" when every ROM is there (in
## its ZIP, its parent's or its BIOS's, beside it or in the other folders).
## Unknown sets aren't judged.
static func problem(path: String) -> String:
	var known := info(path)
	if known.is_empty(): return ""
	var folder := path.get_base_dir()
	var have := crcs(path)
	var names := companions(path)
	var parent_name := names[0]
	var bios_name := names[1]
	var parent_zip := find_set(parent_name, folder)
	if not parent_zip.is_empty(): have.merge(crcs(parent_zip))
	# A BIOS's ROMs ride in its own ZIP. FinalBurn Neo lists them in the game's
	# set too (every Neo Geo BIOS version, of which the core needs only one), so
	# with the BIOS present they aren't counted against the game.
	var bios_roms := {}
	if not bios_name.is_empty() and sets.has(bios_name) and sets[bios_name].bios:
		if crcs(find_set(bios_name, folder)).is_empty():
			return "%s needs %s.zip (the %s BIOS), beside it, in another arcade folder or in your BIOS folder." % [known.title, bios_name, sets[bios_name].title]
		for rom in sets[bios_name].roms: bios_roms[rom[0]] = true
	var missing := 0
	var total := 0
	for rom in known.roms:
		if bios_roms.has(rom[0]): continue
		total += 1
		if not have.has(rom[0]): missing += 1
	if missing == 0: return ""
	if not parent_name.is_empty() and parent_zip.is_empty() and missing < total:
		return "%s is a clone: it also needs its parent set, %s.zip, beside it or in another arcade folder." % [known.title, parent_name]
	if missing == total:
		return "%s doesn't match FinalBurn Neo's set (none of its ROMs are the ones it expects). It may be for another emulator version." % known.title
	return "%s is missing %d of %d ROMs for FinalBurn Neo. The set may be for another emulator version." % [known.title, missing, total]

## CRC-32s in a ZIP, as a set (hex string -> true).
static func crcs(zip_path: String) -> Dictionary:
	var result := {}
	if not FileAccess.file_exists(zip_path): return result
	for entry in Archive.entries(zip_path): result["%08x" % int(entry.crc)] = true
	return result
