extends RefCounted
## Arcade romsets, from an arcade plugin's table (scripts/build-arcade-db.py, from
## FinalBurn Neo's DATs or MAME's -listxml): what each set is called, whether it's a game
## (not a BIOS), whether it runs vertically, and whether a ZIP on disk has the
## ROMs the core needs, so a wrong or incomplete set gets a plain message
## instead of a black screen.
const Archive = preload("res://scripts/content/rom_archive.gd")

## set name -> {title, year, maker, system, parent, romof, bios, vertical, status, roms_raw}
## for the table in use (load_table); roms_of() reads a set's ROM list.
static var sets: Dictionary = {}
static var loaded_from := ""
## Every table read so far, by path: FinalBurn Neo's and MAME's are both in use,
## and switching between them mustn't read a file again.
static var tables: Dictionary = {}
## The arcade plugins' tables, set as plugins load: titles can be read from them
## before anything has identified an arcade game (GameTitle).
static var default_tables: Array[String] = []
## Whether a path is in an arcade console's folder (set by the registry): only
## those are named from the arcade lists, so nes/contra.zip stays the NES game.
static var in_arcade_folder: Callable

## A romset's title from the table, loading it if needed; "" when the name isn't
## a known set. Only short set-style names (no spaces or brackets) are looked up,
## so "Super Mario World (USA).zip" is never taken for one.
static func title_for_file(path: String) -> String:
	var set_name := romset_name(path)
	if set_name.is_empty() or " " in set_name or "(" in set_name: return ""
	if not in_arcade_folder.is_valid() or not in_arcade_folder.call(path): return ""
	for table in default_tables:
		if not tables.has(table): read_table(table)
		var found: Dictionary = tables.get(table, {}).get(set_name, {})
		if not found.is_empty(): return str(found.title)
	return ""

## Makes a table (gzip TSV) the one in use, reading it once per path; `text`
## replaces it (checks).
static func load_table(path: String, text := "") -> void:
	if text.is_empty() and loaded_from == path and not sets.is_empty(): return
	if not text.is_empty() or not tables.has(path): read_table(path, text)
	sets = tables.get(path, {})
	loaded_from = path

## Reads a table into `tables`. A set's ROM list stays text until it's needed
## (roms_of): MAME's table lists hundreds of thousands of ROMs.
static func read_table(path: String, text := "") -> void:
	if text.is_empty():
		var packed := FileAccess.get_file_as_bytes(path)
		if packed.is_empty():
			tables[path] = {}
			return
		text = packed.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	var table := {}
	for line in text.split("\n", false):
		var f := line.split("\t")
		if f.size() < 9: continue
		table[f[0]] = {"title": f[1], "year": f[2], "maker": f[3], "system": f[4], "parent": f[5], "romof": f[6],
			"bios": f[7].contains("b"), "vertical": f[7].contains("v"), "disk": f[7].contains("d"),
			"status": "good" if f[7].contains("g") else ("imperfect" if f[7].contains("i") else ("preliminary" if f[7].contains("p") else "")),
			"roms_raw": f[8]}
	tables[path] = table
	by_crc.erase(path)

## A set's ROMs: [[crc, size, shared with its parent]].
static func roms_of(entry: Dictionary) -> Array:
	if not entry.has("roms"):
		var roms: Array = []
		for item in str(entry.get("roms_raw", "")).split(" ", false):
			var shared := item.begins_with("*")
			var parts := item.trim_prefix("*").split(":")
			if parts.size() == 2: roms.append([parts[0], int(parts[1]), shared])
		entry["roms"] = roms
	return entry.roms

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

## A ZIP whose name the list doesn't know, recognised by its ROMs: the set
## (in the table in use) that holds every ROM it has and the most of them, or
## "" when none does. Old names (MAME's "megamn2a" for "megaman2a") are the
## usual reason. The checksum index is built once per table, on first need.
static var by_crc: Dictionary = {}
static func recognise(path: String) -> String:
	var have := {}
	for entry in Archive.entries(path):
		var file := str(entry.name).to_lower()
		if int(entry.size) == 0 or file.get_extension() in ["txt", "nfo", "diz", "dat", "xml", "htm", "html", "md", "url", "ini", "cfg"]: continue
		have["%08x" % int(entry.crc)] = true
	if have.is_empty(): return ""
	if not by_crc.has(loaded_from):
		var index := {}
		for set_name in sets:
			for rom in roms_of(sets[set_name]):
				if not index.has(rom[0]): index[rom[0]] = []
				index[rom[0]].append(set_name)
		by_crc[loaded_from] = index
	var index: Dictionary = by_crc[loaded_from]
	var counts := {}
	for crc in have:
		for set_name in index.get(crc, []): counts[set_name] = counts.get(set_name, 0) + 1
	var best := ""
	for set_name in counts:
		# Every ROM in the ZIP must belong to the set; the fullest match wins.
		if counts[set_name] < have.size(): continue
		if best.is_empty() or counts[set_name] > counts[best] or (counts[set_name] == counts[best] and set_name < best): best = set_name
	return best

## For a set with a name the list doesn't know: what it is and what to do, or "".
## The set a file is, when its name is wrong ("" otherwise): rename to this.
static func real_name(path: String) -> String:
	if not info(path).is_empty(): return ""
	var real := recognise(path)
	return "" if real == romset_name(path) else real

static func misnamed(path: String) -> String:
	var real := real_name(path)
	if real.is_empty(): return ""
	var known: Dictionary = sets[real]
	var advice := "%s is %s under another name: rename it to %s.zip." % [path.get_file(), known.title, real]
	var parent: String = known.parent
	if not parent.is_empty() and find_set(parent, path.get_base_dir()).is_empty():
		advice += " As a clone it also needs its parent set, %s.zip." % parent
	return advice

## What's wrong with a set, in plain words, or "" when every ROM is there (in
## its ZIP, its parent's or its BIOS's, beside it or in the other folders).
## A set the list doesn't know is recognised by its ROMs when it can be
## (misnamed); otherwise it isn't judged.
static func problem(path: String) -> String:
	var renamed := misnamed(path)
	if not renamed.is_empty(): return renamed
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
		for rom in roms_of(sets[bios_name]): bios_roms[rom[0]] = true
	# A game on a CHD (CPS-3 discs, hard disks) finds it in a folder named after
	# the set, or its parent, beside the ZIP: MAME looks for it there only.
	if known.get("disk", false):
		var has_disk := false
		for owner in [romset_name(path), parent_name]:
			if owner.is_empty(): continue
			for place in [folder]:
				var holder: String = place.path_join(owner)
				if DirAccess.dir_exists_absolute(holder) and Array(DirAccess.get_files_at(holder)).any(func(file): return file.to_lower().ends_with(".chd")): has_disk = true
		if not has_disk: return "%s also needs its CHD disc image, in a folder named %s beside it." % [known.title, romset_name(path)]
	var missing := 0
	var total := 0
	for rom in roms_of(known):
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
