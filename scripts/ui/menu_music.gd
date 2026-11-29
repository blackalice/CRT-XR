extends RefCounted
## Music pages: the album browser, the radio address and the player controls.
var host: Node
var menu: Control
var music_dir := ""
var music_page := 0
var music_origin: Dictionary = {}
var panel_hidden := true

func open_music_browser(path := "") -> void:
	if OS.get_name()=="Windows" and not path.is_empty(): path=menu.library.Locations.normalize_windows_path(path)
	if menu.mode!="music_browser": music_origin=menu.snapshot()
	menu.remember(); menu.clear_input()
	if path.is_empty():
		path=music_dir if not music_dir.is_empty() else (host.music_folder if not host.music_folder.is_empty() else host.music.last_file.get_base_dir())
		if path.is_empty(): path=OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
		if DirAccess.open(path)==null: path=menu.library.home_folder()
	if DirAccess.open(path)==null: menu.show_error("Folder unavailable. Reconnect its drive."); return
	music_dir=path; music_page=0; menu.mode="music_browser"; menu.render()

## Where the radio address was edited from, to return there afterwards.
var radio_origin: Dictionary = {}

func edit_radio_url() -> void:
	menu.remember(); menu.clear_input(); radio_origin=menu.snapshot(); menu.mode="radio_url"; menu.render()
	menu.rename_field.text=host.music.station_url; menu.keys.focus_entry()

func save_radio_url() -> void:
	var url: String = menu.rename_field.text.strip_edges()
	if not url.is_empty() and host.music.parse_url(url).is_empty():
		menu.show_error("Use a direct http:// or https:// MP3 stream URL."); return
	host.music.station_url=url
	menu.restore(radio_origin if not radio_origin.is_empty() else {"mode":"music_browser","category":menu.category,"subsection":menu.subsection})
	menu.notify("Radio URL ready. Choose Play radio to listen.")

func music_browser_items() -> Array:
	var result: Array=[]
	var entries: Array=[]
	if menu.welcome.choosing != "music":
		# Radio and the visualiser are things you play, so they live here rather than in Settings.
		var music = host.music
		result.append(menu.entry(menu.catalog.unavailable(menu.catalog.action("music.radio", "Play radio", func(): music.play_station(music.station_url); menu.refresh(); menu.notify(music.status), "Plays your radio stream: " + music.station_url, music.station_url.is_empty(), ""), "Add a radio stream URL first."), menu.SECTION_HERE, "network"))
		result.append(menu.entry(menu.catalog.action("music.url", "Radio stream URL", edit_radio_url, "Enter a direct MP3 stream URL. Station webpages, AAC and HLS are not supported.", false, "Edit"), menu.SECTION_HERE, "edit"))
		result.append(menu.entry(menu.catalog.action("music.visualiser", "Return to visualiser" if host.visualizer.active else "Start visualiser", host.visualizer.enter, "Show music visuals on the CRT. B returns to the menu without stopping them.", false, ""), menu.SECTION_HERE, "sliders"))
		result.append(menu.entry(menu.catalog.action("music.settings", "Music settings", func(): menu.open_settings_section(2, "Music"), "Repeat, room reverb, radio position and the visualiser's look. Volumes are in Sound → Volumes."), menu.SECTION_HERE, "gear"))
		result.append(menu.entry(menu.catalog.action("music.sources", "Sources", func(): menu.sources.open("music"), "Where CRT XR finds your music: your music folder and radio stream."), menu.SECTION_HERE, "folder"))
	var album: Array=host.music.album_tracks(music_dir)
	# First-run setup chooses the folder the music browser opens first.
	if menu.welcome.choosing=="music":
		var here := music_dir
		result.append(menu.entry(menu.catalog.action("music.use_folder","Use this folder for music",func(): menu.welcome.music_chosen(here),"Music opens here from now on. Your files stay where they are.",false,""),menu.SECTION_HERE,"check","primary","Albums in this folder and its subfolders"))
	if not album.is_empty():
		result.append(menu.entry(menu.catalog.action("music.album","Play this album",func():
			var folder := music_dir
			if await host.music.play_album_async(folder):
				panel_hidden=false
				if menu.mode == "music_browser" and music_dir == folder: menu.mode="pause"; menu.clear_input(); menu.render()
			else: pass,"Play this folder in disc/track order, falling back to natural filenames.",false,""),menu.SECTION_HERE,"album","primary","%d tracks in disc and track order" % album.size()))
	result.append_array(menu.up_entry("music.up",music_dir,open_music_browser))
	for name in DirAccess.get_directories_at(music_dir):
		if name.begins_with("."): continue
		var path := music_dir.path_join(name)
		entries.append(menu.entry(menu.catalog.action("music.folder."+path,name,func(): open_music_browser(path),path),menu.SECTION_INSIDE,"folder"))
	for tag in album:
		var path: String=tag.path
		var row: Dictionary=menu.entry(menu.catalog.action("music.track."+path,str(tag.title),func():
			var folder := music_dir
			if await host.music.play_file_async(path):
				panel_hidden=false
				if menu.mode == "music_browser" and music_dir == folder: menu.mode="pause"; menu.clear_input(); menu.render()
			else: pass,"Play from this track, then continue through the folder. "+str(tag.album),false,"›"),menu.SECTION_INSIDE,"music")
		if not str(tag.artist).is_empty(): row["layout"]="game"; row["detail"]=str(tag.artist)
		entries.append(row)
	if entries.is_empty():
		entries.append(menu.entry(menu.catalog.unavailable(menu.catalog.action("music.empty","No music in this folder",func(): pass,"",true,""),"Open a folder of MP3 albums, or choose a place under Go to."),menu.SECTION_INSIDE,"music"))
	music_page=clampi(music_page,0,maxi(0,(entries.size()-1)/50))
	if music_page>0: result.append(menu.entry(menu.catalog.action("music.previous","Previous page",func(): music_page-=1; menu.clear_input(); menu.render(),"",false,""),menu.SECTION_INSIDE,"up"))
	result.append_array(entries.slice(music_page*50,(music_page+1)*50))
	if (music_page+1)*50<entries.size(): result.append(menu.entry(menu.catalog.action("music.next","Next page",func(): music_page+=1; menu.clear_input(); menu.render(),"",false,""),menu.SECTION_INSIDE,"page"))
	return result+menu.place_entries("music",open_music_browser,func(): menu.games.enter_folder_path(true),[[OS.get_system_dir(OS.SYSTEM_DIR_MUSIC),"Music folder","music"]])

## The deck's LCD: play state, album track and elapsed time; radio has no time.
func deck_state() -> Dictionary:
	var music=host.music
	var playing: bool=music.player.playing and not music.player.stream_paused
	return {"state":"play" if playing else "pause","track":music.track_index+1 if music.tracks.size()>0 else -1,
		"seconds":int(music.position_seconds()) if music.kind=="local" else -1}

## The deck's two lines: the song and artist, then the album and track.
func deck_text() -> PackedStringArray:
	return host.music.now_playing().split("
")

func show_panel() -> void:
	panel_hidden=false
	menu.refresh()
	# Focus lands on the mini player's first usable key rather than the top of the menu.
	menu.memory[menu.state_key()]["id"]="transport.seek" if host.music.duration()>0 else ("transport.play" if not host.music.kind.is_empty() else "transport.choose")

## The Music tile on Home and Pause: opens the mini player under Media, or puts it away.
## Closing never changes playback.
func toggle_panel() -> void:
	if panel_hidden: show_panel(); return
	panel_hidden=true
	menu.refresh()

func visualizer_action() -> Dictionary:
	return menu.catalog.action("transport.visualiser","Visualiser",host.visualizer.enter,"Show or return to the music visualiser on the CRT.",false,"")

func volume_control() -> Dictionary:
	return menu.catalog.number("transport.volume","Music volume",host.music,"volume",0,1,.05,.45,"percent",
		"Album and radio volume. Menu music keeps its own level.",host.music.apply,false).merged({"layout":"transport","skin":"music","icon":"volume","quick":true,"meter":false})

func music_actions() -> Array:
	var result: Array=[]
	var music=host.music
	var active: bool = not music.kind.is_empty() and (music.player.stream != null or music.http != null)
	# Closed, the mini player has no rows: the Music tile in Media opens it.
	if panel_hidden: return result
	if active:
		for item in [menu.catalog.action("transport.previous","Previous",func(): music.skip(-1); menu.refresh(),"",not music.can_skip(-1),""),
			menu.catalog.action("transport.play",music.playback_caption(),func(): music.toggle_playback(); menu.refresh(),"Pause/resume local music; reconnect live radio.",false,""),
			menu.catalog.action("transport.next","Next",func(): music.skip(1); menu.refresh(),"",not music.can_skip(1),""),
			menu.catalog.action("transport.stop","Stop",func(): music.stop(); menu.refresh(),"Stop music. Play restarts the current track.",false,"")]:
			item.layout="transport"
			item["skin"]="music"
			item.icon=item.id.get_slice(".",1)
			if item.id=="transport.play":
				item.icon="pause" if music.player.playing and not music.player.stream_paused else "play"
				item.lead=true
			result.append(item)
		var hide: Dictionary = menu.catalog.action("transport.hide", "Hide panel", func(): panel_hidden=true; menu.refresh(), "Hide the music panel while playback continues.", false, "")
		hide.merge({"layout":"transport", "skin":"music", "icon":"hide"})
		result.append(hide)
		if music.duration()>0:
			result.push_front({"id":"transport.seek","label":"Track position","kind":"seek","layout":"music_seek","skin":"music","getter":music.position_seconds,"setter":music.seek,"duration":music.duration,"progress":music.progress_text,"help":"Left/right seeks 10 seconds; click or drag to jump."})
	if not music.kind.is_empty() and result.is_empty():
		var resume_music: Dictionary=menu.catalog.action("transport.play","Resume music",func(): music.toggle_playback(); menu.refresh(),music.now_playing(),false,"")
		resume_music["row_icon"]="play"
		result.append(resume_music)
	var browse: Dictionary = menu.catalog.action("transport.choose","Browse Music",open_music_browser,"Choose an album or MP3 from local storage or SD card.")
	# Browse Music is always a key of the mini player: beside the transport while playing,
	# beside Resume music when stopped, and leading it when nothing has played yet.
	browse.merge({"layout":"transport","skin":"music","icon":"music","caption":"Browse Music"})
	if result.is_empty(): browse["deck_header"]=false
	elif result.size()==1 and result[0].id=="transport.play":
		result[0].merge({"layout":"transport","skin":"music","icon":"play","caption":"Resume music","lead":true,"deck_header":false})
	result.append(browse)
	var visual: Dictionary=visualizer_action()
	visual.merge({"layout":"transport","skin":"music","icon":"visualiser"})
	result.append(visual)
	result.append(volume_control())
	return result
