extends Control

const GameTitle = preload("res://scripts/content/game_title.gd")
const Simulated = preload("res://scripts/tracking/simulated_tracking.gd")
const WindowsTracking = preload("res://scripts/tracking/xr_windows_tracking.gd")
const LinuxTracking = preload("res://scripts/tracking/xr_linux_tracking.gd")
const OpenTrackTracking = preload("res://scripts/tracking/opentrack_tracking.gd")
const PosePrediction = preload("res://scripts/tracking/pose_prediction.gd")
const SbsExit = preload("res://scripts/ui/sbs_exit.gd")
const CRTWorld = preload("res://scripts/rendering/crt_world.gd")
const Pattern = preload("res://scripts/content/test_pattern.gd")
const LoadingScreen = preload("res://scripts/content/loading_screen.gd")
const Emulation = preload("res://scripts/emulation/emulation_session.gd")
const VideoSession = preload("res://scripts/video/video_session.gd")
const VideoLibrary = preload("res://scripts/video/video_library.gd")
const VideoBar = preload("res://scripts/ui/video_bar.gd")
const FfmpegInstaller = preload("res://scripts/video/ffmpeg_installer.gd")
const PluginHost = preload("res://scripts/plugins/plugin_host.gd")
const Jobs = preload("res://scripts/activity/jobs.gd")
const Storage = preload("res://scripts/activity/storage.gd")
const Menu = preload("res://scripts/ui/menu_controller.gd")
var vmu_display := preload("res://scripts/rendering/vmu_display.gd").new()
var menu: PanelContainer
const Showcase = preload("res://scripts/presets/showcase.gd")
const SettingsDefaults = preload("res://scripts/ui/settings_defaults.gd")
const SettingsStore = preload("res://scripts/ui/settings_store.gd")
const CoreRegistry = preload("res://scripts/emulation/core_registry.gd")
const StartupStatus = preload("res://scripts/ui/startup_status.gd")
const PICTURE_SECTIONS := ["crt", "picture"]
## Picture profile used for every video, kept apart from games and the test signal.
const VIDEO_PROFILE := "video"
const VIDEO_CHECKPOINT_SECONDS := 30.0
## Names for setup slots until you name them yourself.
const PROFILE_NAMES := ["Scene 1", "Scene 2", "Scene 3"]
## What a saved setup holds: TV placement, the room and the base picture.
const SETUP_SECTIONS := ["view", "room", "crt", "picture"]
var settings_store := SettingsStore.new()
var screen_picture_profiles: Dictionary = {}
var display_settings := preload("res://scripts/ui/display_preferences.gd").new()
var scene_msaa := 0
var remember_game_picture := Showcase.PER_GAME_PICTURE
var selected_profile := 0
var profile_undo: ConfigFile
var settings_dirty := false
var capture_requested := "--capture" in OS.get_cmdline_user_args()
var diagnose_requested := "--diagnose-view" in OS.get_cmdline_user_args()
var startup_message := ""
var recovery_elapsed := 0.0
var diagnostics_elapsed := 0.0
signal screenshot_saved(path: String)
var taking_screenshot := false
var last_screenshot_path := ""
var notices: Array[Label] = []
var visualizer_bars: Array = []
var video_bars: Array = []
var notice_time := 0.0
var picture_preset_id := ""
var picture_preset_signature := ""
## picture_signature() of the built-in default picture, set at start-up.
var default_picture_signature := ""
## The room preset in use and the room it set, as for picture presets.
var room_preset_id := ""
var room_preset_signature := ""
var rooms = preload("res://scripts/ui/room_presets.gd").new()
## Saturday Morning TV: the video folder as an always-on channel.
var channel = preload("res://scripts/video/tv_channel.gd").new()
## Opt-in update check and the once-per-version What's new note.
var updates = preload("res://scripts/content/update_check.gd").new()
## Box art from the player's own scrapes, for game rows and Continue.
var box_art: Node
var menu_large_text := false
var game_list_columns := 2
## Console collection (pal, ntsc, japan): console names and icons follow it.
var console_region := "pal"
## Console lists show one row per game, playing the version for console_region.
var library_group_versions := true
## Console lists leave out betas, prototypes, demos, hacks and bad dumps.
var library_hide_extras := false
## Box art beside games in lists, on Continue and on the launch page.
var library_box_art := true
## Download missing box art by itself when the library has new games.
var library_box_art_auto := false
## Look up a game's description on Wikipedia when its page opens without one.
var library_info_online := false
var menu_high_contrast := false
var menu_reduced_motion := false
## The menu screensaver: on/off, and seconds without input before it starts.
var menu_screensaver := true
var menu_screensaver_delay := 120.0
## Settings show every row (true) or only the everyday ones (false, Basic). New
## users start Basic; people set up before it existed keep seeing everything.
var settings_advanced := false
## Sleep timer (this session only): minutes chosen, seconds left, 0 when off.
const SLEEP_CHOICES := [0, 15, 30, 45, 60, 90]
var sleep_minutes := 0
var sleep_left := 0.0
## The tube is switched off (sleep timer or idle menu); any input wakes it.
var tv_asleep := false
## Screensaver style: 0 the drifting logo, 1 switch the TV off.
var menu_screensaver_style := 0
const SCREENSAVER_DELAYS := [30.0, 60.0, 120.0, 300.0, 600.0, 900.0]
var menu_sounds := false
var menu_boot_sound := true
var boot_audio: AudioStreamPlayer
var menu_music_enabled := true
var menu_music_volume := 0.10
var menu_ambience: AudioStreamPlayer

func apply_menu_music() -> void:
	menu_music_volume = clampf(menu_music_volume, 0.0, 1.0) if is_finite(menu_music_volume) else 0.10
	if not is_instance_valid(menu_ambience): return
	menu_ambience.enabled = menu_music_enabled
	menu_ambience.level = menu_music_volume
	menu_ambience.apply()

func play_boot_sound() -> void:
	if not menu_boot_sound: return
	if is_instance_valid(music) and music.player.playing and not music.player.stream_paused: return
	if not is_instance_valid(boot_audio):
		boot_audio = AudioStreamPlayer.new()
		boot_audio.name = "BootSound"
		boot_audio.stream = preload("res://assets/audio/boot.wav")
		add_child(boot_audio)
	boot_audio.play()

func stop_boot_sound() -> void:
	if is_instance_valid(boot_audio): boot_audio.stop()

func apply_console_region(region: String) -> void:
	console_region = region if region in CoreRegistry.REGIONS else "pal"
	CoreRegistry.apply_region(console_region)

func apply_boot_sound() -> void:
	if not menu_boot_sound: stop_boot_sound()

## The menu floats in front of the TV with lifted selections and a dimmed room.
var menu_depth := true
## With menu depth on, the menu bends gently towards you at its sides.
var menu_curve := false
## The menu on the TV itself (menu_on_tv.gd), or floating in front of it.
var menu_on_tv := true
## First-run setup (scripts/ui/menu_welcome.gd) has been finished or skipped.
var welcome_done := true
## The folder the music browser opens first, chosen in first-run setup.
var music_folder := ""
## Accessibility: use the separate reading picture instead of the current CRT settings.
## On by default: menus on the TV use a plain, readable picture, the same for
## every game. Off, they take the current game's colour, signal and tube.
var menu_clean_feed := true
var tv_menu: Node
var menu_was_open := false
## A light controller tick as the menu selection moves, and on confirm.
var menu_haptics := false
## How strong those ticks are, 10% to 100% of the motors' range.
var haptic_strength := 0.8
var menu_depth_view: Node
## The settings as the menu opened, so closing it only says "Saved" after a change.
var settings_on_open := ""
var emulator: Node
var achievements: Node
var video: Node
## Optional plugins (video sources today), found at start-up; see docs/PLUGINS.md.
var plugin_host: Node
## Everything on its way (jobs.gd: Activity, the clock chip, While you played)
## and every cache (storage.gd: the Storage page), for built-in features and plugins alike.
var jobs: Node
var storage: Node
var visualizer: Node
var music: Node
var power_on: Node
## Channel changes, degauss and power-off (scripts/rendering/tv_effects.gd).
var tv_effects: Node
## Changes of scene in the dark (scripts/rendering/scene_transition.gd).
var transition := preload("res://scripts/rendering/scene_transition.gd").new()
var exiting := false
var signal_view: SubViewport
## The loading card as the tube shows it: its 256x240 graphics three times over
## with hard pixels, and its words sharp on top (loading_text.gd), 720 lines
## like the menu.
var card_view: SubViewport
var card_words: Node2D
var pattern_words: Node2D
var was_paused_before_menu := false # the game's, restored when the menu closes
## The video's own: a game and a video never share one pause-restore value.
var video_was_paused_before_menu := false
var provider: TrackingProvider = Simulated.new()
## "glasses" (XR Gaming on Linux, VITURE SDK on Windows) or "opentrack" (UDP 4242).
var tracking_source := "glasses"
var needs_center := false
var tracking_was_valid := false
var previous_tracking_status := ""
var center := Quaternion.IDENTITY
var displayed := Quaternion.IDENTITY
var stereo := false
## Flat screen mode (scripts/rendering/flat_screen.gd): the picture fills the
## window without the room, for playing without glasses. flat_screen_saved is
## the saved choice; --flat turns the mode on for one launch without saving it.
## Glasses sessions and this screen keep separate choices (flat_key), so Flat
## view chosen on the Deck's screen never shows up in the glasses; the other
## kind's choice is carried through saves in flat_screen_other.
var flat_screen := false
var flat_screen_saved := false
var flat_screen_other := false
var flat_screen_launch := "--flat" in OS.get_cmdline_user_args()
var flat: Node
## Flat view's screen: the whole display (0), with the picture fitted to it and
## the tube's edge at the display's edge, or the TV's own shape (1), as before.
var flat_shape := 0
const FLAT_SHAPES := ["Whole display", "TV's shape"]
## Flat view has been offered once (first-run setup's question, or the startup
## suggestion when no glasses are found); it is not offered again.
var flat_view_offered := false
## Seconds since startup without glasses tracking, before suggesting Flat view.
var no_glasses_time := 0.0
const FLAT_VIEW_OFFER_SECONDS := 5.0
## Scripted test runs never get the suggestion unless a test asks for it.
var flat_offer_in_tests := false
var distance: float = Showcase.VIEW.distance
var height_offset: float = Showcase.VIEW.height_offset
var right_stick_distance: bool = Showcase.VIEW.right_stick_distance
var distance_speed: float = Showcase.VIEW.distance_speed
var distance_save_delay := -1.0
## Room settings that are on or off, besides shadows.
const ROOM_SWITCHES := ["show_clock_radio", "clock_24_hour", "show_vcr", "show_game_boxes", "show_game_cover", "follow_clock", "crt_whine", "show_table_lamp", "show_dust", "lightning", "arcade_room", "panel_moves"]
const ROOM_FIELDS := [
	["spill_strength", "Screen glow (0 = off)", 0.0, 1.0, 0.05],
	["screen_bloom", "Screen bloom in the dark (0 = off)", 0.0, 1.0, 0.05],
	["rim_light", "Rim light behind the TV (0 = off)", 0.0, 1.0, 0.05],
	["dust_scale", "Dust size", 0.0, 1.0, 0.05],
	["ambient", "Ambient fill", 0.0, 1.5, 0.02],
	["key_energy", "Warm lamp brightness", 0.0, 8.0, 0.1],
	["fill_energy", "Front fill brightness", 0.0, 4.0, 0.1],
	["warmth", "Light warmth", 0.0, 1.0, 0.05],
	["shadow_strength", "Shadow darkness", 0.0, 1.0, 0.05],
	["cabinet_ao_strength", "Casing recess shading", 0.0, 1.0, 0.05],
	["cabinet_grain_strength", "Plastic grain", 0.0, 1.0, 0.05],
	["lamp_height", "Lamp height", 0.5, 4.0, 0.1],
	["lamp_side", "Lamp side", -3.0, 3.0, 0.1],
	["floor_brightness", "Floor brightness", 0.0, 2.0, 0.05],
	["fade_begin", "Room fade begins (m)", 2.0, 10.0, 0.25],
	["fade_end", "Room fades to black (m)", 3.0, 16.0, 0.25]]
var tv_scale: float = Showcase.VIEW.tv_scale
var ipd: float = Showcase.VIEW.ipd
var convergence: float = Showcase.VIEW.convergence
var smoothing: float = Showcase.VIEW.smoothing
var motion_predict: float = Showcase.VIEW.motion_predict
var vertical_fov := 50.0
var desktop_fov := 50.0
var xr_fov := 24.0
var edge_fade: float = Showcase.VIEW.edge_fade
var scanlines: float = Showcase.CRT.scanlines
var phosphor_mask: float = Showcase.CRT.phosphor_mask
var phosphor_glow: float = Showcase.CRT.phosphor_glow
var glass_reflections: float = Showcase.CRT.glass_reflections
var screen_curvature: float = Showcase.CRT.screen_curvature
var fade_material := ShaderMaterial.new()
var world: Node3D
var pattern: Node2D
## Disc games show a loading card on the TV while they unpack and boot, until
## their picture starts: never a black screen. loading_path is the game it is for.
var loading_screen: Node2D
var loading_path := ""
var loading_started := 0
## A game still black after this long is shown anyway, whatever it draws.
const LOADING_TIMEOUT_MSEC := 30000
## Consoles whose boot takes seconds of black or a hitching start ("loading":
## {"card": true}): the loading card covers them, and with "hold_ms" it stays up
## that long after the game has booted, so shader compiles and cache warm-up
## happen behind it.
func loading_spec(path: String) -> Dictionary:
	return CoreRegistry.SYSTEMS.get(CoreRegistry.identify(path), {}).get("loading", {})
var loading_hold := 0
## Set once Continue has restored the resume point: the game is mid-play, so its
## next picture takes the card down, dark or not, with no boot hold.
var loading_resumed := false
## True while load_game swaps games behind the card, which must stay up.
var loading_game := false
## One programme is replacing another (a game, a video): the old one's stop
## keeps the current TV, so the TV changes once, to the new programme's,
## instead of flicking to the default TV in between.
var programme_changing := false
## The screen a game being launched plays on, chosen when it's picked (""
## otherwise). The old game's stop goes straight to it, and until the launch is
## over only the new game itself may choose another.
var launch_screen := ""
## True while the starting game chooses its own screen (display_preferences).
var choosing_game_screen := false

## The screen a game will play on, from its console and its own choice.
func screen_for_game(path: String) -> String:
	var system := CoreRegistry.identify(path)
	if system.is_empty(): return ""
	return display_settings.preferred_screen("game", system, CoreRegistry.content_hash(path))
var eyes: Array[Camera3D] = []
var views: Array[SubViewport] = []
var panels: Array[SubViewportContainer] = []
var diagnostics: Array[Label] = []
var metrics_visible := false:
	set(value):
		metrics_visible=value
		for label in diagnostics: label.visible=value
## The game's own frame rate in each eye's top-right corner while a game plays.
var game_fps_labels: Array[Label] = []
var game_fps_visible := false:
	set(value):
		game_fps_visible=value
		if not value:
			for label in game_fps_labels: label.visible=false
var settings_panel: PanelContainer
var row: HBoxContainer
var screenshot_pending := false
var menu_view: SubViewport
var menu_overlays: Array[TextureRect] = []
var play_history := preload("res://scripts/content/play_history.gd").new()
var last_game_path := ""
## Unpaused play of the running game not yet added to its total.
var play_clock_game := ""
var play_clock := 0.0
## Dated sessions for the Diary, keyed by the game's content hash like its saves.
var play_diary := preload("res://scripts/content/play_diary.gd").new()
## The running game's content hash and console, taken once it's playing;
## "demo" for demo games, which the diary leaves out.
var play_clock_hash := ""
var play_clock_system := ""
## Seconds of unpaused play since the current game loaded: Pause's "Current session".
## Unlike play_clock it is never flushed to the history, only reset by a new game.
var session_seconds := 0.0
const PLAY_CLOCK_SAVE_SECONDS := 60.0
## Videos are opt-in: nothing appears in the library until a folder is chosen.
var video_dir := ""
var video_style := 0
var video_lines := 240
var video_hardware := true
## 0 shows interlaced video field by field (TV motion), 1 blends the fields.
var video_interlace := 0
## Turn on a video's first subtitle option unless it has its own remembered choice.
var video_subtitles := false
## Green VCR mode text (PLAY, PAUSE, FF, REW) drawn on the video picture.
var video_osd := true
## VHS tape look for videos: 0 off, 1 VHS, 2 worn VHS.
var video_tape := 0
## The VCR's mechanism sounds while videos play.
var video_vcr_sounds := true
var vcr_sounds: Node
## Retained solely to migrate the former shared video picture preference.
var video_own_picture := true
var ffmpeg_installer: Node
var video_library := VideoLibrary.new()
var video_checkpoint := 0.0
## Held D-pad or arrow direction while watching: repeats seeks to scrub.
var video_scrub := 0
var video_scrub_held := 0.0
var video_scrub_wait := 0.0
const SCRUB_DELAY := 0.45
const SCRUB_REPEAT := 0.15
var default_rom_dir := "":
	set(value):
		default_rom_dir = value
		CoreRegistry.library_root = value
var display_report_elapsed := 0.0
var view_diagnosed := false
var sbs_prompt: Control
var sbs_startup := false
var sbs_starting := false
## start_application builds the whole scene; three startup paths reach it.
var application_started := false
var startup_loading := false
var menu_boot_pending := false
var windows_sbs_size := Vector2i.ZERO
var windows_fixed_start := false

func _ready() -> void:
	display_settings.host=self
	# A previously downloaded FFmpeg (Windows) is found before anything asks
	# whether video playback is available.
	FfmpegInstaller.finish_removal()
	FfmpegInstaller.use_installed()
	var migration := preload("res://scripts/content/user_data_migration.gd").migrate()
	if migration.error!=OK: startup_message="Previous settings could not be fully copied. Original data is safe; check storage permissions."
	Input.use_accumulated_input = false
	var startup_args := OS.get_cmdline_user_args()
	for arg in startup_args:
		if arg in ["--sbs","--full-sbs","--sbs-session","--sbs-session-manual","--sbs-prompt"]:
			Input.mouse_mode=Input.MOUSE_MODE_HIDDEN
	if OS.get_name()=="Windows" and ("--windows-xr" in startup_args or (not OS.has_feature("editor") and not "--script" in OS.get_cmdline_args())):
		sbs_prompt=preload("res://scripts/ui/windows_setup.gd").new()
		sbs_prompt.z_index=4096
		sbs_prompt.xr_ready.connect(func(size: Vector2i):
			windows_sbs_size=size
			sbs_startup=true
			start_sbs_session())
		sbs_prompt.desktop_ready.connect(func():
			windows_fixed_start=true
			start_application()
			sbs_prompt.queue_free()
			sbs_prompt=null
			set_process(true))
		add_child(sbs_prompt)
		set_process(false)
		return
	sbs_startup = "--sbs-session" in startup_args or "--sbs-session-manual" in startup_args
	if "--sbs-prompt" in startup_args or sbs_startup:
		sbs_prompt = load("res://scripts/ui/sbs_prompt.gd").new()
		sbs_prompt.manual_confirmation = "--sbs-prompt-manual" in startup_args or "--sbs-session-manual" in startup_args
		sbs_prompt.in_place = sbs_startup
		sbs_prompt.z_index = 4096
		if sbs_startup: sbs_prompt.proceed_requested.connect(start_sbs_session)
		add_child(sbs_prompt)
		if "--startup-black" in startup_args: sbs_prompt.darken()
		set_process(false)
		return
	# Engine boot remains black. Draw branding only once we can control eye layout.
	if not OS.has_feature("editor") and DisplayServer.get_name()!="headless" and not "--script" in OS.get_cmdline_args():
		startup_loading=true;set_process(false)
		var brand=preload("res://scripts/ui/startup_brand.gd").new()
		brand.stereo="--sbs" in startup_args or "--full-sbs" in startup_args
		brand.z_index=4096;add_child(brand)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		start_application()
		brand.queue_free();startup_loading=false;set_process(true)
	else: start_application()

func sbs_target_size() -> Vector2i:
	if windows_sbs_size!=Vector2i.ZERO: return windows_sbs_size
	# The probe profile is explicit; never infer optical SBS from aspect ratio alone.
	if not OS.get_environment("CRT_XR_DISPLAY_PROBE").is_empty():
		var parts := OS.get_environment("CRT_XR_SBS_SIZE").split("x")
		if parts.size()==2:
			var size := Vector2i(int(parts[0]),int(parts[1]))
			if size.x>=640 and size.x<=16384 and size.x%2==0 and size.y>=480 and size.y<=8192: return size
	return Vector2i(3840,1080)

func start_sbs_session() -> void:
	if sbs_starting: return
	sbs_starting = true
	sbs_prompt.darken()
	# Submit black before synchronous asset/core loading, keeping this window.
	await get_tree().process_frame
	if DisplayServer.get_name()!="headless": await RenderingServer.frame_post_draw
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	DisplayServer.window_set_size(sbs_target_size())
	start_application()
	var resume_game: bool = emulator.loaded and not emulator.paused
	if resume_game: emulator.set_paused(true)
	set_process(true)
	# Keep the curtain until both eye viewports have actually been drawn.
	for i in range(3): await get_tree().process_frame
	if DisplayServer.get_name()!="headless": await RenderingServer.frame_post_draw
	sbs_prompt.queue_free()
	sbs_prompt = null
	if not settings_panel.visible: power_on.begin()
	if resume_game: emulator.set_paused(false)
	get_window().grab_focus()
	sbs_starting = false
	print("SBS startup: same-window handover complete")

func start_application() -> void:
	if application_started: return
	application_started = true
	fade_material.shader = load("res://shaders/eye_fade.gdshader")
	if not windows_fixed_start and OS.get_name() in ["Linux", "Windows"] and not "--simulate" in OS.get_cmdline_user_args():
		use_tracking(true)
	signal_view = SubViewport.new()
	signal_view.size = Vector2i(256, 240)
	signal_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	signal_view.disable_3d = true
	add_child(signal_view)
	pattern = Pattern.new()
	signal_view.add_child(pattern)
	loading_screen = LoadingScreen.new()
	loading_screen.visible = false
	loading_screen.set_process(false)
	signal_view.add_child(loading_screen)
	card_view = SubViewport.new()
	card_view.size = Vector2i(768, 720)
	card_view.disable_3d = true
	card_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(card_view)
	var card_pixels := TextureRect.new()
	card_pixels.texture = signal_view.get_texture()
	card_pixels.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	card_pixels.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card_pixels.stretch_mode = TextureRect.STRETCH_SCALE
	card_pixels.size = Vector2(card_view.size)
	card_view.add_child(card_pixels)
	card_words = preload("res://scripts/content/loading_text.gd").new()
	card_words.card = loading_screen
	card_words.visible = false
	card_view.add_child(card_words)
	pattern_words = preload("res://scripts/content/test_pattern_text.gd").new()
	card_view.add_child(pattern_words)
	row = HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 0)
	add_child(row)
	for i in range(2):
		var panel := SubViewportContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.stretch = true
		row.add_child(panel)
		panels.append(panel)
		var view := SubViewport.new()
		# One shadow-casting lamp: give it a full quadrant instead of reserving
		# tiny slots for dozens of lights. Same total atlas size, finer edges.
		view.positional_shadow_atlas_size = 2048
		view.positional_shadow_atlas_quad_0 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1
		view.positional_shadow_atlas_quad_1 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_DISABLED
		view.positional_shadow_atlas_quad_2 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_DISABLED
		view.positional_shadow_atlas_quad_3 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_DISABLED
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		panel.add_child(view)
		views.append(view)
		if i == 0:
			world = CRTWorld.new()
			view.add_child(world)
			world.build(card_view.get_texture())
			world.picture.set_source(card_view.get_texture(), false, Vector2(Pattern.SIZE))
		else:
			view.world_3d = views[0].world_3d
		var camera := Camera3D.new()
		view.add_child(camera)
		camera.current = true
		eyes.append(camera)
		var hud := Label.new()
		hud.visible=metrics_visible
		hud.position = Vector2(22, 18)
		hud.add_theme_font_size_override("font_size", 16)
		hud.add_theme_color_override("font_shadow_color", Color.BLACK)
		hud.add_theme_constant_override("shadow_offset_x", 1)
		hud.add_theme_constant_override("shadow_offset_y", 1)
		panel.add_child(hud)
		diagnostics.append(hud)
		var game_rate := Label.new()
		game_rate.visible=false
		game_rate.add_theme_font_size_override("font_size", 16)
		game_rate.add_theme_color_override("font_shadow_color", Color.BLACK)
		game_rate.add_theme_constant_override("shadow_offset_x", 1)
		game_rate.add_theme_constant_override("shadow_offset_y", 1)
		game_rate.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		panel.add_child(game_rate)
		game_fps_labels.append(game_rate)
		# Each eye fades at its own edges, including at the SBS join.
		panel.material = fade_material
		var notice := Label.new()
		notice.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		notice.offset_top = -75
		notice.offset_bottom = -12
		notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		notice.add_theme_color_override("font_shadow_color", Color.BLACK)
		notice.add_theme_constant_override("shadow_offset_x", 2)
		notice.add_theme_constant_override("shadow_offset_y", 2)
		notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		notice.hide()
		panel.add_child(notice)
		notices.append(notice)
		var bar := VideoBar.new()
		panel.add_child(bar)
		video_bars.append(bar)
		var visual_bar := VideoBar.new()
		visual_bar.use_visualizer()
		panel.add_child(visual_bar)
		visualizer_bars.append(visual_bar)
	world.television.add_child(vmu_display)
	flat = preload("res://scripts/rendering/flat_screen.gd").new()
	flat.name = "FlatScreen"
	add_child(flat)
	flat.setup(self, panels)
	emulator = Emulation.new()
	add_child(emulator)
	# RetroAchievements (Casual): sign-in, unlocks on the CRT, unsent unlocks kept.
	achievements = preload("res://scripts/achievements/retro_achievements.gd").new()
	achievements.name = "RetroAchievements"
	add_child(achievements)
	achievements.setup(self)
	var LiveTrace = preload("res://scripts/diagnostics/live_trace.gd")
	if LiveTrace.requested():
		var trace = LiveTrace.new()
		add_child(trace)
		trace.start(self)
	var FrameRecorder = preload("res://scripts/diagnostics/frame_recorder.gd")
	if FrameRecorder.requested():
		var recorder = FrameRecorder.new()
		add_child(recorder)
		recorder.start(self)
	music=preload("res://scripts/audio/music_player.gd").new()
	menu_ambience = preload("res://scripts/audio/menu_ambience.gd").new()
	menu_ambience.name = "MenuAmbience"
	add_child(menu_ambience)
	add_child(music)
	music.game_player=emulator.player
	power_on=preload("res://scripts/rendering/tv_power_on.gd").new()
	add_child(power_on)
	power_on.setup(world.screen_material,world.screen_light,emulator.tv_audio)
	tv_effects=preload("res://scripts/rendering/tv_effects.gd").new()
	add_child(tv_effects)
	tv_effects.setup(world.screen_material,world.screen_light,emulator.tv_audio)
	tv_effects.power_on=power_on
	transition.name = "SceneTransition"
	transition.host = self
	add_child(transition)
	Input.joy_connection_changed.connect(func(device, connected):
		if not connected:
			emulator.gamepad.disconnect_device(device)
			clear_menu_gamepad()
			show_notice("Controller disconnected. Reconnect it to continue; Escape opens settings with a keyboard.")
		print("Controller ", device, " connected: ", Input.get_joy_name(device) if connected else "disconnected"))
	for device in Input.get_connected_joypads():
		print("Controller ", device, ": ", Input.get_joy_name(device))
	emulator.content_changed.connect(func(texture):
		if loading_path.is_empty() and (not is_instance_valid(visualizer) or not visualizer.active): world.picture.set_source(texture, true, Vector2.ZERO, emulator.rotation))
	emulator.frame_presented.connect(func(image: Image):
		if is_instance_valid(visualizer) and visualizer.active: return
		# The loading card stays up through a disc's black boot frames.
		if not loading_path.is_empty():
			if emulator.rom_path != loading_path: return
			if not picture_started(image): return
			end_loading()
		if tv_menu == null or tv_menu.lights_room(): world.screen_light.set_image(image)
		world.picture.frame_presented(image))
	emulator.game_changed.connect(func(active):
		vmu_display.clear()
		# A switched-off plugin's console was kept only for the game that just closed.
		if CoreRegistry.has_switched_off() and not (active and CoreRegistry.is_switched_off(emulator.system_id)): emulator_plugins_changed()
		if active: stop_boot_sound()
		# A game stopped from the menu takes its loading card with it.
		if not active and not loading_game: end_loading()
		profile_boot_action("cover", func(): show_game_cover(emulator.rom_path if active else ""))
		profile_boot_action("preferences", func(): change_game_preferences(active))
		profile_boot_action("programme", func(): show_programme(active, emulator.fps, emulator.shown_aspect()))
		# The outgoing game keeps its play; the clock starts again for the new one.
		save_play_clock()
		play_diary.end()
		play_clock_game = emulator.rom_path if active else ""
		play_clock_hash = ""
		play_clock = 0.0
		session_seconds = 0.0
		if active:
			last_game_path = emulator.rom_path
			# Demo games never join Recent, so the shelf leaves no trace in your library.
			if not preload("res://scripts/content/demo_shelf.gd").is_demo(last_game_path): profile_boot_action("history", func():
				if jobs != null: jobs.played(last_game_path)
				if not play_history.played(last_game_path): show_notice("Could not save recently played games"))
			profile_boot_action("library", func():
				if save_library() != OK: show_notice("Could not save the recent game location")))
	emulator.aspect_changed.connect(update_programme_aspect)
	video = VideoSession.new()
	add_child(video)
	ffmpeg_installer = FfmpegInstaller.new()
	add_child(ffmpeg_installer)
	jobs = Jobs.new(); jobs.name = "Jobs"; jobs.host = self
	add_child(jobs)
	storage = Storage.new(); storage.name = "Storage"
	add_child(storage)
	storage.declare("boxart", {"title": "Box art", "path": "user://boxart", "note": "Covers from libretro-thumbnails", "cleared": func(): box_art.refresh()})
	storage.declare("content", {"title": "Unpacked discs and ZIPs", "path": "user://cache/content", "note": "Made again when needed", "busy_check": jobs.busy})
	plugin_host = PluginHost.new([], jobs, storage)
	plugin_host.host = self
	add_child(plugin_host)
	updates.jobs = jobs
	video.audio_source = emulator.player
	vcr_sounds = preload("res://scripts/video/vcr_sounds.gd").new()
	vcr_sounds.enabled = video_vcr_sounds
	vcr_sounds.video = video
	add_child(vcr_sounds)
	# The mechanism follows the game volume, like the video's own sound.
	video.mechanism.connect(func(event):
		vcr_sounds.volume_db = emulator.player.volume_db
		vcr_sounds.mechanism(event))
	video.content_changed.connect(func(texture): world.picture.set_source(texture, true))
	video.frame_presented.connect(func(image: Image):
		if tv_menu == null or tv_menu.lights_room(): world.screen_light.set_image(image))
	video.frame_presented.connect(world.picture.frame_presented)
	video.aspect_changed.connect(update_programme_aspect)
	video.active_changed.connect(func(active):
		if active: stop_boot_sound()
		change_game_preferences(active, VIDEO_PROFILE)
		show_programme(active, video.field_rate(), video.display_aspect()))
	video.finished.connect(func():
		# Watched to the end: the next play starts from the beginning.
		video_library.remember(video.path, float(video.info.duration), float(video.info.duration), video.style)
		if channel.active: channel.programme_ended.call_deferred(); return
		if plugin_host != null and plugin_host.videos.video_finished(): return
		flash_video_bar("Finished · A plays it again · B opens the menu"))
	emulator.status_changed.connect(func(_message): refresh_startup_status())
	emulator.speed_mode_changed.connect(func(mode: String):
		if mode == "rewind": show_notice("◀◀  Rewinding · let go of L2 to play on")
		elif mode == "fast": show_notice("▶▶  Fast-forward · ×3")
		else: notice_time = minf(notice_time, 0.4))
	display_settings.read(settings_store.read("user://settings.cfg"))
	var defaults := capture_settings()
	var showcase_defaults := Showcase.config()
	SettingsStore.copy_sections(showcase_defaults,defaults,showcase_defaults.get_sections())
	restore_settings(settings_store.read("user://settings.cfg", defaults))
	# The picture a new profile starts with, so menus can call it Standard rather
	# than Custom (menu_pictures.gd compares the same sections the same way).
	var default_picture := ConfigFile.new()
	SettingsStore.copy_sections(defaults,default_picture,PICTURE_SECTIONS)
	default_picture_signature = default_picture.encode_to_text()
	# New users see first-run setup. Settings saved before it existed, with no
	# [welcome] entry, belong to someone already set up.
	var stored: ConfigFile = settings_store.read("user://settings.cfg")
	welcome_done = bool(stored.get_value("welcome", "done", not stored.get_sections().is_empty()))
	# Basic settings arrived after people had learnt the full set: keep it for them.
	if welcome_done and stored.has_section("accessibility") and not stored.has_section_key("accessibility", "settings_advanced"): settings_advanced = true
	if "--script" in OS.get_cmdline_args() and not stored.has_section_key("accessibility", "settings_advanced"): settings_advanced = true
	start_flat_on_deck_screen()
	var recent := settings_store.read("user://recent.cfg")
	if recent.has_section("library"):
		last_game_path = str(recent.get_value("library", "last_game", ""))
		default_rom_dir = str(recent.get_value("library", "default_rom_dir", ""))
	video_dir = str(recent.get_value("video", "folder", ""))
	music_folder = str(recent.get_value("music", "folder", ""))
	video_style = clampi(int(recent.get_value("video", "style", 0)), 0, VideoSession.STYLES.size() - 1)
	# "line_count" replaces "lines": the old key held the earlier 480 default,
	# which hid the scanlines, so it is not carried over.
	video_lines = 480 if int(recent.get_value("video", "line_count", 240)) == 480 else 240
	video_hardware = bool(recent.get_value("video", "hardware", true))
	video_interlace = clampi(int(recent.get_value("video", "interlace", 0)), 0, VideoSession.INTERLACE_MODES.size() - 1)
	video_subtitles = bool(recent.get_value("video", "subtitles", false))
	video_osd = bool(recent.get_value("video", "osd", true))
	video_tape = clampi(int(recent.get_value("video", "tape", 0)), 0, 2)
	video_vcr_sounds = bool(recent.get_value("video", "vcr_sounds", true))
	if vcr_sounds != null: vcr_sounds.enabled = video_vcr_sounds
	video_own_picture = bool(recent.get_value("video", "own_picture", true))
	play_history.read(last_game_path)
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(request_exit)
	menu_view = SubViewport.new()
	menu_view.name = "SharedMenu"
	menu_view.size = Vector2i(960, 720)
	menu_view.transparent_bg = true
	menu_view.disable_3d = true
	menu_view.gui_embed_subwindows = true
	add_child(menu_view)
	rooms.host = self
	box_art = preload("res://scripts/content/box_art.gd").new()
	box_art.name = "BoxArt"
	add_child(box_art)
	box_art.cover_ready.connect(func(rom_path, texture):
		if emulator.loaded and emulator.rom_path == rom_path: world.set_game_cover(texture, emulator.system_id))
	box_art.marquee_ready.connect(func(rom_path, texture):
		if emulator.loaded and emulator.rom_path == rom_path: world.set_game_marquee(texture))
	visualizer=preload("res://scripts/audio/visualizer_session.gd").new()
	visualizer.host=self
	add_child(visualizer)
	build_settings()
	music.restore_resume_async()
	for panel in panels:
		var overlay := TextureRect.new()
		overlay.texture = menu_view.get_texture()
		overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		overlay.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		panel.add_child(overlay)
		menu_overlays.append(overlay)
	menu_depth_view = preload("res://scripts/ui/menu_depth.gd").new()
	menu_depth_view.name = "MenuDepth"
	add_child(menu_depth_view)
	menu_depth_view.setup(self, menu_overlays, panels)
	tv_menu = preload("res://scripts/ui/menu_on_tv.gd").new()
	tv_menu.name = "MenuOnTV"
	tv_menu.host = self
	add_child(tv_menu)
	set_stereo(sbs_startup or "--sbs" in OS.get_cmdline_user_args() or "--full-sbs" in OS.get_cmdline_user_args())
	if "--full-sbs" in OS.get_cmdline_user_args() or sbs_startup:
		set_stereo(true)
		DisplayServer.window_set_size(sbs_target_size())
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	print("CRT XR ready / Godot ", Engine.get_version_info().string, " / ", OS.get_name())
	var arguments := OS.get_cmdline_user_args()
	for index in range(arguments.size() - 1):
		if arguments[index] == "--rom":
			load_game(arguments[index + 1])
		elif arguments[index] == "--video":
			# Developer flag until videos are in the library menu.
			if not play_video(arguments[index + 1]): show_notice(video.status)
	# The Steam launcher asks for the last game: its Continue chooser when it has
	# an automatic resume point. Without one (a game that crashed before saving)
	# nothing starts on its own; Home's Continue still offers it.
	if "--last-game" in arguments and not "--rom" in arguments and not last_game_path.is_empty() and FileAccess.file_exists(last_game_path) and FileAccess.file_exists(emulator.auto_path_for(last_game_path)):
		if not settings_panel.visible: toggle_settings()
		menu.games.select_file(last_game_path)
	startup_message = settings_store.warning if startup_message.is_empty() else startup_message
	if not emulator.loaded and not video.loaded and not settings_panel.visible and not "--capture" in arguments:
		toggle_settings()
	# First-run setup follows the boot animation on a plain start, ahead of the
	# last-game chooser the Steam launcher asks for. Test scripts and launches
	# straight into a game skip it; --welcome-preview forces it.
	var welcome_forced := "--welcome-preview" in arguments
	if (not welcome_done or welcome_forced) and settings_panel.visible and not emulator.loaded and not video.loaded and not "--capture" in arguments and (welcome_forced or not "--script" in OS.get_cmdline_args()):
		menu.welcome.open()
	refresh_startup_status()
	start_update_notes("--script" in OS.get_cmdline_args() or "--capture" in arguments)
	if "--capture" in arguments:
		power_on.started=true; power_on.set_progress(1.0)
	elif not settings_panel.visible and not is_instance_valid(sbs_prompt): power_on.begin()
	# Wait for display setup/loading curtains to hand over before starting the clock.
	menu_boot_pending = settings_panel.visible and not "--capture" in arguments and (not "--script" in OS.get_cmdline_args() or "--boot-preview" in arguments)
	if menu_boot_pending:
		menu.begin_boot()
		if is_instance_valid(menu.boot): menu.boot.set_process(false)

## A complete persisted configuration, as opposed to applying a preset's fields.
func restore_settings(config: ConfigFile) -> void:
	display_settings.leave_context()
	apply_settings(config)
	display_settings.applied.clear()
	display_settings.base=display_settings.live_picture()
	if display_settings.data.views.is_empty(): display_settings.save_view()
	display_settings.restore_view()
	display_settings.restore_last_screen()

func apply_settings(config: ConfigFile) -> void:
	display_settings.read(config)
	scene_msaa=clampi(int(config.get_value("display_profiles","msaa",0)),0,2)
	apply_scene_msaa()
	flat_screen_saved = bool(config.get_value("display",flat_key(glasses_session()),false))
	flat_screen_other = bool(config.get_value("display",flat_key(not glasses_session()),false))
	flat_view_offered = bool(config.get_value("display","flat_view_offered",flat_view_offered))
	flat_shape = clampi(int(config.get_value("display","flat_shape",0)), 0, FLAT_SHAPES.size() - 1)
	set_flat_screen(flat_screen_saved or flat_screen_launch, false)
	var profiles = config.get_value("screen_profiles", "pictures", screen_picture_profiles)
	if profiles is Dictionary: screen_picture_profiles = profiles.duplicate(true)
	for key in vmu_display.DEFAULTS: vmu_display.set(key,config.get_value("vmu",key,vmu_display.DEFAULTS[key]))
	vmu_display.horizontal = clampf(vmu_display.horizontal,-1.5,1.5)
	vmu_display.vertical = clampf(vmu_display.vertical,-1.5,-0.1)
	vmu_display.forward = clampf(vmu_display.forward,0.2,1.5)
	vmu_display.width = clampf(vmu_display.width,0.2,0.8)
	vmu_display.apply_layout()
	SettingsStore.migrate_view_fov(config)
	SettingsStore.migrate_screen_glow(config)
	picture_preset_id=str(config.get_value("menu","picture_preset_id",""))
	picture_preset_signature=str(config.get_value("menu","picture_preset_signature",""))
	room_preset_id=str(config.get_value("menu","room_preset_id",""))
	room_preset_signature=str(config.get_value("menu","room_preset_signature",""))
	for key in ["menu_large_text","menu_high_contrast","menu_reduced_motion","menu_sounds","menu_haptics","menu_curve"]: set(key,bool(config.get_value("accessibility",key,false)))
	# The plain menu picture became the default on 13 November 2026. Settings saved
	# before then always stored the old default (off), so they take the new one once.
	menu_clean_feed = bool(config.get_value("accessibility","menu_clean_feed",true)) if config.has_section_key("accessibility","menu_plain_picture_default") else true
	menu_boot_sound = bool(config.get_value("accessibility","menu_boot_sound",true))
	apply_boot_sound()
	menu_music_enabled = bool(config.get_value("accessibility","menu_music_enabled",true))
	var menu_level = config.get_value("accessibility","menu_music_volume",0.10)
	menu_music_volume = float(menu_level) if typeof(menu_level) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(menu_level)) else 0.10
	apply_menu_music()
	game_list_columns = clampi(int(config.get_value("accessibility", "game_list_columns", 2)), 1, 3)
	# Two columns, with covers, became the default; a list left on one column moves once.
	if not bool(config.get_value("accessibility", "game_columns_v2", false)) and game_list_columns == 1: game_list_columns = 2
	apply_console_region(str(config.get_value("accessibility", "console_region", "pal")))
	library_group_versions = bool(config.get_value("accessibility", "library_group_versions", true))
	library_hide_extras = bool(config.get_value("accessibility", "library_hide_extras", false))
	library_box_art = bool(config.get_value("accessibility", "library_box_art", true))
	library_box_art_auto = bool(config.get_value("accessibility", "library_box_art_auto", false))
	library_info_online = bool(config.get_value("accessibility", "library_info_online", false))
	menu_depth = bool(config.get_value("accessibility","menu_depth",true))
	menu_on_tv = bool(config.get_value("accessibility","menu_on_tv",true))
	haptic_strength = clampf(float(config.get_value("accessibility","haptic_strength",0.8)),0.1,1.0)
	menu_screensaver = bool(config.get_value("accessibility","menu_screensaver",true))
	menu_screensaver_style = clampi(int(config.get_value("accessibility","menu_screensaver_style",0)),0,1)
	emulator.gamepad.menu_hold_select = bool(config.get_value("accessibility","menu_hold_select",false))
	# Test scripts see every row unless they turn Basic on, as they skip first-run setup.
	settings_advanced = bool(config.get_value("accessibility","settings_advanced","--script" in OS.get_cmdline_args()))
	var delay = config.get_value("accessibility","menu_screensaver_delay",120.0)
	menu_screensaver_delay = float(delay) if typeof(delay) in [TYPE_INT, TYPE_FLOAT] and float(delay) in SCREENSAVER_DELAYS else 120.0
	for key in music.DEFAULTS: music.set(key,config.get_value("music",key,music.DEFAULTS[key]))
	music.apply()
	metrics_visible=bool(config.get_value("preferences","metrics_visible",false))
	game_fps_visible=bool(config.get_value("preferences","game_fps_visible",false))
	power_on.enabled=bool(config.get_value("atmosphere","power_on",true))
	power_on.sound_level=float(config.get_value("atmosphere","power_sound",0.60))
	power_on.reduced_motion=menu_reduced_motion
	power_on.apply()
	tv_effects.channel_change=bool(config.get_value("atmosphere","channel_change",true))
	tv_effects.power_off_effect=bool(config.get_value("atmosphere","power_off",true))
	tv_effects.reduced_motion=menu_reduced_motion
	world.set_reduced_motion(menu_reduced_motion)
	for key in emulator.tv_audio.DEFAULTS:
		emulator.tv_audio.set(key,config.get_value("audio",key,emulator.tv_audio.DEFAULTS[key]))
	emulator.tv_audio.apply()
	right_stick_distance = bool(config.get_value("view", "right_stick_distance", Showcase.VIEW.right_stick_distance))
	distance_speed = clampf(config.get_value("view", "distance_speed", Showcase.VIEW.distance_speed), 0.2, 2.0)
	for setting in ROOM_FIELDS:
		world.set(setting[0], clampf(config.get_value("room", setting[0], world.get(setting[0])), setting[2], setting[3]))
	world.set_wide_finish(clampi(int(config.get_value("room", "wide_finish", 0)), 0, 1))
	world.set_candy_finish(clampi(int(config.get_value("room", "candy_finish", 0)), 0, world.CandyCabinet.FINISHES.size() - 1))
	var legacy_cabinet := "wide" if bool(config.get_value("room", "widescreen", false)) else "standard"
	world.set_cabinet(str(config.get_value("room", "cabinet", legacy_cabinet)))
	world.shadows = bool(config.get_value("room", "shadows", true))
	world.floor_style = clampi(int(config.get_value("room", "floor_style", Showcase.ROOM.floor_style)), 0, world.FLOOR_STYLES.size() - 1)
	world.arcade_lights = clampi(int(config.get_value("room", "arcade_lights", Showcase.ROOM.arcade_lights)), 0, world.ARCADE_LIGHTS.size() - 1)
	for key in ROOM_SWITCHES:
		world.set(key, bool(config.get_value("room", key, Showcase.ROOM[key])))
	world.ambience = clampi(int(config.get_value("room", "ambience", Showcase.ROOM.ambience)), 0, world.room_sound.CHOICES.size() - 1)
	world.ambience_level = clampf(float(config.get_value("room", "ambience_level", Showcase.ROOM.ambience_level)), 0.0, 1.0)
	var preview_depth = config.get_value("emulation", "run_ahead", 1)
	emulator.run_ahead = clampi(int(preview_depth), 0, 2)
	emulator.rewind_enabled = bool(config.get_value("emulation", "rewind", false))
	emulator.set_separate_preview(bool(config.get_value("emulation", "separate_preview", true)))
	distance = clampf(config.get_value("view", "distance", Showcase.VIEW.distance), 1.2, 5.0)
	height_offset = clampf(config.get_value("view", "height_offset", Showcase.VIEW.height_offset), -1.5, 1.5)
	tv_scale = clampf(config.get_value("view", "scale", Showcase.VIEW.tv_scale), 0.5, 1.6)
	ipd = clampf(config.get_value("view", "ipd", Showcase.VIEW.ipd), 0.0, 0.080)
	convergence = clampf(config.get_value("view", "convergence", Showcase.VIEW.convergence), 1.0, 10.0)
	edge_fade = clampf(config.get_value("view", "edge_fade", Showcase.VIEW.edge_fade), 0.0, 0.2)
	desktop_fov = clampf(config.get_value("view", "desktop_fov", desktop_fov),18.0,70.0)
	xr_fov = clampf(config.get_value("view", "xr_fov", xr_fov),18.0,70.0)
	# "glasses" uses the platform's own source (XR Gaming on Linux, the VITURE
	# SDK on Windows); "opentrack" listens for OpenTrack UDP from another tool.
	var source := str(config.get_value("tracking", "source", "glasses"))
	if source != tracking_source:
		tracking_source = source if source in ["glasses", "opentrack"] else "glasses"
		if provider.real: use_tracking(true)
	vertical_fov = xr_fov if provider.real else desktop_fov
	smoothing = clampf(config.get_value("view", "smoothing", Showcase.VIEW.smoothing), 0.0, 0.15)
	motion_predict = clampf(config.get_value("view", "motion_predict", Showcase.VIEW.motion_predict), 0.0, 0.08)
	for axis in ["yaw", "pitch", "roll"]:
		provider.set("invert_" + axis, bool(config.get_value("tracking", "invert_" + axis, false)))
	scanlines = clampf(config.get_value("crt", "scanlines", Showcase.CRT.scanlines), 0.0, 0.7)
	phosphor_mask = clampf(config.get_value("crt", "mask", Showcase.CRT.phosphor_mask), 0.0, 0.5)
	phosphor_glow = clampf(config.get_value("crt", "glow", Showcase.CRT.phosphor_glow), 0.0, 0.4)
	glass_reflections = clampf(config.get_value("crt", "glass", Showcase.CRT.glass_reflections), 0.0, 0.4)
	screen_curvature = clampf(config.get_value("crt", "curvature", Showcase.CRT.screen_curvature), 0.0, 1.0)
	for field in world.picture.all_fields():
		world.picture.values[field[0]] = clampf(config.get_value("picture", field[0], field[5]), field[2], field[3])
	world.picture.mode = clampi(config.get_value("picture", "connection", Showcase.CONNECTION), 0, 3)
	world.picture.keep_aspect = bool(config.get_value("picture", "keep_aspect", true))
	world.picture.fit_mode = clampi(int(config.get_value("picture", "fit_mode", 0)),0,1)
	world.picture.aspect_override = clampi(int(config.get_value("picture", "aspect_override", 0)),0,2)
	remember_game_picture = bool(config.get_value("preferences", "per_game_picture", Showcase.PER_GAME_PICTURE))
	world.picture.refresh()
	world.apply_room_settings()
	fade_material.set_shader_parameter("fade_width", edge_fade)
	world.screen_material.set_shader_parameter("scanlines", scanlines)
	world.screen_material.set_shader_parameter("mask_strength", phosphor_mask)
	world.screen_material.set_shader_parameter("glow_strength", phosphor_glow)
	world.glass_material.set_shader_parameter("reflection_strength", glass_reflections)
	world.set_curvature(screen_curvature)

## Whether the native module can say the system asked the app to quit (Linux:
## SIGTERM, as Steam's Exit Game sends); checked once.
var quit_signal_supported := ClassDB.class_exists("RetroCore") and ClassDB.class_has_method("RetroCore", "quit_requested")

func _process(delta: float) -> void:
	if quit_signal_supported and not exiting and bool(ClassDB.class_call_static("RetroCore", "quit_requested")):
		quit_when_asked()
		return
	notice_time = maxf(0.0, notice_time - delta)
	if sleep_left > 0.0 and not tv_asleep:
		var before := sleep_left
		sleep_left = maxf(0.0, sleep_left - delta)
		if before > 60.0 and sleep_left <= 60.0: show_notice("Sleep timer: the TV switches off in a minute")
		if sleep_left <= 0.0:
			sleep_minutes = 0
			sleep_tv(true)
	if emulator.gamepad.poll_hold_select():
		if settings_panel.visible and menu.mode == "welcome": menu.welcome.menu_shortcut()
		else: toggle_settings()
	# Waking from sleep hands back one long frame: it isn't play.
	track_play_time(minf(delta, 0.25))
	if video.loaded and not video.paused:
		video_checkpoint += delta
		if video_checkpoint >= VIDEO_CHECKPOINT_SECONDS: remember_video_position()
	if video.loaded and video_scrub != 0 and not settings_panel.visible:
		# Holding scrubs: after a short delay, repeat 10 s steps, then 30 s ones.
		video_scrub_held += delta
		video_scrub_wait -= delta
		if video_scrub_held >= SCRUB_DELAY and video_scrub_wait <= 0.0:
			video_scrub_wait = SCRUB_REPEAT
			video.seek_by(video_scrub * (30.0 if video_scrub_held > 2.0 else 10.0))
			flash_video_bar()
	var bar_allowed: bool = video.loaded and not settings_panel.visible
	world.vcr_counter = int(video.clock) if video.loaded else -1
	world.vcr_transport = video.transport()
	for bar in video_bars:
		bar.track(video.title(), video.clock, float(video.info.get("duration", 0.0)), video.paused, delta, bar_allowed)
	# The open menu shows notices in its own status line (menu.notify); the room's
	# copy would print over the menu's footer on the TV.
	var menu_says: bool = settings_panel.visible and not menu.preview
	for notice in notices: notice.visible = notice_time > 0.0 and not menu_says
	var menu_open := settings_panel.visible
	# A core that never shows a frame must not keep the card up for ever.
	if not loading_path.is_empty() and emulator.loaded and Time.get_ticks_msec() - loading_started > LOADING_TIMEOUT_MSEC: end_loading()
	# Warm up the physical tube first. The live space shader keeps moving while
	# the logo timeline and its audio remain held at their first frame.
	tv_menu.update(delta)
	var boot_ready := not startup_loading and not is_instance_valid(sbs_prompt)
	if menu_boot_pending and boot_ready and not power_on.started: power_on.begin()
	if menu_boot_pending and boot_ready and power_on.progress >= 1.0:
		menu_boot_pending = false
		if menu_open: play_boot_sound()
		if is_instance_valid(menu.boot): menu.boot.set_process(true)
	elif menu_boot_pending and is_instance_valid(menu.boot):
		menu.boot.set_process(false)
	var own_music: bool = music.player.playing and not music.player.stream_paused and music.volume > 0.0001
	if music.player.playing and not music.player.stream_paused: stop_boot_sound()
	menu_ambience.update(delta, menu_open and not exiting, own_music, boot_audio, menu_boot_pending or startup_loading or is_instance_valid(sbs_prompt) or capture_requested)
	recovery_elapsed += delta
	if recovery_elapsed >= 1.0:
		recovery_elapsed = 0.0
		refresh_startup_status()
	offer_flat_view(delta)
	# The menu on the TV is a live picture, so the tube keeps updating under it.
	world.picture.paused = false if visualizer.active else (menu_open and not tv_menu.active) or (emulator.paused if emulator.loaded else pattern.paused) and not tv_menu.active
	if right_stick_distance and not menu_open:
		adjust_distance(emulator.gamepad.view_distance_axis(visualizer.active or video.loaded) * distance_speed * delta)
	if distance_save_delay >= 0.0:
		distance_save_delay -= delta
		if distance_save_delay < 0.0: save_settings()
	for overlay in menu_overlays: overlay.visible = menu_open and not tv_menu.active
	for hud in diagnostics: hud.modulate.a = 0.0 if menu_open else 1.0
	var menu_mode := SubViewport.UPDATE_ALWAYS if menu_open else SubViewport.UPDATE_DISABLED
	# A page re-rendered while the menu is up lays its rows out over a few
	# frames; keep showing the last finished picture until it has settled, so
	# changing a setting does not flicker. (Not on opening: that would show a
	# stale menu.)
	if menu.hold_frames > 0:
		menu.hold_frames -= 1
		if menu_open and menu_was_open: menu_mode = SubViewport.UPDATE_DISABLED
	menu_was_open = menu_open
	if menu_view.render_target_update_mode != menu_mode: menu_view.render_target_update_mode = menu_mode
	provider.enabled = not menu_open and not emulator.loaded
	display_report_elapsed += delta
	if display_report_elapsed >= 1.0:
		display_report_elapsed = 0.0
		var report_path := OS.get_environment("CRT_XR_DISPLAY_STATUS")
		if not report_path.is_empty():
			var report := FileAccess.open(report_path, FileAccess.WRITE)
			if report:
				report.store_string(JSON.stringify(display_runtime_report()))
				report.close()
	var previously_valid := tracking_was_valid
	provider.update(delta)
	if previously_valid and not provider.valid and provider.real:
		show_notice("Tracking lost — holding the view steady. Open Game for Retry glasses tracking or Fixed view.")
	if provider.valid and (needs_center or not tracking_was_valid):
		# A sample gap (including a blocked restore) does not move the room's
		# anchor. Rebase only for initial centering or a possible driver reset.
		if provider.real and (needs_center or not provider.recovery_keeps_reference()):
			center = provider.orientation * displayed.inverse()
		provider.acknowledge_recovery()
		needs_center = false
	tracking_was_valid = provider.valid
	if provider.status != previous_tracking_status:
		print("Tracking: ", provider.status, " at=", Time.get_datetime_string_from_system(true), " utc elapsed_us=", Time.get_ticks_usec())
		previous_tracking_status = provider.status
	var target: Quaternion = center.inverse() * provider.orientation if provider.valid else displayed
	# Extrapolate the recent head rotation toward the frame that will reach
	# the eyes. Body-frame velocity is unchanged by the center rotation, so
	# it applies directly; the raw pose still drives recentering above.
	if motion_predict > 0.001 and provider.valid:
		target = PosePrediction.extrapolate(target, provider.angular_velocity, motion_predict)
	displayed = displayed.slerp(target, 1.0 - exp(-delta / smoothing)) if smoothing > 0.001 else target
	# Write only on change: each transform write dirties the TV subtree and its lights.
	var tv_position: Vector3 = tv_menu.lean_position(Vector3(0, 1.25 + height_offset, -distance))
	if world.television.position != tv_position: world.television.position = tv_position
	if world.television.scale != Vector3.ONE * tv_scale: world.television.scale = Vector3.ONE * tv_scale
	vmu_display.tick(delta,emulator)
	if world.cabinet == "candy": world.update_panel(emulator.gamepad.mask(false), emulator.gamepad.analog())
	emulator.tv_audio.update_pose(displayed,Vector3(0,1.25,0),world.television.position,delta)
	music.update_pose(displayed,Vector3(0,1.25,0),world.television.position,delta)
	diagnostics_elapsed += delta
	var refresh_diagnostics := diagnostics_elapsed >= .1
	if refresh_diagnostics: diagnostics_elapsed = 0.0
	for i in range(2):
		var offset := (-0.5 if i == 0 else 0.5) * ipd if stereo else 0.0
		eyes[i].transform = Transform3D(Basis(displayed), Vector3(0, 1.25, 0) + displayed * Vector3(offset, 0, 0))
		# Parallel axes, asymmetric frusta; no toe-in. Convergence is zero disparity distance.
		var near_plane := 0.05
		eyes[i].set_frustum(2.0 * near_plane * tan(deg_to_rad(vertical_fov) / 2.0), Vector2(-offset * near_plane / convergence, 0), near_plane, 50.0)
		if refresh_diagnostics: update_game_fps(i)
		if refresh_diagnostics and diagnostics[i].visible and not menu_open:
			var a := displayed.get_euler() * 180.0 / PI
			diagnostics[i].text = "CRT XR   /   %s\n%s\nYaw %+.1f   Pitch %+.1f   Roll %+.1f\n%.2fm  /  IPD %.0fmm  /  %.0f fps\nL + R + Start / Esc: menu   R3 / R: recenter" % ["LEFT" if stereo and i == 0 else ("RIGHT" if stereo else "DESKTOP"), provider.status, a.y, a.x, a.z, distance, ipd * 1000, Engine.get_frames_per_second()]
	if capture_requested and Engine.get_process_frames() == 30 and not screenshot_pending:
		screenshot_pending = true
		capture.call_deferred()
	if diagnose_requested and Engine.get_process_frames() >= 180 and not view_diagnosed:
		view_diagnosed = true
		diagnose_view.call_deferred()

## No GPU readback: correlate room health with the independent display watcher.
func display_runtime_report() -> Dictionary:
	var screen:=DisplayServer.screen_get_size(get_window().current_screen)
	var angles:=displayed.get_euler()*180.0/PI
	return {"timestamp":Time.get_unix_time_from_system(),"stereo":stereo,
		"width":get_window().size.x,"height":get_window().size.y,"screen":[screen.x,screen.y],
		"frames":Engine.get_process_frames(),"draws":Engine.get_frames_drawn(),
		"room_fps":Engine.get_frames_per_second(),"msaa":scene_msaa,"flat_screen":flat_screen,"widescreen":world.widescreen,
		"tracking_valid":provider.valid,"tracking_status":provider.status,"camera_degrees":[angles.x,angles.y,angles.z],
		"system":emulator.system_id if emulator.loaded else "","source_aspect":world.picture.source_aspect}

func diagnose_view() -> void:
	print("View diagnostic requested: frame=", Engine.get_process_frames(), " pose=", displayed,
		" tracking=", provider.valid)
	await RenderingServer.frame_post_draw
	var image := views[0].get_texture().get_image()
	var lit := 0
	for y in range(0, image.get_height(), 8):
		for x in range(0, image.get_width(), 8):
			if image.get_pixel(x, y).get_luminance() > 0.02: lit += 1
	print("View diagnostic: size=", image.get_size(), " lit_samples=", lit,
		" camera=", eyes[0].global_transform, " tv=", world.television.global_position,
		" fps=", Engine.get_frames_per_second(), " renderer=", DisplayServer.get_name())

func capture() -> void:
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://build/preview.png")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var result := get_viewport().get_texture().get_image().save_png(path)
	print("Preview capture: ", path, " result=", result)
	get_tree().quit(result)

func _input(event: InputEvent) -> void:
	if startup_loading: return
	# A switched-off TV wakes on any button, key or click, and that press does nothing else.
	if tv_asleep and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton) and event.is_pressed():
		wake_tv()
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(menu): menu.release_input(event)
	if is_instance_valid(sbs_prompt): return
	if is_instance_valid(menu): menu.note_input(event)
	# Input that only wakes the menu from its screensaver goes no further.
	if is_instance_valid(menu) and menu.idle_input(event):
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(menu) and menu.boot_cancel_pressed(event):
		menu_boot_pending = false
		stop_boot_sound()
	if is_instance_valid(menu) and is_instance_valid(menu.boot) and menu.boot.active:
		menu.boot.handle(event)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F6:
		take_screenshot()
		get_viewport().set_input_as_handled()
		return
	if emulator.gamepad.handle_event(event):
		# First-run setup teaches the shortcut rather than closing on it.
		if settings_panel.visible and menu.mode == "welcome": menu.welcome.menu_shortcut()
		else: toggle_settings()
		get_viewport().set_input_as_handled()
		return
	if settings_panel.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
			if menu.mode == "welcome": menu.welcome.menu_shortcut()
			else: close_settings()
		elif menu.handle(event): pass
		elif event is InputEventMouse:
			for panel in panels:
				if panel.visible and panel.get_global_rect().has_point(event.position):
					var canvas:=Vector2(menu_view.size)
					var factor := minf(panel.size.x / canvas.x, panel.size.y / canvas.y)
					var origin := panel.global_position + (panel.size - canvas*factor)*.5
					var forwarded: InputEventMouse = event.duplicate()
					forwarded.position = (event.position-origin)/factor
					forwarded.global_position = forwarded.position
					if forwarded is InputEventMouseMotion: forwarded.relative /= factor
					menu_view.push_input(forwarded,true)
					break
		else: menu_view.push_input(event.duplicate(),true)
		get_viewport().set_input_as_handled()
		return
	provider.handle_input(event)
	if visualizer.active and visualizer.handle(event):
		get_viewport().set_input_as_handled()
		return
	if not visualizer.active and video.loaded and video_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_PAGEUP: adjust_distance(-0.10)
			KEY_PAGEDOWN: adjust_distance(0.10)
			KEY_R: recenter()
			KEY_TAB:
				if not emulator.loaded: toggle_settings()
			KEY_F2: set_stereo(not stereo)
			KEY_F3:
				transition.around(func():
					set_flat_screen(not flat_screen)
					show_notice("Flat screen on" if flat_screen else "Flat screen off · back in the room"))
			KEY_F11: toggle_fullscreen()
			KEY_SPACE:
				if emulator.loaded: emulator.set_paused(not emulator.paused)
				else: pattern.paused = not pattern.paused
			KEY_F5:
				if emulator.loaded:
					emulator.save_state()
					show_notice(emulator.status)
			KEY_F8:
				if emulator.loaded:
					toggle_settings()
					menu.play.state_action(false)
			KEY_ESCAPE:
				toggle_settings()
			KEY_F1:
				metrics_visible=not metrics_visible
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_RIGHT_STICK: recenter()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_instance_valid(emulator):
		save_play_clock()
		emulator.gamepad.clear()
		clear_menu_gamepad()
		if is_instance_valid(music): music.save_resume()
		# The Steam button, its overlay or sleep may be followed by Exit Game,
		# which can end the app outright: keep settings and the game's own save
		# (both cheap; unchanged ones aren't rewritten). A resume point is too
		# big to write on every overlay; it's written when asked to quit.
		if is_instance_valid(settings_panel): save_settings()
		emulator.flush_sram()

func recenter() -> void:
	if not provider.valid:
		needs_center = true
		return
	center = provider.orientation
	displayed = Quaternion.IDENTITY

## Switches between the glasses' own tracking and OpenTrack UDP, at once if tracking is on.
func set_tracking_source(source: String) -> void:
	tracking_source = source
	if provider.real: use_tracking(true)
	settings_dirty = true

func use_tracking(real_tracking: bool) -> void:
	var inversion := Vector3(float(provider.invert_pitch), float(provider.invert_yaw), float(provider.invert_roll))
	var changed := real_tracking != provider.real
	if changed and display_settings.initialized: display_settings.save_view()
	if changed:
		if provider.real: xr_fov=vertical_fov
		else: desktop_fov=vertical_fov
	provider.close()
	if not real_tracking: provider = Simulated.new()
	elif tracking_source == "opentrack": provider = OpenTrackTracking.new()
	else: provider = WindowsTracking.new() if OS.get_name() == "Windows" else LinuxTracking.new()
	provider.invert_pitch = bool(inversion.x)
	provider.invert_yaw = bool(inversion.y)
	provider.invert_roll = bool(inversion.z)
	center = Quaternion.IDENTITY
	displayed = Quaternion.IDENTITY
	needs_center = real_tracking
	tracking_was_valid = false
	if changed: vertical_fov = xr_fov if real_tracking else desktop_fov
	if changed and display_settings.initialized: display_settings.restore_view()

## Counts play only while the game runs: not paused, in a menu or loading.
func track_play_time(delta: float) -> void:
	if play_clock_game.is_empty() or not emulator.loaded or emulator.paused or not loading_path.is_empty(): return
	if emulator.rom_path != play_clock_game: return
	if play_clock_hash.is_empty() and not emulator.rom_hash.is_empty():
		play_clock_hash = "demo" if preload("res://scripts/content/demo_shelf.gd").is_demo(play_clock_game) else emulator.rom_hash
		play_clock_system = emulator.system_id
	play_clock += delta
	session_seconds += delta
	if play_clock >= PLAY_CLOCK_SAVE_SECONDS: save_play_clock()

## Adds the clock's whole seconds to the game's total in the play history.
func save_play_clock() -> void:
	var seconds := int(play_clock)
	if seconds <= 0 or play_clock_game.is_empty(): return
	play_clock -= seconds
	play_history.add_play_time(play_clock_game, seconds)
	if not play_clock_hash in ["", "demo"]:
		play_diary.record({"hash": play_clock_hash, "system": play_clock_system, "path": play_clock_game, "title": GameTitle.of(play_clock_game)}, seconds)

func request_exit() -> void:
	save_play_clock()
	remember_video_position()
	if not emulator.save_auto() or not save_settings():
		if not settings_panel.visible: toggle_settings()
		menu.show_error("Could not save before exiting. Check free space and save-folder permissions, then try Exit again.")
		return
	# The tube switches off before the window closes, once.
	if exiting: return
	exiting = true
	print("CRT XR: exiting")
	# The tube's switch-off runs for its own length: not awaited on its finish,
	# which anything clearing the effect (a screen change, waking the TV) would
	# swallow, leaving the app open with nothing to close it.
	if tv_effects.play("power_off"): await get_tree().create_timer(float(tv_effects.DURATION.power_off) + 0.1).timeout
	# Glasses switched by their own button are still in SBS: ask for it before
	# Steam comes back doubled (glasses the driver switches, it switches back).
	var probe := OS.get_environment("CRT_XR_DISPLAY_PROBE")
	if stereo and SbsExit.needed(probe, OS.get_environment("CRT_XR_AUTO_SBS"), Time.get_unix_time_from_system()):
		print("CRT XR: exit waits for the glasses to leave SBS (A or B leaves now)")
		if emulator.loaded: emulator.set_paused(true)
		var note := SbsExit.new()
		note.probe_path = probe
		note.done.connect(get_tree().quit)
		# Its own top layer: above the flat view, the menu and anything else.
		var layer := CanvasLayer.new()
		layer.layer = 128
		add_child(layer)
		layer.add_child(note)
		return
	get_tree().quit()

## Asked to quit by the system (Steam's Exit Game): save the game's resume point
## and battery save, settings and positions, then quit at once. No switch-off
## effect and no glasses note: the launcher restores the display itself, and it
## force-quits after a few seconds.
func quit_when_asked() -> void:
	exiting = true
	print("CRT XR: asked to quit by the system; saving")
	save_play_clock()
	remember_video_position()
	if is_instance_valid(emulator):
		emulator.flush_sram()
		emulator.save_auto()
	save_settings()
	if is_instance_valid(music): music.save_resume()
	get_tree().quit()

func _exit_tree() -> void:
	save_play_clock()
	if video_library != null: video_library.stop_thumbnails()
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	if is_instance_valid(emulator) and is_instance_valid(settings_panel): save_settings()
	provider.close()

func adjust_distance(amount: float) -> void:
	var next := clampf(distance + amount, 1.2, 5.0)
	if is_equal_approx(distance, next): return
	distance = next
	distance_save_delay = 0.75

func toggle_fullscreen() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN else DisplayServer.WINDOW_MODE_FULLSCREEN)

## A short rumble on every connected controller, when Controller vibration is on.
## Both motors run at the same strength: Steam Input passes only a faint
## version through to the Deck's haptics, so a weak motor alone barely registers.
func menu_vibrate(strength: float, seconds: float) -> void:
	if not menu_haptics: return
	var level := clampf(strength * haptic_strength, 0.0, 1.0)
	for device in Input.get_connected_joypads():
		Input.start_joy_vibration(device, level, level, seconds)

func set_stereo(value: bool) -> void:
	if not value and not OS.get_environment("CRT_XR_DISPLAY_STATUS").is_empty():
		return # The managed glasses session keeps its physical and rendered modes aligned.
	stereo = value
	Input.mouse_mode=Input.MOUSE_MODE_HIDDEN if value else Input.MOUSE_MODE_VISIBLE
	panels[1].visible = value
	views[1].render_target_update_mode = SubViewport.UPDATE_ALWAYS if value and not flat_screen else SubViewport.UPDATE_DISABLED
	close_settings()
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_size(Vector2i(1280, 360) if value else (Vector2i(1280,800) if "--deck-mono" in OS.get_cmdline_user_args() else Vector2i(1280,720)))

## Once, at the menu, when glasses have not been found for a few seconds: asks
## whether to use Flat view. Not during first-run setup (it asks itself), the
## boot sequence, a game or video, side-by-side 3D, or scripted test runs.
func offer_flat_view(delta: float) -> void:
	if flat_view_offered or flat_screen or stereo or (provider.real and provider.valid):
		no_glasses_time = 0.0
		return
	if ("--script" in OS.get_cmdline_args() and not flat_offer_in_tests) or capture_requested or not settings_panel.visible: return
	if menu_boot_pending or startup_loading or is_instance_valid(sbs_prompt) or menu.welcome.active: return
	if emulator.loaded or video.loaded or not menu.mode in ["pause", "launch"]: return
	no_glasses_time += delta
	if no_glasses_time < FLAT_VIEW_OFFER_SECONDS: return
	flat_view_offered = true
	settings_dirty = true
	menu.ask("Use Flat view?", "No glasses found. Flat view shows the game full-screen on this screen, without the room. Switch any time with Y on Home.", func():
		set_flat_screen(true)
		show_notice("Flat view on · Y on Home switches back"), "", "Use Flat view", "Keep the room")

## A side-by-side glasses session: launched for SBS, or the Windows XR setup
## found the glasses. Anything else is this screen.
func glasses_session() -> bool:
	var arguments := OS.get_cmdline_user_args()
	return sbs_startup or "--sbs" in arguments or "--full-sbs" in arguments

## Where Flat view's saved choice lives for glasses sessions or for this screen.
static func flat_key(glasses: bool) -> String:
	return "flat_screen_glasses" if glasses else "flat_screen"

## The Deck's own screen in Gaming Mode: the launcher found no glasses, so
## someone who has never chosen starts in Flat view instead of being asked
## later. First-run setup shows This screen chosen; Keep the room or XR view
## turns it off, and that is remembered.
func start_flat_on_deck_screen(deck_screen: bool = "--deck-mono" in OS.get_cmdline_user_args()) -> void:
	if flat_view_offered or flat_screen or not deck_screen: return
	flat_view_offered = true
	set_flat_screen(true)
	if welcome_done: show_notice("Flat view: the game fills the Deck's screen · XR view on Home goes back to the room")

## Turns flat screen mode on or off. The room's eye views stop rendering while it
## is on; the picture, its settings and the menu carry on as they are.
## remember=false applies it without changing the saved choice (--flat, loading).
func set_flat_screen(value: bool, remember := true) -> void:
	if remember:
		flat_screen_saved = value
		flat_screen_launch = false
		settings_dirty = true
	flat_screen = value
	views[0].render_target_update_mode = SubViewport.UPDATE_DISABLED if value else SubViewport.UPDATE_ALWAYS
	views[1].render_target_update_mode = SubViewport.UPDATE_ALWAYS if stereo and not value else SubViewport.UPDATE_DISABLED
	flat.set_active(value)
	if is_instance_valid(menu): menu.refresh()

func toggle_settings() -> void:
	var profile_start := Time.get_ticks_usec()
	if settings_panel.visible:
		close_settings()
		return
	settings_dirty = false
	# The library shows play time up to the moment the menu opened.
	save_play_clock()
	was_paused_before_menu = emulator.paused
	if emulator.loaded: emulator.set_paused(true)
	if video.loaded:
		video_was_paused_before_menu = video.paused
		video.set_paused(true, true)
		remember_video_position()
	emulator.gamepad.set_menu_active(true)
	settings_on_open = capture_settings().encode_to_text()
	settings_panel.show()
	menu.open_pause()
	# Setup left part-way (the menu was closed for it) carries on where it was.
	if menu.welcome.active: menu.welcome.resume()
	refresh_startup_status()
	if emulator.profile_frames: print("PROFILE_BOOT menu_open at=", profile_start, " us=", Time.get_ticks_usec() - profile_start)

## Returns true when the menu is closed afterwards (false: saving failed and it stays open).
## An emulator plugin was switched on or off: its consoles come or go now. The
## game playing keeps its console until it closes; the library is found again.
func emulator_plugins_changed() -> void:
	CoreRegistry.reload_systems(null, emulator.system_id if emulator.loaded else "")
	rom_library_changed()

## Games were added to or removed from the ROM folder (by a ROM source plugin, say): find the library again.
func rom_library_changed() -> void:
	if is_instance_valid(settings_panel) and settings_panel.get("rom_index") != null and not default_rom_dir.is_empty():
		settings_panel.rom_index.start(default_rom_dir)

func close_settings() -> bool:
	var profile_start := Time.get_ticks_usec()
	if not is_instance_valid(settings_panel) or not settings_panel.visible: return true
	stop_boot_sound()
	if is_instance_valid(menu.boot): menu.boot.finish()
	if not save_settings():
		menu.show_error("Settings could not be saved. Check free space and user-folder permissions. Your changes are still here.")
		return false
	menu.error_label.hide()
	if not settings_on_open.is_empty() and capture_settings().encode_to_text() != settings_on_open: show_notice("Settings saved")
	settings_on_open = ""
	clear_menu_gamepad()
	display_settings.finish_edit()
	settings_panel.hide()
	menu_ambience.silence()
	emulator.gamepad.set_menu_active(false)
	if emulator.loaded: emulator.set_paused(true if visualizer.active else was_paused_before_menu)
	if video.loaded and not video.ended: video.set_paused(true if visualizer.active else video_was_paused_before_menu, true)
	if not is_instance_valid(sbs_prompt): power_on.begin()
	# Nothing is left to wait for once the menu is gone.
	menu_boot_pending = false
	if emulator.profile_frames: print("PROFILE_BOOT menu_close at=", profile_start, " us=", Time.get_ticks_usec() - profile_start)
	return true

## Degauss: closes the menu so the wobble and colour swirl show on the picture.
func degauss() -> void:
	close_settings()
	if not settings_panel.visible: tv_effects.play("degauss")

## The playing game's cover on the box beside the TV; "" puts the box's own print back.
func show_game_cover(rom_path: String) -> void:
	world.set_game_cover(null)
	world.set_game_marquee(null)
	if rom_path.is_empty():
		world.set_now_playing("")
		return
	world.set_now_playing.callv(now_playing_lines(rom_path))
	box_art.set_root(default_rom_dir)
	var cover: Texture2D = box_art.cover(rom_path)
	if cover != null: world.set_game_cover(cover, emulator.system_id)
	var marquee: Texture2D = box_art.marquee(rom_path)
	if marquee != null: world.set_game_marquee(marquee)

## [title, maker · year] for the arcade cabinet's topper: an arcade set's from
## FinalBurn Neo's list (without its regional detail), otherwise the game's title.
func now_playing_lines(rom_path: String) -> Array:
	var system: String = emulator.system_id
	var title := ""
	var parts := PackedStringArray()
	if emulator.Registry.detects(system, "arcade_romset"):
		var Sets = emulator.Registry.ArcadeSets
		Sets.load_table(emulator.Registry.game_db_path(system))
		var known: Dictionary = Sets.info(rom_path)
		if not known.is_empty():
			title = str(known.title).get_slice(" (", 0)
			for t in [known.maker, known.year]:
				if not str(t).is_empty(): parts.append(str(t))
	if title.is_empty():
		var info: Dictionary = GameTitle.info(rom_path)
		title = str(info.get("title", rom_path.get_file().get_basename()))
		for t in [info.get("publisher", ""), info.get("year", "")]:
			if not str(t).is_empty(): parts.append(str(t))
	return [title, " · ".join(parts)]

func preview_power_on() -> void:
	var already_started: bool = power_on.started
	close_settings()
	if not settings_panel.visible and already_started: power_on.begin(true)

func choose_rom() -> void:
	if not settings_panel.visible: toggle_settings()
	menu.games.open_library()

## The TV shows a programme rather than the test signal (show_programme).
var programme_active := false
## The menu covers the TV's picture: the test signal behind it needn't be drawn.
var signal_covered := false

## The test signal's and loading card's viewports redraw only while they can be
## seen: not under a programme, nor under the menu on the TV (a loading card
## always does). A paused viewport keeps its last picture, so none goes black.
func apply_signal_updates() -> void:
	var loading := not loading_path.is_empty()
	var needed := loading or not signal_covered
	pattern.set_process(pattern.visible and needed)
	var update := SubViewport.UPDATE_DISABLED if not needed else (SubViewport.UPDATE_ONCE if programme_active and not loading else SubViewport.UPDATE_ALWAYS)
	if signal_view.render_target_update_mode != update: signal_view.render_target_update_mode = update
	if card_view.render_target_update_mode != update: card_view.render_target_update_mode = update

func cover_signal(covered: bool) -> void:
	if signal_covered == covered: return
	signal_covered = covered
	apply_signal_updates()

## Switches the TV between the test signal and a programme (a game or a video).
func show_programme(active: bool, rate: float, aspect: float) -> void:
	if is_instance_valid(visualizer) and visualizer.active: visualizer.leave(false)
	var loading := not loading_path.is_empty()
	pattern.visible = not active and not loading
	programme_active = active
	apply_signal_updates()
	pattern_words.visible = not active and not loading
	card_words.visible = loading
	# Switching programmes is a channel change; the first is the power-on instead.
	# A game behind the loading card is the same channel.
	if active and not loading and power_on.progress >= 1.0: tv_effects.play("channel")
	if active:
		# Started from the menu on the TV: the menu keeps its own shape while it is up, and
		# the programme's rate and shape are what it puts back, or the video would be fitted as 4:3.
		if tv_menu != null and tv_menu.active:
			tv_menu.saved.rate = rate
			tv_menu.saved.aspect = aspect
		else:
			world.picture.source_rate = rate
			world.picture.source_aspect = aspect
		world.picture.refresh()
	else:
		world.picture.source_rate = 60.0
		world.picture.source_aspect = 4.0 / 3.0
		world.screen_light.set_image(null)
		# A disc's card has its own picture (card_view); the test signal is underneath it.
		world.picture.set_source(card_view.get_texture(), false, Vector2(Pattern.SIZE))

func update_programme_aspect(aspect: float) -> void:
	var turns: int = emulator.rotation if emulator.loaded and not video.loaded else 0
	if tv_menu != null and tv_menu.active: tv_menu.saved.aspect=aspect; tv_menu.saved.rotation=turns
	elif loading_path.is_empty():
		world.picture.source_aspect=aspect
		world.picture.rotation=turns
		world.picture.refresh()

## Puts the loading card for a disc game on the TV, with progress 0..1 while it
## unpacks or negative while it boots (which restarts the black-screen timeout).
func show_loading(path: String, progress := -1.0) -> void:
	var starting := loading_path != path
	loading_path = path
	loading_started = Time.get_ticks_msec()
	loading_screen.title = GameTitle.of(path)
	loading_screen.progress = progress
	if starting:
		loading_screen.elapsed = 0.0
		loading_hold = 0
		loading_resumed = false
	loading_screen.queue_redraw()
	card_words.queue_redraw()
	loading_screen.visible = true
	loading_screen.set_process(true)
	pattern_words.visible = false
	card_words.visible = true
	pattern.visible = false
	pattern.set_process(false)
	signal_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	card_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	world.screen_light.set_image(null)
	world.picture.source_rate = 60.0
	world.picture.source_aspect = 4.0 / 3.0
	world.picture.set_source(card_view.get_texture(), false, Vector2(Pattern.SIZE))
	if starting and power_on.progress >= 1.0: tv_effects.play("channel")

## Continue restored the game behind the card: show it from its next picture.
## (The fresh-boot hold exists for shader compiles during a disc's boot.)
func resume_ready(path: String) -> void:
	if loading_path != path: return
	loading_hold = 0
	loading_resumed = true

func update_loading(path: String, progress: float) -> void:
	if loading_path == path: loading_screen.progress = progress

## Takes the card down: to the game's picture once it runs, else the test signal.
func end_loading() -> void:
	if loading_path.is_empty(): return
	loading_path = ""
	loading_hold = 0
	loading_resumed = false
	loading_screen.visible = false
	loading_screen.set_process(false)
	card_words.visible = false
	# Clear the cached card after hiding its nodes, even before the new game
	# has produced a texture. Otherwise the next launch can reuse its old title.
	card_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	signal_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	if emulator.loaded and emulator.texture != null:
		signal_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		world.picture.source_rate = emulator.fps
		world.picture.source_aspect = emulator.shown_aspect()
		world.picture.set_source(emulator.texture, true, Vector2.ZERO, emulator.rotation)
	elif not emulator.loaded and not video.loaded: show_programme(false, 60.0, 4.0 / 3.0)

## A game's picture has started once a frame shows something other than black,
## sampled on a coarse grid; after the timeout any frame counts.
func picture_started(image: Image) -> bool:
	var waited := Time.get_ticks_msec() - loading_started
	if waited > LOADING_TIMEOUT_MSEC: return true
	if loading_resumed: return image != null and not image.is_empty()
	if waited < loading_hold: return false
	if image == null or image.is_empty(): return false
	var lit := 0
	for row in range(12):
		for column in range(16):
			var colour := image.get_pixel((column * 2 + 1) * image.get_width() / 32, (row * 2 + 1) * image.get_height() / 24)
			if maxf(colour.r, maxf(colour.g, colour.b)) > 0.12: lit += 1
	return lit >= 4

## Before a zipped disc unpacks: the playing game is saved and stopped (it would
## play on behind the card), any video too, and the card goes up.
func stop_for_disc(path: String, background := false) -> bool:
	programme_changing = true
	if video.loaded: stop_video()
	loading_game = true
	var stopped := true
	if background: stopped = await emulator.stop_for_launch()
	else:
		stopped = emulator.save_auto()
		if stopped: emulator.stop()
	loading_game = false
	programme_changing = false
	if not stopped: return false
	if loading_path.is_empty() or loading_path == path: show_loading(path, 0.0)
	return true

func play_video(path: String, from_seconds := 0.0) -> bool:
	programme_changing = true
	var opened := _play_video(path, from_seconds)
	programme_changing = false
	if not opened: settle_programme()
	return opened

## What's wrong with an arcade romset, or "" (not arcade, or complete).
func arcade_set_problem(path: String) -> String:
	if path.get_extension().to_lower() != "zip": return ""
	return emulator.Registry.arcade_problem(path)

## After a programme change that didn't start anything: nothing is playing, so
## the TV goes to the one for no programme.
func settle_programme() -> void:
	if not emulator.loaded and not video.loaded: change_game_preferences(false)

func _play_video(path: String, from_seconds := 0.0) -> bool:
	channel.host = self
	channel.leave()
	if loading_game or emulator.transition_busy:
		startup_message = "A game operation is still running. Please wait for it to finish."
		return false
	if visualizer.active: visualizer.leave()
	startup_message = ""
	end_loading()
	if emulator.loaded:
		emulator.save_auto()
		emulator.stop()
	remember_video_position()
	# Music would talk over the programme; it stays paused where it was.
	if music.player.playing and not music.player.stream_paused: music.toggle_playback()
	video.lines = video_lines
	video.hardware = video_hardware
	video.interlace = video_interlace
	video.osd_enabled = video_osd
	video.set_tape(video_tape)
	var saved_style := video_library.style(path)
	video.style = saved_style if saved_style >= 0 else video_style
	if not video.open(path):
		startup_message = video.status
		return false
	if plugin_host != null and plugin_host.videos.titles.has(path): video.display_title = plugin_host.videos.title_for(path)
	if from_seconds > 0.0: video.seek_to(from_seconds)
	# A choice made for this video before wins; otherwise the default applies.
	var remembered = video_library.subtitle(path)
	var names: PackedStringArray = video.subtitle_names()
	if remembered is String: video.select_subtitles(names.find(remembered))
	elif video_subtitles and not names.is_empty(): video.select_subtitles(0)
	video_checkpoint = 0.0
	return true

func stop_video() -> void:
	remember_video_position()
	video.stop()

## Saves where the current video is and its display style; cheap enough to call often.
func remember_video_position() -> void:
	video_checkpoint = 0.0
	if not video.loaded: return
	var length := float(video.info.duration)
	var position: float = length if video.ended else video.clock
	if video_library.remember(video.path, position, length, video.style) != OK:
		show_notice("Could not save the video position. Check user-folder permissions.")

func flash_video_bar(note := "") -> void:
	for bar in video_bars: bar.flash(note)

## Selects subtitle option `index` (wrapping, with off between the last option and
## the first) for the playing video and remembers it; returns its name.
func choose_subtitles(index: int) -> String:
	var names: PackedStringArray = video.subtitle_names()
	if names.is_empty(): return "none in this video"
	var choice := posmod(index + 1, names.size() + 1) - 1
	video.select_subtitles(choice)
	video_library.set_subtitle(video.path, names[choice] if choice >= 0 else "")
	return names[choice] if choice >= 0 else "Off"

func video_input(event: InputEvent) -> bool:
	# Controller first: A pauses, the D-pad seeks (up/down by a minute, so the
	# L+R+Start menu chord stays free; hold left/right to scrub), Y changes the
	# picture shape, X the audio track.
	var action := ""
	if event is InputEventJoypadButton:
		if event.button_index in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
			var direction := -1 if event.button_index == JOY_BUTTON_DPAD_LEFT else 1
			if event.pressed: video_scrub = direction; video_scrub_held = 0.0; video_scrub_wait = 0.0
			elif video_scrub == direction: video_scrub = 0
		if event.pressed:
			action = {JOY_BUTTON_A:"pause",JOY_BUTTON_DPAD_LEFT:"back",JOY_BUTTON_DPAD_RIGHT:"forward",JOY_BUTTON_DPAD_UP:"forward_long",
				JOY_BUTTON_DPAD_DOWN:"back_long",JOY_BUTTON_Y:"style",JOY_BUTTON_X:"audio",JOY_BUTTON_B:"menu",JOY_BUTTON_START:"menu"}.get(event.button_index,"")
	elif event is InputEventKey and event.pressed:
		# Held arrows repeat through the keyboard's own echo.
		if event.echo and not event.physical_keycode in [KEY_LEFT, KEY_RIGHT]: return false
		action = {KEY_SPACE:"pause",KEY_ENTER:"pause",KEY_LEFT:"back",KEY_RIGHT:"forward",KEY_UP:"forward_long",KEY_DOWN:"back_long",
			KEY_V:"style",KEY_A:"audio",KEY_S:"subtitles",KEY_BACKSPACE:"menu"}.get(event.physical_keycode,"")
	match action:
		"pause":
			if video.ended: video.seek_to(0.0)
			else: video.set_paused(not video.paused)
			flash_video_bar()
		"back_long", "forward_long" when channel.active:
			# On the channel, up and down change programme.
			channel.next_programme(1 if action == "forward_long" else -1)
		"back", "forward", "back_long", "forward_long":
			video.seek_by({"back":-10.0,"forward":10.0,"back_long":-60.0,"forward_long":60.0}[action])
			flash_video_bar()
		"style": flash_video_bar("Picture shape: " + video.cycle_style())
		"subtitles": flash_video_bar("Subtitles: " + choose_subtitles(video.subtitle_choice + 1))
		"audio":
			var track: String = video.cycle_audio_track()
			flash_video_bar("Audio: " + track if not track.is_empty() else "This video has one audio track")
		"menu":
			video_scrub = 0
			toggle_settings()
		_: return false
	return true

func profile_boot_action(label: String, action: Callable) -> void:
	var started := Time.get_ticks_usec()
	action.call()
	if emulator.profile_frames:
		print("PROFILE_BOOT ", label, " at=", started, " us=", Time.get_ticks_usec() - started)

func shows_loading_card(path: String) -> bool:
	return bool(loading_spec(path).get("card", false))

func load_game(path: String) -> bool:
	return call("_load_game", path, false)

func load_game_async(path: String, background := true) -> bool:
	return await _load_game(path, background)

func _load_game(path: String, background: bool) -> bool:
	if visualizer.active: visualizer.leave()
	startup_message = ""
	# An arcade set missing ROMs (or its BIOS, or its parent) would only show a
	# black screen: say what's wrong instead, before anything is stopped.
	var arcade_problem := arcade_set_problem(path)
	if not arcade_problem.is_empty():
		startup_message = arcade_problem
		if not settings_panel.visible: toggle_settings()
		menu.show_error(arcade_problem)
		return false
	var restore_paused := was_paused_before_menu
	programme_changing = true
	if video.loaded: stop_video()
	# Discs boot through seconds of black: the loading card covers them.
	var carded := shows_loading_card(path)
	if carded: show_loading(path)
	else: end_loading()
	loading_game = true
	var opened: bool = await emulator.load_rom_async(path) if background else emulator.load_rom(path)
	loading_game = false
	programme_changing = false
	if not opened: settle_programme()
	if opened and carded and loading_path == path:
		# The hold counts from when the game has booted, not from the click.
		loading_started = Time.get_ticks_msec()
		loading_hold = int(loading_spec(path).get("hold_ms", 0))
	if not opened:
		if not loading_path.is_empty() and loading_path != path: return false
		end_loading()
		startup_message = "Could not open the game. Check the ROM location and emulator files. " + emulator.status
		if not settings_panel.visible: toggle_settings()
		if emulator.loaded: was_paused_before_menu = restore_paused
		menu.show_error(startup_message)
	elif settings_panel.visible:
		emulator.set_paused(true)
		was_paused_before_menu = false
		menu.refresh()
	refresh_startup_status()
	if opened and background and not settings_panel.visible: menu.prepare_pause.call_deferred()
	return opened

func save_library() -> Error:
	var recent := settings_store.read("user://recent.cfg")
	recent.set_value("library", "last_game", last_game_path)
	recent.set_value("library", "default_rom_dir", default_rom_dir)
	recent.set_value("video", "folder", video_dir)
	recent.set_value("music", "folder", music_folder)
	recent.set_value("video", "style", video_style)
	recent.set_value("video", "line_count", video_lines)
	recent.set_value("video", "hardware", video_hardware)
	recent.set_value("video", "interlace", video_interlace)
	recent.set_value("video", "subtitles", video_subtitles)
	recent.set_value("video", "osd", video_osd)
	recent.set_value("video", "tape", video_tape)
	recent.set_value("video", "vcr_sounds", video_vcr_sounds)
	recent.set_value("video", "own_picture", video_own_picture)
	if recent.has_section_key("video", "lines"): recent.erase_section_key("video", "lines")
	return SettingsStore.write("user://recent.cfg", recent)

func build_settings() -> void:
	menu = Menu.new()
	menu.host = self
	music.playback_error.connect(func(message):
		if is_instance_valid(menu) and menu.visible: menu.show_error(message)
		else: show_notice(message))
	music.transport_changed.connect(func():
		if is_instance_valid(menu) and menu.visible and menu.mode=="pause": menu.refresh())
	music.status_changed.connect(func():
		if is_instance_valid(menu) and menu.visible: menu.refresh_labels())
	settings_panel = menu
	menu_view.add_child(menu)
	refresh_startup_status()

func profile_path() -> String:
	return "user://presets/slot-%d.cfg" % selected_profile

func save_profile(title: String) -> bool:
	var config := ConfigFile.new()
	# The view, the room and the picture; input delay belongs to the games, not the room.
	SettingsStore.copy_sections(capture_settings(), config, PackedStringArray(SETUP_SECTIONS))
	config.set_value("meta","name",title.strip_edges().left(32) if not title.strip_edges().is_empty() else PROFILE_NAMES[selected_profile])
	if SettingsStore.write(profile_path(),config) == OK:
		show_notice("Setup saved: " + str(config.get_value("meta","name")))
		return true
	show_notice("Setup could not be saved. Check free space and user-folder permissions.")
	return false

func load_profile() -> void:
	if not FileAccess.file_exists(profile_path()) and not FileAccess.file_exists(profile_path()+".bak"):
		show_notice("This setup slot is empty. Save a setup here first.")
		return
	var reader := SettingsStore.new()
	var saved := reader.read(profile_path())
	if not saved.has_section("view"):
		show_notice("Setup could not be read. Current settings are unchanged.")
		return
	profile_undo = capture_settings()
	var merged := capture_settings()
	# Older setups also stored input delay ([emulation]); it is no longer applied.
	SettingsStore.copy_sections(saved,merged,PackedStringArray(SETUP_SECTIONS))
	merged.set_value("room","widescreen",world.widescreen)
	merged.set_value("room","cabinet",world.cabinet)
	# Validate against live types before applying user-editable files.
	var validator := ConfigFile.new()
	validator.parse(merged.encode_to_text())
	apply_settings(validated_settings(validator,profile_undo))
	rebuild_settings()
	show_notice("Scene loaded. Undo is available in Scenes & help › Scenes." + (" " + reader.warning if not reader.warning.is_empty() else ""))

func validated_settings(config: ConfigFile, fallback: ConfigFile) -> ConfigFile:
	for section in fallback.get_sections():
		for key in fallback.get_section_keys(section):
			var old = fallback.get_value(section,key)
			var value = config.get_value(section,key,old)
			var valid := typeof(value) == typeof(old)
			if typeof(old) in [TYPE_INT,TYPE_FLOAT]: valid = typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(value))
			if not valid: config.set_value(section,key,old)
	return config

func undo_profile() -> void:
	if profile_undo == null:
		show_notice("Load a saved setup first; then you can undo it here.")
		return
	apply_settings(profile_undo)
	profile_undo = null
	rebuild_settings()
	show_notice("Previous setup restored")

func game_picture_path(key: String) -> String:
	return "user://games/" + key + ("" if world.cabinet == "standard" else "-" + world.cabinet) + ".cfg"

func remember_screen_baseline() -> void:
	var config := ConfigFile.new()
	SettingsStore.copy_sections(capture_settings(), config, PICTURE_SECTIONS)
	display_settings.base_into(config)
	screen_picture_profiles[world.cabinet] = config.encode_to_text()

func apply_scene_msaa() -> void:
	for view in views: view.msaa_3d=[Viewport.MSAA_DISABLED,Viewport.MSAA_2X,Viewport.MSAA_4X][scene_msaa]

func set_widescreen(enabled: bool) -> void:
	set_cabinet("wide" if enabled else "standard")

## Chooses the standard TV, the wide TV or the arcade cabinet ("candy") for
## what's playing, at the scope being edited (display_preferences.gd).
func set_cabinet(id: String) -> void:
	if world.cabinet == id or not transition.enabled():
		display_settings.choose_screen(id)
		return
	transition.around(func(): display_settings.choose_screen(id); menu.refresh())

func _switch_cabinet(id: String) -> void:
	if id not in world.CABINETS or (id == world.CandyCabinet.ID and not world.CandyCabinet.available()): id = "standard"
	# Mid-launch, nothing but the starting game moves off its screen.
	if not launch_screen.is_empty() and id != launch_screen and not choosing_game_screen: return
	if world.cabinet == id: return
	remember_screen_baseline()
	display_settings.save_view()
	world.set_cabinet(id)
	var target := Showcase.config()
	if screen_picture_profiles.has(id): target.parse(str(screen_picture_profiles[id]))
	var merged := capture_settings()
	SettingsStore.copy_sections(target, merged, PICTURE_SECTIONS)
	apply_settings(merged)
	display_settings.restore_view()
	settings_dirty = true

func change_game_preferences(active: bool, key := "") -> void:
	display_settings.leave_context()
	display_settings.begin_context(active,key,not active and programme_changing)
	display_settings.base=display_settings.live_picture()
	display_settings.migrate_picture()
	display_settings.resolve_picture()
	settings_dirty = true

## Resets this TV's video defaults and the current video override.
func reset_video_picture() -> void:
	if display_settings.kind!="video": return
	display_settings.commit()
	display_settings.data.pictures["video."+display_settings.screen_id()+".screen"]={"picture.mode":3}
	if not display_settings.content.is_empty(): display_settings.data.pictures.erase("video."+display_settings.screen_id()+".content."+display_settings.content)
	display_settings.resolve_picture()
	show_notice("Video picture reset to Auto composite")

func set_remember_game_picture(enabled: bool) -> void:
	remember_game_picture = enabled
	settings_dirty = true

func forget_game_picture() -> void:
	if display_settings.content.is_empty():
		show_notice("Load a game first.")
		return
	display_settings.set_scope(0)
	display_settings.inherit_picture()
	rebuild_settings()
	show_notice("This game now inherits its platform picture")

func refresh_startup_status() -> void:
	if not is_instance_valid(menu): return
	var gaming_mode := not OS.get_environment("GAMESCOPE_WAYLAND_DISPLAY").is_empty()
	for key in ["XDG_CURRENT_DESKTOP","XDG_SESSION_DESKTOP","DESKTOP_SESSION"]:
		gaming_mode = gaming_mode or OS.get_environment(key).to_lower().contains("gamescope")
	var state := StartupStatus.describe(emulator.loaded,default_rom_dir,last_game_path,
		provider.real,provider.valid,provider.status,stereo,get_window().size,gaming_mode,sbs_target_size())
	menu.status_title = state.title
	menu.status_detail = state.detail + (" " + startup_message if not startup_message.is_empty() else "")
	if menu.visible: menu.refresh_labels()

func reset_selected_option() -> void:
	menu.reset_option()

func reset_all_options() -> void:
	if visualizer.active: visualizer.leave()
	visualizer.preset_index=0;visualizer.brightness=1.0;visualizer.automatic=true
	visualizer.save_preferences()
	if not settings_panel.visible: return
	display_settings.leave_context()
	display_settings.data=display_settings.get_script().new().data.duplicate(true)
	display_settings.data.legacy_import=false
	display_settings.reset_platform_display_defaults()
	screen_picture_profiles.clear()
	world.set_widescreen(false)
	for index in range(5): SettingsDefaults.apply(self,index)
	scene_msaa=0;apply_scene_msaa()
	set_flat_screen(false)
	flat_screen_other = false
	flat_shape = 0
	display_settings.scope=0
	display_settings.base=display_settings.live_picture()
	display_settings.refresh_screen()
	emulator.tv_audio.reset_defaults()
	music.reset_defaults()
	for key in ["menu_large_text","menu_high_contrast","menu_reduced_motion","menu_sounds","menu_haptics","menu_curve"]: set(key,false)
	menu_clean_feed = true
	menu_boot_sound = true
	menu_music_enabled = true
	menu_music_volume = 0.10
	apply_menu_music()
	game_list_columns = 2
	apply_console_region("pal")
	menu_depth = true
	menu_on_tv = true
	haptic_strength = 0.8
	menu_screensaver = true
	menu_screensaver_delay = 120.0
	settings_advanced = false
	emulator.gamepad.menu_hold_select = false
	menu_screensaver_style = 0
	power_on.enabled=true; power_on.sound_level=.60; power_on.reduced_motion=false; power_on.apply()
	tv_effects.channel_change=true; tv_effects.power_off_effect=true; tv_effects.reduced_motion=false
	world.set_reduced_motion(false)
	rebuild_settings()
	show_notice("All settings reset to defaults")

func rebuild_settings() -> void:
	settings_dirty = false
	if is_instance_valid(menu): menu.refresh()

func apply_picture_preset(name: String) -> void:
	world.picture.preset(name)
	scanlines = 0.0 if name == "clean" else 0.70
	phosphor_mask = 0.0 if name == "clean" else (0.50 if name == "rgb" else 0.40)
	phosphor_glow = 0.0 if name == "clean" else 0.25
	world.screen_material.set_shader_parameter("scanlines", scanlines)
	world.screen_material.set_shader_parameter("mask_strength", phosphor_mask)
	world.screen_material.set_shader_parameter("glow_strength", phosphor_glow)
	rebuild_settings()
	show_notice("%s picture preset" % name.capitalize())

func fit_tv_to_view() -> void:
	var aspect := float(maxi(views[0].size.x, 1))/float(maxi(views[0].size.y, 1))
	var vertical := tan(deg_to_rad(vertical_fov)*0.5)*0.85
	var horizontal := vertical*aspect
	var eye_margin := ipd*0.5*(1.0+5.0/convergence)
	var half_width := .9
	var half_height := .65
	if not world.imported_screen.is_empty():
		var bounds: AABB = world.imported_screen.cabinet_bounds
		half_width = maxf(half_width, maxf(absf(bounds.position.x), absf(bounds.end.x)))
		half_height = maxf(half_height, maxf(absf(bounds.position.y), absf(bounds.end.y)))
	var scale_limit := minf((4.8*vertical-absf(height_offset))/half_height, (4.8*horizontal-eye_margin)/half_width)
	if scale_limit < 0.5:
		height_offset = 0.0
		scale_limit = minf(4.8*vertical/half_height, (4.8*horizontal-eye_margin)/half_width)
	tv_scale = clampf(minf(tv_scale, scale_limit), 0.5, 1.6)
	distance = clampf(maxf((half_height*tv_scale+absf(height_offset))/vertical, (half_width*tv_scale+eye_margin)/horizontal)+0.2, 1.2, 5.0)
	recenter()
	rebuild_settings.call_deferred()
	show_notice("TV fitted to neutral view")

## "GameCube  59.9 fps  100%": emulated frames per second and the speed against
## the game's own rate. Hidden in menus, while paused and behind a loading card.
func update_game_fps(eye: int) -> void:
	var label := game_fps_labels[eye]
	var show: bool = game_fps_visible and emulator.loaded and not emulator.paused and loading_path.is_empty() and not settings_panel.visible
	if label.visible != show: label.visible = show
	if not show: return
	var target: float = maxf(emulator.fps, 1.0)
	var console: String = emulator.Registry.SYSTEMS[emulator.system_id].name
	label.text = "%s   %.1f fps   %d%%" % [console, emulator.game_fps, roundi(emulator.game_fps / target * 100.0)]
	label.add_theme_color_override("font_color", Color.WHITE if emulator.game_fps >= target * 0.97 else Color("ffd060"))
	label.reset_size()
	label.position = Vector2(panels[eye].size.x - label.size.x - 22.0, 18.0)

## After start-up settles (past the boot sequence): tell someone who has just
## updated where What's new is, and run the daily check if they turned it on.
func start_update_notes(scripted: bool) -> void:
	if updates.get_parent() == null: add_child(updates)
	if scripted: return
	updates.finished.connect(func(result: Dictionary):
		if result.get("newer", false) and not updates.checking: show_notice("CRT XR %s is available · Scenes & help › System › Updates" % updates.pretty(str(result.tag))))
	await get_tree().create_timer(6.0).timeout
	if updates.should_show_whats_new(welcome_done):
		show_notice("Updated to CRT XR %s · What's new is in Scenes & help › Help" % updates.current_version())
		updates.mark_whats_new_seen()
	elif not welcome_done:
		# A new user has nothing to catch up on.
		updates.mark_whats_new_seen()
	updates.startup_check()

## Sets the sleep timer from Sound → Music (minutes; 0 turns it off).
func set_sleep_timer(minutes: int) -> void:
	sleep_minutes = minutes
	sleep_left = minutes * 60.0
	if minutes > 0: show_notice("Sleep timer: the TV switches off in %d minutes" % minutes)

## Switches the tube off: with the timer, music and the game or video stop too.
## The room stays, lit only by the dark set; any input switches it back on.
func sleep_tv(stop_everything: bool) -> void:
	if tv_asleep: return
	if stop_everything:
		save_play_clock()
		if emulator.loaded:
			emulator.save_auto()
			emulator.set_paused(true)
		if video.loaded:
			remember_video_position()
			video.set_paused(true, true)
		if is_instance_valid(music): music.stop()
		if visualizer.active: visualizer.leave()
		if settings_panel.visible: close_settings()
		if emulator.loaded: emulator.set_paused(true)
	tv_asleep = true
	# A floating menu would hang in the dark: hide it until the TV wakes.
	if settings_panel.visible: settings_panel.modulate.a = 0.0
	if not tv_effects.play("power_off"):
		world.screen_material.set_shader_parameter("power_off", 1.0)
		world.screen_light.power_level = 0.0

func wake_tv() -> void:
	if not tv_asleep: return
	tv_asleep = false
	settings_panel.modulate.a = 1.0
	tv_effects.clear()
	world.screen_light.power_level = 1.0
	power_on.begin(true)
	if not settings_panel.visible: toggle_settings()

func show_notice(message: String) -> void:
	for notice in notices: notice.text = message
	notice_time = 4.0
	if is_instance_valid(menu): menu.notify(message)

func screenshot_directory() -> String:
	var override := OS.get_environment("CRT_XR_SCREENSHOT_DIR")
	if not override.is_empty(): return override
	var pictures := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if pictures.is_empty(): return ProjectSettings.globalize_path("user://Screenshots")
	return pictures.path_join("CRT XR")

func take_screenshot() -> String:
	if taking_screenshot: return ""
	taking_screenshot = true
	# Read only the eye viewport (or the flat picture): HUD, settings and the SBS
	# join are outside it.
	# Keep the running display mode and the game's current pause state intact.
	await RenderingServer.frame_post_draw
	var image: Image = (flat.view if flat_screen else views[0]).get_texture().get_image()
	var folder := screenshot_directory()
	var error := DirAccess.make_dir_recursive_absolute(folder)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var stem := "CRT XR-%s-%03d" % [stamp, Time.get_ticks_msec() % 1000]
	var path := folder.path_join(stem + ".png")
	var suffix := 2
	while FileAccess.file_exists(path):
		path = folder.path_join("%s-%d.png" % [stem, suffix])
		suffix += 1
	if error == OK: error = image.save_png(path)
	taking_screenshot = false
	if error != OK:
		show_notice("Screenshot could not be saved: %s" % error_string(error))
		return ""
	last_screenshot_path = path
	print("Screenshot saved: ", path)
	show_notice("Screenshot saved to %s" % folder)
	screenshot_saved.emit(path)
	return path

func clear_menu_gamepad() -> void:
	if is_instance_valid(menu): menu.clear_input()

func handle_settings_gamepad(event: InputEvent) -> bool:
	return menu.handle(event)

func navigate_settings(direction: Vector2i) -> void:
	menu.navigate(direction)

func set_room_value(property: String, value: float) -> void:
	world.set(property, value)
	if property == "fade_end": world.fade_begin = minf(world.fade_begin, value - 0.5)
	world.apply_room_settings()

## Applies a built-in lighting mood (RoomPresets.MOODS).
func room_preset(preset: String) -> void:
	var values: Dictionary = rooms.MOODS.get(preset, rooms.MOODS.late)
	for key in values: world.set(key, values[key])
	world.apply_room_settings()

func capture_settings() -> ConfigFile:
	if provider.real: xr_fov=vertical_fov
	else: desktop_fov=vertical_fov
	var config := ConfigFile.new()
	for key in vmu_display.DEFAULTS: config.set_value("vmu",key,vmu_display.get(key))
	config.set_value("tracking", "source", tracking_source)
	config.set_value("menu","picture_preset_id",picture_preset_id)
	config.set_value("menu","picture_preset_signature",picture_preset_signature)
	config.set_value("menu","room_preset_id",room_preset_id)
	config.set_value("menu","room_preset_signature",room_preset_signature)
	config.set_value("view","desktop_fov",desktop_fov)
	config.set_value("view","xr_fov",xr_fov)
	for key in music.DEFAULTS: config.set_value("music",key,music.get(key))
	config.set_value("atmosphere","power_on",power_on.enabled)
	config.set_value("atmosphere","power_sound",power_on.sound_level)
	config.set_value("atmosphere","channel_change",tv_effects.channel_change)
	config.set_value("atmosphere","power_off",tv_effects.power_off_effect)
	for key in emulator.tv_audio.DEFAULTS: config.set_value("audio",key,emulator.tv_audio.get(key))
	config.set_value("preferences", "per_game_picture", remember_game_picture)
	config.set_value("preferences","metrics_visible",metrics_visible)
	config.set_value("preferences","game_fps_visible",game_fps_visible)
	for key in ["menu_large_text","menu_high_contrast","menu_reduced_motion","menu_sounds","menu_boot_sound","menu_haptics","menu_depth","menu_on_tv","menu_curve","menu_clean_feed","haptic_strength","game_list_columns","console_region","library_group_versions","library_hide_extras","menu_screensaver","menu_screensaver_delay","settings_advanced","menu_screensaver_style","library_box_art","library_box_art_auto","library_info_online"]: config.set_value("accessibility",key,get(key))
	config.set_value("accessibility","menu_plain_picture_default",true)
	config.set_value("accessibility","game_columns_v2",true)
	config.set_value("accessibility","menu_hold_select",emulator.gamepad.menu_hold_select)
	config.set_value("accessibility","menu_music_enabled",menu_music_enabled)
	config.set_value("accessibility","menu_music_volume",menu_music_volume)
	config.set_value("welcome","done",welcome_done)
	config.set_value("emulation", "run_ahead", emulator.run_ahead)
	config.set_value("emulation", "rewind", emulator.rewind_enabled)
	config.set_value("emulation", "separate_preview", emulator.separate_preview)
	config.set_value("view", "right_stick_distance", right_stick_distance)
	config.set_value("view", "distance_speed", distance_speed)
	for setting in ROOM_FIELDS: config.set_value("room", setting[0], world.get(setting[0]))
	config.set_value("room", "shadows", world.shadows)
	config.set_value("room", "floor_style", world.floor_style)
	config.set_value("room", "arcade_lights", world.arcade_lights)
	config.set_value("room", "wide_finish", world.wide_finish)
	config.set_value("room", "candy_finish", world.candy_finish)
	config.set_value("room", "lighting_version", SettingsStore.LIGHTING_VERSION)
	config.set_value("room", "ambience", world.ambience)
	config.set_value("room", "ambience_level", world.ambience_level)
	for key in ROOM_SWITCHES:
		config.set_value("room", key, world.get(key))
	for pair in [["distance", distance], ["height_offset", height_offset], ["scale", tv_scale], ["ipd", ipd], ["convergence", convergence], ["edge_fade", edge_fade], ["vertical_fov", vertical_fov], ["smoothing", smoothing], ["motion_predict", motion_predict]]:
		config.set_value("view", pair[0], pair[1])
	for axis in ["yaw", "pitch", "roll"]:
		config.set_value("tracking", "invert_" + axis, provider.get("invert_" + axis))
	config.set_value("crt", "scanlines", scanlines)
	config.set_value("crt", "mask", phosphor_mask)
	config.set_value("crt", "glow", phosphor_glow)
	for field in world.picture.all_fields(): config.set_value("picture", field[0], world.picture.values[field[0]])
	config.set_value("picture", "connection", world.picture.mode)
	config.set_value("picture", "keep_aspect", world.picture.keep_aspect)
	config.set_value("picture", "fit_mode", world.picture.fit_mode)
	config.set_value("picture", "aspect_override", world.picture.aspect_override)
	config.set_value("display_profiles","data",display_settings.data.duplicate(true))
	config.set_value("display_profiles","msaa",scene_msaa)
	config.set_value("display",flat_key(glasses_session()),flat_screen_saved)
	config.set_value("display",flat_key(not glasses_session()),flat_screen_other)
	config.set_value("display","flat_view_offered",flat_view_offered)
	config.set_value("display","flat_shape",flat_shape)
	config.set_value("room", "widescreen", world.widescreen)
	config.set_value("room", "cabinet", world.cabinet)
	config.set_value("screen_profiles", "pictures", screen_picture_profiles.duplicate(true))
	config.set_value("crt", "glass", glass_reflections)
	config.set_value("crt", "curvature", screen_curvature)
	return config

func save_settings() -> bool:
	display_settings.commit()
	display_settings.save_view()
	remember_screen_baseline()
	if is_instance_valid(music) and music.save_resume()!=OK: return false
	var config := capture_settings()
	display_settings.base_into(config)
	var error := SettingsStore.write("user://settings.cfg", config)
	if error != OK:
		show_notice("Settings could not be saved. Check free space and user-folder permissions.")
		return false
	return true
