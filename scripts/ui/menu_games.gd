extends RefCounted
## Game pages: the library and its locations, the folder browser, console,
## recent, most played and favourite lists, jump to letter, and choosing a game to play.
const RomIndex = preload("res://scripts/content/rom_index.gd")
const History = preload("res://scripts/content/play_history.gd")
const GameTitle = preload("res://scripts/content/game_title.gd")
const VideoSession = preload("res://scripts/video/video_session.gd")
const FfmpegInstaller = preload("res://scripts/video/ffmpeg_installer.gd")
var host: Node
var menu: Control
## Lists this long or longer offer Jump to letter.
const JUMP_MINIMUM := 20
const GAMES_PER_PAGE := 50
var launch_path := ""
var launch_origin: Dictionary = {}
## A newer choice supersedes any launch still waiting for the channel animation.
var launch_generation := 0
var library_system := "snes"
var game_page := 0
var system_pages: Dictionary = {}
var alphabet_origin := "games"
var folder_path_origin: Dictionary = {}
var folder_path_music := false
## Titles that more than one game in a console's list shares, so those rows name
## their region or revision: [index revision, system, {title: true}].
var shared_titles_cache: Array = [-1, "", {}]
## The versions of the game on the launch page, when it has more than one.
var launch_versions: Array = []
## A console's list after grouping and hiding: [key, entries].
var console_cache: Array = ["", []]
## Tags that "Hide betas, demos & hacks" leaves out. Translations stay.
const EXTRAS := ["Beta","Prototype","Demo","Sample","Kiosk","Debug","Promo","Hack","Bad dump","Overdump","Bad checksum","BIOS"]
## Regions each console collection plays first when a game has several versions.
const REGION_PREFERENCE := {"pal":["Europe","UK","Australia","Germany","France","Spain","Italy","Netherlands","Sweden","Scandinavia","PAL"],
	"ntsc":["USA","Canada","NTSC"],"japan":["Japan"]}

func open_library() -> void:
	menu.remember(); menu.clear_input(); menu.mode="library"; menu.preview=false
	menu.search_query=""; menu.search_field.text=""
	menu.scan_preferred_id=""
	menu.library.default_dir = host.default_rom_dir
	# Rescans only when a folder or gamelist changed since the last scan (Refresh
	# and choosing a folder always rescan).
	menu.rom_index.refresh(host.default_rom_dir)
	menu.render()
	if host.library_box_art_auto: auto_box_art.call_deferred()

## With automatic box art on: once a session, after the scan, fetch what's missing.
var auto_box_art_done := false
func auto_box_art() -> void:
	if auto_box_art_done or not host.library_box_art_auto: return
	while menu.rom_index.scanning:
		await menu.get_tree().create_timer(1.0).timeout
	if auto_box_art_done or box_art_fetcher().running: return
	auto_box_art_done = true
	if missing_box_art() > 0: download_box_art(true)

## Library games without art that the collection could match (cached per scan).
var missing_cache := [-1, 0]
func missing_box_art() -> int:
	if missing_cache[0] == menu.rom_index.revision and not box_art_fetcher().running: return missing_cache[1]
	var count := box_art_candidates().size()
	missing_cache = [menu.rom_index.revision, count]
	return count

func open_library_tools() -> void:
	menu.remember(); menu.clear_input(); menu.mode="library_tools"; menu.render()

## The quick-access shelves (Recently added, Recently played, Most played,
## Favourites), each once it holds something.
func quick_access() -> Array:
	var h=host
	var result: Array = []
	var added: Array = shelf("added")
	if not added.is_empty(): result.append(
		menu.card(menu.catalog.action("library.added","Recently added",func(): open_history("added"),"Games that arrived from RomM and other sources and haven't been played yet.",false,"%d new" % added.size()),"JUST ARRIVED","recent",menu.MenuSkin.AMBER,"QUICK ACCESS"))
	if not h.play_history.recent.is_empty(): result.append(
		menu.card(menu.catalog.action("library.recent","Recently played",func(): open_history("recent"),"Return to your latest games. Unplugged-card entries are kept.",h.play_history.recent.is_empty(),"%d game%s" % [h.play_history.recent.size(),"" if h.play_history.recent.size()==1 else "s"]),"PICK UP & PLAY","recent",menu.MenuSkin.AMBER,"QUICK ACCESS"))
	var week: Dictionary = diary_summary("week", 0)
	# Once there's a diary, also in a quiet week, so earlier weeks stay in reach.
	if not h.play_diary.is_empty(): result.append(
		menu.card(menu.catalog.action("library.diary","This week",open_diary,"Your play diary: when you played what, by week, month and year. It stays on this device.",false,History.duration(int(week.seconds)) if int(week.seconds) >= 60 else "Nothing yet"),"YOUR PLAY DIARY","most_played",menu.MenuSkin.AMBER,"QUICK ACCESS"))
	var most: Array[String] = h.play_history.most_played()
	if not most.is_empty(): result.append(
		menu.card(menu.catalog.action("library.most_played","Most played",func(): open_history("most_played"),"The games you've spent longest with. Only time spent playing counts, not menus or pauses.",false,"%d game%s" % [most.size(),"" if most.size()==1 else "s"]),"YOUR ALL-TIME TOP","most_played",menu.MenuSkin.AMBER,"QUICK ACCESS"))
	if not h.play_history.favourites.is_empty(): result.append(
		menu.card(menu.catalog.action("library.favourites","Favourites",func(): open_history("favourites"),"Your favourites across every supported console. Press {X} on a game to add it.",h.play_history.favourites.is_empty(),"%d game%s" % [h.play_history.favourites.size(),"" if h.play_history.favourites.size()==1 else "s"]),"YOUR PERSONAL SHELF","favourites",Color("dfb984"),"QUICK ACCESS"))
	return result

func library_items() -> Array:
	var h=host
	if menu.rom_index.total()==0:
		var setup: Array = [menu.card(menu.catalog.action("library.setup","Set up your ROM library" if h.default_rom_dir.is_empty() else "Choose a ROM folder",open_library_tools,"Choose your ROM folder or SD card. Supported games are found automatically."),"CHOOSE A FOLDER TO GET STARTED","locations",menu.MenuSkin.AMBER,"LIBRARY SETUP")]
		# Free demo games, until your own library has some: separate from your ROMs.
		var DemoShelf = preload("res://scripts/content/demo_shelf.gd")
		if not menu.rom_index.scanning:
			for game in DemoShelf.games():
				var path: String = game.path
				var spec: Dictionary = menu.library.Registry.SYSTEMS[game.system]
				setup.append(menu.card(menu.catalog.action("library.demo:"+path,str(game.title),func(): select_file(path),
					"A free game included with CRT XR to try the TV with. " + DemoShelf.credit(game) + ". It goes away once your own games are set up.",false,str(spec.get("short",spec.name))),
					"TRY A DEMO",spec.get("icon",game.system),Color("9fd3c7"),"TRY THE TV"))
		return setup
	var result: Array = []
	result.append_array(quick_access())
	for system in menu.library.Registry.SYSTEMS:
		var id: String=system
		var count: int=console_games(id).size()
		if count==0: continue
		# A console's maker and era on its card ("badge").
		var badge: Array = menu.library.Registry.SYSTEMS[id].get("badge", ["CONSOLE", "c3cbd9"])
		result.append(menu.card(menu.catalog.action("library.system."+id,menu.library.Registry.SYSTEMS[id].name,func(): open_system(id),"",false,"%d game%s" % [count,"" if count==1 else "s"]),badge[0],menu.library.Registry.SYSTEMS[id].get("icon",id),Color(badge[1]),"YOUR CONSOLES"))
	if h.default_rom_dir.is_empty():
		result.push_front(menu.card(menu.catalog.action("library.setup","Set up your ROM library",open_library_tools,"Choose the folder containing snes, nes, megadrive and your other systems. Subfolders are included automatically."),"START HERE","locations",menu.MenuSkin.AMBER,"LIBRARY SETUP"))
	var detail := "Choose your main ROM folder" if h.default_rom_dir.is_empty() else "Folders · SD cards · Plugins"
	result.append(menu.card(menu.catalog.action("library.locations","Sources",open_library_tools,"Where CRT XR finds your games: your ROM folder, SD cards, and plugins such as RomM.",false,detail),"MAKE YOURSELF AT HOME","locations",Color("aeb6bf"),"YOUR CONSOLES" if menu.rom_index.total()>0 else "LIBRARY"))
	# Box art: one press to fill in covers for games your scrapes don't cover.
	if menu.rom_index.total() > 0 and not menu.rom_index.scanning:
		var fetch = box_art_fetcher()
		var missing: int = missing_box_art()
		if fetch.running or missing > 0:
			result.append(menu.card(menu.catalog.action("library.get_boxart","Stop box art" if fetch.running else "Get box art",
				(func(): stop_box_art()) if fetch.running else func(): download_box_art(),
				"Downloads front covers from the free libretro-thumbnails collection for games without art. Kept in CRT XR's own folder; your ROM folders aren't touched.",false,
				("%d of %d" % [fetch.done, fetch.total]) if fetch.running else ("%d without art" % missing)),"COVERS FOR YOUR SHELF","search",Color("dfb984"),"YOUR CONSOLES"))
	# A random pick, like flicking through the shelf, beside Sources.
	if menu.rom_index.total() > 1: result.append(
		menu.card(menu.catalog.action("library.random","Surprise me",surprise,"Picks a game at random from your whole library.",false,"›"),"CAN'T DECIDE?","refresh",Color("9fd3c7"),"YOUR CONSOLES"))
	return result

func library_tool_items() -> Array:
	var h=host
	var result: Array=[]
	var rom := "ROM LIBRARY"
	if h.default_rom_dir.is_empty():
		result.append(menu.entry(menu.catalog.action("library.default","Choose your ROM folder",browse_folders,"Browse to the main roms folder (the one containing snes, nes, megadrive and so on), then choose Use this folder.",false,"›"),rom,"folder","primary","Pick it once; every supported console inside is found for you."))
	else:
		var games: int=menu.rom_index.total()
		result.append(menu.entry(menu.catalog.action("library.default","Change ROM folder",browse_folders,"Pick a different main ROM folder. Your files stay where they are.",false,"›"),rom,"folder","",menu.short_path(h.default_rom_dir)+(" · "+menu.count_caption(games,"game") if games>0 else "")))
		result.append(menu.entry(menu.catalog.action("library.refresh","Refresh library",refresh_library,"Rescans the ROM folder for added or removed games.",false,""),rom,"refresh"))
		result.append(menu.entry(menu.catalog.action("library.clear","Forget ROM folder",func(): menu.ask("Forget your ROM folder?", "The Game Library empties until you choose a folder again, which rescans it. Your files aren't touched.", func(): set_default(""), "", "Forget", "Keep it"),"Forget the folder without changing any files.",false,""),rom,"clear","danger"))
	# ROM source plugins (RomM): games sent to this device land in the ROM folder.
	if h.plugin_host != null: result.append_array(menu.sources.rows("games", "FROM PLUGINS", "library"))
	if menu.rom_index.total() > 0:
		var art := "BOX ART"
		var fetch = box_art_fetcher()
		var busy: bool = fetch.running
		result.append(menu.entry(menu.catalog.action("library.boxart","Stop box art" if busy else "Get box art",(func(): stop_box_art()) if busy else download_box_art,
			"For games your own scrapes don't cover, fetches front covers from the free libretro-thumbnails collection, matched by game name. They're kept in CRT XR's own folder; your ROM folders aren't touched. Needs an internet connection.",false,
			("%d of %d" % [fetch.done, fetch.total]) if busy else ""),art,"search"))
		result.append(menu.entry(menu.catalog.action("library.boxart_settings","Box art and list settings",func(): menu.open_settings_section(10, "Library"),
			"Show or hide box art, download it automatically, choose list columns and which games are listed.",false,"›"),art,"gear"))
	var find := "FIND A FOLDER"
	for candidate in menu.library.Locations.library_candidates(menu.library.home_folder(),menu.library.Locations.sd_cards()):
		var path: String=candidate
		result.append(menu.entry(menu.catalog.action("library.detected:"+path,"Found a ROM folder",func(): open_folder(path),"Open this detected library, then choose Use this folder for my library.",false,"›"),find,"search","",path))
	result.append(menu.entry(menu.catalog.action("library.browse","Browse this computer",browse_folders,"Start from your ROM folder, or your home folder.",false,""),find,"folder","","",true))
	result.append(menu.entry(menu.catalog.action("library.sd","SD card",open_cards,"Browse a mounted Steam Deck SD card.",false,""),find,"sd","","",true))
	if OS.get_name()=="Windows": result.append(menu.entry(menu.catalog.action("library.drives","Computer drives",open_drives,"Choose a drive, then browse to your ROM folder.",false,""),find,"drive","","",true))
	result.append(menu.entry(menu.catalog.action("library.path","Type a folder or network path…",enter_folder_path,"Enter a drive folder or a network share path; Windows handles sign-in.",false,""),find,"network","","",true))
	return result

func browser_items() -> Array:
	var here: String = menu.library.current_dir
	var result: Array=[menu.entry(menu.catalog.action("folder.remember","Use this folder for my library",func():
		var for_setup: bool = menu.welcome.choosing=="library"
		if not set_default(here): return
		if for_setup: menu.welcome.library_chosen()
		elif host.default_rom_dir==here: open_library(),"Every supported console in this folder and its subfolders becomes your library. Choose the parent ROM folder, not one console's folder.",false,""),menu.SECTION_HERE,"check","primary","Finds games for every console in here and its subfolders")]
	result.append_array(menu.up_entry("folder.up",here,open_folder))
	for item in menu.library.entries:
		var path: String=item.path
		if item.folder:
			var console: String=str(item.system)
			result.append(menu.entry(menu.catalog.action("file:"+path,item.label,func(): open_folder(path),path,false,console if not console.is_empty() else "›"),menu.SECTION_INSIDE,"folder"))
		else:
			result.append(menu.entry(menu.catalog.action("file:"+path,item.label,func(): select_file(path),path,false,str(item.get("system","Game"))),menu.SECTION_INSIDE,"cartridge"))
	if menu.library.entries.is_empty():
		result.append(menu.entry(menu.catalog.unavailable(menu.catalog.action("folder.empty","No folders or games here",func(): pass,"",true),"Go up, or pick another place below."),menu.SECTION_INSIDE))
	return result+menu.place_entries("folder",open_folder,enter_folder_path)

## A random game from the whole library (versions grouped as the lists show them).
func surprise() -> void:
	var pool: Array = []
	for system in menu.library.Registry.SYSTEMS:
		pool.append_array(console_games(system))
	if pool.is_empty(): return
	var game: Dictionary = pool[randi() % pool.size()]
	menu.notify("Tonight's pick: " + str(game.get("label", str(game.path).get_file())))
	select_file(str(game.path), game.get("versions", []))

func box_art_fetcher():
	if not host.has_node("BoxArtFetch"):
		var fetch = preload("res://scripts/content/box_art_fetch.gd").new()
		fetch.name = "BoxArtFetch"
		host.add_child(fetch)
		var jobs = menu.jobs()
		if jobs != null: fetch.hold = jobs.busy
		fetch.progress.connect(func(done: int, total: int, found: int):
			if box_art_job != null: box_art_job.progress(done, total, "%d of %d games · %d found" % [done, total, found])
			if done % 10 == 0 and menu.mode == "library_tools": menu.refresh())
		fetch.paused.connect(func(waiting: bool):
			if box_art_job == null: return
			if waiting: box_art_job.waiting("Paused while a game is open")
			else: box_art_job.running())
		fetch.finished.connect(func(found: int, missing: int):
			host.box_art.refresh()
			# The playing game's cover may have just arrived: put it on its box.
			if found > 0 and host.emulator.loaded and host.world.game_cover == null: host.show_game_cover(host.emulator.rom_path)
			missing_cache = [-1, 0]
			# A run with nothing to fetch says nothing (Get box art already said so).
			var summary: String = fetch.summary(box_art_stopping)
			if box_art_job != null:
				if box_art_stopping: box_art_job.stopped(summary)
				else: box_art_job.done(summary)
			box_art_job = null
			box_art_stopping = false
			if not summary.is_empty():
				if jobs != null: jobs.notify("Box art: " + summary)
				else: host.show_notice("Box art: " + summary)
			if menu.visible: menu.refresh())
	return host.get_node("BoxArtFetch")

## Every library game without art whose name the collection can match:
## [system, path, name, console folder].
func box_art_candidates(include_missing := false) -> Array:
	var games: Array = []
	for system in menu.library.Registry.SYSTEMS:
		for game in menu.rom_index.games.get(system, []):
			var path := str(game.path)
			var arcade: bool = menu.library.Registry.detects(system, "arcade_romset")
			# An arcade game wants its logo for the cabinet's marquee as well.
			var has_box: bool = not host.box_art.find(path).is_empty()
			var has_logo: bool = arcade and not host.box_art.find(path, host.box_art.MARQUEE_TYPES, host.box_art.MARQUEE_BESIDE).is_empty()
			if has_box and (not arcade or has_logo): continue
			# Each piece here already or not in the collection last time: nothing to ask for.
			if not include_missing and box_art_fetcher().known_missing(path, has_box, has_logo): continue
			var names: Array
			if arcade:
				# By FinalBurn Neo's title, then its parent's (a clone's art is often filed there).
				names = arcade_titles(system, path)
			else:
				var identified: String = menu.rom_index.identity.name_for(system, path) if game.get("identified", false) else ""
				names = box_art_fetcher().names_for(path.get_file(), identified)
				# A name with no region is unlikely to be in the collection.
				names = names.filter(func(name): return str(name).contains("("))
			if names.is_empty(): continue
			games.append([system, path, names, host.box_art.console_folder(path)])
	return games

## An arcade set's titles in FinalBurn Neo's list: its own, then its parent's.
func arcade_titles(system: String, path: String) -> Array:
	var Registry = menu.library.Registry
	var Sets = Registry.ArcadeSets
	Sets.load_table(Registry.game_db_path(system))
	var names: Array = []
	var known: Dictionary = Sets.info(path)
	if known.is_empty(): return names
	names.append(str(known.title))
	var parent: String = known.parent
	if not parent.is_empty() and Sets.sets.has(parent): names.append(str(Sets.sets[parent].title))
	return names

## The running box art download's job (jobs.gd), or null.
var box_art_job = null
var box_art_stopping := false

func download_box_art(quiet := false, retry := false) -> void:
	var fetch = box_art_fetcher()
	var queued: int = fetch.start(box_art_candidates(retry), retry)
	missing_cache = [-1, 0]
	var jobs = menu.jobs()
	if queued > 0 and jobs != null:
		box_art_job = jobs.start({"title": "Box art", "source": "Library", "detail": "%s to look up" % menu.count_caption(queued, "game"), "state": "running", "opens": {"page": "library"},
			"stop": func(): stop_box_art()})
	if quiet and queued == 0: return
	menu.notify(("Downloading box art for %s…" % menu.count_caption(queued, "game")) if queued > 0 else "Every game the collection can match already has box art.")
	menu.refresh()

## Stops the box art download (its row, or Y in Activity).
func stop_box_art() -> void:
	box_art_stopping = true
	box_art_fetcher().cancel()
	menu.refresh()

func refresh_library() -> void:
	var previous: String = menu.selected_id
	menu.remember(); menu.clear_input(); menu.error_label.hide()
	menu.rom_index.start(host.default_rom_dir)
	menu.scan_preferred_id=previous if menu.mode=="library" else ""
	menu.render()

func open_system(system: String) -> void:
	menu.remember(); menu.clear_input(); menu.search_query=""; menu.search_field.text=""
	library_system=system; game_page=int(system_pages.get(system,0))
	console_cache=["",[]] # The version last played may have changed since.
	var count: int = console_games(system).size()
	game_page=clampi(game_page,0,maxi(0,(count-1)/GAMES_PER_PAGE))
	menu.mode="games"; menu.render()

func change_game_page(delta: int) -> void:
	var count: int = game_entries().size()
	var next := clampi(game_page+delta,0,maxi(0,(count-1)/GAMES_PER_PAGE))
	if next==game_page: return
	menu.remember(); menu.clear_input(); game_page=next; system_pages[library_system]=game_page
	menu.render()
	menu.play_navigation_click()

func open_folder(path: String) -> void:
	menu.remember(); menu.clear_input()
	if not menu.library.show_folder(path): menu.show_error(menu.library.message); return
	menu.error_label.hide()
	menu.mode="browser"; menu.render()

func open_drives() -> void:
	menu.remember(); menu.clear_input(); menu.mode="drives"; menu.render()

func enter_folder_path(for_music := false) -> void:
	menu.remember(); folder_path_origin=menu.snapshot(); folder_path_music=for_music
	menu.clear_input(); menu.mode="folder_path"; menu.render()
	menu.rename_field.text=menu.music.music_dir if for_music else menu.library.current_dir
	menu.keys.focus_entry(); menu.rename_field.select_all()

func submit_folder_path() -> void:
	var path: String = menu.library.Locations.normalize_windows_path(menu.rename_field.text) if OS.get_name()=="Windows" else menu.rename_field.text.strip_edges()
	if path.is_empty(): menu.show_error("Enter a folder path, such as D:/roms or //server/share/roms."); return
	if DirAccess.open(path)==null:
		menu.show_error("Cannot open this folder. Check the path, drive or network connection. For a network share, connect and sign in through Windows File Explorer first.")
		return
	if folder_path_music:
		var origin: Dictionary = menu.music.music_origin.duplicate()
		menu.music.open_music_browser(path)
		menu.music.music_origin=origin
	else: open_folder(path)

func browse_folders() -> void:
	var candidates := [menu.library.current_dir,host.default_rom_dir,host.last_game_path.get_base_dir(),menu.library.home_folder()]
	for path in candidates:
		if not str(path).is_empty() and DirAccess.open(path)!=null:
			open_folder(path); return
	menu.show_error("No available folder could be opened.")

func open_default() -> void:
	if host.default_rom_dir.is_empty(): menu.show_error("No default folder yet. Browse to your ROM folder and press {R1}.")
	else: open_folder(host.default_rom_dir)

func open_cards() -> void:
	var paths: Array = menu.library.cards()
	if paths.is_empty(): menu.show_error("No SD card is mounted. Insert the card, then try again.")
	elif paths.size()==1: open_folder(paths[0])
	else: menu.remember(); menu.clear_input(); menu.mode="volumes"; menu.render()

func set_default(path: String) -> bool:
	if not path.is_empty() and DirAccess.open(path)==null:
		menu.show_error("Open an available folder before setting a default."); return false
	var previous: String = host.default_rom_dir
	host.default_rom_dir = path
	if host.save_library()!=OK:
		host.default_rom_dir = previous
		menu.show_error("Default folder could not be saved. Check that user storage is writable.")
		return false
	menu.library.default_dir = path
	menu.rom_index.start(path)
	menu.notify("ROM library folder saved. Choose game shows systems after scanning." if not path.is_empty() else "Default folder cleared; your ROMs are unchanged")
	return true

## Plays a game, or first offers Continue and, for a game with several versions,
## which one to play.
func select_file(path: String, versions: Array = []) -> void:
	if not FileAccess.file_exists(path): menu.show_error("Game unavailable. Reconnect its SD card and try again."); return
	launch_versions = versions if versions.size()>1 else []
	var saved := has_saves(path)
	if saved or not launch_versions.is_empty():
		menu.remember(); launch_origin=menu.snapshot(); launch_path=path; launch_pick=-1
		launch_pick=int(picked_save(path).get("slot", -1))
		menu.clear_input(); menu.mode="launch"; menu.memory["launch"]={"id":"launch.continue" if saved else "launch.play","scroll":0}; menu.render()
	else: launch_game(path,false)

## Plays a game. Its screen (TV or cabinet) is chosen now and held until the
## launch is over, so the loading card and the game appear on it and nothing
## switches to another screen and back in between.
func launch_game(path: String, continuing: bool, slot := -1) -> void:
	# An arcade set under an old name: offer to rename it, then play it.
	if path.get_extension().to_lower() == "zip":
		var real: String = menu.library.Registry.arcade_real_name(path)
		if not real.is_empty():
			offer_rename(path, real, continuing, slot)
			return
	launch_generation += 1
	var generation := launch_generation
	host.launch_screen = host.screen_for_game(path)
	# Another screen: the old tube powers off as the room dims, the change
	# happens in the dark, and the new screen powers on with the game.
	var cycle: bool = not host.launch_screen.is_empty() and host.launch_screen != host.world.cabinet and host.transition.enabled() \
		and FileAccess.file_exists(path) and host.arcade_set_problem(path).is_empty()
	if cycle:
		await host.transition.power_down()
		power_up_pending = true
	await _launch_game(path, continuing, slot, generation)
	reveal()
	# A later launch holds its own screen.
	if generation == launch_generation: host.launch_screen = ""

## Asks to rename a misnamed arcade set to its real name; on yes renames it,
## refreshes the library and plays it, or says what it still needs.
func offer_rename(path: String, real: String, continuing: bool, slot: int) -> void:
	var renamed := path.get_base_dir().path_join(real + "." + path.get_extension())
	var title := str(menu.library.Registry.ArcadeSets.sets.get(real, {}).get("title", real))
	menu.ask("Rename %s?" % path.get_file(), "It's %s, but under another name, so the emulator can't find it. CRT XR can rename it to %s." % [title, renamed.get_file()], func():
		if FileAccess.file_exists(renamed):
			menu.show_error("%s is already there, so %s was left as it is." % [renamed.get_file(), path.get_file()])
			return
		if DirAccess.rename_absolute(path, renamed) != OK:
			menu.show_error("Could not rename %s. Check that the folder can be written to." % path.get_file())
			return
		menu.library.Registry.archive_cache.erase(path)
		# Recent, Favourites, play time and the diary follow the new name.
		host.play_history.rename(path, renamed)
		host.play_diary.move_path(path, renamed)
		host.box_art.refresh()
		refresh_library()
		var still: String = host.arcade_set_problem(renamed)
		if still.is_empty(): launch_game(renamed, continuing, slot)
		else: menu.show_error("Renamed to %s. %s" % [renamed.get_file(), still]), "", "Rename", "Not now")

## The new screen powers on: as soon as the old game has stopped and the screen
## changed (a disc's loading card is on it), or when the launch ends.
var power_up_pending := false
func reveal() -> void:
	if not power_up_pending: return
	power_up_pending = false
	host.transition.power_up()

func _launch_game(path: String, continuing: bool, slot: int, generation: int) -> void:
	# A zipped disc is hundreds of megabytes: unpack it in the background while
	# the room keeps tracking, then start it.
	if host.emulator.needs_unpacking(path): await unpack_then_launch(path, continuing, slot); return
	# Draw one loading card before the background save/unload/boot sequence.
	# The same card owns the complete transition to the selected game.
	if host.shows_loading_card(path):
		# Card first, drawn, and only then the old game's resume save and stop (a
		# disc game's state is large): the playing game stays paused behind the menu.
		host.show_loading(path, 0.0)
		host.was_paused_before_menu = true
		host.video_was_paused_before_menu = true
		if not host.close_settings(): host.end_loading(); return
		for i in range(3): await host.get_tree().process_frame
		if DisplayServer.get_name() != "headless": await RenderingServer.frame_post_draw
		# Keep the short channel cue before changing consoles; the work below
		# runs in the background while the room continues to update.
		await host.get_tree().create_timer(0.55).timeout
		if generation != launch_generation or host.loading_path != path: return
		while host.loading_game or host.emulator.get("transition_busy") == true: await host.get_tree().process_frame
		if generation != launch_generation or host.loading_path != path: return
		var stopped: bool = await host.stop_for_disc(path, true)
		reveal()
		if generation != launch_generation: return
		if not stopped:
			host.end_loading()
			if not menu.visible: host.toggle_settings()
			menu.show_error(host.emulator.status); return
	while host.loading_game or host.emulator.get("transition_busy") == true: await host.get_tree().process_frame
	if generation != launch_generation: return
	# A game still loaded (a cartridge chosen while one plays): its resume point
	# and unload run in the background, as for discs, so the room keeps tracking
	# (a paused PS2 or GameCube state is over 100 MB).
	if host.emulator.loaded:
		host.loading_game = true
		var stopped: bool = await host.emulator.stop_for_launch()
		host.loading_game = false
		if generation != launch_generation: return
		if not stopped:
			menu.show_error(host.emulator.status); return
	var opened: bool = await host.load_game_async(path, true)
	if generation != launch_generation: return
	if not opened: menu.show_error(host.startup_message); return
	if continuing:
		host.loading_game = true
		# Each call awaited on its own: GDScript does not await a coroutine picked by
		# a ternary, and errors instead.
		var resumed: bool
		if slot >= 0: resumed = await host.emulator.load_state_async(slot)
		else: resumed = await host.emulator.load_auto_async()
		host.loading_game = false
		if generation != launch_generation: return
		if not resumed:
			host.end_loading()
			if not menu.visible: host.toggle_settings()
			menu.show_error(host.emulator.status + " Choose Fresh boot to play without this resume point.")
			return
		host.resume_ready(path)
	var feedback: String = host.emulator.status
	host.was_paused_before_menu=false
	host.close_settings()
	if continuing: host.show_notice(feedback)

## Back to the room while the disc unpacks: the TV shows the loading card and its
## progress, then the game boots behind it.
## Unpacks a zipped disc, then plays it: from the save slot chosen, if any.
func unpack_then_launch(path: String, continuing: bool, slot := -1) -> void:
	var emulator: Node = host.emulator
	if not emulator.unpacking.is_empty() and emulator.unpacking != path:
		menu.show_error("Another disc is still being unpacked. Try again when it is ready."); return
	host.show_loading(path, 0.0)
	host.was_paused_before_menu = true
	if not host.close_settings(): host.end_loading(); return
	var stopped: bool = await host.stop_for_disc(path, true)
	reveal()
	if not stopped: menu.show_error(emulator.status); return
	if host.loading_path != path: return
	emulator.unpack_disc(path)
	if not emulator.unpack_progress.is_connected(show_unpack_progress): emulator.unpack_progress.connect(show_unpack_progress)
	# One launch per unpack: a second choice of the same game replaces the first.
	for connection in emulator.unpack_finished.get_connections(): emulator.unpack_finished.disconnect(connection.callable)
	emulator.unpack_finished.connect(func(finished: String, error: String):
		# Something else was chosen meanwhile: the disc is ready for next time.
		if finished != path or host.loading_path != path: return
		if not error.is_empty():
			host.end_loading()
			if not menu.visible: host.toggle_settings()
			menu.show_error("Could not unpack %s: %s" % [GameTitle.of(path), error]); return
		launch_game(path, continuing, slot),
		CONNECT_ONE_SHOT)
	host.was_paused_before_menu = false
	host.close_settings()

func show_unpack_progress(path: String, done: int, total: int) -> void:
	host.update_loading(path, float(done) / maxi(total, 1))

func open_history(which: String) -> void:
	menu.remember(); menu.clear_input(); menu.search_query=""; menu.search_field.text=""; menu.mode=which; menu.render()

## One game's row. `shared` lists titles other games in this list also use: those
## rows add their region or revision ("Europe · Rev 1") so they can be told apart.
func game_item(path: String, label: String, shared: Dictionary = {}, versions: Array = []) -> Dictionary:
	var favourite: bool = path in host.play_history.favourites
	var item: Dictionary = menu.catalog.action("game:"+path,label,func(): select_file(path,versions),"Open this cartridge or mark it as a favourite.",false,"" if favourite else "›")
	if favourite: item["value_icon"]="heart"
	item["rom_path"]=path
	item["layout"]="game"
	var folder := path.get_base_dir().get_file()
	var parts: Array[String]=[]
	# A console's own list already names the console; mixed lists need it.
	if menu.mode!="games":
		var system: String=menu.library.Registry.identify(path)
		if system.is_empty(): system=RomIndex.Folders.system(folder)
		parts.append(menu.library.Registry.SYSTEMS[system].name if not system.is_empty() else "Game")
	var named: Dictionary = GameTitle.info(path)
	if versions.size()>1: parts.append("%d versions" % versions.size())
	elif shared.has(title_key(label,path)) and not str(named.variant).is_empty(): parts.append(str(named.variant))
	parts.append_array(named.tags)
	if not FileAccess.file_exists(path): parts.append("File not found")
	elif RomIndex.Folders.system(folder).is_empty(): parts.append(folder)
	var total := play_label(path)
	if not total.is_empty(): parts.append(total)
	if menu.jobs() != null and menu.jobs().is_new(path):
		parts.push_front("NEW")
		item["emphasis"]="primary"
	var played: int=host.play_history.last_played(path)
	if played>0: parts.append(("last " if not total.is_empty() else "Played ")+menu.ago(played))
	elif total.is_empty():
		# Not played yet: what its gamelist or TOSEC name says about it.
		if str(named.get("year","")).is_valid_int(): parts.append(str(named.year))
		var kind := str(named.get("genre",named.get("publisher","")))
		if not kind.is_empty(): parts.append(kind)
	item["detail"]=" · ".join(parts)
	# Covers get a fixed, generous slot sized to the list's columns; a game
	# without art keeps the slot, showing its console, so titles line up.
	var cover_size: Vector2 = {1: Vector2(112, 84), 2: Vector2(92, 84), 3: Vector2(64, 72)}.get(clampi(host.game_list_columns, 1, 3), Vector2(92, 84))
	with_box_art(item, path, cover_size)
	item["help"]="{A} plays it, {Y} shows its cover and details, {X} makes it a favourite."
	return item

## A game's total play time, "3h 20m played", or empty under a minute.
func play_label(path: String) -> String:
	var total := History.duration(host.play_history.play_time(path))
	return "" if total.is_empty() else total + " played"

## Shows a game's box art in its row, when the player's scrapes have some.
## A row's cover: the same recessed slot everywhere (game lists, Continue,
## Recent), holding the box art, or the console when there is none.
func with_box_art(item: Dictionary, rom_path: String, size := Vector2(72,64)) -> Dictionary:
	if not host.library_box_art: return item
	host.box_art.set_root(host.default_rom_dir)
	item["thumbnail_path"]=rom_path; item["thumbnail_size"]=size; item["thumbnail_well"]=true
	item["thumbnail_console"]=console_icon(rom_path)
	item["thumbnail"]=host.box_art.texture(rom_path) if not host.box_art.find(rom_path).is_empty() else null
	return item

## The console icon for a game, for covers that have no art.
func console_icon(rom_path: String) -> String:
	var system: String = menu.library.Registry.identify(rom_path)
	if system.is_empty(): system = RomIndex.Folders.system(rom_path.get_base_dir().get_file())
	if system.is_empty(): system = library_system
	return str(menu.library.Registry.SYSTEMS.get(system, {}).get("icon", system))

## A large cover for a page (game info, starting a game): the large front
## cover when there is one, else the list art, else the console.
func cover_panel(rom_path: String, size: Vector2) -> Control:
	var well := Panel.new(); well.custom_minimum_size=size; well.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
	well.add_theme_stylebox_override("panel",menu.MenuSkin.box(Color(0.02,0.04,0.12,0.8),Color(0.45,0.55,0.85,0.45),2,0))
	well.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var glyph = preload("res://scripts/ui/console_glyph.gd").new()
	glyph.kind=console_icon(rom_path); glyph.size=Vector2(96,96); glyph.position=(size-Vector2(96,96))*0.5
	glyph.modulate=Color(1,1,1,0.5); glyph.mouse_filter=Control.MOUSE_FILTER_IGNORE; well.add_child(glyph)
	var picture := TextureRect.new(); picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED; picture.position=Vector2(6,6); picture.size=size-Vector2(12,12)
	picture.mouse_filter=Control.MOUSE_FILTER_IGNORE; well.add_child(picture)
	var show := func(texture: Texture2D):
		if texture == null or not is_instance_valid(picture): return
		picture.texture=texture; glyph.visible=false
	if host.library_box_art:
		host.box_art.set_root(host.default_rom_dir)
		var big: Texture2D = host.box_art.cover(rom_path)
		if big != null: show.call(big)
		else:
			var small: Texture2D = host.box_art.texture(rom_path) if not host.box_art.find(rom_path).is_empty() else null
			if small != null: show.call(small)
			var arrived := func(path: String, texture: Texture2D, large: bool):
				if path == rom_path and (large or picture.texture == null): show.call(texture)
			var on_cover := func(path, texture): arrived.call(path, texture, true)
			var on_art := func(path, texture): arrived.call(path, texture, false)
			host.box_art.cover_ready.connect(on_cover)
			host.box_art.art_ready.connect(on_art)
			# The page is rebuilt often: stop listening when this cover goes.
			well.tree_exiting.connect(func():
				if host.box_art.cover_ready.is_connected(on_cover): host.box_art.cover_ready.disconnect(on_cover)
				if host.box_art.art_ready.is_connected(on_art): host.box_art.art_ready.disconnect(on_art))
	return well

func toggle_favourite() -> void:
	var row = menu.selected_row()
	if row==null or not row.item.has("rom_path"): return
	if not host.play_history.toggle(row.item.rom_path):
		menu.show_error("Favourite could not be saved. Check user-folder permissions."); return
	menu.refresh(); menu.notify("Favourites updated")

func game_entries() -> Array:
	var games: Array=console_games(library_system)
	if menu.search_query.is_empty(): return games
	return games.filter(func(game): return GameTitle.matches(menu.search_query,str(game.path),str(game.label)))

## The paths of a quick-access list: "recent", "favourites", "most_played" or "added" (from RomM and other sources, until played).
func shelf(which: String) -> Array:
	match which:
		"recent": return host.play_history.recent
		"added": return menu.jobs().recently_added() if menu.jobs() != null else []
		"most_played": return host.play_history.most_played()
	return host.play_history.favourites

func history_paths() -> Array:
	var paths: Array=shelf(menu.mode)
	if menu.search_query.is_empty(): return paths
	return paths.filter(func(path): return GameTitle.matches(menu.search_query,str(path)))

# ── Search with the on-screen keys: matches appear under them as you type ──

## The list the search screen was opened from, and returns to.
var search_origin := "games"
const LIVE_RESULTS := 5

## Search… on long lists (with a keyboard, Ctrl+F searches the list itself).
func search_rows(count: int) -> Array:
	if menu.input_kind=="keyboard" or (count<=JUMP_MINIMUM and menu.search_query.is_empty()): return []
	return [menu.catalog.action("games.search","Search…",open_game_search,"Type part of a name; matching games appear under the keys as you type.")]

func open_game_search() -> void:
	if menu.mode not in ["games","recent","favourites","most_played","added"]: return
	menu.remember(); menu.clear_input(); search_origin=menu.mode
	menu.rename_field.text=menu.search_query; menu.mode="game_search"; menu.render()
	menu.rename_field.caret_column=menu.rename_field.text.length(); menu.keys.focus_entry()

## Games in the list the search came from whose names match.
func search_matches(query: String) -> Array:
	if query.is_empty(): return []
	if search_origin=="games":
		return console_games(library_system).filter(func(game): return GameTitle.matches(query,str(game.path),str(game.label)))
	var result: Array=[]
	for path in shelf(search_origin):
		if GameTitle.matches(query,str(path)): result.append({"path":path,"label":GameTitle.of(path)})
	return result

## Back to the list, showing only the matches.
func run_game_search() -> void:
	menu.search_query=menu.rename_field.text.strip_edges(); menu.search_field.text=menu.search_query
	game_page=0; menu.mode=search_origin; menu.clear_input(); menu.render()

func game_search_items() -> Array:
	var query: String = menu.rename_field.text.strip_edges()
	var found := search_matches(query)
	var label := "Show all games" if query.is_empty() else ("Show %d game%s" % [found.size(),"" if found.size()==1 else "s"])
	menu.keys.live_summary=match_summary(found.map(func(game): return str(game.label)),query)
	var result: Array = menu.keys.text_keys()+[menu.catalog.action("game_search.go",label,run_game_search,"Show the list with only these games.",not query.is_empty() and found.is_empty()),menu.catalog.action("game_search.cancel","Cancel",menu.back,"Back to the list as it was.")]
	for game in found.slice(0,LIVE_RESULTS):
		var item: Dictionary=game_item(str(game.path),str(game.label),{},game.get("versions",[]))
		var open: Callable=item.action
		var id: String=item.id
		item["id"]="game_search.result:"+str(game.path)
		item["section"]="MATCHES"
		# Opens from the filtered list, so Back from the game lands among the matches.
		item["action"]=func(): run_game_search(); menu.select(id,false); open.call()
		result.append(item)
	if not query.is_empty() and found.is_empty(): result.append(menu.catalog.unavailable(menu.catalog.action("game_search.none","No games match",func(): pass,"",true),"Try fewer letters."))
	return result

## "Super Mario World · Mario Bros. · 3 more", or what to do when nothing matches.
static func match_summary(labels: Array, query: String) -> String:
	if query.is_empty(): return "Type part of a name; matches appear as you type."
	if labels.is_empty(): return "Nothing matches “%s” yet. Try fewer letters." % query
	var shown := labels.slice(0,3)
	return " · ".join(shown)+(" · %d more" % (labels.size()-shown.size()) if labels.size()>shown.size() else "")

func open_alphabet() -> void:
	if menu.mode not in ["games","recent","favourites","most_played","added"]: return
	menu.remember(); menu.clear_input(); alphabet_origin=menu.mode; menu.mode="alphabet"; menu.render()

func alphabet_entries() -> Array:
	if alphabet_origin=="games": return game_entries()
	var paths: Array=shelf(alphabet_origin)
	var result: Array=[]
	for path in paths:
		if GameTitle.matches(menu.search_query,str(path)): result.append({"path":path,"label":GameTitle.of(path),"sort":GameTitle.info(path).sort})
	return result

## A game's Jump to letter heading: "The Legend of Zelda" is under L.
func letter_for(game: Dictionary) -> String:
	return GameTitle.letter(str(game.get("sort",GameTitle.sort_key(str(game.label)))))

## A title with its tags: a bad dump or Disc 2 is already told apart by its tag.
func title_key(label: String, path: String) -> String:
	return label+"|"+",".join(GameTitle.info(path).tags)

## Titles (with tags) used by more than one of these games.
func shared_titles(entries: Array) -> Dictionary:
	var seen: Dictionary={}
	var shared: Dictionary={}
	for game in entries:
		var title: String=title_key(str(game.label),str(game.path))
		if seen.has(title): shared[title]=true
		seen[title]=true
	return shared

func jump_to_letter(letter: String) -> void:
	var entries:=alphabet_entries()
	for i in range(entries.size()):
		if letter_for(entries[i])!=letter: continue
		menu.remember(); menu.clear_input(); menu.mode=alphabet_origin
		if menu.mode=="games": game_page=i/GAMES_PER_PAGE; system_pages[library_system]=game_page
		menu.selected_id="game:"+str(entries[i].path)
		menu.memory[menu.state_key()]={"id":menu.selected_id}
		menu.render(); return

func game_title_action() -> void:
	if not menu.search_query.is_empty():
		menu.search_field.text=""; menu.update_search(""); return
	var row=menu.selected_row()
	if row!=null and row.item.has("rom_path"): open_info(str(row.item.rom_path), row.item.get("versions", []), str(row.item.label))

# ── A game's page: its cover, details and description (Y on a game) ─────────

const GameInfo = preload("res://scripts/content/game_info.gd")

var info_path := ""
var info_versions: Array = []
## The name the list showed (gamelist or identified name), used as the page's title.
var info_label := ""
var info_origin: Dictionary = {}
var info_online: Dictionary = {}
var info_status := ""
## Which part of the text is showing (L1 / R1): an index into info_sections().
var info_section := 0
## Title screens and screenshots, loaded once: file path -> texture.
var info_pictures: Dictionary = {}

func info_source():
	if not host.has_node("GameInfo"):
		var source = GameInfo.new()
		source.name = "GameInfo"
		host.add_child(source)
		source.looked_up.connect(func(path: String, result: Dictionary):
			if path != info_path: return
			if not result.has("error"): info_online = result
			# No article: the saved miss (and any older summary) is what's shown.
			elif result.get("missing", false): info_online = GameInfo.cached(path)
			info_status = str(result.get("error", ""))
			# refresh() keeps where you'd scrolled to; render() would jump back to Play.
			if menu.mode == "game_info": menu.refresh())
		source.picture_ready.connect(func(path: String, _file: String):
			if path == info_path and menu.mode == "game_info": menu.refresh())
	return host.get_node("GameInfo")

func open_info(path: String, versions: Array = [], label := "") -> void:
	menu.remember(); info_origin = menu.snapshot()
	info_path = path; info_versions = versions; info_status = ""; info_section = 0
	info_label = label if not label.is_empty() else GameTitle.of(path)
	info_online = GameInfo.cached(path)
	if info_online.get("missing", false): info_status = GameInfo.MISSING
	menu.clear_input(); menu.mode = "game_info"; menu.render()
	# Automatic look-ups also bring older, shorter results up to date.
	if host.library_info_online and not GameInfo.current(info_online): look_up_info()

var local_cache := ["", {}]
func local_info() -> Dictionary:
	if local_cache[0] != info_path:
		local_cache = [info_path, GameInfo.from_gamelist(info_path, host.default_rom_dir)]
	return local_cache[1]

func info_system(path: String) -> String:
	var system: String = menu.library.Registry.identify(path)
	if system.is_empty(): system = RomIndex.Folders.system(path.get_base_dir().get_file())
	return system

## Words that tell same-named articles apart: the console's names.
func console_words(path: String) -> Array:
	var spec: Dictionary = menu.library.Registry.SYSTEMS.get(info_system(path), {})
	var words: Array = [str(spec.get("name", "")), str(spec.get("short", ""))]
	# And the other names it went by ("other_names").
	words.append_array(spec.get("other_names", []))
	return words.filter(func(word): return not str(word).is_empty())

## What to ask libretro's collection for this game's title screen and
## screenshot: [list, [names…], console folder], or [] when box art is off.
func picture_request(path: String) -> Array:
	if not host.library_box_art: return []
	var system := info_system(path)
	var list: String = box_art_fetcher().playlist(system, path)
	if list.is_empty(): return []
	var names: Array
	if menu.library.Registry.detects(system, "arcade_romset"): names = arcade_titles(system, path)
	else:
		var identified := ""
		for game in menu.rom_index.games.get(system, []):
			if str(game.path) == path and game.get("identified", false): identified = menu.rom_index.identity.name_for(system, path)
		names = box_art_fetcher().names_for(path.get_file(), identified).filter(func(name): return str(name).contains("("))
	host.box_art.set_root(host.default_rom_dir)
	return [list, names, host.box_art.console_folder(path)] if not names.is_empty() else []

func look_up_info() -> void:
	info_status = "Looking it up on Wikipedia…"
	var platforms: Array = menu.library.Registry.SYSTEMS.get(info_system(info_path), {}).get("metadata", {}).get("wikidata", [])
	var title := str(GameTitle.parse(info_label + ".x").title) if not info_label.is_empty() else GameTitle.of(info_path)
	info_source().look_up(info_path, title, console_words(info_path), platforms, picture_request(info_path))
	if menu.mode == "game_info": menu.render()

## A console's own page (TV, emulator options, BIOS, controls), from its library card (Y).
func open_console_page(system: String) -> void:
	var plugin_id := str(menu.library.Registry.SYSTEMS.get(system, {}).get("plugin_id", ""))
	if not plugin_id.is_empty(): menu.plugin_settings.open(plugin_id, "core.tv." + system)

func info_items() -> Array:
	var c = menu.catalog
	var path := info_path
	var result: Array = []
	# Side by side under the facts, so the text below stays in view. One word
	# each: three tiles share the column beside the cover.
	var play: Dictionary = menu.tile(c.action("game_info.play", "Play", func(): select_file(path, info_versions), "", not FileAccess.file_exists(path), ""), "play", "primary", "info", 3)
	result.append(play)
	# Favourite keeps its word either way; the heart fills when it is one.
	var favourite: bool = path in host.play_history.favourites
	result.append(menu.tile(c.action("game_info.favourite", "Favourite", func():
		if not host.play_history.toggle(path): menu.show_error("Favourite could not be saved. Check user-folder permissions."); return
		menu.refresh(), "Unmark this game as a favourite." if favourite else "Add it to Favourites.", false, ""), "heart" if favourite else "heart_outline", "", "info", 3))
	# Its own settings, from here without starting it.
	result.append(menu.tile(c.action("game_info.settings", "Settings", func(): menu.this_game.open_file(path),
		"What this game does differently from your setup, and Reset this game.", not FileAccess.file_exists(path), ""), "gear", "", "info", 3))
	# One line each, trimmed rather than wrapped onto a second.
	for tile in result: tile["inline"] = true
	# RetroAchievements: a card under the buttons, in the banner,
	# opening the game's Achievements page (menu_achievements.gd).
	var achievements: Dictionary = menu.achievements_page.card(path, info_system(path))
	if not achievements.is_empty(): result.append(achievements)
	# Nothing looked up yet, or only a summary from before sections and facts:
	# offered in the text panel (decorate_info moves it there).
	# A game Wikipedia had no article for can be asked about again, by hand.
	var missing: bool = info_online.get("missing", false)
	if not GameInfo.current(info_online) or missing:
		var label := "Look it up again" if missing else "Look up more details" if not info_online.is_empty() or not str(local_info().get("description", "")).is_empty() else "Look it up"
		result.append(menu.tile(c.action("game_info.lookup", label, look_up_info,
			"Reads this game's Wikipedia article and its facts from Wikidata, and gets its title screen and a screenshot. Only the game's name is sent. Turn on automatic look-ups in Games › Library.", info_source().busy == path, ""), "search", "", "info_more", 1))
	return result

## Up to `limit` characters, ending at a sentence where one fits, else a word, with "…".
static func short_text(text: String, limit: int) -> String:
	var clean := text.strip_edges().replace("\n", " ")
	if clean.length() <= limit: return clean
	var cut := clean.left(limit)
	var stop := cut.rfind(". ")
	if stop > limit / 2: return cut.left(stop + 1)
	var space := cut.rfind(" ")
	return cut.left(space if space > 0 else limit).strip_edges() + "…"

func info_heading() -> String:
	return info_label

## The line under the name: console · year · developer.
func info_subtitle() -> String:
	var parts := PackedStringArray([str(menu.library.Registry.SYSTEMS.get(info_system(info_path), {}).get("name", "Game"))])
	for line in info_facts():
		if line[0] == "Released":
			var year := RegEx.create_from_string("[0-9]{4}").search(str(line[1]))
			if year != null: parts.append(year.get_string())
		elif line[0] == "Developer": parts.append(str(line[1]))
	return " · ".join(parts)

## The page's readings, in order: [{title, text, source}]. Your gamelist's
## description first, then the article's sections. (Achievements have a card
## and a page of their own.)
## The panel's first part is the game's details: its facts, title screen and
## screenshot (details_view). The readings follow it.
func info_sections() -> Array:
	return [{"title": "Details", "text": "", "source": "", "details": true}] + reading_sections()

func reading_sections() -> Array:
	var result: Array = []
	var mine := str(local_info().get("description", ""))
	if not mine.is_empty(): result.append({"title": "About", "text": mine, "source": "From your gamelist"})
	if info_online.is_empty(): return result
	var credit := "From Wikipedia, “%s” · CC BY-SA" % str(info_online.get("title", ""))
	if info_online.has("facts"): credit += " · Facts from Wikidata"
	var parts: Array = info_online.get("sections", [])
	if parts.is_empty(): parts = [{"title": "About", "text": str(info_online.get("description", ""))}]
	for part in parts:
		var title := str(part.get("title", ""))
		# Beside your own description, Wikipedia's opening is its "Overview".
		if title == "About" and not mine.is_empty(): title = "Overview"
		if not str(part.get("text", "")).is_empty(): result.append({"title": title, "text": str(part.text), "source": credit})
	return result

## L1 / R1 (Q / E): the previous or next part of the text.
func step_info_section(step: int) -> void:
	var count := info_sections().size()
	if count < 2: return
	info_section = posmod(info_section + step, count)
	menu.play_navigation_click(); show_info_section()

## The text panel's tabs and words, kept so a new part swaps in place: the
## page around it, its scroll and the selection stay as they are.
var info_tabs: Array = []
var info_strip: Dictionary = {}
var info_details: Control = null
var info_words: Label = null
var info_credit: Label = null
var info_box: Control = null

func show_info_section() -> void:
	var parts := info_sections()
	if info_words == null or not is_instance_valid(info_words) or parts.is_empty() or info_tabs.size() != parts.size():
		menu.refresh(); return
	info_section = clampi(info_section, 0, parts.size() - 1)
	var details: bool = parts[info_section].get("details", false)
	info_words.text = str(parts[info_section].text); info_words.visible = not details
	if info_credit != null and is_instance_valid(info_credit):
		info_credit.text = str(parts[info_section].source); info_credit.visible = not details and not info_credit.text.is_empty()
	if info_details != null and is_instance_valid(info_details): info_details.visible = details
	menu.choose_tab(info_strip, info_section)
	# Reading further down: start the new part at its top, tabs in view.
	# Otherwise the page stays exactly where it is.
	var top: float = info_box.global_position.y - menu.scroll.global_position.y
	if top < 0.0: menu.scroll.scroll_vertical = int(menu.scroll.scroll_vertical + top)

## Up on a page scrolled past the selected button scrolls back first, rather
## than jumping to the button above.
func info_scrolled_past_selection() -> bool:
	var row = menu.selected_row()
	return row != null and row.get_global_rect().position.y < menu.scroll.get_global_rect().position.y - 1.0

## The details beside the cover, as [label, value]: your gamelist first, then
## Wikidata's facts, then your play.
func info_facts() -> Array:
	var path := info_path
	var named: Dictionary = GameTitle.info(path)
	var local := local_info()
	var facts: Dictionary = info_online.get("facts", {})
	var online := func(key: String) -> String: return ", ".join(PackedStringArray(facts.get(key, []).slice(0, 2)))
	var lines: Array = []
	var add := func(label: String, value: String) -> void:
		if not value.strip_edges().is_empty(): lines.append([label, value])
	add.call("Version", str(named.get("variant", "")))
	var released: String = GameInfo.release_text(facts.get("dates", []))
	if released.is_empty() or not released.contains(" "): released = str(local.get("year", named.get("year", released)))
	add.call("Released", released)
	for pair in [["developer", "Developer"], ["publisher", "Publisher"]]:
		add.call(pair[1], str(local.get(pair[0], named.get(pair[0], online.call(pair[0])))))
	add.call("Series", online.call("series"))
	add.call("Genre", str(local.get("genre", named.get("genre", online.call("genre")))))
	add.call("Players", str(local.get("players", named.get("players", online.call("modes")))))
	add.call("Director", online.call("director"))
	add.call("Designer", online.call("designer"))
	add.call("Music", online.call("composer"))
	var ratings: Array = []
	if facts.has("esrb"): ratings.append("ESRB " + str(facts.esrb[0]))
	if facts.has("pegi"): ratings.append(str(facts.pegi[0]))
	add.call("Rated", " · ".join(PackedStringArray(ratings)))
	var played := play_label(path)
	if not played.is_empty(): add.call("Played", played.trim_suffix(" played"))
	var last: int = host.play_history.last_played(path)
	if last > 0: add.call("Last played", menu.ago(last))
	var diary: Dictionary = host.play_diary.game_record(path)
	if not diary.is_empty():
		# Play from before the diary began has no date: then it's only the diary's first.
		var before: bool = host.play_history.play_time(path) > int(diary.seconds) + 60
		add.call("In diary since" if before else "First played", date_text(int(diary.first)))
		add.call("Sessions", str(diary.sessions))
	if info_versions.size() > 1: add.call("Versions", str(info_versions.size()))
	if lines.size() < 6: add.call("File", path.get_file())
	return lines

## A title screen or screenshot kept by ES-DE beside your library, or "".
func local_picture(path: String, kinds: Array) -> String:
	var box_art = host.box_art
	box_art.set_root(host.default_rom_dir)
	var folder: String = box_art.console_folder(path)
	var base := path.get_file().get_basename().to_lower()
	for root in box_art.media_roots():
		for kind in kinds:
			var found: String = box_art.match_in(str(root).path_join(folder).path_join(kind), base)
			if not found.is_empty(): return found
	for kind in kinds:
		var found: String = box_art.match_in(path.get_base_dir().path_join("media").path_join(kind), base)
		if not found.is_empty(): return found
	return ""

## The title screen and screenshot to show: yours from ES-DE, else downloaded.
func info_picture_files() -> Array:
	if not host.library_box_art: return []
	var files: Array = []
	var folder: String = host.box_art.console_folder(info_path)
	for kind in [[["titlescreens"], "titles"], [["screenshots", "snaps"], "snaps"]]:
		var file := local_picture(info_path, kind[0])
		if file.is_empty():
			var downloaded := GameInfo.picture_path(kind[1], folder, info_path)
			if FileAccess.file_exists(downloaded): file = downloaded
		if not file.is_empty(): files.append(file)
	return files

func picture_texture(file: String) -> Texture2D:
	if not info_pictures.has(file):
		var image := Image.load_from_file(file)
		info_pictures[file] = ImageTexture.create_from_image(image) if image != null and not image.is_empty() else null
		if info_pictures.size() > 24: info_pictures.erase(info_pictures.keys()[0])
	return info_pictures[file]

func info_text_size(size: int) -> int:
	return size + (2 if host.menu_large_text else 0)


const COVER_SIZE := Vector2(150, 150)
const PICTURE_WIDTH := 240.0

## The page around its buttons, in two bands. A banner: the cover in a square
## box (portrait, landscape and square art all fit it whole) beside Play,
## Favourite, Settings and the Achievements card. Below it one full-width panel
## in parts (L1 / R1): Details (facts, title screen, screenshot), then the text.
## The game's name is the menu's own heading, and its console, year and
## developer the line under it, so nothing here repeats them.
func decorate_info(column: VBoxContainer) -> void:
	var path := info_path
	var banner := HBoxContainer.new(); banner.add_theme_constant_override("separation", 18)
	banner.add_child(cover_panel(path, COVER_SIZE))
	var actions := VBoxContainer.new(); actions.add_theme_constant_override("separation", 8)
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL; actions.alignment = BoxContainer.ALIGNMENT_CENTER
	banner.add_child(actions)
	# Only a name too long for the heading even at its smallest is spelt out here.
	if menu.heading_trimmed:
		var whole := Label.new(); whole.text = info_label; whole.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		whole.add_theme_font_size_override("font_size", info_text_size(18))
		menu.MenuSkin.weigh(whole, menu.MenuSkin.SEMIBOLD); menu.MenuSkin.shadow(whole)
		actions.add_child(whole)
	var more: Control = null
	for row in menu.rows:
		var tiles: Control = row.get_parent()
		if tiles.get_parent() == null or not tiles is GridContainer: continue
		if row.item.get("group", "") == "info" and tiles.get_parent() != actions:
			tiles.get_parent().remove_child(tiles); actions.add_child(tiles)
		elif row.item.get("group", "") == "info_more": more = tiles
	for row in menu.rows:
		if row.item.id != "game_info.achievements": continue
		if row.item.has("progress"): row.words.add_child(menu.achievements_page.bar(float(row.item.progress)))
		row.get_parent().remove_child(row); actions.add_child(row)
	# Below it, one full-width panel to read: Details first, then the article.
	var top: Array[Control] = [banner, text_panel(more)]
	for i in range(top.size()):
		column.add_child(top[i]); column.move_child(top[i], i)

## The Details part: facts in two columns, then the title screen and
## screenshot side by side, each in the same 4:3 slot.
func details_view() -> Control:
	var view := VBoxContainer.new(); view.add_theme_constant_override("separation", 14)
	var lines := info_facts()
	if not lines.is_empty():
		var grid := GridContainer.new(); grid.columns = 2
		grid.add_theme_constant_override("h_separation", 24); grid.add_theme_constant_override("v_separation", 7)
		var rows_each: int = ceili(lines.size() / 2.0)
		for i in range(rows_each):
			for half in [0, rows_each]:
				var index: int = i + half
				var cell := fact_row(lines[index] if index < lines.size() else [], false)
				cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				grid.add_child(cell)
		view.add_child(grid)
	var pictures := info_picture_files()
	if not pictures.is_empty():
		var strip := HBoxContainer.new(); strip.add_theme_constant_override("separation", 12)
		for file in pictures:
			var texture := picture_texture(file)
			if texture == null: continue
			var frame := PanelContainer.new(); frame.add_theme_stylebox_override("panel", menu.MenuSkin.box(Color("061440"), Color("3858a0"), 2, 3))
			frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var picture := TextureRect.new(); picture.texture = texture; picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			picture.custom_minimum_size = Vector2(PICTURE_WIDTH, PICTURE_WIDTH * 0.75)
			picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
			frame.add_child(picture); strip.add_child(frame)
		if strip.get_child_count() > 0: view.add_child(strip)
	return view

## One detail: its name, then its value on one line, trimmed.
func fact_row(line: Array, narrow: bool) -> Control:
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 10); row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if line.is_empty(): return row
	var key := Label.new(); key.text = line[0]; key.custom_minimum_size.x = 88 if narrow else 130
	key.add_theme_font_size_override("font_size", info_text_size(16 if narrow else 17)); key.add_theme_color_override("font_color", menu.MenuSkin.MUTED)
	var value := Label.new(); value.text = line[1]; value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# One line each, trimmed: a wrapping label beside another shrinks to nothing.
	value.autowrap_mode = TextServer.AUTOWRAP_OFF; value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; value.clip_text = true
	value.add_theme_font_size_override("font_size", info_text_size(16 if narrow else 18)); value.tooltip_text = line[1]
	row.add_child(key); row.add_child(value)
	return row

## The text: a row of its parts (L1 / R1 or a click), the part showing, and
## where it came from. With nothing to read yet, the look-up button sits here.
func text_panel(more: Control) -> Control:
	var box := PanelContainer.new(); box.add_theme_stylebox_override("panel", menu.MenuSkin.box(Color("0b1a48"), Color("3858a0"), 2, 14))
	var inner := VBoxContainer.new(); inner.add_theme_constant_override("separation", 8); box.add_child(inner)
	var parts := info_sections()
	info_section = clampi(info_section, 0, maxi(parts.size() - 1, 0))
	info_tabs = []; info_strip = {}; info_words = null; info_credit = null; info_details = null; info_box = box
	if parts.size() > 1:
		# Settings' own tab strip: one line, scrolling sideways to keep the chosen part in view.
		info_strip = menu.tab_strip(parts.map(func(part): return str(part.title)), info_section,
			func(index: int): info_section = index; show_info_section(), 16)
		info_tabs = info_strip.tabs
		inner.add_child(info_strip.bar)
	var part: Dictionary = parts[info_section]
	var details: bool = part.get("details", false)
	info_details = details_view(); info_details.visible = details
	inner.add_child(info_details)
	var about := Label.new(); about.text = str(part.text); about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.add_theme_font_size_override("font_size", info_text_size(19) + (1 if host.menu_large_text else 0))
	about.add_theme_color_override("font_color", menu.MenuSkin.TEXT); about.visible = not details
	inner.add_child(about); info_words = about
	var credit := Label.new(); credit.text = str(part.source); credit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	credit.add_theme_font_size_override("font_size", 14); credit.add_theme_color_override("font_color", menu.MenuSkin.MUTED)
	credit.visible = not details and not credit.text.is_empty()
	inner.add_child(credit); info_credit = credit
	# A look-up under way, or what went wrong with the last one.
	# Nothing to read yet: say what a look-up would add, beside its button.
	var status := info_status if not info_status.is_empty() else ("Nothing to read about this game yet. Look it up for its story, release details, title screen and a screenshot. Only its name is sent." if parts.size() == 1 else "")
	if not status.is_empty() and (info_source().busy != info_path or parts.size() == 1):
		var problem := Label.new(); problem.text = status; problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		problem.add_theme_font_size_override("font_size", 15); problem.add_theme_color_override("font_color", menu.MenuSkin.MUTED)
		inner.add_child(problem)
	if more != null:
		more.get_parent().remove_child(more); inner.add_child(more)
	return box

## Name the actual return destination: startup has no preceding page to go back to.
func launch_return_label() -> String:
	match launch_origin.get("mode", "pause"):
		"pause": return "Go to Home" if not host.emulator.loaded and not host.video.loaded else "Back to menu"
		"recent": return "Back to Recently played"
		"favourites": return "Back to Favourites"
		"most_played": return "Back to Most played"
		"added": return "Back to Recently added"
		"browser": return "Back to folders"
		"games", "library": return "Back to library"
	return "Back"

func launch_items() -> Array:
	var path := launch_path
	var result: Array = []
	var saves := launch_saves(path)
	if not saves.is_empty():
		var pick := picked_save(path)
		var slot := int(pick.get("slot", -1))
		var continuing: Dictionary = menu.catalog.action("launch.continue","Continue" if slot < 0 else "Continue from %s" % save_name(slot),func(): launch_game(path,true,slot),"",false,"")
		continuing["emphasis"] = "primary"
		continuing["row_icon"] = "play"
		continuing["min_height"] = 72
		var fresh: Dictionary = menu.catalog.action("launch.fresh","Fresh boot",func(): launch_game(path,false),"From the console's start-up. In-game saves are kept.",false,"")
		result.append_array([continuing, fresh])
	else:
		var play: Dictionary = menu.catalog.action("launch.play","Play",func(): launch_game(path,false),"",false,"")
		play["emphasis"] = "primary"; play["row_icon"] = "play"; play["min_height"] = 84
		result.append(play)
	if launch_versions.size()>1:
		var names := version_names(launch_versions)
		result.append({"id":"launch.version","label":"Version","kind":"choice","choices":names,"default":0,"visual":false,
			"getter":func(): return maxi(0,launch_versions.find(launch_path)),
			"setter":func(value): choose_version(int(value)),
			"help":"Each version keeps its own saves and resume point."})
	result.append(menu.catalog.action("launch.cancel",launch_return_label(),menu.back,"",false,""))
	# The save strip: the resume point and the four slots, A continues from one.
	if not saves.is_empty():
		var picked := int(picked_save(path).get("slot", -1))
		for slot in [-1, 0, 1, 2, 3]:
			var file: String = host.emulator.auto_path_for(path) if slot < 0 else host.emulator.state_path_for(path, slot)
			var exists := not file.is_empty() and FileAccess.file_exists(file)
			var chosen: int = slot
			var tile: Dictionary = menu.tile(menu.catalog.unavailable(menu.catalog.action("launch.save.%d" % (slot + 1), save_name(slot), func(): launch_pick = chosen; launch_game(path, true, chosen),
				("Continue from this save.") if exists else "", not exists, ""), "Nothing saved here."), "", "primary" if slot == picked and exists else "", "saves", 5)
			tile["detail_getter"] = (func(): return menu.saved_when(host.emulator.state_stamp(file)).replace("today at ", "").replace("yesterday at ", "Yest ").replace(" at ", " ")) if exists else (func(): return "Empty")
			# Compact cards: name over time. The big frame above already shows the
			# picked save's picture, so the strip stays short enough to fit.
			tile["stacked"] = true; tile["min_height"] = 64; tile["no_value"] = true
			result.append(tile)
	return result

## The launch page switches to another version of the game.
func choose_version(index: int) -> void:
	launch_path=launch_versions[clampi(index,0,launch_versions.size()-1)]
	menu.selected_id="launch.version"
	menu.refresh()

## True when the game has an automatic resume point to continue from.
func has_resume(path: String) -> bool:
	return FileAccess.file_exists(host.emulator.auto_path_for(path))

# ── Welcome back: the saves to continue from (resume point and four slots) ───

## Which save Continue starts from: -1 the resume point, 0–3 a slot.
var launch_pick := -1

## The game's saves, resume point first: [{slot, path, stamp}] for those that exist.
func launch_saves(path: String) -> Array:
	var saves: Array = []
	var auto: String = host.emulator.auto_path_for(path)
	if FileAccess.file_exists(auto): saves.append({"slot": -1, "path": auto, "stamp": host.emulator.state_stamp(auto)})
	for slot in range(menu.play.STATE_SLOTS):
		var file: String = host.emulator.state_path_for(path, slot)
		if not file.is_empty() and FileAccess.file_exists(file): saves.append({"slot": slot, "path": file, "stamp": host.emulator.state_stamp(file)})
	return saves

func has_saves(path: String) -> bool:
	return not launch_saves(path).is_empty()

func save_name(slot: int) -> String:
	return "Resume" if slot < 0 else "Slot %d" % (slot + 1)

func picked_save(path: String) -> Dictionary:
	for save in launch_saves(path):
		if int(save.slot) == launch_pick: return save
	var saves := launch_saves(path)
	return saves[0] if not saves.is_empty() else {}

## L1 / R1 on Welcome back: the previous or next save.
func pick_save(step: int) -> void:
	var saves := launch_saves(launch_path)
	if saves.size() < 2: return
	var at := 0
	for i in range(saves.size()):
		if int(saves[i].slot) == int(picked_save(launch_path).get("slot", -1)): at = i
	launch_pick = int(saves[posmod(at + step, saves.size())].slot)
	menu.play_menu_sound()
	menu.render()

## How each version is told apart: its region and revision, then any tags,
## or its file name when those say nothing new.
func version_names(paths: Array) -> Array:
	var names: Array = []
	for path in paths:
		var named: Dictionary = GameTitle.info(path)
		var parts: Array = [] if str(named.variant).is_empty() else [str(named.variant)]
		parts.append_array(named.tags)
		names.append(" · ".join(parts))
	var labels: Array = names.duplicate()
	for i in range(names.size()):
		if str(names[i]).is_empty() or names.count(names[i])>1: labels[i]=str(paths[i]).get_file()
	return labels

## Recently played, most played or favourites, with Jump to letter on long lists.
func history_items() -> Array:
	var paths: Array = history_paths()
	var result: Array = search_rows(paths.size())+([menu.catalog.action("games.jump","Jump to letter…",open_alphabet,"Jump to a game with the controller.",paths.is_empty())] if paths.size() > JUMP_MINIMUM else [])
	var shared := shared_titles(paths.map(func(path): return {"label":GameTitle.of(path),"path":path}))
	for path in paths: result.append(game_item(path,GameTitle.of(path),shared))
	return result

## One console's games, a page at a time.
func console_items() -> Array:
	var listed: Array = game_entries()
	var result: Array = search_rows(listed.size())+([menu.catalog.action("games.jump","Jump to letter…",open_alphabet,"Jump to a game with the controller.",listed.is_empty())] if listed.size() > JUMP_MINIMUM else [])
	# Across the whole console, so a clash on the next page still names its region.
	if shared_titles_cache[0]!=menu.rom_index.revision or shared_titles_cache[1]!=library_system or menu.rom_index.scanning:
		shared_titles_cache=[menu.rom_index.revision,library_system,shared_titles(console_games(library_system))]
	for game in listed.slice(game_page*GAMES_PER_PAGE,(game_page+1)*GAMES_PER_PAGE):
		var path: String = game.path
		result.append(game_item(path,game.label,shared_titles_cache[2],game.get("versions",[])))
	if listed.size()>GAMES_PER_PAGE:
		result.append(menu.catalog.action("games.previous","Previous page",func(): change_game_page(-1),"Also available with {L1}. {←→} jumps ten games.",game_page==0))
		result.append(menu.catalog.action("games.next","Next page",func(): change_game_page(1),"Also available with {R1}. {←→} jumps ten games.",(game_page+1)*GAMES_PER_PAGE>=listed.size()))
	return result

## A grid of letters; those with no games are greyed out.
func letter_items() -> Array:
	var result: Array=[]
	var available: Dictionary={}
	for game in alphabet_entries(): available[letter_for(game)]=true
	for letter in ["#","A","B","C","D","E","F","G","H","I","J","K","L","M","N","O","P","Q","R","S","T","U","V","W","X","Y","Z"]:
		var chosen: String=letter
		var item: Dictionary=menu.catalog.action("letter."+chosen,chosen,func(): jump_to_letter(chosen),"Jump to the first matching game.",not available.has(chosen))
		item.layout="letter"; result.append(item)
	return result

func drive_items() -> Array:
	var result: Array = []
	for drive in menu.library.Locations.computer_drives():
		var path: String = drive
		result.append(menu.entry(menu.catalog.action("drive:"+path,"Drive "+path.trim_suffix("/"),func(): open_folder(path),"Browse this drive.",false,"›"),"DRIVES","drive"))
	result.append(menu.entry(menu.catalog.action("drives.path","Type a folder or network path…",enter_folder_path,"Use a network share such as //server/share/roms, or enter a drive path.",false,""),menu.SECTION_PLACES,"network","","",true))
	return result

func volume_items() -> Array:
	var result: Array = []
	for path in menu.library.cards():
		var location: String = path
		result.append(menu.entry(menu.catalog.action("volume:"+location,location.get_file(),func(): open_folder(location),location,false,"›"),"SD CARDS","sd"))
	return result

## A console's games as its list shows them: hidden extras left out, and versions
## of one game in one row that plays the preferred version.
func console_games(system: String) -> Array:
	var games: Array = menu.rom_index.games.get(system,[])
	var group: bool = host.library_group_versions
	var hide: bool = host.library_hide_extras
	if not group and not hide: return games
	# The list itself is in the key too: tests and refreshes replace it outright.
	var ends: String = "" if games.is_empty() else str(games[0].path)+str(games[-1].path)
	var key := "%d|%s|%s|%s|%s|%d|%s" % [menu.rom_index.revision,system,group,hide,host.console_region,games.size(),ends]
	if console_cache[0]==key: return console_cache[1]
	var shown: Array = games.filter(func(game): return not hide or not is_extra(str(game.path)))
	if group: shown = group_versions(shown)
	console_cache=[key,shown]
	return shown

## Betas, prototypes, demos, hacks and bad dumps.
func is_extra(path: String) -> bool:
	for tag in GameTitle.info(path).tags:
		if tag in EXTRAS or tag.get_slice(" ",0) in EXTRAS: return true
	return false

## One entry per title and tags (so Disc 2 and a hack stay their own rows),
## in list order, with its versions when there are several.
func group_versions(games: Array) -> Array:
	var groups: Dictionary = {}
	var order: Array = []
	for game in games:
		var named: Dictionary = GameTitle.info(str(game.path))
		var tags: Array = Array(named.tags).filter(func(tag): return tag!="Alternate" and tag!="Fixed")
		var key: String = str(game.label)+"|"+",".join(tags)
		if not groups.has(key):
			groups[key]=[]; order.append(key)
		groups[key].append(game)
	var result: Array = []
	for key in order:
		var members: Array = groups[key]
		if members.size()==1:
			result.append(members[0]); continue
		var paths: Array = members.map(func(game): return str(game.path))
		var entry: Dictionary = members[paths.find(preferred_version(paths))].duplicate()
		entry["versions"]=paths
		result.append(entry)
	return result

## The version you last played; otherwise your region's, then World; among
## equals the last in the list, usually the latest revision.
func preferred_version(paths: Array) -> String:
	var best := ""
	var best_played := 0
	for path in paths:
		var played: int = host.play_history.last_played(path)
		if played>best_played:
			best=path; best_played=played
	if not best.is_empty(): return best
	var wanted: Array = REGION_PREFERENCE.get(host.console_region,[])
	var best_score := -1
	for path in paths:
		var score := 0
		for region in GameTitle.info(path).get("regions",[]):
			if region in wanted: score=maxi(score,2)
			elif region=="World": score=maxi(score,1)
		if score>=best_score:
			best=path; best_score=score
	return best

## The letters a page of a console's list covers, such as "D-F".
func page_letters() -> String:
	var page := game_entries().slice(game_page*GAMES_PER_PAGE,(game_page+1)*GAMES_PER_PAGE)
	if page.is_empty(): return ""
	var first := letter_for(page[0])
	var last := letter_for(page[-1])
	return first if first==last else first+"-"+last

## A library setting changed: rebuild the lists it shapes.
func list_changed() -> void:
	console_cache=["",[]]; shared_titles_cache=[-1,"",{}]
	menu.refresh()

# ── The play diary: when you played what (This week card) ───────────────────

const Diary = preload("res://scripts/content/play_diary.gd")
const DIARY_VIEWS := ["week", "month", "year"]
const DIARY_BAR_HEIGHT := 64.0
var diary_view := "week"
## 0 is the week, month or year holding today; -1 the one before.
var diary_step := 0

func open_diary() -> void:
	menu.remember(); menu.clear_input(); menu.search_query=""; menu.search_field.text=""
	diary_view = "week"; diary_step = 0
	menu.mode = "diary"; menu.render()

func diary_span(view := "", step := 0, use_page := true) -> Dictionary:
	return Diary.period(diary_view if use_page else view, diary_step if use_page else step, Diary.today())

func diary_summary(view: String, step: int) -> Dictionary:
	var span := diary_span(view, step, false)
	return host.play_diary.summary(int(span.first), int(span.last))

## L1/R1: week, month or year.
func step_diary_view(step: int) -> void:
	diary_view = DIARY_VIEWS[posmod(DIARY_VIEWS.find(diary_view) + step, DIARY_VIEWS.size())]
	diary_step = 0
	menu.play_navigation_click(); menu.render()

## Left and right: an earlier or later week, month or year, never past this one.
func step_diary(step: int) -> void:
	var next := mini(diary_step + step, 0)
	if next == diary_step: return
	diary_step = next
	menu.play_navigation_click(); menu.render()

func diary_items() -> Array:
	var span := diary_span()
	var summary: Dictionary = host.play_diary.summary(int(span.first), int(span.last))
	var result: Array = []
	for hash in Diary.ranked(summary):
		var game: Dictionary = summary.games[hash]
		var path := str(game.path)
		var item := game_item(path, str(game.title) if not str(game.title).is_empty() else GameTitle.of(path))
		var parts: Array[String] = []
		var system := str(game.get("system", ""))
		if menu.library.Registry.SYSTEMS.has(system): parts.append(str(menu.library.Registry.SYSTEMS[system].name))
		var time := History.duration(int(game.seconds))
		parts.append(time if not time.is_empty() else "Under a minute")
		parts.append("%d session%s" % [int(game.sessions), "" if int(game.sessions) == 1 else "s"])
		parts.append("last " + date_text(int(game.start)))
		if not FileAccess.file_exists(path): parts.append("File not found")
		item["detail"] = " · ".join(parts)
		item["help"] = "{A} plays it, {Y} shows its cover and details."
		result.append(item)
	result.append(menu.catalog.action("diary.clear", "Clear diary…", ask_clear_diary,
		"Forget when you played what. Play time totals, Recent and Favourites stay.", host.play_diary.is_empty()))
	return result

func ask_clear_diary() -> void:
	menu.ask("Clear your play diary?", "CRT XR forgets when you played what. Play time totals, Recent and Favourites stay. This can't be undone.", func():
		if not host.play_diary.clear(): menu.show_error("Some of the diary could not be removed. Check user-folder permissions.")
		else: menu.render(); menu.notify("Diary cleared"), "", "Clear", "Cancel")

## The subtitle: which week, month or year, and how it went.
func diary_subtitle() -> String:
	var span := diary_span()
	var summary: Dictionary = host.play_diary.summary(int(span.first), int(span.last))
	var parts: Array[String] = [str(span.label)]
	if int(summary.seconds) > 0:
		var time := History.duration(int(summary.seconds))
		parts.append(time if not time.is_empty() else "Under a minute")
		parts.append("%d game%s" % [summary.games.size(), "" if summary.games.size() == 1 else "s"])
		parts.append("%d day%s played" % [summary.days.size(), "" if summary.days.size() == 1 else "s"])
	if diary_step == 0:
		var streak: int = host.play_diary.streak()
		if streak > 1: parts.append("%d-day streak" % streak)
	return " · ".join(parts)

func diary_empty_text() -> String:
	return "Nothing played this %s. %s" % [diary_view, "Press ← for earlier ones." if not host.play_diary.is_empty() else "Play a game and it appears here."]

## A blocky bar for each day (each month in a year view) above the games.
func decorate_diary(column: VBoxContainer) -> void:
	var span := diary_span()
	var summary: Dictionary = host.play_diary.summary(int(span.first), int(span.last))
	var buckets: Array = []
	match diary_view:
		"week":
			for i in range(7): buckets.append([["Mon","Tue","Wed","Thu","Fri","Sat","Sun"][i], int(summary.days.get(int(span.first) + i, 0)), int(span.first) + i])
		"month":
			for day in range(int(span.first), int(span.last) + 1):
				var date := int(Diary.date_of(day).day)
				buckets.append([str(date) if date == 1 or date % 5 == 0 else "", int(summary.days.get(day, 0)), day])
		"year":
			for month in range(12): buckets.append([Diary.MONTHS[month].left(1), 0, -1])
			for day in summary.days: buckets[int(Diary.date_of(int(day)).month) - 1][1] += int(summary.days[day])
	var most := 1
	for bucket in buckets: most = maxi(most, int(bucket[1]))
	var today := Diary.today()
	var box := PanelContainer.new(); box.add_theme_stylebox_override("panel", menu.MenuSkin.box(Color("0b1a48"), Color("3858a0"), 2, 12))
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var strip := HBoxContainer.new(); strip.add_theme_constant_override("separation", 2 if diary_view == "month" else 8)
	box.add_child(strip)
	for bucket in buckets:
		var slot := VBoxContainer.new(); slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL; slot.add_theme_constant_override("separation", 4)
		var holder := VBoxContainer.new(); holder.alignment = BoxContainer.ALIGNMENT_END; holder.custom_minimum_size.y = DIARY_BAR_HEIGHT
		var bar := ColorRect.new(); bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Whole pixels in steps, like the menu's other graphics; an empty day shows a stub.
		var height := snappedf(DIARY_BAR_HEIGHT * float(bucket[1]) / most, 4.0) if int(bucket[1]) > 0 else 2.0
		bar.custom_minimum_size.y = maxf(height, 4.0 if int(bucket[1]) > 0 else 2.0)
		bar.color = menu.MenuSkin.AMBER if int(bucket[1]) > 0 else Color("3858a0")
		if int(bucket[2]) == today and int(bucket[1]) > 0: bar.color = menu.MenuSkin.VALUE
		holder.add_child(bar); slot.add_child(holder)
		var label := Label.new(); label.text = str(bucket[0]); label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", info_text_size(13 if diary_view == "month" else 15)); label.add_theme_color_override("font_color", menu.MenuSkin.MUTED)
		label.clip_text = true
		slot.add_child(label); strip.add_child(slot)
	column.add_child(box); column.move_child(box, 0)

## "3 Nov 2026" in local time.
static func date_text(unix: int) -> String:
	var date := Diary.date_of(Diary.day_of(unix, Diary.local_offset()))
	return "%d %s %d" % [int(date.day), Diary.MONTHS[int(date.month) - 1].left(3), int(date.year)]
