extends RefCounted
## Cartridge-first support. Ambiguous .bin files require a Sega header; .cue files resolve their first image.
## Cartridges may also sit alone in a ZIP; Sega CD discs may be CHD files in a Sega CD folder.
## Systems with a "bios_any" list need one of those files in the bios folder next to the application;
## "bios_optional" files are staged when present but not required.
## PlayStation discs are .cue sheets, .bin/.iso images and PS1 .pbp eboots whose own
## data says PlayStation, .m3u playlists of those, or CHDs in a PlayStation folder.
## "controller" is the Libretro device in port 1; "analog" systems take the sticks
## (and leave the left stick off the D-pad); "triggers" systems take L2/R2; systems
## with "preview": false are too heavy to run a second time for input preview.
## "hardware" cores draw with OpenGL, on a thread of their own with a hidden
## context; "options" are core option values that replace the core's defaults.
const Archive = preload("res://scripts/content/rom_archive.gd")
const Folders = preload("res://scripts/content/console_folders.gd")
const PluginRegistry = preload("res://scripts/plugins/plugin_registry.gd")
## Per-console settings shown in Settings → Emulation: [option, label, choices,
## values, help, default label]. Consoles on one core share a list.
const DEFINITIONS := {
}

## Where the console collection comes from: names and icons follow it. PAL is the base
## in DEFINITIONS; each region overrides only what differs (name, short, icon file).
const REGIONS := ["pal", "ntsc", "japan"]
const REGION_LABELS := ["PAL (Europe)", "NTSC (Americas)", "Japan"]
static var region := "pal"

## DEFINITIONS plus the consoles emulator plugins add (docs/EMULATOR-PLUGINS-PLAN.md).
## Declared before SYSTEMS: available_systems() fills them while SYSTEMS is made.
static var BASE: Dictionary = {}
## Where plugins are read from; empty means the plugin registry's default folders.
static var plugin_roots: Array = []
## Consoles, extensions and folder names a plugin could not have, and why.
static var plugin_diagnostics := PackedStringArray()
## Consoles of switched-off plugins, by extension: {name, plugin}. Used to say why
## a game will not start instead of calling it unsupported.
static var switched_off_consoles := {}

static var SYSTEMS: Dictionary = available_systems()

## Names and icons for a region; run again to switch. Mutates SYSTEMS in place so
## everything reading a console's name, short or icon follows.
static func apply_region(id: String) -> void:
	region = id if id in REGIONS else "pal"
	for system in SYSTEMS:
		var spec: Dictionary = SYSTEMS[system]
		var base: Dictionary = BASE[system]
		spec["name"] = base.name
		if base.has("short"): spec["short"] = base.short
		else: spec.erase("short")
		spec["icon"] = base.get("icon", system)
		var regional: Dictionary = base.get("regions", {}).get(region, {})
		for key in regional: spec[key] = regional[key]

static func available_systems() -> Dictionary:
	BASE = in_order(merged_definitions())
	var systems := BASE.duplicate(true)
	return systems

## Consoles in library order ("order"; built-in and plugin consoles alike), so
## moving a console into a plugin does not move it in the library.
static func in_order(systems: Dictionary) -> Dictionary:
	var ids: Array = systems.keys()
	var position := {}
	for index in ids.size(): position[ids[index]] = index
	ids.sort_custom(func(a, b):
		var first := float(systems[a].get("order", 1000)); var second := float(systems[b].get("order", 1000))
		return first < second if first != second else position[a] < position[b])
	var result := {}
	for id in ids: result[id] = systems[id]
	return result

## Reads emulator plugins again and updates SYSTEMS in place, so everything
## holding it sees the change; `roots` replaces the folders read (null keeps them).
## Switching a plugin off takes effect at once, except for `keep`: the console of
## the game that is playing stays, marked "switched_off", so that game runs on
## until it closes. It is no longer identified, so nothing new starts or is listed.
static func reload_systems(roots = null, keep := "") -> void:
	if roots != null: plugin_roots = roots
	var held: Dictionary = SYSTEMS.get(keep, {}).duplicate(true)
	var fresh := available_systems()
	SYSTEMS.clear()
	SYSTEMS.merge(fresh)
	if not held.is_empty() and not SYSTEMS.has(keep):
		held["switched_off"] = true
		SYSTEMS[keep] = held
		BASE[keep] = held.duplicate(true)
	apply_region(region)

## A console that is still loaded only for the game playing (its plugin is off).
static func is_switched_off(system: String) -> bool:
	return SYSTEMS.has(system) and bool(SYSTEMS[system].get("switched_off", false))

static func has_switched_off() -> bool:
	return SYSTEMS.values().any(func(spec): return bool(spec.get("switched_off", false)))

## {name, plugin} when `path` would be a switched-off plugin's game, else {}.
static func switched_off_console(path: String) -> Dictionary:
	return switched_off_consoles.get(path.get_extension().to_lower(), {})

## DEFINITIONS with every enabled emulator plugin's consoles added. Reading the
## manifests runs no plugin code. A plugin never replaces a built-in console,
## extension or folder name; each clash is kept in plugin_diagnostics.
static func merged_definitions() -> Dictionary:
	var merged := DEFINITIONS.duplicate(true)
	plugin_diagnostics = PackedStringArray()
	switched_off_consoles = {}
	var aliases := {}
	var extensions := {}
	for system in merged:
		for extension in merged[system].extensions: extensions[extension] = system
		for folder in merged[system].get("folders", []): aliases[Folders.key(str(folder))] = system
	var registry := PluginRegistry.new(plugin_roots)
	registry.scan(true)
	var disabled := PluginRegistry.disabled_ids()
	# Plugins that ship with CRT XR claim consoles, extensions and folders before
	# ones the player added; within each, by id.
	var records: Array = registry.with_capability("emulator")
	var rank := {"bundled": 0, "installed": 1, "user": 2}
	records.sort_custom(func(a, b):
		var first: int = rank.get(str(a.origin), 3); var second: int = rank.get(str(b.origin), 3)
		return first < second if first != second else str(a.id) < str(b.id))
	for record in records:
		var manifest: Dictionary = record.manifest
		if disabled.has(record.id):
			for system in manifest.systems:
				for extension in manifest.systems[system].extensions:
					if not extensions.has(extension): switched_off_consoles[extension] = {"name": str(manifest.systems[system].name), "plugin": record.name}
			continue
		var cores: Dictionary = manifest.get("cores", {})
		var ids: Array = manifest.systems.keys()
		ids.sort()
		for system in ids:
			if merged.has(system):
				plugin_diagnostics.append("%s: console “%s” is already provided by %s; kept that one." % [record.name, system, merged[system].get("plugin", "CRT XR")])
				continue
			var spec: Dictionary = manifest.systems[system].duplicate(true)
			spec.aspect = float(spec.aspect)
			if spec.has("controller"): spec.controller = int(spec.controller)
			var kept: Array = []
			for extension in spec.extensions:
				if extensions.has(extension): plugin_diagnostics.append("%s: .%s files already mean %s; kept that." % [record.name, extension, merged[extensions[extension]].name])
				else:
					extensions[extension] = system
					kept.append(extension)
			spec.extensions = kept
			for folder in [system] + Array(spec.get("folders", [])):
				var key := Folders.key(str(folder))
				var taken := str(aliases.get(key, ""))
				if taken.is_empty() or taken == system: aliases[key] = system
				else: plugin_diagnostics.append("%s: a “%s” folder already means %s; kept that." % [record.name, folder, merged.get(taken, {}).get("name", taken)])
			spec["plugin"] = record.name
			spec["plugin_id"] = record.id
			var file := str(cores.get(spec.core, {}).get(PluginRegistry.platform_key(), ""))
			if not file.is_empty(): spec["core_file"] = ProjectSettings.globalize_path(str(record.dir).path_join(file))
			# Its system files sit in its own folder (core_data.gd looks there first).
			if spec.has("core_data"): spec["core_data_dir"] = ProjectSettings.globalize_path(str(record.dir).path_join(str(spec.core_data.source)))
			if spec.get("metadata", {}).has("game_db"): spec["game_db_path"] = ProjectSettings.globalize_path(str(record.dir).path_join(spec.metadata.game_db))
			if str(spec.get("metadata", {}).get("names", "")) == "arcade_dat" and not str(spec.get("game_db_path", "")) in ArcadeSets.default_tables: ArcadeSets.default_tables.append(str(spec.game_db_path))
			merged[system] = spec
	Folders.aliases = aliases
	ArcadeSets.in_arcade_folder = func(path: String) -> bool: return detects(folder_system(path), "arcade_romset")
	for line in plugin_diagnostics: push_warning("Emulator plugin: " + line)
	return merged

## Where a console's battery saves, states and core files live. SNES keeps the
## first release's folder; a console that moves into a plugin keeps its id and
## core, and so its saves.
static func save_directory(system: String) -> String:
	return str(SYSTEMS[system].get("save_folder", "user://saves/" + system + "/" + str(SYSTEMS[system].core)))

## Built-in game-name tables (No-Intro and others, by checksum or serial).
const GAME_DB := "res://assets/game-db"

## A console's game-name table ("metadata": {"game_db"}), from its plugin or the app; "" for none.
static func game_db_path(system: String) -> String:
	var spec: Dictionary = BASE.get(system, {})
	if spec.has("game_db_path"): return spec.game_db_path
	var file := str(spec.get("metadata", {}).get("game_db", ""))
	return "" if file.is_empty() else GAME_DB.path_join(file)

## Content checks the host knows, in the order they run, with the extensions
## each reads. A console lists the ones that mean it ("detect"); a check no
## console lists is skipped, so removing a console's plugin changes nothing for
## the others. Besides these, "chd_folder" (a .chd in the console's folder),
## "zip_disc" (a zipped disc in its folder), "m3u" (playlists of its discs) and
## "arcade_romset" (a ZIP in its folder is a whole arcade romset, given to the
## core as it is, with its parent and BIOS sets beside it).
const DETECTORS := [
	["gamecube_disc", ["iso", "gcm", "rvz", "wia", "wbfs"]],
	["wii_disc", ["iso", "gcm", "rvz", "wia", "wbfs"]],
	["sega_cd_header", ["bin"]],
	["sega_header", ["bin", "md"]],
	["psx_disc", ["bin", "iso"]],
	["ps2_disc", ["iso"]],
	["psp_disc", ["iso"]],
	["psx_eboot", ["pbp"]],
	["psp_eboot", ["pbp"]],
]
const FOLDER_DETECTORS := ["chd_folder", "zip_disc", "m3u", "arcade_romset"]
const ArcadeSets = preload("res://scripts/content/arcade_sets.gd")
## Extensions never claimed by "extensions" alone: .md also means Markdown.
const NEEDS_DETECTOR := ["md"]
## The checks a cue sheet's first image goes through.
const DISC_IMAGE_DETECTORS := ["sega_cd_header", "psx_disc", "ps2_disc", "psp_disc"]

## The console that lists a check, or "" (none, or switched off).
static func detected_by(detector: String) -> String:
	for system in SYSTEMS:
		if detector in SYSTEMS[system].get("detect", []) and not SYSTEMS[system].get("switched_off", false): return system
	return ""

## Whether `system` is identified by `detector` (and is available).
static func detects(system: String, detector: String) -> bool:
	return SYSTEMS.has(system) and detector in SYSTEMS[system].get("detect", []) and not SYSTEMS[system].get("switched_off", false)

## Runs one content check. `file` is the open file, shared by the checks (on a
## network share each open costs a round trip); some checks read by path.
static func check_content(detector: String, path: String, file: FileAccess, extension: String) -> bool:
	match detector:
		"gamecube_disc", "wii_disc": return nintendo_disc(path) == detector.trim_suffix("_disc")
		"sega_cd_header", "sega_header":
			if file == null: return false
			file.seek(0)
			return header_system(file.get_buffer(0x110), extension) == ("segacd" if detector == "sega_cd_header" else "megadrive")
		"psx_disc": return psx_disc(file)
		"ps2_disc": return ps2_disc(file)
		"psp_disc": return psp_disc(file)
		"psx_eboot": return psx_eboot(path)
		"psp_eboot": return psp_eboot(path)
	return false

## Checks that read the open file rather than the path.
const FILE_DETECTORS := ["sega_cd_header", "sega_header", "psx_disc", "ps2_disc", "psp_disc"]

## The console a file's contents say, trying the checks in order; `only` limits
## them (and ignores the extension), as for a cue sheet's image.
static func content_system(path: String, extension: String, only: Array = []) -> String:
	var file: FileAccess = null
	for entry in DETECTORS:
		var detector: String = entry[0]
		var applies: bool = detector in only if not only.is_empty() else extension in entry[1]
		if not applies: continue
		var system := detected_by(detector)
		if system.is_empty(): continue
		if file == null and detector in FILE_DETECTORS: file = FileAccess.open(path, FileAccess.READ)
		if check_content(detector, path, file, extension): return system
	return ""

static func identify(path: String) -> String:
	var extension := path.get_extension().to_lower()
	if extension == "cue": return disc_identify(path)
	if extension == "m3u": return playlist_identify(path)
	if extension == "zip": return archive_game(path).get("system", "")
	# A CHD's sectors are compressed, so its console folder says what it holds.
	if extension == "chd":
		var folder := folder_system(path)
		return folder if detects(folder, "chd_folder") else ""
	var system := extension_system(extension)
	if not system.is_empty(): return system
	return content_system(path, extension)

static func extension_system(extension: String) -> String:
	for system in SYSTEMS:
		if not extension in NEEDS_DETECTOR and extension in SYSTEMS[system].extensions and not SYSTEMS[system].get("switched_off", false): return system
	return ""

## Mega Drive or Sega CD from the header at 0x100, for .bin and .md files.
static func header_system(header: PackedByteArray, extension: String) -> String:
	if header.size() < 0x104: return ""
	if extension == "bin" and tag_at(header, 0x100, "SEGADISCSYSTEM"): return "segacd"
	if not tag_at(header, 0x100, "SEGA"): return ""
	# Genesis Plus GX has no 32X hardware; those images would boot to a black screen.
	return "" if tag_at(header, 0x100, "SEGA 32X") else "megadrive"

static func tag_at(header: PackedByteArray, offset: int, tag: String) -> bool:
	if header.size() < offset + tag.length(): return false
	return header.slice(offset, offset + tag.length()).get_string_from_ascii() == tag

## The console named by the nearest folder above a file, or "".
static func folder_system(path: String) -> String:
	var folder := path.get_base_dir()
	for depth in range(4):
		var system := Folders.system(folder.get_file())
		if not system.is_empty() or folder.get_base_dir() == folder: return system
		folder = folder.get_base_dir()
	return ""

## Archive lookups by path, with the modified time they were made at: scans,
## the browser and menus ask about the same ZIPs often.
static var archive_cache := {}

## The cartridge inside a ZIP as {system, entry, size}, or {} when it holds
## none. A PlayStation disc ZIP (its cue and tracks, or one image) in a
## PlayStation folder is {system, entry, size, disc: true}: it is unpacked whole
## before play. Other discs are not read from ZIPs.
static func archive_game(path: String) -> Dictionary:
	var stamp := FileAccess.get_modified_time(path)
	var cached: Dictionary = archive_cache.get(path, {})
	if cached.get("stamp", -1) == stamp: return cached.game
	var game := {}
	var console := folder_system(path)
	if detects(console, "arcade_romset"):
		game = arcade_game(path, console)
		archive_cache[path] = {"stamp": stamp, "game": game}
		return game
	for entry in Archive.entries(path):
		var extension: String = entry.name.get_extension().to_lower()
		var system := extension_system(extension)
		# A Mega Drive cartridge by its header; discs are not read from ZIPs.
		if system.is_empty() and extension in ["bin", "md"] and entry.size <= Archive.HEADER_LIMIT and not detected_by("sega_header").is_empty():
			if header_system(Archive.read(path, entry.name).slice(0, 0x110), extension) == "megadrive": system = detected_by("sega_header")
		if not system.is_empty() and entry.size <= Archive.PLAY_LIMIT:
			# The CRC lets the library name the game without reading the ZIP again.
			game = {"system": system, "entry": entry.name, "size": entry.size, "crc": entry.crc}
			break
	if game.is_empty(): game = archived_disc(path)
	archive_cache[path] = {"stamp": stamp, "game": game}
	return game

## An arcade romset: the whole ZIP is the game ({system, romset: true, size}).
## BIOS sets aren't games. A set the table places on another installed arcade
## console (a CPS-2 game in an "arcade" folder) is listed there.
static func arcade_game(path: String, console: String) -> Dictionary:
	ArcadeSets.load_table(game_db_path(console))
	if ArcadeSets.info(path).is_empty():
		for other in SYSTEMS:
			if other == console or not detects(other, "arcade_romset") or game_db_path(other) == game_db_path(console): continue
			ArcadeSets.load_table(game_db_path(other))
			if not ArcadeSets.info(path).is_empty(): console = other; break
		ArcadeSets.load_table(game_db_path(console))
	if not ArcadeSets.is_game(path): return {}
	var system := str(ArcadeSets.info(path).get("system", console))
	if not detects(system, "arcade_romset"): system = console
	var total := 0
	for item in Archive.entries(path): total += item.size
	return {"system": system, "entry": "", "romset": true, "size": total}

## Folders where an arcade game's BIOS or parent set may be besides its own:
## the other arcade folders in the same ROM folder (and the library's), then
## the BIOS folders.
static func arcade_folders(path: String) -> Array[String]:
	var folders: Array[String] = []
	var own := path.get_base_dir()
	var roots: Array[String] = [own.get_base_dir()]
	if not library_root.is_empty() and library_root != roots[0]: roots.append(library_root)
	for root in roots:
		if not DirAccess.dir_exists_absolute(root): continue
		for name in DirAccess.get_directories_at(root):
			var folder := root.path_join(name)
			if folder != own and not folders.has(folder) and detects(Folders.system(name), "arcade_romset"): folders.append(folder)
	for folder in bios_sources():
		if not folders.has(folder): folders.append(folder)
	return folders

## The set an arcade ZIP really is when its name is wrong (an old MAME name),
## or "": the menu offers to rename it.
static func arcade_real_name(path: String) -> String:
	var system := identify(path)
	if not detects(system, "arcade_romset"): return ""
	ArcadeSets.load_table(game_db_path(system))
	ArcadeSets.other_folders = arcade_folders(path)
	return ArcadeSets.real_name(path)

## What's wrong with an arcade set, in plain words ("" when it's complete).
static func arcade_problem(path: String) -> String:
	var system := identify(path)
	if not detects(system, "arcade_romset"): return ""
	ArcadeSets.load_table(game_db_path(system))
	ArcadeSets.other_folders = arcade_folders(path)
	return ArcadeSets.problem(path)

## An arcade game's BIOS and parent found away from it are copied into the
## core's own folder in its system directory (FinalBurn Neo looks beside the
## game, then in <system>/fbneo/). A copy already the same size is kept.
static func stage_arcade_sets(path: String, system_directory: String) -> void:
	var system := identify(path)
	if not detects(system, "arcade_romset"): return
	ArcadeSets.load_table(game_db_path(system))
	ArcadeSets.other_folders = arcade_folders(path)
	var needed := ArcadeSets.needed_elsewhere(path)
	if needed.is_empty(): return
	# FinalBurn Neo looks in <system>/fbneo/, MAME in <system>/mame/roms/ ("arcade_sets_folder").
	var destination := system_directory.path_join(str(SYSTEMS[system].get("arcade_sets_folder", SYSTEMS[system].core)))
	DirAccess.make_dir_recursive_absolute(destination)
	for source in needed:
		var target := destination.path_join(source.get_file().to_lower())
		if FileAccess.file_exists(target) and FileAccess.get_size(target) == FileAccess.get_size(source): continue
		DirAccess.copy_absolute(source, target)

## A disc in a ZIP, judged by its folder like a CHD: its tracks are compressed.
## The cue leads; a ZIP holding just one image plays that image.
static func archived_disc(path: String) -> Dictionary:
	var console := folder_system(path)
	if not detects(console, "zip_disc"): return {}
	var items := Archive.entries(path)
	var total := 0
	for item in items: total += item.size
	for wanted in ["cue", "pbp", "iso", "bin"]:
		for item in items:
			if item.name.get_extension().to_lower() == wanted and (wanted == "cue" or items.size() == 1):
				return {"system": console, "entry": item.name, "size": total, "disc": true}
	return {}

## Hashes of plain files by path, with the size and modified time they were
## made at: menus ask for a game's resume point on every redraw.
static var hash_cache := {}
const LARGE_IMAGE := 64 * 1024 * 1024

## SHA-256 naming the game's saves: of the file; for a ZIP, of the cartridge
## inside, so saves are shared with the same game unzipped; for a CHD, of its
## header, which carries a SHA-1 of the whole disc, so a 300 MB+ image is not
## read end to end on the main thread.
static func content_hash(path: String) -> String:
	var extension := path.get_extension().to_lower()
	if extension == "zip": return zip_hash(path)
	# Any file: hashed once per change (the Welcome back page asks many times
	# per redraw, and a disc's sample is a megabyte read from the SD card).
	var stamp := [FileAccess.get_modified_time(path), FileAccess.get_size(path)]
	var known: Dictionary = hash_cache.get(path, {})
	if known.get("stamp") == stamp: return str(known.sha256)
	var digest := file_hash(path, extension)
	if not digest.is_empty(): hash_cache[path] = {"stamp": stamp, "sha256": digest}
	return digest

## A file's hash: a disc image by its opening sample (and size), anything else whole.
static func file_hash(path: String, extension: String) -> String:
	if extension == "chd":
		var disc := FileAccess.open(path, FileAccess.READ)
		if disc == null: return ""
		var hashing := HashingContext.new()
		hashing.start(HashingContext.HASH_SHA256)
		hashing.update(disc.get_buffer(4096))
		return hashing.finish().hex_encode()
	# PlayStation images run to hundreds of megabytes: their opening megabyte holds
	# the volume and boot data that tell discs apart, and the size goes in too.
	if extension in ["pbp", "iso", "cdi", "gcm", "rvz", "wia", "wbfs", "cso"] or (extension == "bin" and FileAccess.get_size(path) > LARGE_IMAGE and SYSTEMS.get(identify(path), {}).get("sampled_hash", false)):
		var image := FileAccess.open(path, FileAccess.READ)
		if image == null: return ""
		var sampled := HashingContext.new()
		sampled.start(HashingContext.HASH_SHA256)
		sampled.update(var_to_bytes(image.get_length()))
		sampled.update(image.get_buffer(1024 * 1024))
		return sampled.finish().hex_encode()
	return FileAccess.get_sha256(path)

static func zip_hash(path: String) -> String:
	var game := archive_game(path)
	if game.is_empty(): return ""
	# A disc ZIP's (or romset's) directory already carries each file's CRC-32 and size.
	if (game.get("disc", false) or game.get("romset", false)) and not game.has("sha256"):
		var listing := HashingContext.new()
		listing.start(HashingContext.HASH_SHA256)
		for item in Archive.entries(path): listing.update(("%s|%08x|%d\n" % [item.name.get_file(), item.crc, item.size]).to_utf8_buffer())
		game["sha256"] = listing.finish().hex_encode()
	if not game.has("sha256"):
		var bytes := Archive.read(path, game.entry)
		if bytes.is_empty(): return ""
		var hashing := HashingContext.new()
		hashing.start(HashingContext.HASH_SHA256)
		hashing.update(bytes)
		game["sha256"] = hashing.finish().hex_encode()
	return game.sha256

## A file a core can open: the game itself, or its cartridge unpacked from a
## ZIP into the content cache. "" when it cannot be unpacked, or for a disc ZIP
## that has not been unpacked yet (see needs_unpacking).
static func content_file(path: String) -> String:
	if path.get_extension().to_lower() != "zip": return path
	var game := archive_game(path)
	if game.is_empty(): return ""
	# The core opens a romset ZIP itself, finding its parent and BIOS beside it.
	if game.get("romset", false): return path
	if game.get("disc", false): return Archive.unpacked_disc(path, game.entry)
	return Archive.extract(path, game.entry)

## A disc ZIP whose files are not yet in the content cache: too large to unpack
## while the view waits, so the caller unpacks it in the background first.
static func needs_unpacking(path: String) -> bool:
	if path.get_extension().to_lower() != "zip": return false
	var game := archive_game(path)
	return game.get("disc", false) and Archive.unpacked_disc(path, game.entry).is_empty()

## The images a cue sheet names, as full paths, in order.
static func cue_files(cue_path: String) -> Array[String]:
	var files: Array[String] = []
	for line in FileAccess.get_file_as_string(cue_path).split("\n"):
		var trimmed := line.strip_edges()
		if not trimmed.to_upper().begins_with("FILE"): continue
		var name := ""
		var quote := trimmed.find("\"")
		if quote >= 0:
			var closing := trimmed.find("\"", quote + 1)
			if closing < 0: continue
			name = trimmed.substr(quote + 1, closing - quote - 1)
		else:
			var words := trimmed.split(" ", true)
			if words.size() < 2: continue
			name = words[1]
		files.append(cue_path.get_base_dir().path_join(name).simplify_path())
	return files

static func disc_identify(cue_path: String) -> String:
	var files := cue_files(cue_path)
	if files.is_empty(): return ""
	# The first image (the data track) decides.
	if not FileAccess.file_exists(files[0]): return ""
	return content_system(files[0], "bin", DISC_IMAGE_DETECTORS)

## The discs an .m3u playlist lists, as full paths; comments and blank lines skipped.
static func playlist_files(m3u_path: String) -> Array[String]:
	var files: Array[String] = []
	for line in FileAccess.get_file_as_string(m3u_path).split("\n"):
		var name := line.strip_edges()
		if name.is_empty() or name.begins_with("#"): continue
		files.append(name if name.is_absolute_path() else m3u_path.get_base_dir().path_join(name).simplify_path())
	return files

## A playlist of matching PlayStation or Dreamcast discs; reject mixed systems.
static func playlist_identify(m3u_path: String) -> String:
	var files := playlist_files(m3u_path)
	if files.is_empty() or files[0].get_extension().to_lower() in ["m3u", "zip"]: return ""
	var system := identify(files[0])
	for file in files:
		if file.get_extension().to_lower() in ["m3u", "zip"] or identify(file) != system: return ""
	return system if detects(system, "m3u") else ""

## Files a cue sheet or playlist among paths already stands for, so a game appears
## once rather than as its cue, its tracks and each disc of its playlist.
static func gdi_files(path: String) -> Array[String]:
	var files: Array[String] = []
	var pattern := RegEx.new()
	pattern.compile('^[0-9]+\\s+[0-9]+\\s+[0-9]+\\s+[0-9]+\\s+(?:"([^"\\r\\n]+)"|([^\\s]+))\\s+[0-9]+\\s*$')
	for line in FileAccess.get_file_as_string(path).split("\n"):
		var found := pattern.search(line.strip_edges())
		if found != null:
			var name := found.get_string(1) if not found.get_string(1).is_empty() else found.get_string(2)
			files.append(path.get_base_dir().path_join(name).simplify_path())
	return files

static func playlist_members(paths: Array) -> Dictionary:
	var members := {}
	for path in paths:
		var extension: String = path.get_extension().to_lower()
		if extension == "cue":
			for file in cue_files(path): members[file] = true
		elif extension == "gdi":
			for file in gdi_files(path): members[file] = true
		elif extension == "m3u" and not playlist_identify(path).is_empty():
			for file in playlist_files(path):
				members[file] = true
				if file.get_extension().to_lower() == "gdi":
					for track in gdi_files(file): members[track] = true
	return members

## Sector layouts of disc images: raw 2352-byte sectors (Mode 2, then Mode 1),
## then plain 2048-byte ISO sectors, each as [sector size, data offset].
const DISC_LAYOUTS := [[2352, 24], [2352, 16], [2048, 0]]

## ISO/GCM carry a big-endian GameCube magic at 0x1c, Wii discs theirs at 0x18.
## WIA/RVZ retain the disc header uncompressed at 0x58 and declare the disc type
## (1 GameCube, 2 Wii) at 0x48 (Dolphin docs/WiaAndRvz.md). WBFS keeps the Wii
## disc header at 0x200. Neither a folder name nor the extension establishes the console.
const GAMECUBE_MAGIC := [0xc2, 0x33, 0x9f, 0x3d]
const WII_MAGIC := [0x5d, 0x1c, 0x9e, 0xa3]

## "gamecube", "wii" or "" from a disc image's header.
static func nintendo_disc(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return ""
	var extension := path.get_extension().to_lower()
	var header := file.get_buffer(0x220)
	var offset := 0
	var declared := 0
	if extension in ["rvz", "wia"]:
		var expected := PackedByteArray([0x52, 0x56, 0x5a, 1]) if extension == "rvz" else PackedByteArray([0x57, 0x49, 0x41, 1])
		if header.size() < 0xd8 or header.slice(0, 4) != expected: return ""
		declared = big_u32(header, 0x48)
		offset = 0x58
	elif extension == "wbfs":
		if not tag_at(header, 0, "WBFS"): return ""
		offset = 0x200
	if header.size() < offset + 0x20: return ""
	var gamecube := header.slice(offset + 0x1c, offset + 0x20) == PackedByteArray(GAMECUBE_MAGIC)
	var wii := header.slice(offset + 0x18, offset + 0x1c) == PackedByteArray(WII_MAGIC)
	# The declared type and the embedded magic must agree.
	if wii and not gamecube and declared in [0, 2]: return "wii"
	if gamecube and not wii and declared in [0, 1] and extension != "wbfs": return "gamecube"
	return ""

static func big_u32(bytes: PackedByteArray, at: int) -> int:
	return (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3]

static func gamecube_disc(path: String) -> bool:
	return nintendo_disc(path) == "gamecube"

static func disc_sector(file: FileAccess, layout: Array, sector: int) -> PackedByteArray:
	var offset: int = sector * layout[0] + layout[1]
	if offset + 2048 > file.get_length(): return PackedByteArray()
	file.seek(offset)
	return file.get_buffer(2048)

## A PlayStation disc: its ISO 9660 volume names the PLAYSTATION system. PS2 discs
## share that name, so one whose SYSTEM.CNF boots with BOOT2 is not one.
static func psx_disc(file: FileAccess) -> bool:
	if file == null: return false
	for layout in DISC_LAYOUTS:
		var volume := disc_sector(file, layout, 16)
		if volume.size() < 2048 or not tag_at(volume, 1, "CD001") or not tag_at(volume, 8, "PLAYSTATION"): continue
		return not system_cnf(file, layout, volume).contains("BOOT2")
	return false

## The text of SYSTEM.CNF in the disc's root directory, or "".
static func system_cnf(file: FileAccess, layout: Array, volume: PackedByteArray) -> String:
	return root_file(file, layout, volume, "SYSTEM.CNF").get_string_from_ascii()

## The first sector (2048 bytes) of a file in the disc's root directory, or empty.
static func root_file(file: FileAccess, layout: Array, volume: PackedByteArray, wanted: String) -> PackedByteArray:
	var root := volume.decode_u32(156 + 2)
	var length := mini(volume.decode_u32(156 + 10), 4 * 2048)
	for index in range(ceili(length / 2048.0)):
		var sector := disc_sector(file, layout, root + index)
		var at := 0
		while at + 33 < sector.size():
			var size := sector[at]
			if size == 0: break
			var name := sector.slice(at + 33, at + 33 + sector[at + 32]).get_string_from_ascii()
			if name.to_upper().begins_with(wanted):
				return disc_sector(file, layout, sector.decode_u32(at + 2))
			at += size
	return PackedByteArray()

## A PlayStation 2 disc: a PLAYSTATION volume whose SYSTEM.CNF boots with BOOT2.
static func ps2_disc(file: FileAccess) -> bool:
	if file == null: return false
	for layout in DISC_LAYOUTS:
		var volume := disc_sector(file, layout, 16)
		if volume.size() < 2048 or not tag_at(volume, 1, "CD001") or not tag_at(volume, 8, "PLAYSTATION"): continue
		return system_cnf(file, layout, volume).contains("BOOT2")
	return false

## A PSP UMD image: its ISO 9660 volume names the PSP GAME system.
static func psp_disc(file: FileAccess) -> bool:
	if file == null: return false
	var volume := disc_sector(file, [2048, 0], 16)
	return volume.size() >= 2048 and tag_at(volume, 1, "CD001") and tag_at(volume, 8, "PSP GAME")

## A PSP eboot: a .pbp that is not a PlayStation one.
static func psp_eboot(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	return file != null and file.get_length() >= 0x28 and file.get_buffer(4) == PackedByteArray([0, 0x50, 0x42, 0x50])

## A PlayStation eboot (a PSP-format .pbp holding a PS1 disc): its DATA.PSAR
## starts with PSISOIMG (one disc) or PSTITLEIMG (several). PSP games do not.
static func psx_eboot(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 0x28: return false
	var header := file.get_buffer(0x28)
	if header.slice(0, 4) != PackedByteArray([0, 0x50, 0x42, 0x50]): return false
	var data := header.decode_u32(0x24)
	if data + 12 > file.get_length(): return false
	file.seek(data)
	var magic := file.get_buffer(12).get_string_from_ascii()
	return magic.begins_with("PSISOIMG") or magic.begins_with("PSTITLEIMG")

static func core_path(system: String) -> String:
	var override := OS.get_environment("CRT_XR_CORE")
	if override.is_empty(): override=OS.get_environment("RETROCRT_CORE")
	if not override.is_empty(): return override
	# An emulator plugin's own core, else the one the application ships.
	if FileAccess.file_exists(str(SYSTEMS[system].get("core_file", ""))): return SYSTEMS[system].core_file
	var base := ProjectSettings.globalize_path("res://") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	return base.path_join("cores/" + SYSTEMS[system].core + "_libretro." + ("dll" if OS.get_name()=="Windows" else "so"))

## Cores whose audio survives the same-instance preview (save/run/restore) unchanged.
## Only used when Separate preview core is off: the default second copy of the core
## is never rewound, so its audio is identical to having no preview at all.
## Gambatte, Genesis Plus GX and NeoPop keep audio buffers outside their save states,
## so each restore drops or repeats samples: a buzz at the frame rate. Nestopia and
## mGBA show milder frame-edge artefacts; the remaining cores are unmeasured.
## Add a core only after tests/preview_audio_test.py passes with a game that has sound.
const PREVIEW_SAFE_CORES := ["snes9x"]

static func preview_safe(system: String) -> bool:
	return SYSTEMS.has(system) and SYSTEMS[system].core in PREVIEW_SAFE_CORES

## The user's main ROM folder, kept current by the app; its EmuDeck-style sibling
## bios folder is searched too.
static var library_root := ""

## Folders searched for BIOS files, in order: CRT_XR_BIOS; a bios folder beside the
## application; on the Steam Deck install, ~/Applications/CRT-XR/bios (release
## folders are replaced on update, so files beside the app would not survive);
## and the bios folder next to the ROM folder (EmuDeck keeps roms and bios side by
## side). The host gives cores one system/save directory, so the system's own BIOS
## files are staged there. Only declared names are copied: shared emulator bios
## folders can be huge.
static func bios_sources() -> Array[String]:
	var folders: Array[String] = []
	var override := OS.get_environment("CRT_XR_BIOS")
	if not override.is_empty(): folders.append(override)
	var base := ProjectSettings.globalize_path("res://") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	folders.append(base.path_join("bios"))
	if base.get_base_dir().get_file() == "releases": folders.append(base.get_base_dir().get_base_dir().path_join("bios"))
	if not library_root.is_empty(): folders.append(library_root.get_base_dir().path_join("bios"))
	return folders

## Where to tell users to put BIOS files: a folder that survives app updates.
static func preferred_bios_folder() -> String:
	var base := ProjectSettings.globalize_path("res://") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	if base.get_base_dir().get_file() == "releases": return base.get_base_dir().get_base_dir().path_join("bios")
	return base.path_join("bios")

static func bios_file(name: String) -> String:
	for source_folder in bios_sources():
		var folder: String = source_folder.path_join(name.get_base_dir())
		var filename := name.get_file()
		if FileAccess.file_exists(folder.path_join(filename)): return folder.path_join(filename)
		# Dumps are named SCPH5501.BIN as often as scph5501.bin, and the Steam
		# Deck's file system tells the two apart.
		if not DirAccess.dir_exists_absolute(folder): continue
		for file in DirAccess.get_files_at(folder):
			if file.to_lower() == filename.to_lower(): return folder.path_join(file)
	return ""

## The first required BIOS file present, by its staged name, or "".
static func first_bios(system: String) -> String:
	for name in SYSTEMS[system].get("bios_any", []):
		if not bios_file(name).is_empty(): return name
	return ""

static func bios_satisfied(system: String) -> bool:
	var names: Array = SYSTEMS[system].get("bios_any", [])
	if names.is_empty(): return true
	for name in names:
		if not bios_file(name).is_empty(): return true
	return false


static func stage_bios(system: String, destination: String) -> void:
	# Where in the system directory the core looks ("bios_folder"); also tried in the BIOS sources.
	var bios_folder := str(SYSTEMS[system].get("bios_folder", ""))
	if not bios_folder.is_empty():
		destination = destination.path_join(bios_folder)
		DirAccess.make_dir_recursive_absolute(destination)
	var names: Array = SYSTEMS[system].get("bios_any", []) + SYSTEMS[system].get("bios_optional", [])
	# A core that is told which BIOS to use gets only that one.
	if SYSTEMS[system].has("bios_option"): names = [first_bios(system)] if not first_bios(system).is_empty() else []
	for name in names:
		var source := bios_file(name)
		if source.is_empty() and not bios_folder.is_empty(): source = bios_file(bios_folder.path_join(name))
		if source.is_empty(): continue
		var target := destination.path_join(name)
		# Refresh a staged copy the user has since replaced.
		if FileAccess.file_exists(target) and FileAccess.get_sha256(target) == FileAccess.get_sha256(source): continue
		var bytes := FileAccess.get_file_as_bytes(source)
		if bytes.is_empty(): continue
		var file := FileAccess.open(target, FileAccess.WRITE)
		if file != null:
			file.store_buffer(bytes)
			file.close()
