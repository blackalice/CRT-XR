extends RefCounted
## Two questions about the ROM library that anything adding games asks (a ROM
## source plugin such as RomM, today): where does a console's game go, and is
## this game already here under another name?
##
## folder_for(): an existing folder for the console under the ROM folder wins
## (games join "PlayStation" when that is what the player named it); otherwise
## the first folder name CRT XR knows becomes a new folder. When the ROM folder is
## itself that console's folder, games go straight into it.
##
## find(): compares sizes first within a small time budget per frame, then a ZIP
## entry's CRC, a CHD's header SHA-1, or a loose file's SHA-1 (hashed on a
## worker thread so frames are never held up). It waits for a library rescan to
## finish (a rescan empties the list first) and gives up as soon as `stop` says so
## (play started, or the player cancelled).
##
## Only files up to HASH_LIMIT are hashed. Disc images share fixed sizes (every
## full GameCube ISO is 1,459,978,240 bytes), so a size match means nothing and
## hashing them all would read tens of gigabytes; for those only the name counts.
const ConsoleFolders = preload("res://scripts/content/console_folders.gd")
const Archive = preload("res://scripts/content/rom_archive.gd")
## Main-thread time the check may use per frame.
const SCAN_BUDGET_USEC := 2000
## Frames to wait for a library rescan to finish before checking anyway.
const SCAN_WAIT_FRAMES := 3600
const HASH_CHUNK := 1024 * 1024
## Largest file hashed to look for a copy: every cartridge, no disc images.
const HASH_LIMIT := 128 * 1024 * 1024
## HASH_LIMIT, lowered by tests.
static var hash_limit := HASH_LIMIT
## A disc's sheet (.cue) names its tracks: those files are compared too.
const SHEETS := ["cue", "gdi", "m3u", "ccd", "toc"]
const SHEET_LIMIT := 64 * 1024

## Where a platform's games go under `root`: {path, system, problem, wait}.
## `names` are the platform's folder names as the source knows them ("psx",
## "ps"), best first. `wait` is true when the problem can pass (no ROM folder
## yet, its SD card out): the caller should hold the game, not fail it.
static func folder_for(root: String, names: Array) -> Dictionary:
	var system := ""
	var chosen := ""
	for name in names:
		var found := ConsoleFolders.system(str(name))
		if not found.is_empty():
			system = found
			chosen = str(name)
			break
	if system.is_empty():
		return {"path": "", "system": "", "problem": "CRT XR does not play %s games" % (str(names[0]) if not names.is_empty() else "these"), "wait": false}
	if root.is_empty():
		return {"path": "", "system": system, "problem": "No ROM folder is set yet (Games → Sources)", "wait": true}
	var dir := DirAccess.open(root)
	if dir == null:
		return {"path": "", "system": system, "problem": "The ROM folder is not available (is its SD card in?)", "wait": true}
	var own := ConsoleFolders.system(root.get_file())
	if own == system: return {"path": root, "system": system, "problem": "", "wait": false}
	if not own.is_empty():
		return {"path": "", "system": system, "problem": "Your ROM folder is one console's folder (%s); choose the folder above it to receive other consoles' games" % root.get_file(), "wait": false}
	var existing := ""
	for sub in dir.get_directories():
		if ConsoleFolders.system(sub) != system: continue
		if ConsoleFolders.key(sub) == ConsoleFolders.key(chosen): existing = sub; break
		if existing.is_empty(): existing = sub
	return {"path": root.path_join(existing if not existing.is_empty() else chosen), "system": system, "problem": "", "wait": false}

## A file of `system` in `index` (rom_index.gd) with the same contents as
## `piece` ({size, crc, sha1, chd_sha1}), or "" when none is found or `busy`
## (a Callable: play started, or the player cancelled) turns true meanwhile.
## `progress` (optional) is called with (checked, total) as games are looked at.
static func find(tree: SceneTree, index, system: String, piece: Dictionary, busy: Callable, progress := Callable()) -> String:
	var size := int(piece.get("size", 0))
	var crc := str(piece.get("crc", "")).to_lower()
	var sha1 := str(piece.get("sha1", "")).to_lower()
	var chd_sha1 := str(piece.get("chd_sha1", "")).to_lower()
	if index == null or (size <= 0 and chd_sha1.is_empty()) or busy.call(): return ""
	var waited := 0
	while bool(index.get("scanning")) and waited < SCAN_WAIT_FRAMES:
		await tree.process_frame
		if busy.call(): return ""
		waited += 1
	var listings := {}
	var started := Time.get_ticks_usec()
	var games: Array = Array(index.games.get(system, [])).duplicate()
	# Too big to hash, and no cheap fingerprint to compare: nothing more to look at.
	if size > hash_limit and chd_sha1.is_empty() and crc.is_empty(): return ""
	var checked := 0
	for game in games:
		checked += 1
		if Time.get_ticks_usec() - started > SCAN_BUDGET_USEC:
			if progress.is_valid(): progress.call(checked, games.size())
			await tree.process_frame
			if busy.call(): return ""
			started = Time.get_ticks_usec()
		var path := str(game.get("path", ""))
		var extension := path.get_extension().to_lower()
		if extension == "zip":
			if crc.is_empty(): continue
			for entry in Archive.entries(path):
				if int(entry.size) == size and ("%08x" % int(entry.crc)) == crc: return path
		elif extension == "chd":
			if not chd_sha1.is_empty() and chd_sha1 in chd_hashes(path): return path
		elif not sha1.is_empty() and size <= hash_limit:
			var candidates: Array = [path]
			if extension in SHEETS: candidates.append_array(sheet_files(path, listings))
			for candidate in candidates:
				var file := FileAccess.open(candidate, FileAccess.READ)
				if file == null or file.get_length() != size: continue
				file.close()
				var digest: String = await sha1_on_thread(tree, candidate, busy)
				if digest == "busy": return ""
				if digest == sha1: return candidate
				started = Time.get_ticks_usec()
	return ""

## The files beside a disc sheet that it names (its tracks), not the whole folder.
static func sheet_files(sheet: String, listings: Dictionary) -> Array:
	var file := FileAccess.open(sheet, FileAccess.READ)
	if file == null: return []
	var text := file.get_buffer(mini(file.get_length(), SHEET_LIMIT)).get_string_from_utf8().to_lower()
	var folder := sheet.get_base_dir()
	if not listings.has(folder): listings[folder] = DirAccess.get_files_at(folder)
	var result: Array = []
	for name in listings[folder]:
		if name != sheet.get_file() and text.contains(str(name).to_lower()): result.append(folder.path_join(name))
	return result

## SHA-1 of a file, read on a worker thread; "busy" when `busy` turned true meanwhile.
static func sha1_on_thread(tree: SceneTree, path: String, busy: Callable) -> String:
	var stop := [false]
	var digest := [""]
	var task := WorkerThreadPool.add_task(func(): digest[0] = hash_file(path, stop))
	while not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame
		if busy.call(): stop[0] = true
	WorkerThreadPool.wait_for_task_completion(task)
	return "busy" if stop[0] else str(digest[0])

static func hash_file(path: String, stop: Array) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return ""
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA1)
	while file.get_position() < file.get_length():
		if stop[0]: return ""
		hashing.update(file.get_buffer(mini(HASH_CHUNK, file.get_length() - file.get_position())))
	return hashing.finish().hex_encode()

## The SHA-1s a CHD (v5) header records: of its raw data, and of data and metadata.
static func chd_hashes(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 124 or file.get_buffer(8).get_string_from_ascii() != "MComprHD": return []
	file.seek(64)
	var raw := file.get_buffer(20).hex_encode()
	return [raw, file.get_buffer(20).hex_encode()]
