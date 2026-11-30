extends SceneTree
## Box art download: names and addresses as libretro-thumbnails uses them, and
## downloaded art found by the box art lookup.
const Fetch = preload("res://scripts/content/box_art_fetch.gd")
const BoxArt = preload("res://scripts/content/box_art.gd")
var failures := 0
func check(ok: bool, text: String):
	print("PASS: " if ok else "FAIL: ", text)
	if not ok: failures += 1
func _initialize(): call_deferred("run")
func run():
	check(Fetch.thumbnail_name("Sonic & Knuckles (World)") == "Sonic _ Knuckles (World)", "& becomes _ as the collection names files")
	check(Fetch.thumbnail_name("Q*bert: Qubes (USA)") == "Q_bert_ Qubes (USA)", "* and : become _")
	var url: String = Fetch.url_for("snes", "/r/snes/Super Mario World (USA).sfc", "Super Mario World (USA)")
	check(url.begins_with("https://thumbnails.libretro.com/Nintendo%20-%20Super%20Nintendo%20Entertainment%20System/Named_Boxarts/Super%20Mario%20World%20") and url.ends_with(".png"), "SNES art comes from its Named_Boxarts folder: " + url)
	check(Fetch.playlist("gameboy", "x/Tetris DX (World).gbc") == "Nintendo - Game Boy Color", "Game Boy Color games use their own collection")
	check(Fetch.playlist("gameboy", "x/Tetris (World).gb") == "Nintendo - Game Boy", "Game Boy games use the Game Boy collection")
	check(Fetch.url_for("unknown", "x.bin", "X").is_empty(), "Unknown consoles are skipped")
	# libretro's server down: the same list from its GitHub repository.
	var mirror: String = Fetch.address("Nintendo - Super Nintendo Entertainment System", "Named_Boxarts", "Super Mario World (USA)", true)
	check(mirror == "https://raw.githubusercontent.com/libretro-thumbnails/Nintendo_-_Super_Nintendo_Entertainment_System/master/Named_Boxarts/Super%20Mario%20World%20%28USA%29.png", "The GitHub fallback reads the list's own repository: " + mirror)
	# Arcade games: a flyer from FinalBurn Neo's list and a logo for the cabinet's marquee from MAME's.
	check(Fetch.playlist("neogeo", "x/mslug.zip") == "FBNeo - Arcade Games" and Fetch.logo_list("neogeo") == "MAME" and Fetch.logo_list("snes").is_empty(), "Arcade games use FinalBurn Neo's list for art and MAME's for logos")
	var planner = Fetch.new()
	var arcade_jobs: Array = planner.plan([["neogeo", "/roms/neogeo/mslug.zip", ["Metal Slug - Super Vehicle-001"], "neogeo"]], true)
	check(arcade_jobs.size() == 2 and arcade_jobs[1][0][0] == ["MAME", "Named_Logos", "Metal Slug - Super Vehicle-001"] and str(arcade_jobs[1][1]).ends_with("neogeo/marquees/mslug.png"), "An arcade game queues its box art and its logo: %s" % [arcade_jobs])
	check(planner.plan([["snes", "/roms/snes/Game (USA).sfc", ["Game (USA)"], "snes"]], true).size() == 1, "Other games queue only their box art")
	planner.free()
	# A downloaded cover is found by the ordinary lookup.
	var art = BoxArt.new()
	var roms := ProjectSettings.globalize_path("user://fetch-roms")
	art.set_root(roms)
	var rom := roms.path_join("snes/Super Mario World (USA).sfc")
	check(art.console_folder(rom) == "snes", "The console folder is the folder under the ROM root")
	check(art.find(rom).is_empty(), "No art before downloading")
	var target := Fetch.save_path("snes", rom)
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var image := Image.create(4, 4, false, Image.FORMAT_RGB8); image.save_png(target)
	art.refresh()
	check(art.find(rom) == target, "Downloaded art is found for its game")
	check(art.find(rom, BoxArt.COVER_TYPES, BoxArt.COVER_BESIDE) == target, "and printed on the box on the table")
	# A downloaded logo is the arcade game's marquee (not its box art).
	var arcade_rom := roms.path_join("neogeo/mslug.zip")
	var logo := Fetch.logo_path("neogeo", arcade_rom)
	DirAccess.make_dir_recursive_absolute(logo.get_base_dir())
	image.save_png(logo)
	art.refresh()
	check(art.find(arcade_rom, BoxArt.MARQUEE_TYPES, BoxArt.MARQUEE_BESIDE) == logo and art.find(arcade_rom).is_empty(), "A downloaded logo lights the cabinet's marquee, and isn't taken for box art")
	var fetch = Fetch.new()
	check(fetch.start([["snes", rom, ["Super Mario World (USA)"], "snes"]]) == 0, "Games that already have downloaded art are not fetched again")
	# The download is a .part file: its format comes from its bytes, not its name.
	var part := target + ".part"
	DirAccess.copy_absolute(target, part)
	check(Fetch.valid_image(part), "A PNG saved as .part is recognised as a picture")
	var junk := FileAccess.open(part, FileAccess.WRITE); junk.store_string("<html>Not found</html>"); junk.close()
	check(not Fetch.valid_image(part), "An error page is not a picture")
	# Spellings: file name, identified name, GoodTools written out, then without extra tags.
	check(Fetch.from_goodtools("Kirby's Dream Land (UE) [!]") == "Kirby's Dream Land (USA, Europe)", "GoodTools (UE) becomes (USA, Europe)")
	check(Fetch.from_goodtools("Super Mario Land (W) (V1.1)") == "Super Mario Land (World)", "GoodTools (W) becomes (World)")
	var names: Array = Fetch.names_for("Donkey Kong Country (Europe) (En,Fr,De) (Rev 1).sfc", "")
	check(names == ["Donkey Kong Country (Europe) (En,Fr,De) (Rev 1)", "Donkey Kong Country (Europe)"], "No-Intro names are tried whole, then without their tags: %s" % [names])
	# Misses are remembered and skipped next time.
	var other := roms.path_join("snes/Not A Real Game (USA).sfc")
	fetch.misses_loaded = true
	fetch.misses.set_value("missing", other.md5_text(), true)
	check(fetch.known_missing(other) and fetch.start([["snes", other, ["Not A Real Game (USA)"], "snes"]]) == 0, "A game the collection didn't have is not asked for again")
	# An arcade game wants a cover and a logo: one found and the other not in the
	# collection is settled, not "without art" every session.
	var cab := roms.path_join("cps2/sfa.zip")
	fetch.misses.set_value("missing", Fetch.cover_key(Fetch.Registry.identify(cab), cab), true)
	var logos := not Fetch.logo_list(Fetch.Registry.identify(cab)).is_empty()
	check(fetch.known_missing(cab, false, true), "A missing cover with its logo here is settled")
	check(not logos or not fetch.known_missing(cab, false, false), "A missing cover with its logo not yet tried is still to ask for")
	var cab2 := roms.path_join("cps2/sfa2.zip")
	fetch.misses.set_value("missing", (cab2 + "|logo").md5_text(), true)
	check(fetch.known_missing(cab2, true, false), "A cover here with its logo not in the collection is settled")
	# Politeness: a named User-Agent, Retry-After obeyed, a per-session ceiling.
	check(Fetch.user_agent().begins_with("CRT-XR/") and Fetch.user_agent().contains("github.com/blackalice/CRT-XR"), "Requests name CRT XR")
	check(is_equal_approx(Fetch.retry_after(PackedStringArray(["Content-Type: text/html", "Retry-After: 12"])), 12.0), "Retry-After in seconds is obeyed")
	check(is_equal_approx(Fetch.retry_after(PackedStringArray(["Retry-After: 99999"])), Fetch.MAX_RETRY_AFTER) and is_equal_approx(Fetch.retry_after(PackedStringArray()), Fetch.DEFAULT_RETRY_AFTER), "Long or missing Retry-After uses the cap or a default")
	Fetch.session_requests = Fetch.SESSION_LIMIT
	var later := roms.path_join("snes/Later Game (USA).sfc")
	check(fetch.start([["snes", later, ["Later Game (USA)"], "snes"]], true) == 0 and fetch.stopped == "limit", "Past the session's share, the rest waits for next time")
	Fetch.session_requests = 0
	# What a finished run says: nothing at all with nothing to fetch; otherwise
	# what came, what the collection lacks and what failed, plainly.
	var told = Fetch.new()
	told.total = 0
	check(told.summary().is_empty(), "A run with nothing to fetch says nothing")
	told.total = 10; told.found = 7; told.not_found = 3; told.failed = 0
	check(told.summary() == "7 downloaded, 3 not in the collection", "A run says what came and what the collection lacks: " + told.summary())
	told.found = 0; told.not_found = 0; told.failed = 10; Fetch.source = "github"
	check(told.summary().begins_with("10 couldn't be downloaded from GitHub"), "Failed downloads say where from and what to do: " + told.summary())
	told.failed = 0; told.not_found = 4; told.total = 4
	check(told.summary() == "None of the 4 are in the collection", "No art for any of them says so: " + told.summary())
	told.found = 2; told.not_found = 0
	check(told.summary(true) == "2 downloaded, stopped", "Stopped says what came first: " + told.summary(true))
	Fetch.source = ""
	told.free()
	fetch.free(); art.free()
	print("BOX ART FETCH: %d failures" % failures)
	quit(1 if failures else 0)
