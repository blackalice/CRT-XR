extends RefCounted
## Video pages: the video folder and its picker, search, continue watching,
## the pause menu while watching, and setting up FFmpeg on Windows.
const VideoSession = preload("res://scripts/video/video_session.gd")
const VideoLibrary = preload("res://scripts/video/video_library.gd")
const FfmpegInstaller = preload("res://scripts/video/ffmpeg_installer.gd")
var host: Node
var menu: Control
const VIDEOS_PER_PAGE := 50
var install_progress := ""
var install_rendered := 0
var video_view_dir := ""
var video_page := 0
var video_launch_path := ""
var video_folder_dir := ""
var video_origin := {}
var folder_origin := {}

## Windows has no system FFmpeg: offer to fetch just the libraries video needs.
## Elsewhere, say what to install.
func video_setup_items(section: String) -> Array:
	var installer: Node = host.ffmpeg_installer
	if OS.get_name() != "Windows" or installer == null:
		return [menu.entry(menu.catalog.unavailable(menu.catalog.action("library.ffmpeg_missing","Video playback needs FFmpeg",func(): pass,
			"CRT XR plays videos with the system's FFmpeg 7.1 or 8. SteamOS includes it; on other systems install it with the package manager.",true),
			"Install FFmpeg 7.1 or 8 to watch videos."),section,"video")]
	if installer.busy:
		return [menu.entry(menu.catalog.unavailable(menu.catalog.action("library.ffmpeg_setup","Setting up video playback…",func(): pass,"Downloading FFmpeg's video libraries.",true),install_progress),section,"video","","",false)]
	return [menu.entry(menu.catalog.action("library.ffmpeg_setup","Set up video playback",func():
		menu.ask("Download the video libraries?","CRT XR fetches FFmpeg's five video libraries (LGPL, "+FfmpegInstaller.size_note()+") from github.com/BtbN/FFmpeg-Builds and keeps them in its own folder. Only these files come down, each one checked; nothing else on this computer changes.",start_ffmpeg_install),
		"Windows has no built-in FFmpeg. One download ("+FfmpegInstaller.size_note()+") lets you watch MP4 and MKV files on the TV.",false,"›"),
		section,"video","primary","Downloads FFmpeg's video libraries, "+FfmpegInstaller.size_note())]

## The FFmpeg download's job (jobs.gd), or null.
var install_job = null

func start_ffmpeg_install() -> void:
	var installer: Node = host.ffmpeg_installer
	var jobs = menu.jobs()
	if jobs != null:
		install_job = jobs.start({"title": "Video playback (FFmpeg)", "source": "Videos", "kind": "wanted", "state": "running", "detail": "Starting", "opens": {"page": "videos"}})
	if not installer.progress.is_connected(show_install_progress): installer.progress.connect(show_install_progress)
	if not installer.finished.is_connected(install_finished): installer.finished.connect(install_finished)
	install_progress = "Starting…"
	menu.mode = "videos"
	installer.install()
	menu.render()

func show_install_progress(done: int, total: int, label: String) -> void:
	install_progress = ("%.1f of %.1f MB · %s" % [done / 1048576.0, total / 1048576.0, label]) if total > 0 else label
	if install_job != null: install_job.progress(done, total, install_progress)
	# A few redraws a second are plenty for a progress line.
	if menu.mode == "videos" and menu.visible and Time.get_ticks_msec() - install_rendered > 250:
		install_rendered = Time.get_ticks_msec()
		menu.remember(); menu.render()

func install_finished(ok: bool, message: String) -> void:
	if install_job != null:
		if ok: install_job.done(message)
		else: install_job.failed(message, start_ffmpeg_install)
		install_job = null
	if menu.mode == "videos" and menu.visible: menu.remember(); menu.render()
	if ok: menu.notify(message + ". Choose a video folder to start.")
	else: menu.show_error(message)

## One video as a list row: its length, where you stopped and its thumbnail.
func video_row(path: String, label: String, section: String, place := "") -> Dictionary:
	var length: float=host.video_library.duration(path)
	var resume: float=host.video_library.position(path)
	var parts: Array[String]=[]
	if length>0.0: parts.append(VideoLibrary.clock(length))
	if resume>0.0: parts.append("Resume at "+VideoLibrary.clock(resume))
	if not place.is_empty(): parts.append(place)
	var row: Dictionary=menu.entry(menu.catalog.action("video:"+path,label,func(): select_video(path),"Play on the TV. A pauses, the D-pad seeks, Y changes the picture shape.",false,"›"),section,"video")
	row["layout"]="game"; row["detail"]=" · ".join(parts)
	row["thumbnail_path"]=path; row["thumbnail"]=host.video_library.thumbnail(path)
	return row

## Where a video sits under the video folder, for search and continue rows.
func video_place(path: String) -> String:
	var folder := path.get_base_dir()
	return "" if folder==host.video_dir else folder.trim_prefix(host.video_dir+"/")

func video_items() -> Array:
	if not VideoSession.available(): return video_setup_items("VIDEO SETUP")
	if host.video_dir.is_empty():
		return menu.plugins.entry_rows("ONLINE")+[menu.entry(menu.catalog.action("library.video_folder","Choose a video folder",open_video_folder_picker,"Choose a folder containing your videos.",false,"›"),"VIDEO SETUP","video","primary")]
	if not host.video_library.thumbnail_ready.is_connected(menu.thumbnail_arrived): host.video_library.thumbnail_ready.connect(menu.thumbnail_arrived)
	var result: Array=[]
	if not menu.search_query.is_empty():
		result.append(menu.entry(menu.catalog.action("videos.clear_search","Clear search",func(): menu.search_query=""; menu.search_field.text=""; menu.clear_input(); menu.render(),"Back to your videos.",false,""),"SEARCH","clear","","",true))
		var found: Array=host.video_library.search(host.video_dir,menu.search_query)
		var section := "RESULTS FOR “%s”" % menu.search_query
		for item in found: result.append(video_row(item.path,item.label,section,video_place(item.path)))
		if found.is_empty(): result.append(menu.entry(menu.catalog.unavailable(menu.catalog.action("videos.none","No videos match",func(): pass,"",true),"Try fewer letters, or clear the search."),section))
		return result
	if video_view_dir==host.video_dir:
		result.append(menu.entry(menu.catalog.action("videos.channel","Saturday Morning TV",watch_channel,
			"Your videos as a channel that's always on: today's running order started at 6 am, so you tune in mid-programme. Up and Down change programme; the next starts by itself.",false,"›"),"ON AIR NOW","video","primary","Tune in to your own channel"))
		result.append_array(menu.plugins.entry_rows("ONLINE"))
		for resume in host.video_library.continue_watching(5):
			var path: String=resume.path
			var seconds: float=resume.position
			var row: Dictionary=video_row(path,host.plugin_host.videos.title_for(path),"CONTINUE WATCHING",video_place(path))
			row["id"]="video.continue:"+path
			row["action"]=func(): play_continue(path,seconds)
			row["help"]="Carry on from "+VideoLibrary.clock(seconds)+". {Y} removes it from Continue watching."
			row["continue_path"]=path
			result.append(row)
		if menu.input_kind!="keyboard": result.append(menu.entry(menu.catalog.action("videos.search","Search videos…",open_video_search,"Find a video anywhere in your video folder. With a keyboard, Ctrl+F searches as you type.",false,""),"FIND","search","","",true))
		result.append(menu.entry(menu.catalog.action("videos.sources","Sources",func(): menu.sources.open("videos"),"Where CRT XR finds your videos: your video folder and plugins such as YouTube.",false,"›"),"FIND","folder","","",true))
	if video_view_dir!=host.video_dir: result.append_array(menu.up_entry("videos.up",video_view_dir,open_videos))
	var entries: Array=host.video_library.list(video_view_dir)
	video_page=clampi(video_page,0,maxi(0,(entries.size()-1)/VIDEOS_PER_PAGE))
	if video_page>0: result.append(menu.entry(menu.catalog.action("videos.previous","Previous page",func(): video_page-=1; menu.clear_input(); menu.render(),"",false,""),menu.SECTION_INSIDE,"up"))
	for item in entries.slice(video_page*VIDEOS_PER_PAGE,(video_page+1)*VIDEOS_PER_PAGE):
		var path: String=item.path
		if item.folder: result.append(menu.entry(menu.catalog.action("videos.folder:"+path,item.label,func(): open_videos(path),"Open this folder."),menu.SECTION_INSIDE,"folder"))
		else: result.append(video_row(path,item.label,menu.SECTION_INSIDE))
	if (video_page+1)*VIDEOS_PER_PAGE<entries.size(): result.append(menu.entry(menu.catalog.action("videos.next","Next page",func(): video_page+=1; menu.clear_input(); menu.render(),"",false,""),menu.SECTION_INSIDE,"page"))
	if entries.is_empty(): result.append(menu.entry(menu.catalog.unavailable(menu.catalog.action("videos.empty","No MP4 or MKV videos here",func(): pass,"Add videos to this folder, or choose another video folder.",true),"Add MP4 or MKV files to this folder."),menu.SECTION_INSIDE))
	if video_view_dir==host.video_dir:
		result.append(menu.entry(menu.catalog.action("library.video_folder","Change video folder",open_video_folder_picker,"Choose another video folder.",false,"›"),"VIDEO FOLDER","folder"))
		result.append(menu.entry(menu.catalog.action("library.video_clear","Remove video folder",func(): set_video_folder(""),"Forget the folder without changing your files.",false,""),"VIDEO FOLDER","clear","danger"))
		if FfmpegInstaller.installed():
			result.append(menu.entry(menu.catalog.action("library.ffmpeg_remove","Remove downloaded video libraries",func(): menu.ask("Remove the video libraries?","Videos stop playing until set up again. The files go when CRT XR next starts.",func(): FfmpegInstaller.remove(); menu.notify("Video libraries will be removed when CRT XR restarts.")),"Your videos are not touched.",false,""),"VIDEO FOLDER","clear","danger"))

		result.append(menu.entry(menu.catalog.action("videos.settings", "Video settings", func(): menu.open_settings_section(8, "Picture"), "Playback, subtitles and VCR appearance."), "PREFERENCES", "gear"))
	return result

## Search with the on-screen keys (controller) or a keyboard.
func open_video_search() -> void:
	search_pool=[]; search_pool_ready=false
	menu.remember(); menu.clear_input(); menu.rename_field.text=menu.search_query; menu.mode="video_search"; menu.render()
	menu.rename_field.caret_column=menu.rename_field.text.length(); menu.keys.focus_entry()

func run_video_search() -> void:
	menu.search_query=menu.rename_field.text.strip_edges(); menu.search_field.text=menu.search_query
	video_page=0; menu.mode="videos"; menu.clear_input(); menu.render()

## How many matches the search screen lists under the keys while you type.
const LIVE_RESULTS := 5
const POOL_LIMIT := 5000
## Every video under the folder, read once per search screen so typing does
## not walk a network share on each key.
var search_pool: Array = []
var search_pool_ready := false

func live_matches(query: String) -> Array:
	if query.is_empty(): return []
	if not search_pool_ready:
		search_pool_ready=true; collect_videos(host.video_dir,0)
	var lowered := query.to_lower()
	return search_pool.filter(func(item): return str(item.label).to_lower().contains(lowered))

func collect_videos(folder: String, depth: int) -> void:
	if depth>4 or search_pool.size()>=POOL_LIMIT: return
	for item in host.video_library.list(folder):
		if search_pool.size()>=POOL_LIMIT: return
		if item.folder: collect_videos(item.path,depth+1)
		else: search_pool.append(item)

## The keys, then the best matches so far: picking one plays it from the results.
func video_search_items() -> Array:
	var query: String = menu.rename_field.text.strip_edges()
	var found: Array = live_matches(query)
	var label := "Search" if query.is_empty() else ("Show %d video%s" % [found.size(),"" if found.size()==1 else "s"])
	menu.keys.live_summary=menu.games.match_summary(found.map(func(item): return str(item.label)),query)
	var result: Array = menu.keys.text_keys()+[menu.catalog.action("video_search.go",label,run_video_search,"Show videos whose names contain this.",not query.is_empty() and found.is_empty()),menu.catalog.action("video_search.cancel","Cancel",menu.back,"Back to your videos.")]
	for item in found.slice(0,LIVE_RESULTS):
		var row: Dictionary=video_row(item.path,item.label,"MATCHES",video_place(item.path))
		var play: Callable=row.action
		var id: String=row.id
		row["id"]="video_search.result:"+str(item.path)
		# Opens from the results list, so Back from the video lands among them.
		row["action"]=func(): run_video_search(); menu.select(id,false); play.call()
		result.append(row)
	if not query.is_empty() and found.is_empty(): result.append(menu.entry(menu.catalog.unavailable(menu.catalog.action("video_search.none","No videos match",func(): pass,"",true),"Try fewer letters."),"MATCHES"))
	return result

## Videos are opt-in: shown only once a folder is chosen and FFmpeg is present.
func videos_shown() -> bool:
	return not host.video_dir.is_empty() and VideoSession.available()

func open_videos(path := "") -> void:
	if menu.mode not in ["videos", "video_search", "video_launch", "video_folder"]: video_origin=menu.snapshot()
	if path.is_empty(): path=host.video_dir
	if path.is_empty() or not VideoSession.available():
		menu.remember(); menu.clear_input(); video_view_dir=path; menu.mode="videos"; menu.render(); return
	menu.search_query=""; menu.search_field.text=""
	if DirAccess.open(path)==null:
		menu.remember(); menu.clear_input(); video_view_dir=path; menu.mode="videos"; menu.render()
		menu.show_error("Video folder unavailable. Reconnect its drive or SD card, or choose another video folder."); return
	menu.remember(); menu.clear_input(); menu.error_label.hide()
	if path!=video_view_dir: video_page=0
	video_view_dir=path; menu.mode="videos"; menu.render()

func select_video(path: String) -> void:
	if not FileAccess.file_exists(path): menu.show_error("Video unavailable. Reconnect its drive or SD card and try again."); return
	if host.video_library.position(path)>0.0:
		menu.remember(); video_launch_path=path; menu.clear_input(); menu.mode="video_launch"; menu.render()
	else: play_video(path,0.0)

## Y on a Continue watching row: forget its place, so it leaves the list.
func remove_continue(path: String) -> void:
	if host.video_library.forget_position(path) != OK:
		menu.show_error("Couldn't update Continue watching. Check CRT XR can write to its settings folder."); return
	menu.notify("Removed from Continue watching · it starts from the beginning next time")
	menu.render()

func watch_channel() -> void:
	host.channel.host = host
	if not host.channel.tune_in(): menu.show_error("Saturday Morning TV needs MP4, M4V or MKV videos in your video folder."); return
	host.video_was_paused_before_menu=false
	host.close_settings()

## A Continue row. A plugin's video whose cached file was cleared cannot start from here.
func play_continue(path: String, seconds: float) -> void:
	if not FileAccess.file_exists(path) and host.plugin_host.videos.titles.has(path):
		menu.show_error("This video is no longer saved on this device. Open it again from its plugin."); return
	play_video(path,seconds)

func play_video(path: String, from_seconds: float) -> void:
	if not host.play_video(path,from_seconds): menu.show_error(host.startup_message); return
	host.video_was_paused_before_menu=false
	host.close_settings()

## The deck's LCD: paused or playing, and the elapsed time.
func deck_state() -> Dictionary:
	return {"state":"pause" if host.video.paused else "play","track":-1,"seconds":int(host.video.clock)}

## The deck's two lines: the video, then its format and length.
func deck_text() -> PackedStringArray:
	var video=host.video
	return PackedStringArray([host.plugin_host.videos.title_for(video.path),
		"%s · %s" % [str(video.info.get("codec","")).to_upper(),VideoLibrary.clock(float(video.info.get("duration",0.0)))]])

func video_pause_items() -> Array:
	var h=host
	var video=h.video
	var length := float(video.info.get("duration",0.0))
	var tracks: PackedStringArray=video.track_names()
	var style_row := {"id":"video.style","label":"Broadcast framing","kind":"choice","choices":VideoSession.STYLES,"default":h.video_style,
		"getter":func(): return video.style,"setter":func(value):
			video.set_style(int(value)); h.remember_video_position(),
		"help":"Original keeps the video's shape; the others simulate a 4:3 broadcast."}
	var timeline := {"id":"video.seek","label":"Position","kind":"seek","layout":"video_seek","deck_header":false,"getter":func(): return video.clock,"setter":func(value): video.seek_to(float(value)),
		"duration":func(): return length,"progress":func(): return VideoLibrary.clock(video.clock)+" / "+VideoLibrary.clock(length),
		"help":"Left/right seeks 10 seconds; click or drag to jump."}
	var tape_row := {"id":"video.tape","label":"Tape look","kind":"choice","choices":VideoSession.TAPES,"default":0,
		"getter":func(): return h.video_tape,"setter":func(value): h.video_tape=int(value); video.set_tape(h.video_tape); h.save_library(),
		"help":"VHS wear and noise bars while seeking. Shared by all videos."}
	# The video's card leads as the game's does, with Start over and Stop as small tiles beside
	# it; the Position row sits right under them, and Media, Quick settings and Actions follow.
	var restart: Dictionary = menu.play.top_tile(menu.catalog.action("video.restart","Start over",func(): video.seek_to(0.0); h.video_was_paused_before_menu=false; h.close_settings(),"Plays the video again from the start."),"refresh")
	var stop: Dictionary = menu.play.top_tile(menu.catalog.action("video.stop","Stop",func(): h.stop_video(); menu.open_pause(),"Saves your place and returns the TV to its test signal."),"stop")
	var card: Dictionary = menu.play.top_card(menu.catalog.action("resume",h.plugin_host.videos.title_for(video.path),h.close_settings,"Return to the video with your settings saved.",false,""),
		"%s / %s" % [VideoLibrary.clock(video.clock),VideoLibrary.clock(length)],"›")
	menu.play.preview_fields(card,"",menu.play.preview_size(video.display_aspect()),menu.play.pause_frame,"video")
	timeline["skin"]="music"
	var items: Array=[card,restart,stop]
	items.append_array(menu.plugins.queue_tiles())
	for item in items: item["columns"]=items.size()
	items.append(timeline)
	var music: Array=menu.music.music_actions()
	items.append_array(menu.play.media_tiles(44,"games","video.choose",func(): open_videos(video.path.get_base_dir() if video.path.get_base_dir().begins_with(h.video_dir) else ""),music,false,7))
	items.append_array(music)
	var controls: Array=menu.quick_controls(true)
	controls[0]["section_extra"]=7
	controls.append_array([style_row,tape_row])
	var subtitles: PackedStringArray=video.subtitle_names()
	if not subtitles.is_empty():
		controls.append({"id":"video.subtitles","label":"Subtitles","kind":"choice","choices":["Off"]+Array(subtitles),"default":0,
			"getter":func(): return video.subtitle_choice+1,"setter":func(value): h.choose_subtitles(int(value)-1),
			"help":"Shown on the TV like broadcast subtitles. S changes them while watching; each video remembers its choice."})
	if tracks.size()>1:
		controls.append({"id":"video.audio","label":"Audio track","kind":"choice","choices":Array(tracks),"default":0,
			"getter":func(): return int(video.info.get("audio_track",0)),"setter":func(value): video.select_audio_track(int(value)),
			"help":"Language or commentary track. X changes it while watching."})
	for control in controls:
		control.merge({"layout":"tile","group":"quick","columns":3,"section":"QUICK SETTINGS","quick":true,"inline":true,"arrow_width":18,"compact":true,"meter":false,"min_width":menu.QUICK_WIDTH,"gap":menu.TILE_GAP},true)
	items.append_array(controls)
	items.append_array(menu.play.action_slots(menu.play.action_tiles()))
	return items

## Folder picker for the video folder: folders only, with the videos inside shown as a count.
func open_video_folder_picker(path := "") -> void:
	if menu.mode != "video_folder":
		folder_origin=menu.snapshot()
		if menu.mode != "videos": video_origin=folder_origin
	if path.is_empty():
		for candidate in [host.video_dir,OS.get_system_dir(OS.SYSTEM_DIR_MOVIES),menu.library.home_folder()]:
			if not str(candidate).is_empty() and DirAccess.open(candidate)!=null: path=candidate; break
	if DirAccess.open(path)==null: menu.show_error("Folder unavailable. Reconnect its drive."); return
	menu.remember(); menu.clear_input(); menu.error_label.hide()
	video_folder_dir=path; menu.mode="video_folder"; menu.render()

func video_folder_items() -> Array:
	var here: Array=host.video_library.list(video_folder_dir)
	var videos := here.filter(func(item): return not item.folder).size()
	var result: Array=[menu.entry(menu.catalog.action("video_folder.use","Use this folder for videos",func(): set_video_folder(video_folder_dir),
		"Videos in this folder and its subfolders appear in Videos.",false,""),menu.SECTION_HERE,"check","primary",
		menu.count_caption(videos,"video")+" here · subfolders included")]
	result.append_array(menu.up_entry("video_folder.up",video_folder_dir,open_video_folder_picker))
	for item in here:
		if not item.folder: continue
		var path: String=item.path
		result.append(menu.entry(menu.catalog.action("video_folder.open:"+path,item.label,func(): open_video_folder_picker(path),path),menu.SECTION_INSIDE,"folder"))
	return result+menu.place_entries("video_folder",open_video_folder_picker,func(): pass,[[OS.get_system_dir(OS.SYSTEM_DIR_MOVIES),"Videos folder","video"]],false)

func set_video_folder(path: String) -> void:
	var previous: String=host.video_dir
	host.video_dir=path
	if host.save_library()!=OK:
		host.video_dir=previous
		menu.show_error("The video folder could not be saved. Check that user storage is writable."); return
	host.video_library.refresh()
	if menu.welcome.choosing=="video" and not path.is_empty():
		menu.welcome.resume(); menu.notify("Video folder ready."); return
	video_view_dir=path; video_page=0; menu.mode="videos"; menu.render()
	menu.notify("Video folder removed. Your videos are unchanged." if path.is_empty() else "Video folder ready.")

## Continue a part-watched video, or start it again.
func launch_items() -> Array:
	var path := video_launch_path
	var seconds: float = host.video_library.position(path)
	return [menu.catalog.action("video_launch.continue","Continue",func(): play_video(path,host.video_library.position(path)),host.plugin_host.videos.title_for(path)+" • from "+VideoLibrary.clock(seconds)),
		menu.catalog.action("video_launch.fresh","Start from the beginning",func(): play_video(path,0.0),"Your saved place is replaced as you watch."),
		menu.catalog.action("video_launch.cancel","Back",menu.back,"Return to your videos.")]
