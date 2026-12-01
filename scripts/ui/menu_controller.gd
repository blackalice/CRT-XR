extends PanelContainer
const GameTitle = preload("res://scripts/content/game_title.gd")
const MenuSkin = preload("res://scripts/ui/menu_theme.gd")
const NAV_CLICK = preload("res://assets/audio/menu-click.mp3")
const Row = preload("res://scripts/ui/setting_row.gd")
const LibraryCard = preload("res://scripts/ui/library_card.gd")
const GameRow = preload("res://scripts/ui/library_game_row.gd")
const MusicIcon = preload("res://scripts/ui/music_transport_icon.gd")
const LcdReadout = preload("res://scripts/ui/lcd_readout.gd")
const MusicTimeline = preload("res://scripts/ui/music_timeline.gd")
const ActionRow = preload("res://scripts/ui/action_row.gd")
const Catalog = preload("res://scripts/ui/menu_catalog.gd")
const Library = preload("res://scripts/ui/rom_library.gd")
const RomIndex = preload("res://scripts/content/rom_index.gd")
const ResumePreview = preload("res://scripts/ui/resume_preview.gd")
const Confirmation = preload("res://scripts/ui/confirmation_panel.gd")
const LocationBar = preload("res://scripts/ui/location_bar.gd")
const InputGlyph = preload("res://scripts/ui/input_glyph.gd")
const GlyphText = preload("res://scripts/ui/glyph_text.gd")
const RowIcon = preload("res://scripts/ui/row_icon.gd")
const HomeTile = preload("res://scripts/ui/home_tile.gd")
## Home and Pause tiles: three 278 px columns across the 852 px reading area, 9 px apart.
const TILE_GAP := 9
const QUICK_WIDTH := 278
## Page builders and actions, one helper per area; each reaches the menu and host.
var state_previews := preload("res://scripts/emulation/state_previews.gd").new()
var preparing_pause := false
var pause_cache := {}
var pause_cache_owner: Control

func prepare_pause() -> void:
	if visible or preparing_pause: return
	preparing_pause = true
	while host.loading_game or host.emulator.transition_busy:
		await get_tree().process_frame
		if visible:
			preparing_pause = false
			return
	var previous_mode := mode
	var previous_preview := preview
	var previous_selection := selected_id
	var previous_revision := layout_revision
	mode = "pause"
	preview = false
	await _render(true)
	if not visible and layout_revision == previous_revision + 1:
		mode = previous_mode
		preview = previous_preview
		selected_id = previous_selection
	preparing_pause = false

func pause_row_shape(definition: Dictionary) -> Dictionary:
	var shape := {}
	# A picture is pushed into the reused row (see _render), so a fresh one never forces a rebuild.
	for key in definition:
		if key in ["label", "disabled", "disabled_reason", "value", "help", "nav_row", "nav_col", "tile_index", "tile_count", "tile_columns", "thumbnail"] or typeof(definition[key]) == TYPE_CALLABLE: continue
		shape[key] = definition[key]
	if definition.get("layout", "") == "transport" and definition.get("icon", "") in ["play", "pause"]: shape["icon"] = "play_pause"
	return shape

func pause_style() -> Array:
	return [host.menu_large_text, host.menu_high_contrast, input_kind]

func pause_shape(definitions: Array) -> String:
	return JSON.stringify([definitions.map(pause_row_shape), pause_style()])

func cache_owner() -> Control:
	if not is_instance_valid(pause_cache_owner):
		pause_cache_owner = Control.new()
		pause_cache_owner.hide()
		pause_cache_owner.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(pause_cache_owner)
	return pause_cache_owner

func park_layout() -> void:
	cache_owner()
	for child in column.get_children():
		column.remove_child(child)
		if child in pause_cache.get("children", []): pause_cache_owner.add_child(child)
		else: child.queue_free()

## The pinned Actions of Home and Pause are cached with the page, so they are parked
## rather than freed; a page without them frees whatever else is pinned.
func park_pinned() -> void:
	cache_owner()
	for child in pinned.get_children():
		pinned.remove_child(child)
		if child in pause_cache.get("pinned", []): pause_cache_owner.add_child(child)
		else: child.queue_free()

func discard_pause_cache() -> void:
	for child in pause_cache.get("children", []) + pause_cache.get("pinned", []):
		if is_instance_valid(child):
			if child.get_parent() != null: child.get_parent().remove_child(child)
			child.queue_free()
	pause_cache = {}

var backdrop: ColorRect
var reading_shade: ColorRect
var reading_frame: MarginContainer
var help_frame: PanelContainer
var help_slot: Control
var subtitle_row: HBoxContainer
## The editing scope strip, in place of the context line on scoped tabs (Picture,
## Games): "EDITING  This game · All SNES games · Game defaults", changed with
## View (Select) or S. Its pills are rebuilt only when their choices change.
var scope_strip: HBoxContainer
var scope_pills: HBoxContainer
var scope_shown := ""
## Settings' category rail is 68 px of icons; L1/R1 (Q/E) open it into a labelled
## 330 px drawer that steps one category per press and closes by itself once
## DRAWER_TIME passes without another press. A closes it at once. While it is
## open it owns the controller, and the page behind it is dimmed.
const DRAWER_TIME := 1.2
const RAIL_WIDTH := 68
const DRAWER_WIDTH := 330
## The rail, the tab bar and the page below it share this height (canvas y 104 to 613).
const RAIL_HEIGHT := 509
## The title row's height on every page.
const HEADER_HEIGHT := 56
var drawer_open := false
## Seconds left before the open drawer closes: the one restartable timer.
var drawer_time := 0.0
var rail_slot: Control
var drawer_dim: ColorRect
var category_header: HBoxContainer
var category_title_box: Control
var category_keys: Array[Label] = []
var layout_box: VBoxContainer
var top_row: HBoxContainer
var page_box: VBoxContainer
var page_row: HBoxContainer
var settings_gap: Control
## The Settings help panel beside the rows: the focused setting's name, its help
## and where its value comes from.
var info_panel: PanelContainer
var info_title: Label
var info_slot: Control
var info_text: Control
var info_notice: Label
var info_from: Label
var info_source: Label
var info_key := ""
## Where the changed-settings list (Start, or F) was opened from.
var changed_origin: Dictionary = {}
var scan_icon: Control
## Each category's icon in the sidebar, by CATEGORIES order.
const CATEGORY_ICONS := ["fit","tv","audio","lamp","gamepad","save","help","sliders","play","sliders","gear"]
var pictures := preload("res://scripts/ui/menu_pictures.gd").new()
var looks := preload("res://scripts/ui/menu_looks.gd").new()
var videos := preload("res://scripts/ui/menu_videos.gd").new()
var plugins := preload("res://scripts/ui/menu_plugins.gd").new()
var plugin_settings := preload("res://scripts/ui/menu_plugin_settings.gd").new()
var this_game := preload("res://scripts/ui/menu_this_game.gd").new()
var music := preload("res://scripts/ui/menu_music.gd").new()
var games := preload("res://scripts/ui/menu_games.gd").new()
var play := preload("res://scripts/ui/menu_play.gd").new()
var keys := preload("res://scripts/ui/menu_keys.gd").new()
var controls := preload("res://scripts/ui/menu_controls.gd").new()
var welcome := preload("res://scripts/ui/menu_welcome.gd").new()
var activity := preload("res://scripts/ui/menu_activity.gd").new()
var storage_page := preload("res://scripts/ui/menu_storage.gd").new()
var achievements_page := preload("res://scripts/ui/menu_achievements.gd").new()
var sources := preload("res://scripts/ui/menu_sources.gd").new()
## File screens share one structure: where you are (the location bar), what
## you can do here (THIS FOLDER), what is inside (CONTENTS) and other places
## (GO TO). Section names are shown as small headers between rows.
const SECTION_HERE := "THIS FOLDER"
const SECTION_INSIDE := "CONTENTS"
const SECTION_PLACES := "GO TO"
const StatusLine = preload("res://scripts/ui/status_line.gd")
const HelpArticle = preload("res://scripts/ui/help_article.gd")
## Confirmation answers shown in the danger colour.
const DESTRUCTIVE := ["Exit","Delete","Forget","Remove","Reset","Overwrite","Stop","Replace"]
var location_bar: PanelContainer
## Category IDs are stable (navigation memory, shortcuts, tests); the sidebar
## shows SETTINGS_ORDER. Controls (4), Saved setups (5) and Quick settings (7)
## live inside other categories now and stay as hidden aliases.
const CATEGORIES := ["View & glasses","Picture","Sound","Room","Controls","Saved setups","Scenes & help","Quick settings","Videos","Menu & access","Games"]
const SETTINGS_ORDER := [0, 1, 3, 2, 10, 8, 9, 6]
const HIDDEN_CATEGORIES := [4, 5, 7]
var host
var catalog := Catalog.new()
var library := Library.new()
var rom_index := RomIndex.new()
var mode := "pause"
## Settings opens on View the first time, then wherever you last were. (Quick
## settings is no longer a category: its everyday controls sit on the pause menu.)
var category := 0
## The quick tile being adjusted, if any; it survives a re-render (Room rebuilds the menu).
var editing_id := ""
const EVERYDAY := 7
var subsection := 0
var sections: Dictionary = {}
var settings_origin: Dictionary = {}
var memory: Dictionary = {}
var selected_id := ""
var items: Array = []
var rows: Array = []
var preview := false
var input_kind := initial_input_kind()
var deck_controls := is_steam_deck()
var search_query := ""
var search_field: LineEdit
var back_button: Button
var back_glyph: Control
## The category and section shortcuts as drawn controls, shown instead of the
## key chips while a controller is in use.
var category_pad_hint: Control
var section_pad_hint: Control
var preview_glyph: Control
var preview_button: Button
var section_hint: Label
var tab_position: Label
## The settings tab being shown, as built for this render.
var current_page: Dictionary = {}
var heading: Label
var heading_symbol: TextureRect
var subtitle: Label
var help_label: Control
var hints: HFlowContainer
var exit_footer: Button
## The view chip beside Exit on Home and the pause menu: shows Flat view or Room view (Y switches; a click does too).
var flat_footer: Button
## A footer button has the selection (Down past the last row); footer_flat says
## it is Flat view rather than Exit. Left and right move between them.
var exit_selected := false
var footer_flat := false
## The chip beside the clock: shown while a job is under way or needs you
## (jobs.gd), and opens Activity. Up from the top row of Home or the pause menu
## selects it; a pointer can click it anywhere.
var activity_chip: Button
var chip_selected := false
var chip_connected := false
## "While you played" was on screen: its notices are cleared when the menu closes.
var held_seen := false
var error_label: Control
var body: HBoxContainer
var sidebar: VBoxContainer
var sidebar_panel: PanelContainer
var section_rule: ColorRect
var section_bar: HBoxContainer
var section_tabs: HBoxContainer
var section_block: VBoxContainer
var section_scroll: ScrollContainer
## How far a tab's underline reaches below its text to sit on the baseline rule.
const SECTION_UNDERLINE_REACH := 8
var scroll: ScrollContainer
var column: VBoxContainer
var compact: Label
## Rows that stay put below a scrolling page, such as first-run setup's Next.
var pinned: VBoxContainer
## First-run setup's six step marks, beside the subtitle.
var step_marks: HBoxContainer
var confirm_panel: PanelContainer
var music_heading: Label
## The Now playing deck's second line, and what fills both lines.
var deck_detail: Label
var deck_text: Callable
var rename_field: LineEdit
var sidebar_buttons: Array[Button] = []
var direction := Vector2i.ZERO
var repeat_remaining := 0.0
var stick := Vector2.ZERO
var stick_blocked := false
var dpad: Dictionary = {}
var held: Dictionary = {}
var blocked: Dictionary = {}
var triggers: Dictionary = {}
var device := -1
var default_armed := false
var rendering := false
var layout_revision := 0
## Frames a re-rendered page needs to settle (wrapped text, then the saved
## scroll); main holds the menu's last finished picture for that long.
const SETTLE_FRAMES := 3
var hold_frames := 0
var selecting := false
var scan_refresh_elapsed := 0.0
var scan_revision := -1
var scan_preferred_id := ""
var refresh_elapsed := 0.0
var notification := ""
var notification_time := 0.0
var notification_context := ""
var status_title := "Choose a game"
var status_detail := "Open a game from your library, or adjust the test signal."
var confirmation: Dictionary = {}
var return_state: Dictionary = {}
var draft_names: Dictionary = {}
var rename_preset := -1
## The look being renamed ("" when none).
var rename_look := ""
## Your own room being looked at or renamed (-1 when none).
var my_room := -1
var rename_room := -1
var status_line: Control
var help_title := ""
var help_copy := ""
var help_origin: Dictionary = {}
var entry_initialized := false
var sound_player: AudioStreamPlayer
var focus_tween: Tween
var boot: Control
var screensaver: Control
## Seconds the open menu has gone without input; the screensaver starts after
## host.menu_screensaver_delay of them.
var idle_time := 0.0

static func is_steam_deck() -> bool:
	if OS.get_name()!="Linux": return false
	if OS.get_environment("SteamDeck")=="1": return true
	# Works in Desktop Mode too, where Steam's environment flag may be absent.
	# Read one line: reading this sysfs file whole can return stray bytes after
	# the name, so the comparison failed at random in Desktop Mode.
	var dmi := FileAccess.open("/sys/devices/virtual/dmi/id/product_name", FileAccess.READ)
	var product := dmi.get_line().strip_edges() if dmi != null else ""
	return product in ["Jupiter", "Galileo", "Steam Deck"]

static func initial_input_kind() -> String:
	return "controller" if is_steam_deck() else "keyboard"

static func boot_cancel_pressed(event: InputEvent) -> bool:
	return preload("res://scripts/ui/menu_boot.gd").cancel_pressed(event)

func begin_boot() -> void:
	if is_instance_valid(boot): return
	if host.menu_reduced_motion or host.menu_high_contrast: return
	boot = preload("res://scripts/ui/menu_boot.gd").new()
	boot.menu = self
	add_child(boot)

func screensaver_allowed() -> bool:
	# Not over first-run setup, the boot sequence, typing or a preview of the picture.
	if not host.menu_screensaver or not visible or preview or mode == "welcome": return false
	if is_instance_valid(boot) and boot.active: return false
	var focus := get_viewport().gui_get_focus_owner()
	return not (focus is LineEdit)

func begin_screensaver() -> void:
	if is_instance_valid(screensaver): return
	screensaver = preload("res://scripts/ui/menu_screensaver.gd").new()
	screensaver.menu = self
	add_child(screensaver)

func end_screensaver() -> void:
	idle_time = 0.0
	if not is_instance_valid(screensaver): return
	screensaver.finish()
	screensaver = null
	clear_input()

static func wakes(event: InputEvent) -> bool:
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton: return event.pressed
	if event is InputEventJoypadMotion: return absf(event.axis_value) > .35
	if event is InputEventMouseMotion: return event.relative.length() > 2.0
	return false

## Any input counts as activity; while the screensaver is up it only wakes the
## menu, so the press that brings the page back does not also act on it.
func idle_input(event: InputEvent) -> bool:
	if not wakes(event): return false
	idle_time = 0.0
	if not is_instance_valid(screensaver): return false
	end_screensaver()
	return true


func _ready() -> void:
	add_child(state_previews)
	state_previews.ready_for.connect(func(path):
		if not visible: return
		if items.any(func(item): return item.get("thumbnail_path", "") == path) or (mode == "launch" and host.emulator.auto_path_for(games.launch_path) == path) or (mode == "confirm" and confirmation.get("preview", "") == path): refresh())
	for helper in [pictures,looks,videos,plugins,plugin_settings,this_game,music,games,play,keys,controls,welcome,activity,storage_page,sources,achievements_page]: helper.host=host; helper.menu=self
	# The menu stops processing once hidden, so the screensaver is put away here.
	visibility_changed.connect(func(): if not visible: end_screensaver(); end_drawer())
	theme = MenuSkin.create()
	host.box_art.art_ready.connect(thumbnail_arrived)
	sound_player=AudioStreamPlayer.new(); sound_player.volume_db=-28; add_child(sound_player)
	position = Vector2(36,28)
	size = Vector2(888,664)
	catalog.host = host; catalog.menu = self
	library.default_dir = host.default_rom_dir
	# The space backdrop fills the whole panel; the page sits inside its frame.
	backdrop=MenuSkin.space_backdrop(); add_child(backdrop)
	reading_shade = ColorRect.new()
	reading_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reading_shade.color = Color(0.0, 0.025, 0.08, 0.82)
	reading_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(reading_shade)
	var frame := MarginContainer.new()
	reading_frame=frame
	var centred := CenterContainer.new()
	add_child(centred)
	frame.custom_minimum_size=Vector2(888,664)
	# The page gets the height: slim margins top and bottom, wider at the sides.
	for side in ["left","right"]: frame.add_theme_constant_override("margin_"+side,18)
	for side in ["top","bottom"]: frame.add_theme_constant_override("margin_"+side,12)
	centred.add_child(frame)
	var layout := VBoxContainer.new()
	layout_box = layout
	layout.add_theme_constant_override("separation",6)
	frame.add_child(layout)
	var top := HBoxContainer.new()
	top_row = top
	layout.add_child(top)
	heading_symbol = TextureRect.new()
	heading_symbol.texture = preload("res://assets/branding/menu-symbol.png")
	heading_symbol.custom_minimum_size = Vector2(64, 32)
	heading_symbol.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	heading_symbol.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	heading_symbol.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# The top inset shifts the centred mark down one pixel-grid cell.
	var symbol_inset := MarginContainer.new()
	symbol_inset.add_theme_constant_override("margin_top", 4)
	symbol_inset.add_child(heading_symbol)
	top.add_child(symbol_inset)
	heading = Label.new(); heading.text = "CRT XR"
	heading.add_theme_font_size_override("font_size",32)
	MenuSkin.weigh(heading,MenuSkin.BOLD)
	# Chrome lettering with a dark outline and a one-cell drop shadow.
	heading.add_theme_color_override("font_color",Color.WHITE)
	heading.add_theme_color_override("font_outline_color",Color("000418"))
	heading.add_theme_constant_override("outline_size",6)
	heading.add_theme_color_override("font_shadow_color",Color("000418"))
	heading.add_theme_constant_override("shadow_offset_x",3); heading.add_theme_constant_override("shadow_offset_y",3)
	var chrome := ShaderMaterial.new(); chrome.shader=preload("res://shaders/menu_chrome.gdshader"); heading.material=chrome
	heading.resized.connect(func(): chrome.set_shader_parameter("height",heading.size.y))
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A long game title shortens with an ellipsis instead of widening the panel
	# past its edge (with the Deck's battery beside it, it did).
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top.add_child(heading)
	back_button = Button.new(); back_button.text = "Back  [B]"
	back_button.focus_mode = Control.FOCUS_NONE
	back_button.pressed.connect(back)
	status_line = StatusLine.new(); status_line.host = host
	activity_chip = Button.new(); activity_chip.name = "ActivityChip"
	activity_chip.focus_mode = Control.FOCUS_NONE
	activity_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	activity_chip.add_theme_font_size_override("font_size", 18)
	activity_chip.pressed.connect(func(): activity.open())
	activity_chip.hide()
	top.add_child(activity_chip)
	top.add_child(status_line)
	top.add_child(back_button)
	back_button.flat=true; back_button.add_theme_font_size_override("font_size",16); MenuSkin.weigh(back_button,MenuSkin.REGULAR)
	back_glyph=InputGlyph.new("B", 30.0); top.add_child(back_glyph)
	subtitle = Label.new()
	subtitle.add_theme_color_override("font_color",MenuSkin.MUTED)
	subtitle.add_theme_font_size_override("font_size",20)
	subtitle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	subtitle_row = HBoxContainer.new(); subtitle_row.add_theme_constant_override("separation",8)
	scan_icon = RowIcon.new("scan", MenuSkin.AMBER); scan_icon.hide()
	subtitle_row.add_child(scan_icon); subtitle_row.add_child(subtitle)
	step_marks = HBoxContainer.new(); step_marks.add_theme_constant_override("separation",4)
	step_marks.size_flags_vertical = Control.SIZE_SHRINK_CENTER; step_marks.hide()
	subtitle_row.add_child(step_marks)
	scope_strip = HBoxContainer.new(); scope_strip.name = "ScopeStrip"; scope_strip.add_theme_constant_override("separation",8); scope_strip.hide()
	scope_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scope_title := Label.new(); scope_title.text = "EDITING"
	scope_title.add_theme_font_size_override("font_size",14); scope_title.add_theme_color_override("font_color",MenuSkin.MUTED)
	scope_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER; MenuSkin.weigh(scope_title,MenuSkin.BOLD); MenuSkin.shadow(scope_title)
	scope_strip.add_child(scope_title)
	scope_pills = HBoxContainer.new(); scope_pills.add_theme_constant_override("separation",6)
	scope_pills.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scope_strip.add_child(scope_pills)
	# On Settings the strip is a bar the width of the page; View sits at its right end.
	var scope_gap := Control.new(); scope_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scope_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope_strip.add_child(scope_gap)
	var scope_key := key_hint(); scope_key.name = "ScopeKey"; scope_key.text = "S"; scope_key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scope_strip.add_child(scope_key)
	var scope_glyph := InputGlyph.new("back", 26.0); scope_glyph.name = "ScopeGlyph"; scope_glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scope_strip.add_child(scope_glyph)
	var scope_edge := Control.new(); scope_edge.custom_minimum_size.x = 6; scope_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope_strip.add_child(scope_edge)
	scope_strip.move_child(scope_title, 0)
	var scope_pad := Control.new(); scope_pad.custom_minimum_size.x = 4; scope_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope_strip.add_child(scope_pad); scope_strip.move_child(scope_pad, 0)
	subtitle_row.add_child(scope_strip)
	subtitle_row.draw.connect(draw_scope_bar)
	layout.add_child(subtitle_row)
	location_bar=LocationBar.new(); location_bar.hide(); layout.add_child(location_bar)
	# Messages name controls in braces ("press {R1}"): drawn as the same glyphs as the hints.
	error_label = GlyphText.new("", 20, Color("ffb59c"))
	error_label.controller=input_kind=="controller"
	error_label.lead_icon = "warn"
	layout.add_child(error_label); error_label.hide()
	confirm_panel = Confirmation.new()
	layout.add_child(confirm_panel); confirm_panel.hide()
	rename_field = LineEdit.new()
	rename_field.max_length = 32
	rename_field.placeholder_text = "Name · Use on-screen keys or type"
	rename_field.text_submitted.connect(func(_text):
		if mode=="folder_path": games.submit_folder_path()
		elif mode=="radio_url": music.save_radio_url()
		else: save_draft_name())
	# Typing on a physical keyboard counts as an edit too (and updates live searches).
	rename_field.text_changed.connect(func(_text): keys.changed())
	layout.add_child(rename_field); rename_field.hide()
	body = HBoxContainer.new()
	body.add_theme_constant_override("separation",16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(body)
	# Categories sit on their own surface so they read apart from the page: a 68 px
	# rail of icons that opens into a labelled drawer over the page (see DRAWER_TIME).
	rail_slot = Control.new()
	rail_slot.custom_minimum_size = Vector2(RAIL_WIDTH, RAIL_HEIGHT)
	rail_slot.z_index = 1
	rail_slot.resized.connect(layout_rail)
	body.add_child(rail_slot)
	drawer_dim = ColorRect.new(); drawer_dim.color = Color(0.0, 0.02, 0.08, 0.6); drawer_dim.hide()
	drawer_dim.gui_input.connect(func(event): if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT: close_drawer())
	rail_slot.add_child(drawer_dim)
	sidebar_panel = PanelContainer.new()
	var rail_panel := MenuSkin.box(Color("000c30"),Color("2c4a90"),2,0)
	rail_panel.content_margin_left = 2; rail_panel.content_margin_right = 2; rail_panel.content_margin_top = 6; rail_panel.content_margin_bottom = 2
	sidebar_panel.add_theme_stylebox_override("panel",rail_panel)
	rail_slot.add_child(sidebar_panel)
	sidebar = VBoxContainer.new()
	sidebar.add_theme_constant_override("separation",8)
	sidebar_panel.add_child(sidebar)
	# The shoulder badges head the rail; the drawer adds its name to their left.
	category_header = HBoxContainer.new(); category_header.custom_minimum_size.y=34
	category_header.add_theme_constant_override("separation",0)
	category_header.alignment = BoxContainer.ALIGNMENT_CENTER
	var category_title := Label.new(); category_title.text="CATEGORIES"
	category_title.add_theme_font_size_override("font_size",18); category_title.add_theme_color_override("font_color",MenuSkin.TEXT)
	MenuSkin.shadow(category_title)
	category_title.size_flags_horizontal=Control.SIZE_EXPAND_FILL; category_title.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	var title_margin := MarginContainer.new(); title_margin.add_theme_constant_override("margin_left",10)
	title_margin.size_flags_horizontal=Control.SIZE_EXPAND_FILL; title_margin.add_child(category_title); category_header.add_child(title_margin)
	title_margin.hide(); category_title_box = title_margin
	var category_badges := HBoxContainer.new(); category_badges.add_theme_constant_override("separation",2)
	category_badges.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	# A keyboard shows Q and E as two chips in the badges' place.
	for key_name in ["Q","E"]:
		var chip := key_hint(); chip.name="CategoryHint"+key_name; chip.text=key_name; chip.size_flags_vertical=Control.SIZE_SHRINK_CENTER
		category_keys.append(chip); category_badges.add_child(chip)
	category_pad_hint=badge_pair("L1","R1"); category_pad_hint.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	category_badges.add_child(category_pad_hint)
	var badge_margin := MarginContainer.new(); badge_margin.add_theme_constant_override("margin_right",6); badge_margin.add_child(category_badges)
	category_header.add_child(badge_margin); sidebar.add_child(category_header)
	for i in range(CATEGORIES.size()):
		var index := i
		var button := Button.new()
		# Button does not draw font shadows, so its caption is a Label (shown by the
		# drawer); the rail is the icon alone, named by its tooltip.
		button.text = ""
		button.tooltip_text = CATEGORIES[i]
		var caption := Label.new(); caption.name="CategoryCaption"; caption.text=CATEGORIES[i]
		caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		caption.offset_left=56; caption.offset_right=-10
		caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		caption.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS; caption.clip_text=true
		caption.add_theme_font_size_override("font_size",20); MenuSkin.shadow(caption)
		caption.mouse_filter=Control.MOUSE_FILTER_IGNORE; caption.hide(); button.add_child(caption)
		button.custom_minimum_size.y = 48
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.icon = RowIcon.doubled(CATEGORY_ICONS[i])
		button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		button.add_theme_color_override("icon_normal_color",MenuSkin.MUTED)
		for state in ["icon_hover_color","icon_pressed_color","icon_focus_color","icon_hover_pressed_color"]: button.add_theme_color_override(state,MenuSkin.TEXT)
		for style in ["normal","pressed"]: button.add_theme_stylebox_override(style,rail_box())
		button.add_theme_stylebox_override("hover",rail_box(false,true))
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func(): pick_category(index))
		sidebar.add_child(button); sidebar_buttons.append(button)
	# Keep category IDs stable while putting the everyday route first.
	sidebar.move_child(sidebar_buttons[7],1)
	for hidden_category in HIDDEN_CATEGORIES: sidebar_buttons[hidden_category].hide()
	for i in range(SETTINGS_ORDER.size()):
		sidebar.move_child(sidebar_buttons[SETTINGS_ORDER[i]], i + 1)
	var content := VBoxContainer.new()
	page_box = content
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation",8)
	body.add_child(content)
	# Bar and baseline rule sit flush in one block so a tab's underline can land on
	# the rule while the tabs themselves live in a clipping scroll strip.
	section_block = VBoxContainer.new()
	section_block.add_theme_constant_override("separation",0)
	content.add_child(section_block)
	section_bar = HBoxContainer.new()
	section_bar.add_theme_constant_override("separation",6)
	section_block.add_child(section_bar)
	# Tabs keep their size; when a category has more than fits, the strip scrolls
	# sideways to keep the chosen tab in view instead of widening the page.
	section_scroll = ScrollContainer.new()
	section_scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	section_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
	section_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	section_scroll.follow_focus=false
	section_bar.add_child(section_scroll)
	var tabs_margin := MarginContainer.new()
	tabs_margin.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	tabs_margin.add_theme_constant_override("margin_bottom",SECTION_UNDERLINE_REACH)
	section_scroll.add_child(tabs_margin)
	section_tabs = HBoxContainer.new()
	section_tabs.add_theme_constant_override("separation",8)
	tabs_margin.add_child(section_tabs)
	# "2 / 4": where this tab sits, so tabs past the strip's edge are never a surprise.
	tab_position=Label.new(); tab_position.name="TabPosition"
	tab_position.add_theme_font_size_override("font_size",14); tab_position.add_theme_color_override("font_color",MenuSkin.MUTED)
	tab_position.size_flags_vertical=Control.SIZE_SHRINK_CENTER; MenuSkin.shadow(tab_position)
	section_bar.add_child(tab_position)
	section_hint=key_hint(); section_hint.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	section_hint.tooltip_text="Previous / next section"
	section_bar.add_child(section_hint)
	section_pad_hint=badge_pair("L2","R2"); section_pad_hint.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	section_bar.add_child(section_pad_hint)
	# A baseline under the tabs; the chosen tab's underline sits on it.
	section_rule=ColorRect.new(); section_rule.color=Color("3a3f46"); section_rule.custom_minimum_size.y=1
	section_rule.mouse_filter=Control.MOUSE_FILTER_IGNORE; section_block.add_child(section_rule)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Always leave room for the scrollbar. With AUTO, a page whose wrapped rows sit
	# right at the visible height can flip forever: the bar narrows the rows, a
	# label wraps and the page grows, the bar goes, the label unwraps. Linux font
	# metrics hit that on Room → Videos and flooded the message queue until crash.
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.follow_focus = false
	search_field=LineEdit.new()
	search_field.placeholder_text="Search games…  (Ctrl+F)"
	search_field.text_changed.connect(update_search)
	content.add_child(search_field); search_field.hide()
	# The rows and, on Settings, the help panel beside them.
	page_row = HBoxContainer.new()
	page_row.add_theme_constant_override("separation",9)
	page_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(page_row)
	var scroll_frame := Control.new()
	scroll_frame.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll_frame.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	page_row.add_child(scroll_frame)
	build_info_panel()
	scroll_frame.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var edges := preload("res://scripts/ui/scroll_edges.gd").new()
	edges.scroll=scroll
	edges.panel=self
	scroll_frame.add_child(edges)
	edges.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pointer := preload("res://scripts/ui/menu_pointer.gd").new()
	pointer.menu=self; pointer.scroll=scroll
	scroll_frame.add_child(pointer)
	column = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",6)
	scroll.add_child(column)
	compact = Label.new()
	compact.add_theme_font_size_override("font_size",24); MenuSkin.weigh(compact,MenuSkin.SEMIBOLD)
	compact.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	compact.add_theme_color_override("font_color",MenuSkin.AMBER)
	layout.add_child(compact); compact.hide()
	pinned = VBoxContainer.new(); pinned.add_theme_constant_override("separation",6)
	layout.add_child(pinned); pinned.hide()
	help_label = GlyphText.new("", 20, Color("09132b"))
	help_label.controller=input_kind=="controller"
	help_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	# Help sits in a framed message window, as console menus put their text.
	help_frame = PanelContainer.new()
	var window := MenuSkin.box(Color("c5d7ff"),Color("3858a0"),2,0)
	window.content_margin_left=14; window.content_margin_right=14; window.content_margin_top=6; window.content_margin_bottom=6
	help_frame.add_theme_stylebox_override("panel",window)
	# A minimum on the text itself still grows when a long explanation wraps.
	# Keep text inside a fixed slot so selection cannot resize the page.
	help_slot=Control.new();help_slot.custom_minimum_size.y=64;help_slot.clip_contents=true
	help_slot.add_child(help_label);help_frame.add_child(help_slot)
	# On Settings the footer sits at the bottom of the page and this gap takes the slack.
	settings_gap = Control.new(); settings_gap.size_flags_vertical = Control.SIZE_EXPAND_FILL; settings_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE; settings_gap.hide()
	layout.add_child(settings_gap)
	layout.add_child(help_frame)
	hints = preload("res://scripts/ui/shortcut_footer.gd").new()
	hints.pressed.connect(footer_pressed)
	hints.add_theme_font_size_override("font_size",18)
	hints.add_theme_color_override("font_color",MenuSkin.MUTED)
	hints.custom_minimum_size.y=42
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	hints.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	footer.add_child(hints)
	flat_footer=Button.new()
	flat_footer.name="FlatView"
	flat_footer.icon=RowIcon.doubled("fit")
	flat_footer.add_theme_constant_override("icon_max_width",24)
	flat_footer.focus_mode=Control.FOCUS_NONE
	flat_footer.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	flat_footer.add_theme_font_size_override("font_size",18)
	flat_footer.add_theme_color_override("font_color",MenuSkin.TEXT)
	flat_footer.pressed.connect(toggle_flat_view)
	footer.add_child(flat_footer)
	exit_footer=Button.new()
	exit_footer.icon=RowIcon.doubled("exit")
	exit_footer.add_theme_constant_override("icon_max_width",24)
	exit_footer.focus_mode=Control.FOCUS_NONE
	exit_footer.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	exit_footer.add_theme_font_size_override("font_size",18)
	exit_footer.add_theme_color_override("font_color",MenuSkin.TEXT)
	exit_footer.add_theme_stylebox_override("normal",MenuSkin.box(Color("701c28"),Color("e87870"),2,6))
	exit_footer.add_theme_stylebox_override("hover",MenuSkin.box(Color("982830"),Color("ffc0a8"),2,6))
	exit_footer.pressed.connect(request_exit)
	footer.add_child(exit_footer)
	layout.add_child(footer)
	preview_button=Button.new(); preview_button.text="Adjust with preview"
	preview_button.focus_mode=Control.FOCUS_NONE
	preview_button.pressed.connect(toggle_preview)
	top.add_child(preview_button)
	preview_button.flat=true; preview_button.add_theme_font_size_override("font_size",16); MenuSkin.weigh(preview_button,MenuSkin.REGULAR)
	preview_glyph=InputGlyph.new("X", 30.0); top.add_child(preview_glyph)
	# The LCD clock is pinned to the right corner; context buttons change to its left.
	top.move_child(status_line,-1)
	top.add_theme_constant_override("separation",10)
	visibility_changed.connect(func(): set_process(visible))
	visibility_changed.connect(func():
		if visible or not held_seen: return
		held_seen = false
		if jobs() != null: jobs().clear_held())
	open_pause()
	hide()

## A category on the rail or in the drawer: the open one is lit with an amber left edge.
## The icon's left margin keeps it at the same x (and so the same place) in both.
func rail_box(chosen := false, hover := false) -> StyleBoxFlat:
	var style := MenuSkin.box(Color("1c3470") if chosen else (Color("102860") if hover else Color.TRANSPARENT),MenuSkin.AMBER,0,0)
	style.content_margin_left=16; style.content_margin_right=4
	style.content_margin_top=4; style.content_margin_bottom=4
	if chosen: style.border_width_left=3
	return style

## Two controller badges side by side (L1 R1, L2 R2), each drawn on its own as the
## Deck's design shows them, rather than one "L1 / R1" run of text.
func badge_pair(first: String, second: String, height := 26.0) -> HBoxContainer:
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation",2)
	pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for badge in [first, second]: pair.add_child(InputGlyph.new(badge, height))
	return pair

## Home and the game or video Pause menu share one layout (menu_play.gd).
func home_view() -> bool:
	return mode == "pause" and not preview

## Whether the Settings layout (rail, tabs, strip, rows and help panel) is on screen.
func settings_view() -> bool:
	return mode == "settings" and not preview

## The Settings help panel: pale blue like the old help window, with the focused
## setting's name over a rule, its help text, and its source at the bottom.
func build_info_panel() -> void:
	info_panel = PanelContainer.new()
	info_panel.custom_minimum_size.x = 234
	info_panel.hide()
	var window := MenuSkin.box(Color("c5d7ff"),Color("3858a0"),2,0)
	window.content_margin_left=12; window.content_margin_right=12; window.content_margin_top=8; window.content_margin_bottom=10
	info_panel.add_theme_stylebox_override("panel",window)
	var column_box := VBoxContainer.new(); column_box.add_theme_constant_override("separation",6)
	info_panel.add_child(column_box)
	info_title = Label.new(); info_title.add_theme_font_size_override("font_size",18)
	info_title.add_theme_color_override("font_color",Color("09132b")); info_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column_box.add_child(info_title)
	var rule := ColorRect.new(); rule.color = Color("8da3d6"); rule.custom_minimum_size.y = 1; rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column_box.add_child(rule)
	# The text keeps to its slot, so a long explanation never pushes the source out.
	info_slot = Control.new(); info_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL; info_slot.clip_contents = true
	info_text = GlyphText.new("", 20, Color("09132b"))
	info_text.controller = input_kind=="controller"
	info_text.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	info_slot.add_child(info_text); column_box.add_child(info_slot)
	info_notice = Label.new(); info_notice.add_theme_font_size_override("font_size",16); info_notice.add_theme_color_override("font_color",Color("5a3a00"))
	info_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; info_notice.hide()
	column_box.add_child(info_notice)
	var origin := VBoxContainer.new(); origin.name = "Origin"; origin.add_theme_constant_override("separation",0)
	info_from = Label.new(); info_from.add_theme_font_size_override("font_size",14); info_from.add_theme_color_override("font_color",Color("4a5f9a"))
	info_source = Label.new(); info_source.add_theme_font_size_override("font_size",20); info_source.add_theme_color_override("font_color",Color("09132b"))
	info_source.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	origin.add_child(info_from); origin.add_child(info_source); column_box.add_child(origin)
	page_row.add_child(info_panel)

## Draws the rail at its width: 68 px collapsed, or the open drawer over the page.
## Only the width and the labels change, so the icons never move.
func layout_rail() -> void:
	# The slot reports its first size while the rail is still being built.
	if sidebar_buttons.size() < CATEGORIES.size(): return
	sidebar_panel.position = Vector2.ZERO
	sidebar_panel.size = Vector2(DRAWER_WIDTH if drawer_open else RAIL_WIDTH, rail_slot.size.y)
	drawer_dim.position = Vector2.ZERO
	drawer_dim.size = Vector2(body.size.x, rail_slot.size.y)
	drawer_dim.visible = drawer_open
	category_title_box.visible = drawer_open
	category_header.alignment = BoxContainer.ALIGNMENT_BEGIN if drawer_open else BoxContainer.ALIGNMENT_CENTER
	category_header.get_child(1).add_theme_constant_override("margin_right", 6 if drawer_open else 0)
	for button in sidebar_buttons:
		var caption: Label = button.get_node("CategoryCaption")
		caption.visible = drawer_open
		caption.add_theme_font_size_override("font_size", 23 if host.menu_large_text else 20)

## Draws the editing strip's bar on Settings, the width of the page.
func draw_scope_bar() -> void:
	if not settings_view() or not scope_strip.visible: return
	var bar := Rect2(Vector2.ZERO, Vector2(subtitle_row.size.x, 36))
	subtitle_row.draw_rect(bar, Color("08153f"))
	subtitle_row.draw_rect(bar, Color("3858a0"), false, 1.0)

## Puts the chrome of the current screen in place: the Settings layout (rail,
## tabs over strip over rows and help, footer at the bottom) or the ordinary page.
func apply_settings_layout(on: bool) -> void:
	if not on: end_drawer()
	var home := home_view()
	# One header height on every page, so the title and clock never jump when a
	# page opens (Settings was 58, Home 56 and other pages their natural 48).
	top_row.custom_minimum_size.y = HEADER_HEIGHT
	body.add_theme_constant_override("separation", 9 if on else 16)
	# A canvas taller than 720 (Flat view on a 16:10 display) lengthens the page;
	# the rail, rows and help panel take that height like the other pages do.
	body.custom_minimum_size.y = RAIL_HEIGHT + extra_height() if on else 0
	body.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if on else Control.SIZE_EXPAND_FILL
	settings_gap.visible = on
	page_box.add_theme_constant_override("separation", 12 if on else 8)
	section_bar.custom_minimum_size.y = 39 if on else 0
	subtitle_row.custom_minimum_size.y = 38 if on else 0
	rail_slot.visible = on
	info_panel.visible = on
	# The page's scrollbar sits in the gap beside the rows, so they keep the full 532 px.
	scroll.offset_right = 10 if on or home else 0
	# The context line and strip sit between the tabs and the rows on Settings.
	var subtitle_home: Control = page_box if on else layout_box
	if subtitle_row.get_parent() != subtitle_home:
		subtitle_row.get_parent().remove_child(subtitle_row)
		subtitle_home.add_child(subtitle_row); subtitle_home.move_child(subtitle_row, 1)
	layout_rail()

## Steps the rail's category, opening the drawer if it is closed. Every press
## starts the closing timer again, so a run of presses keeps the drawer up.
func step_category(delta: int) -> void:
	if not settings_view(): return
	drawer_open = true
	drawer_time = DRAWER_TIME
	switch_category(delta)

## Closes the drawer and returns to the selected category's settings: its saved
## tab, focused row and scroll are restored by the render, as for any category.
func close_drawer(confirm := false) -> void:
	if not drawer_open: return
	end_drawer()
	remember(); clear_input()
	if confirm: play_menu_sound(true)
	render()

## Puts the drawer away without drawing anything; for leaving Settings, where the
## next screen draws itself.
func end_drawer() -> void:
	drawer_time = 0.0
	if not drawer_open: return
	drawer_open = false
	layout_rail()

## A rail icon or drawer row picked with the mouse: that category, and no drawer.
func pick_category(target: int) -> void:
	if not settings_view(): return
	end_drawer()
	if target == category: remember(); render(); return
	remember(); clear_input()
	sections[category] = subsection
	category = target
	subsection = int(sections.get(category,0))
	render()
	play_navigation_click()

## A small key chip, such as "Q / E", so shortcuts read apart from content.
func key_hint() -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size",14)
	label.add_theme_color_override("font_color",Color("c9cbce"))
	MenuSkin.weigh(label,MenuSkin.SEMIBOLD)
	var chip := MenuSkin.box(Color("000c30"),Color("3858a0"),2,0)
	chip.content_margin_left=8; chip.content_margin_right=8; chip.content_margin_top=2; chip.content_margin_bottom=2
	label.add_theme_stylebox_override("normal",chip)
	label.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
	return label

func state_key() -> String:
	match mode:
		"settings": return "settings:%d:%d" % [category,subsection]
		# Each help page keeps its own place; a new one opens at the top.
		"help": return "help:"+help_title
		"music_browser": return "music:%s:%d" % [music.music_dir,music.music_page]
		"videos": return "videos:%s:%d" % [videos.video_view_dir,videos.video_page]
		"video_folder": return "video_folder:"+videos.video_folder_dir
		"plugin", "plugin_text": return plugins.state_key()
		"browser": return "browser:"+library.current_dir
		"games": return "games:%s:%s:%d" % [host.default_rom_dir,games.library_system,games.game_page]
		"slot": return "slot:%d" % host.selected_profile
		"my_preset": return "my_preset:%d" % pictures.my_preset
		"look": return "look:" + looks.look
		"game_info": return "game_info:" + games.info_path
		"achievements": return "achievements:" + achievements_page.list_path
		"look_games": return "look_games:%s:%s:%d" % [looks.look, looks.choose_system, looks.choose_page]
		"my_room": return "my_room:%d" % my_room
		"plugin_settings": return "plugin_settings:" + plugin_settings.plugin_id
		"this_game": return "this_game:" + this_game.hash
		"states": return "states:%s" % play.states_saving
		"welcome": return "welcome:"+welcome.step
	return mode

func remember() -> void:
	if is_instance_valid(scroll): memory[state_key()] = {"id":selected_id,"scroll":scroll.scroll_vertical}

func refresh() -> void:
	if not is_instance_valid(column): return
	remember(); clear_input()
	if visible: render.call_deferred()

func open_pause() -> void:
	remember(); clear_input()
	settings_origin.clear()
	# Opening the menu starts from a clean slate: no half-finished edit or rename.
	editing_id = ""; rename_room = -1; rename_preset = -1; entry_initialized = false
	mode = "pause"; preview = false
	selected_id = "resume" if host.emulator.loaded or host.video.loaded else ("home.continue" if FileAccess.file_exists(host.last_game_path) else "home.library")
	memory[state_key()] = {"id":selected_id,"scroll":0}
	# The paused game's picture is drawn once, here, for the card at the top of the page.
	play.capture_pause_frame()
	render()

func open_settings() -> void:
	remember(); clear_input()
	settings_origin.clear(); end_drawer()
	mode = "settings"; preview = false
	subsection = int(sections.get(category,0))
	render()

## Settings from a game's pause menu: on Picture (This game) unless you were
## last in Picture or Games, which are about the game too.
func open_settings_for_game() -> void:
	if host.emulator.loaded and not category in [1, 10]:
		sections[category] = subsection
		category = 1
	open_settings()

## Activity shortcuts use section titles rather than fragile numeric offsets.
func open_settings_section(target: int, title: String) -> void:
	remember(); clear_input()
	if mode == "music_browser" and music.music_origin.get("mode") != "settings" or mode == "videos" and videos.video_origin.get("mode") != "settings":
		settings_origin = snapshot()
	end_drawer()
	mode = "settings"; preview = false; category = target
	var pages := catalog.pages(target)
	subsection = 0
	for i in range(pages.size()):
		if pages[i].title == title: subsection = i; break
	sections[category] = subsection
	render()

func switch_category(delta: int) -> void:
	if mode!="settings" or preview: return
	var previous := category
	remember(); clear_input()
	sections[category] = subsection
	# Step through the sidebar as it reads, not through the category ids.
	var order: Array = sidebar_buttons.filter(func(button): return button.visible)
	order.sort_custom(func(a, b): return a.get_index() < b.get_index())
	category = sidebar_buttons.find(order[posmod(order.find(sidebar_buttons[category])+delta,order.size())])
	subsection = int(sections.get(category,0))
	render()
	if category != previous: play_navigation_click()

## Scrolls the tab strip so the chosen tab, plus a little of its neighbours, is in
## view. Waits a frame because freshly built tabs have no layout yet.
func reveal_section_tab(tab: Control) -> void:
	await get_tree().process_frame
	if not is_instance_valid(tab) or not is_instance_valid(section_scroll): return
	var view := section_scroll.size.x
	var slack := 48.0
	var left := tab.position.x - slack
	var right := tab.position.x + tab.size.x + slack
	var scroll_x := float(section_scroll.scroll_horizontal)
	if left < scroll_x: scroll_x = left
	elif right > scroll_x + view: scroll_x = right - view
	section_scroll.scroll_horizontal = int(maxf(scroll_x, 0.0))

## A tab's look, shared by Settings' sections and the game and Achievements
## pages: the chosen one shaded with an amber underline.
func style_tab(tab: Button, chosen: bool) -> void:
	MenuSkin.weigh(tab,MenuSkin.SEMIBOLD if chosen else MenuSkin.REGULAR)
	var tab_style := MenuSkin.box(Color("142852") if chosen else Color.TRANSPARENT,MenuSkin.AMBER,0,6)
	tab_style.content_margin_left=18; tab_style.content_margin_right=18; tab_style.content_margin_top=1; tab_style.content_margin_bottom=1
	tab_style.set_corner_radius_all(0)
	# Reach down to the baseline rule so the underline sits on it.
	tab_style.expand_margin_bottom=SECTION_UNDERLINE_REACH
	if chosen: tab_style.border_width_bottom=3
	tab.add_theme_stylebox_override("normal",tab_style)
	tab.add_theme_stylebox_override("pressed",tab_style)
	var hover_style: StyleBoxFlat=tab_style.duplicate(); hover_style.bg_color=Color("102860")
	tab.add_theme_stylebox_override("hover",hover_style)
	tab.add_theme_color_override("font_color",MenuSkin.TEXT if chosen else MenuSkin.MUTED)

## A strip of tabs like Settings' own, for a page's panel: one line that scrolls
## sideways to keep the chosen tab in view, L1 / R1 at its ends with a pad,
## and "2 / 5" when there are more than fit. {bar, tabs, scroll, position}.
func tab_strip(titles: Array, chosen: int, pick: Callable, font_size := 17) -> Dictionary:
	var bar := HBoxContainer.new(); bar.add_theme_constant_override("separation",6)
	var pad: bool = input_kind=="controller" and titles.size()>1
	if pad: bar.add_child(InputGlyph.new("L1",24.0))
	var strip := ScrollContainer.new(); strip.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	strip.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER; strip.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	strip.follow_focus=false
	bar.add_child(strip)
	var margin := MarginContainer.new(); margin.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_bottom",SECTION_UNDERLINE_REACH); strip.add_child(margin)
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation",4); margin.add_child(row)
	var tabs: Array = []
	for i in range(titles.size()):
		var tab := Button.new(); tab.text=str(titles[i]); tab.focus_mode=Control.FOCUS_NONE
		tab.add_theme_font_size_override("font_size",font_size+(2 if host.menu_large_text else 0))
		style_tab(tab,i==chosen)
		var index := i
		tab.pressed.connect(func(): pick.call(index))
		row.add_child(tab); tabs.append(tab)
	var position := Label.new(); position.add_theme_font_size_override("font_size",14); position.add_theme_color_override("font_color",MenuSkin.MUTED)
	position.size_flags_vertical=Control.SIZE_SHRINK_CENTER; position.text="%d / %d" % [chosen+1,titles.size()]
	position.visible=titles.size()>1
	bar.add_child(position)
	if pad: bar.add_child(InputGlyph.new("R1",24.0))
	if chosen>=0 and chosen<tabs.size(): reveal_tab_in.call_deferred(strip,tabs[chosen])
	return {"bar":bar,"tabs":tabs,"scroll":strip,"position":position}

## Marks another tab chosen in a strip made by tab_strip(), and brings it into view.
func choose_tab(strip: Dictionary, chosen: int) -> void:
	for i in range(strip.tabs.size()): style_tab(strip.tabs[i],i==chosen)
	strip.position.text="%d / %d" % [chosen+1,strip.tabs.size()]
	reveal_tab_in(strip.scroll,strip.tabs[chosen])

## Scrolls a strip so this tab, with a little of its neighbours, is in view.
func reveal_tab_in(strip: ScrollContainer, tab: Control) -> void:
	await get_tree().process_frame
	if not is_instance_valid(tab) or not is_instance_valid(strip): return
	var view := strip.size.x
	var slack := 48.0
	var left := tab.position.x - slack
	var right := tab.position.x + tab.size.x + slack
	var scroll_x := float(strip.scroll_horizontal)
	if left < scroll_x: scroll_x = left
	elif right > scroll_x + view: scroll_x = right - view
	strip.scroll_horizontal = int(maxf(scroll_x, 0.0))

func switch_section(delta: int) -> void:
	if mode!="settings" or preview or drawer_open: return
	var next := posmod(subsection+delta,catalog.pages(category).size())
	if next == subsection: return
	remember(); clear_input()
	subsection = next
	sections[category] = subsection
	render()
	play_navigation_click()

## Every setting that differs from its default, across Settings, as a list that
## jumps to each one. The same test as the rows' changed-value dot.
func open_changed() -> void:
	if mode == "changed": back(); return
	if mode != "settings" or drawer_open: return
	remember(); clear_input()
	changed_origin = snapshot()
	preview = false
	mode = "changed"
	memory[state_key()] = {"id":"", "scroll":0}
	render()

func changed_items() -> Array:
	var result: Array = reach_changes()
	var playing_game: bool = not result.is_empty()
	var game_options := "core.%s.%s." % [host.emulator.system_id, host.emulator.rom_hash]
	for target in SETTINGS_ORDER:
		var pages: Array = catalog.pages(target)
		for index in range(pages.size()):
			var tab: Dictionary = pages[index]
			for row in tab.rows:
				if not row is Dictionary or not str(row.get("kind", "")) in ["number", "choice", "toggle"] or row.get("disabled", false): continue
				# During play, this game's picture and emulator options are in the This game group above.
				if playing_game and (row.has("picture_field") or str(row.get("id", "")).begins_with(game_options)): continue
				if not Row.differs(row): continue
				var where := "%s › %s" % [CATEGORIES[target], tab.title]
				var go_to := [target, index, str(row.id)]
				var item: Dictionary = catalog.action("changed." + str(row.id), str(row.label), func(): jump_to_setting(go_to[0], go_to[1], go_to[2]),
					"%s. Default: %s. {A} takes you there." % [where, Row.format_value(row, true, row.default)], false, Row.format_value(row))
				result.append(entry(item, where.to_upper()))
	if result.is_empty():
		result.append(catalog.unavailable(catalog.action("changed.none", "Nothing changed yet", func(): pass, "", true, ""), "Every setting is at its default."))
	return result

## During play, the changed list starts with what this game and its console's games
## do differently, each group with its own reset; everything else follows.
func reach_changes() -> Array:
	var emulator = host.emulator
	if not emulator.loaded or emulator.rom_hash.is_empty(): return []
	var rows: Array = []
	var console: String = emulator.system_id
	var short: String = this_game.console_name_of(console)
	var groups := [["This game", this_game.differences_of(emulator.rom_path, console, emulator.rom_hash), "changed.game"],
		["All %s games" % short, this_game.console_differences(console), "changed.console"]]
	for group in groups:
		var found: Array = group[1]
		if found.is_empty(): continue
		for index in range(found.size()):
			var item: Dictionary = found[index]
			var go: Array = item.go
			var row: Dictionary = catalog.action("%s.%d" % [group[2], index], str(item.label), func(): this_game.open_place(go),
				"%s.%s" % [item.detail, " {A} takes you there." if not go.is_empty() else ""], false, str(item.value))
			result_entry(rows, row, str(group[0]).to_upper())
		var reset: Dictionary
		if group[2] == "changed.game": reset = catalog.action("changed.game.reset", "Reset this game…", func(): this_game.open_playing(); this_game.confirm_reset(), "Its own settings go back to your %s and all-games settings." % short, false, "")
		else: reset = catalog.action("changed.console.reset", "Reset all %s games…" % short, func(): this_game.confirm_reset_console(console), "Their shared settings go back to your all-games settings; games with their own keep them.", false, "")
		reset["emphasis"] = "danger"
		result_entry(rows, reset, str(group[0]).to_upper())
	return rows

func result_entry(rows: Array, item: Dictionary, section: String) -> void:
	rows.append(entry(item, section))

## Where Settings was opened from (Music, Videos, Home…) while a setting picked
## from the Changed list is open: B goes back to the list, and leaving the list
## goes back there.
var changed_outer: Dictionary = {}

func jump_to_setting(target: int, index: int, id: String) -> void:
	end_drawer()
	changed_outer = settings_origin.duplicate()
	mode = "settings"; category = target; subsection = index; sections[target] = index
	settings_origin = {"mode": "changed", "category": changed_origin.get("category", category), "subsection": changed_origin.get("subsection", subsection)}
	memory[state_key()] = {"id":id, "scroll":0}
	clear_input(); render()

## The scope strip's choices on this tab ({} when it has none).
func current_scope() -> Dictionary:
	if mode != "settings" or preview: return {}
	return current_page.get("scope", {})

## Moves the editing scope along the strip (View / Select, or S), wrapping round.
func change_scope(delta: int) -> void:
	if drawer_open: return
	var scope := current_scope()
	if scope.is_empty() or scope.choices.size() < 2: return
	var next := posmod(int(scope.index) + delta, scope.choices.size())
	set_scope(next)

func set_scope(index: int) -> void:
	if drawer_open: return
	var scope := current_scope()
	if scope.is_empty() or index == int(scope.index): return
	remember(); clear_input()
	scope.set.call(index)
	play_navigation_click()
	notify("Editing " + str(scope.choices[index]))

## Draws the strip for this tab: amber for the scope being edited.
func refresh_scope_strip() -> void:
	subtitle_row.queue_redraw()
	var scope := current_scope()
	scope_strip.visible = not scope.is_empty()
	if scope.is_empty(): return
	var key := "%s|%d|%s" % [",".join(scope.choices), int(scope.index), input_kind]
	scope_strip.get_node("ScopeKey").visible = input_kind != "controller"
	scope_strip.get_node("ScopeGlyph").visible = input_kind == "controller" and scope.choices.size() > 1
	if scope_strip.get_node("ScopeKey").visible: scope_strip.get_node("ScopeKey").visible = scope.choices.size() > 1
	if key == scope_shown: return
	scope_shown = key
	for child in scope_pills.get_children(): scope_pills.remove_child(child); child.queue_free()
	for i in range(scope.choices.size()):
		var index := i
		var chosen: bool = i == int(scope.index)
		var pill := Button.new()
		pill.name = "Scope%d" % i
		pill.text = str(scope.choices[i])
		pill.focus_mode = Control.FOCUS_NONE
		pill.add_theme_font_size_override("font_size", 16)
		MenuSkin.weigh(pill, MenuSkin.SEMIBOLD if chosen else MenuSkin.REGULAR)
		var style := MenuSkin.box(MenuSkin.AMBER if chosen else Color("0c1840"), MenuSkin.AMBER if chosen else Color("3858a0"), 1, 0)
		style.content_margin_left = 10; style.content_margin_right = 10; style.content_margin_top = 1; style.content_margin_bottom = 1
		for state in ["normal", "pressed", "hover", "hover_pressed"]: pill.add_theme_stylebox_override(state, style)
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			pill.add_theme_color_override(state, Color("1a1405") if chosen else MenuSkin.TEXT)
		pill.pressed.connect(func(): set_scope(index))
		scope_pills.add_child(pill)

## True when even the smallest size didn't fit and the heading trims the name.
var heading_trimmed := false

func fit_heading() -> void:
	heading_trimmed = false
	var font: Font = heading.get_theme_font("font")
	var room: float = heading.size.x
	if font == null or room <= 0.0: return
	for size in [32, 28, 26, 24]:
		heading.add_theme_font_size_override("font_size", size)
		if font.get_string_size(heading.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= room: return
	heading_trimmed = true

func snapshot() -> Dictionary:
	return {"mode":mode,"category":category,"subsection":subsection}

func restore(state: Dictionary) -> void:
	mode = state.mode; category = state.category; subsection = state.subsection; end_drawer()
	clear_input(); render()

func back() -> void:
	if not editing_id.is_empty(): finish_editing(); return
	if preview:
		remember(); keep_position_tile(); preview = false; clear_input(); render(); return
	# B with the category drawer open only puts the drawer away, as A does.
	if settings_view() and drawer_open: close_drawer(); return
	remember(); clear_input()
	match mode:
		"pause": host.close_settings()
		"settings":
			# B always leaves Settings, drawer open or not: back to where it was opened
			# from (Music settings, Video settings, the changed list), else Home or the pause menu.
			end_drawer()
			if settings_origin.is_empty(): mode="pause"; render()
			else:
				var origin := settings_origin
				settings_origin = {}
				restore(origin)
		"library": mode="pause"; render()
		"library_tools": mode="library"; render()
		"browser", "volumes", "drives":
			# A folder picker opened by first-run setup returns to it.
			if welcome.choosing=="library": welcome.resume()
			else: mode="library_tools"; render()
		"games", "recent", "favourites", "most_played", "added", "diary": mode="library"; render()
		"alphabet": mode=games.alphabet_origin; render()
		"launch": restore(games.launch_origin)
		"slot": mode="settings"; render()
		"folder_path": restore(games.folder_path_origin)
		"rename":
			mode="my_room" if rename_room>=0 else ("my_preset" if rename_preset>=0 else ("look" if not rename_look.is_empty() else "slot"))
			# The targets belong to this rename only; a later rename sets its own.
			rename_room=-1; rename_preset=-1; rename_look=""; render()
		"look": mode="settings"; render()
		"game_info": restore(games.info_origin)
		"achievements": achievements_page.back()
		"look_games": looks.chooser_back()
		"my_preset", "my_room": mode="settings"; render()
		"plugin_settings": plugin_settings.back()
		"this_game": this_game.back()
		"states": mode="pause"; render()
		"music_browser": restore(music.music_origin)
		"videos":
			# Subfolders step back up towards the video folder before leaving it.
			if videos.video_view_dir!=host.video_dir and videos.video_view_dir.begins_with(host.video_dir): videos.open_videos(videos.video_view_dir.get_base_dir())
			else: restore(videos.video_origin if not videos.video_origin.is_empty() else {"mode":"pause","category":category,"subsection":subsection})
		"video_launch": mode="videos"; render()
		"video_search": mode="videos"; render()
		"game_search": mode=games.search_origin; render()
		"video_folder": restore(videos.folder_origin if not videos.folder_origin.is_empty() else {"mode":"videos","category":category,"subsection":subsection})
		"plugin": plugins.back()
		"plugin_text": plugins.cancel_text()
		"activity": activity.back()
		"storage": storage_page.back()
		"sources": sources.back()
		"radio_url": restore(music.radio_origin if not music.radio_origin.is_empty() else {"mode":"music_browser","category":category,"subsection":subsection})
		"help": restore(help_origin)
		"changed":
			if not changed_outer.is_empty():
				settings_origin = changed_outer
				changed_outer = {}
			restore(changed_origin if not changed_origin.is_empty() else {"mode":"settings","category":category,"subsection":subsection})
		"confirm": restore(return_state)
		"welcome": welcome.back()

## A question with Cancel selected first. The answer button is named by the
## title's first word ("Overwrite this setup?" → Overwrite) unless `answer` names
## it; `cancel` can name the other button.
func ask(title: String, detail: String, callback: Callable, preview_path := "", answer := "", cancel := "Cancel") -> void:
	remember(); return_state = snapshot(); clear_input()
	confirmation = {"title":title,"detail":detail,"callback":callback,"preview":preview_path,"answer":answer,"cancel":cancel}
	mode = "confirm"
	memory[state_key()] = {"id":"cancel","scroll":0}
	render()

## A short list of choices for one setting: [[label, help, callable]], then Cancel.
func choose(title: String, detail: String, choices: Array) -> void:
	remember(); return_state = snapshot(); clear_input()
	confirmation = {"title": title, "detail": detail, "choices": choices}
	mode = "confirm"
	memory[state_key()] = {"id": "choice.0", "scroll": 0}
	render()

func confirm_reset() -> void:
	ask("Reset all settings?","Restores option defaults. Games, SRAM and save states are kept.",host.reset_all_options)

func confirmed() -> void:
	var callback: Callable = confirmation.callback
	restore(return_state)
	callback.call()

func open_my_room(index: int) -> void:
	remember(); clear_input(); my_room=index; mode="my_room"; render()

## The room quick switch: left/right moves through Custom, the built-in moods
## and your saved rooms, changing the room at once.
## The everyday controls the pause and home menus carry under Room: the picture
## preset and game volume from the Everyday page, as compact rows you adjust
## with left and right.
func quick_controls(video_view := false) -> Array:
	var room: Dictionary = room_choice("pause.room")
	room.help = "Switch room presets. Custom keeps your own room."
	var preset: Dictionary = {}
	var volume: Dictionary = {}
	for source in catalog.pages(EVERYDAY)[0].rows:
		if source.id == "quick.preset": preset = source.duplicate()
		elif source.id == "quick.game_volume": volume = source.duplicate()
		# At the arcade cabinet the room tile is its lights.
		elif source.id == "quick.arcade_lights":
			room = source.duplicate(); room.id = "pause.arcade_lights"; room.label = "Lights"
	preset.id="pause.preset"; preset.label="Picture"; preset["row_icon"]="tv"
	volume.id="pause.game_volume"; volume.label="Game volume"; volume["row_icon"]="audio"
	preset.help = "Change the picture preset. Custom restores your tuned picture."
	volume.help = "Adjust video audio." if video_view else "Adjust game audio independently of music."
	if video_view:volume.label="Video volume"
	# TV position opens the preview strip, where up and down switch between its
	# distance and height; so height is a tile only while that preview is open.
	var position_ids: Array = ["quick.view.distance", "quick.view.height_offset"] if preview else ["quick.view.distance"]
	# Flat view has no TV to place: its screen's shape takes that tile. On the
	# whole display the TV model changes nothing, so the game's shape takes its tile.
	var whole_display: bool = host.flat_screen and host.flat_shape == 0
	# Row one reads Picture, Room, TV; row two TV position, Screen fit, Game volume.
	var tv_tile: Array = []
	var position_tiles: Array = []
	var fit_tile: Array = []
	if host.flat_screen:
		position_ids = []
		var shape: Dictionary = catalog.flat_shape_row("pause.flat_shape")
		# Tile values keep to the tile's one line: short names for the same choices.
		shape.merge({"label":"Screen","row_icon":"view","choices":["Whole","TV's"],"help":"Whole display fits the game to this screen; TV's shape keeps the TV's outline."}, true)
		position_tiles.append(shape)
	for wanted in position_ids + ["quick.tv", "quick.fit"]:
		if wanted == "quick.tv" and whole_display:
			var game_shape := picture_row("picture.source_aspect")
			if not game_shape.is_empty():
				game_shape.merge({"id":"pause.game_shape","row_icon":"tv","choices":["Auto","4:3","16:9"],"help":"Automatic normally. 16:9 if a game's widescreen mode looks squeezed."}, true)
				game_shape.erase("detail_getter") # the tiles beside it have no source line
				tv_tile.append(game_shape)
			continue
		for source in catalog.pages(EVERYDAY)[0].rows:
			if source.id != wanted: continue
			var control: Dictionary = source.duplicate()
			control.id = str(source.id).replace("quick.", "pause.")
			control["row_icon"] = {"quick.view.distance":"view", "quick.view.height_offset":"up", "quick.tv":"tv", "quick.fit":"fit"}[source.id]
			if source.id.begins_with("quick.view."):
				control["quick_preview"] = true
				if preview: control["title_size"] = 18
				if source.id == "quick.view.distance" and not preview: control.label = "TV position"
				control.help = "Preview: move the TV nearer, farther, up or down." if source.id == "quick.view.distance" else "Moves the screen, stand and room up or down."
				position_tiles.append(control)
			elif source.id == "quick.tv":
				control.help = "The TV for this game or video."
				tv_tile.append(control)
			else:
				control.label = "Screen fit"
				control.help = "Fit shows it all; Fill crops; Stretch reshapes."
				fit_tile.append(control)
	var result: Array = [preset, room] + tv_tile + position_tiles + fit_tile + [volume]
	for row in result:
		row.merge({"layout":"tile","group":"quick","columns":3,"section":"QUICK SETTINGS","quick":true,"inline":true,"arrow_width":18,"compact":true,"meter":false,"min_width":QUICK_WIDTH,"gap":TILE_GAP}, true)
	return result

## A copy of one row from the Picture settings, by id; empty if it is not there.
func picture_row(id: String) -> Dictionary:
	for page in catalog.pages(CATEGORIES.find("Picture")):
		for source in page.rows:
			if source is Dictionary and source.get("id", "") == id: return source.duplicate()
	return {}

func room_choice(id: String) -> Dictionary:
	var choices: Array = host.rooms.choices()
	return {"id":id,"label":"Room","kind":"choice","choices":choices.map(func(pair): return pair[1]),"visual":true,"row_icon":"lamp",
		"getter":func(): return maxi(0,choices.map(func(pair): return pair[0]).find(host.rooms.active())),
		"setter":func(value):
			host.rooms.apply(str(choices[int(value)][0]))
			host.rebuild_settings(),
		"help":"Warm bedroom, Bright inspection, Dim XR or a room you saved under Room → Rooms. Custom is your own tuned room."}

func save_my_room(index: int) -> void:
	var title: String=host.rooms.name(index)
	var callback := func():
		if host.rooms.save(index)!=OK: show_error("Room could not be saved. Check free space and user-folder permissions."); return
		refresh(); notify("Saved · "+title)
	if host.rooms.saved(index): ask("Overwrite this room?","Replace “%s” with the current room?" % title,callback)
	else: callback.call()

func delete_my_room(index: int) -> void:
	var title: String=host.rooms.name(index)
	ask("Delete this room?","Remove “%s”? The room you're in does not change." % title,func():
		host.rooms.delete(index); mode="settings"; refresh(); notify("Deleted · "+title))

func open_slot(slot: int) -> void:
	remember(); clear_input(); host.selected_profile=slot; mode="slot"; render()

func save_setup() -> void:
	var title := str(draft_names.get(host.selected_profile,setup_name()))
	var callback := func():
		if host.save_profile(title): refresh(); notify("Saved · "+title)
		else: show_error("Scene could not be saved. Check free space and user-folder permissions.")
	if FileAccess.file_exists(host.profile_path()) or FileAccess.file_exists(host.profile_path()+".bak"):
		ask("Overwrite this scene?","Replace “%s” with your current view, room and picture settings?" % setup_name(),callback)
	else: callback.call()

func setup_name() -> String:
	var config = host.settings_store.read(host.profile_path())
	return str(config.get_value("meta","name",host.PROFILE_NAMES[host.selected_profile]))

func save_draft_name() -> void:
	if not rename_look.is_empty():
		host.display_settings.rename_look(rename_look, rename_field.text)
		host.settings_dirty = true
		var renamed: String = host.display_settings.look_name(rename_look)
		rename_look=""; mode="look"; clear_input(); render(); notify("Renamed · "+renamed); return
	if rename_room>=0:
		if host.rooms.rename(rename_room,rename_field.text)!=OK: show_error("Room could not be renamed. Check user-folder permissions."); return
		var title: String=host.rooms.name(rename_room)
		rename_room=-1; mode="my_room"; clear_input(); render(); notify("Renamed · "+title); return
	if rename_preset>=0: pictures.rename_my_preset(rename_preset,rename_field.text); return
	var named := rename_field.text.strip_edges().left(32)
	# A saved scene is renamed in its file at once, as rooms and presets are; an
	# empty slot keeps the name for when it's saved.
	if FileAccess.file_exists(host.profile_path()):
		var config: ConfigFile = host.settings_store.read(host.profile_path())
		config.set_value("meta", "name", named)
		if host.settings_store.write(host.profile_path(), config) != OK: show_error("Scene could not be renamed. Check user-folder permissions."); return
		draft_names.erase(host.selected_profile)
		mode="slot"; clear_input(); render(); notify("Renamed · " + named); return
	draft_names[host.selected_profile] = named
	mode="slot"; clear_input(); render()
	notify("Name ready · Save this scene here to keep it")



func card(item: Dictionary, caption: String, glyph: String, accent: Color, group: String) -> Dictionary:
	item.merge({"layout":"card","caption":caption,"glyph":glyph,"accent":accent,"group":group})
	return item



## Places a row in a section, with an icon, emphasis and an optional detail line.
func entry(item: Dictionary, section: String, icon := "", emphasis := "", detail := "", compact := false) -> Dictionary:
	item["section"]=section
	if not icon.is_empty(): item["row_icon"]=icon
	if not emphasis.is_empty(): item["emphasis"]=emphasis
	if not detail.is_empty(): item["layout"]="game"; item["detail"]=detail
	if compact: item["compact"]=true
	return item

## "Up to D:" for the parent of `path`, or nothing at a drive or share root.
func up_entry(id: String, path: String, callback: Callable) -> Array:
	var parent := path.get_base_dir()
	if parent.is_empty() or parent==path: return []
	var name := parent.get_file() if not parent.get_file().is_empty() else parent
	return [entry(catalog.action(id,"Up to "+name,callback.bind(parent),"",false,""),SECTION_INSIDE,"up")]

## The other places a file screen can jump to: home, SD cards, drives, a typed path.
func place_entries(prefix: String, open: Callable, path_entry: Callable, extra: Array = [], typed := true) -> Array:
	var result: Array=[]
	for place in extra+[[library.home_folder(),"Home folder","home"]]:
		var path: String=place[0]
		if not path.is_empty(): result.append(entry(catalog.action(prefix+".place:"+path,place[1],open.bind(path),path,false,""),SECTION_PLACES,place[2],"","",true))
	for mount in library.cards():
		var path: String=mount
		result.append(entry(catalog.action(prefix+".sd:"+path,"SD card",open.bind(path),path,false,""),SECTION_PLACES,"sd","","",true))
	if OS.get_name()=="Windows":
		for drive in library.Locations.computer_drives():
			var path: String=drive
			result.append(entry(catalog.action(prefix+".drive:"+path,"Drive "+path.trim_suffix("/"),open.bind(path),"Browse this drive, including mapped network drives.",false,""),SECTION_PLACES,"drive","","",true))
	if typed: result.append(entry(catalog.action(prefix+".path","Type a folder or network path…",path_entry,"Enter a local folder or a share such as //server/share. Windows handles the sign-in.",false,""),SECTION_PLACES,"network","","",true))
	return result










func thumbnail_arrived(path: String, texture: Texture2D) -> void:
	for row in rows:
		if row.item.get("thumbnail_path","")==path: row.set_thumbnail(texture)




























## "just now", "5 minutes ago", "yesterday", "3 days ago" or a date.
static func ago(unix: int) -> String:
	var seconds := int(Time.get_unix_time_from_system()) - unix
	if seconds < 60: return "just now"
	if seconds < 3600: return "%d minute%s ago" % [seconds / 60, "" if seconds / 60 == 1 else "s"]
	if seconds < 86400: return "%d hour%s ago" % [seconds / 3600, "" if seconds / 3600 == 1 else "s"]
	var days := seconds / 86400
	if days == 1: return "yesterday"
	if days < 14: return "%d days ago" % days
	var date := Time.get_date_dict_from_unix_time(unix)
	return "%d %s" % [date.day, ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][date.month - 1]]

## When something was saved, in local time: "today at 14:32", "yesterday at
## 09:05", "Tue at 14:32" this week, then "3 Nov at 14:32" or "3 Nov 2025 at 14:32".
static func saved_when(unix: int, now := 0) -> String:
	if unix <= 0: return "at an unknown time"
	if now <= 0: now = int(Time.get_unix_time_from_system())
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var local := Time.get_datetime_dict_from_unix_time(unix + bias)
	var clock := "%02d:%02d" % [local.hour, local.minute]
	var days := floori(float(now + bias) / 86400.0) - floori(float(unix + bias) / 86400.0)
	if days <= 0: return "today at " + clock
	if days == 1: return "yesterday at " + clock
	if days < 7: return "%s at %s" % [["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][local.weekday], clock]
	var month: String = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][local.month - 1]
	if local.year == Time.get_datetime_dict_from_unix_time(now + bias).year: return "%d %s at %s" % [local.day, month, clock]
	return "%d %s %d at %s" % [local.day, month, local.year, clock]

## The end of a long folder path, so it fits on one line: "…/snes/rpgs".
static func short_path(path: String, keep := 2) -> String:
	var parts := path.replace("\\", "/").split("/", false)
	if parts.size() <= keep + 1: return path
	return "…/" + "/".join(parts.slice(parts.size() - keep))

## A compact action in a two-column grid of tiles. Actions you go to sit in
## tiles; rows you adjust with left/right, and panels, stay full width.
## A tile in a grid of tiles. Tiles of one `group` share a grid of `columns`.
func tile(item: Dictionary, icon: String, emphasis := "", group := "tiles", columns := 2) -> Dictionary:
	item.merge({"layout":"tile","row_icon":icon,"compact":true,"value":"","group":group,"columns":columns}, true)
	if not emphasis.is_empty(): item["emphasis"]=emphasis
	return item
















func get_items() -> Array:
	var h = host
	match mode:
		"music_browser": return music.music_browser_items()
		"radio_url": return keys.text_keys()+[catalog.action("radio.save","Use this URL",music.save_radio_url),catalog.action("radio.cancel","Cancel",back)]
		"videos": return videos.video_items()
		"video_search": return videos.video_search_items()
		"game_search": return games.game_search_items()
		"video_folder": return videos.video_folder_items()
		"plugin": return plugins.items()
		"plugin_text": return plugins.text_items()
		"activity": return activity.items()
		"storage": return storage_page.items()
		"sources": return sources.items()
		"video_launch": return videos.launch_items()
		"pause":
			if h.video.loaded: return videos.video_pause_items()
			return play.pause_items() if h.emulator.loaded else play.home_items()
		"launch": return games.launch_items()
		"recent", "favourites", "most_played", "added": return games.history_items()
		"diary": return games.diary_items()
		"settings":
			var pages: Array = catalog.pages(category)
			subsection = clampi(subsection, 0, pages.size() - 1)
			current_page = pages[subsection]
			return current_page.rows
		"help": return []
		"changed": return changed_items()
		"welcome": return welcome.items()
		"library": return games.library_items()
		"library_tools": return games.library_tool_items()
		"games": return games.console_items()
		"alphabet": return games.letter_items()
		"browser": return games.browser_items()
		"drives": return games.drive_items()
		"volumes": return games.volume_items()
		"states": return play.state_items()
		"my_room":
			var saved: bool=h.rooms.saved(my_room)
			return [catalog.unavailable(catalog.action("room_mine.apply","Use this room",func(): h.rooms.apply("mine.%d" % my_room); h.rebuild_settings(); refresh(); notify(h.rooms.name(my_room)+" in use"),"Changes the lighting, floor and props. The picture stays as it is.",not saved),"Nothing is saved here yet."),
				catalog.action("room_mine.save","Save current room here",func(): save_my_room(my_room),"Stores the current lighting, shadows, floor and props in this room."),
				catalog.unavailable(catalog.action("room_mine.rename","Rename",func(): rename_room=my_room; rename_preset=-1; mode="rename"; entry_initialized=false; clear_input(); render(); keys.focus_entry(),"Use the on-screen keys or a physical keyboard.",not saved),"Save a room here first."),
				catalog.unavailable(catalog.action("room_mine.delete","Delete",func(): delete_my_room(my_room),"Removes this room. The room you're in does not change.",not saved),"Nothing is saved here yet.")]
		"slot":
			var saved := FileAccess.file_exists(h.profile_path()) or FileAccess.file_exists(h.profile_path()+".bak")
			return [catalog.action("slot.save","Save this scene here",save_setup,"Stores the current room, view and picture in this slot."),
				catalog.unavailable(catalog.action("slot.load","Load scene",h.load_profile,"Applies this scene's view, room and picture. Display mode, tracking and input delay stay as they are; games with their own picture or look keep it.",not saved),"Save a scene to this slot first."),
				catalog.action("slot.rename","Rename scene",func(): rename_preset=-1; rename_room=-1; mode="rename"; entry_initialized=false; clear_input(); render(); keys.focus_entry(),"Use the on-screen keys or a physical keyboard."),
				catalog.unavailable(catalog.action("slot.undo","Undo last scene load",h.undo_profile,"Restores the settings from before the last scene load.",h.profile_undo==null),"Available after loading a scene.")]
		"folder_path": return keys.text_keys()+[catalog.action("folder_path.open","Open folder",games.submit_folder_path,"Opens a local folder or a network share you can access in Windows."),catalog.action("folder_path.cancel","Cancel",back)]
		"my_preset": return pictures.items()
		"look": return looks.items()
		"plugin_settings": return plugin_settings.items()
		"this_game": return this_game.items()
		"game_info": return games.info_items()
		"achievements": return achievements_page.list_items()
		"look_games": return looks.chooser_items()
		"rename": return keys.text_keys()+[catalog.action("rename.save","Use this name",save_draft_name,"Renames this preset now." if rename_preset>=0 else "The new name is stored when you save the setup."),catalog.action("rename.cancel","Cancel",back,"Leave the name unchanged.")]
		# Dialog titles lead with their verb ("Overwrite this setup?"), which names the button.
		"confirm":
			# A list of choices ("Apply to…"): each runs after returning to where it was asked.
			if confirmation.has("choices"):
				var listed: Array = []
				for choice in confirmation.choices:
					var run: Callable = choice[2]
					listed.append(catalog.action("choice." + str(listed.size()), str(choice[0]), func(): restore(return_state); run.call(), str(choice[1]), false, ""))
				return listed + [catalog.action("cancel", "Cancel", back, "Keep things as they are.", false, "")]
			var named: String = str(confirmation.get("answer", ""))
			var answer: Dictionary = catalog.action("confirm",named if not named.is_empty() else str(confirmation.title).get_slice(" ",0).trim_suffix("?"),confirmed,confirmation.detail,false,"")
			if answer.label in DESTRUCTIVE: answer["emphasis"]="danger"
			return [catalog.action("cancel",str(confirmation.get("cancel","Cancel")),back,"Keep things as they are.",false,""),answer]
	return []

func render() -> void:
	render_labels.clear()
	# A fresh entry screen starts in letters, unedited.
	keys.update_mode(mode)
	connect_activity()
	# Normal page changes keep the existing synchronous API. Background
	# preparation is the only branch that yields between construction batches.
	call("_render", false)

func _render(incremental: bool) -> void:
	if not is_instance_valid(column) or (not visible and not incremental): return
	var profile_start := Time.get_ticks_usec()
	var profile_stages := {}
	exit_selected=false; footer_flat=false
	rendering = true
	layout_revision+=1
	var build_revision := layout_revision
	park_pinned()
	items = get_items()
	profile_stages["items_us"] = Time.get_ticks_usec() - profile_start
	var profile_stage := Time.get_ticks_usec()
	if preview:
		items = items.filter(func(item): return item.get("quick_preview",false) if mode in ["pause","welcome"] else item.get("visual",false))
		if mode == "pause":
			for item in items: item.erase("layout")
	# Settings rows are drawn compact (56 px, the meter in the row) and carry no detail line.
	if settings_view():
		for item in items:
			item["settings_row"] = true
			# "More settings" / "Fewer settings" read as a quiet note, not a row.
			if str(item.id).begins_with("advanced.note.") or str(item.id).begins_with("advanced.fewer."): item["plain"] = true; item["min_height"] = 30
	column.add_theme_constant_override("separation", 5 if mode == "pause" else 6)
	pinned.add_theme_constant_override("separation", 4 if home_view() else 6)
	help_slot.custom_minimum_size.y = 32 if mode == "pause" else 64
	var pause_key := pause_shape(items) if mode == "pause" and not preview else ""
	var reuse_pause: bool = not pause_key.is_empty() and pause_cache.get("key", "") == pause_key
	if reuse_pause:
		if column.get_children() != pause_cache.children:
			park_layout()
			for child in pause_cache.children:
				child.get_parent().remove_child(child)
				column.add_child(child)
		for child in pause_cache.pinned:
			if child.get_parent() != pinned:
				child.get_parent().remove_child(child)
				pinned.add_child(child)
		rows = pause_cache.rows.duplicate()
		music_heading = pause_cache.music_heading
		deck_detail = pause_cache.deck_detail
		deck_text = pause_cache.deck_text
		for i in range(rows.size()):
			for key in ["nav_row", "nav_col", "tile_index", "tile_count", "tile_columns"]:
				if rows[i].item.has(key): items[i][key] = rows[i].item[key]
			rows[i].item = items[i]
			# A new picture (the frame the game paused on) is pushed in; it is not part of the key.
			if items[i].has("thumbnail_path"): rows[i].set_thumbnail(items[i].get("thumbnail"))
			rows[i].refresh()
	else:
		if not pause_key.is_empty(): discard_pause_cache()
		park_layout()
		rows.clear()
		profile_stages["clear_us"] = Time.get_ticks_usec() - profile_stage
		profile_stage = Time.get_ticks_usec()
		var group := ""
		var section := ""
		var grid: GridContainer
		music_heading=null; deck_detail=null
		var accordion_group := ""
		var accordion_layout: VBoxContainer
		var accordion_body: VBoxContainer
		var music_layout: VBoxContainer
		var transport_grid: HBoxContainer
		# The on-screen keys: one line per keyboard row, so Space can be wide.
		var keyboard: VBoxContainer
		var key_line: HBoxContainer
		var key_line_row := -1
		var group_row := -1
		var group_index := 0
		var tiles: Container
		var tile_group := ""
		var tile_counts := {}
		var tile_numbers := {}
		var game_grid: GridContainer
		var game_grid_count := items.filter(func(entry): return (entry.get("layout", "")=="game" and entry.has("rom_path")) or int(entry.get("grid_columns", 0)) > 1).size()
		var game_grid_index := 0
		for entry in items:
			if entry.get("layout","")=="tile":
				var named := str(entry.get("group","tiles")); tile_counts[named]=int(tile_counts.get(named,0))+1
		var slice_started := Time.get_ticks_usec()
		for item in items:
			if incremental and Time.get_ticks_usec() - slice_started >= 3000:
				await get_tree().process_frame
				if layout_revision != build_revision: return
				slice_started = Time.get_ticks_usec()
			var parent: Container=pinned if item.get("pinned",false) else column
			if item.get("layout","") in ["transport","music_seek","music_link","video_resume","video_seek"]:
				if music_layout==null:
					var watching: bool = items.any(func(entry): return str(entry.get("layout","")).begins_with("video_"))
					var helper = videos if watching else music
					# The Now playing deck, after the Mega-CD control panel: the LCD
					# and the title, the timeline, then one row of keys.
					# The well fills the panel; the deck sits inside it, inset.
					var panel := PanelContainer.new(); panel.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
					panel.add_child(MenuSkin.pixel_panel("music_well"))
					var inset := MarginContainer.new()
					for side in ["left","top","right","bottom"]: inset.add_theme_constant_override("margin_"+side,8)
					panel.add_child(inset); column.add_child(panel)
					music_layout=VBoxContainer.new(); music_layout.add_theme_constant_override("separation",6); inset.add_child(music_layout)
					if item.get("deck_header",true):
						var display := HBoxContainer.new(); display.add_theme_constant_override("separation",12); music_layout.add_child(display)
						var lcd := LcdReadout.new(); lcd.source=helper.deck_state; display.add_child(lcd)
						var words := VBoxContainer.new(); words.add_theme_constant_override("separation",0)
						words.size_flags_horizontal=Control.SIZE_EXPAND_FILL; words.alignment=BoxContainer.ALIGNMENT_CENTER; display.add_child(words)
						music_heading=Label.new(); music_heading.add_theme_font_size_override("font_size",20); MenuSkin.weigh(music_heading,MenuSkin.SEMIBOLD)
						deck_detail=Label.new(); deck_detail.add_theme_font_size_override("font_size",16); deck_detail.add_theme_color_override("font_color",MenuSkin.MUTED)
						for line in [music_heading,deck_detail]:
							line.autowrap_mode=TextServer.AUTOWRAP_OFF; line.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
							MenuSkin.shadow(line); words.add_child(line)
						deck_text=helper.deck_text
				if item.layout=="transport":
					if transport_grid==null:
						transport_grid=HBoxContainer.new(); transport_grid.add_theme_constant_override("separation",6); music_layout.add_child(transport_grid)
					parent=transport_grid
				else: parent=music_layout
			if item.get("layout","")=="card":
				if item.group!=group:
					if grid!=null: group_row+=ceili(float(group_index)/2.0)
					else: group_row=0
					group=item.group; group_index=0
					var label := Label.new(); label.text=group; label.add_theme_font_size_override("font_size",16); MenuSkin.weigh(label,MenuSkin.BOLD); label.add_theme_color_override("font_color",MenuSkin.MUTED); column.add_child(label)
					grid=GridContainer.new();grid.columns=2;grid.add_theme_constant_override("h_separation",10);grid.add_theme_constant_override("v_separation",10);column.add_child(grid)
				parent=grid
				item["nav_row"]=group_row+group_index/2; item["nav_col"]=group_index%2; group_index+=1
			if item.get("layout","")=="tile":
				var named := str(item.get("group","tiles"))
				# Home and Pause pin their Actions below the scrolling page.
				var holder: Container = pinned if item.get("pinned",false) else column
				if tiles==null or named!=tile_group:
					tile_group=named
					# A group can carry its own heading, above its grid.
					if item.has("section") and item.section!=section:
						section=item.section
						var heading := Label.new(); heading.text=section; heading.add_theme_font_size_override("font_size",16); MenuSkin.weigh(heading,MenuSkin.BOLD); heading.add_theme_color_override("font_color",MenuSkin.MUTED)
						# Home and Pause set each heading's own gap above it by growing the label,
						# with its text kept at the bottom, so it stays next to the tiles it names.
						if item.has("section_extra"): heading.custom_minimum_size.y=24+int(item.section_extra); heading.vertical_alignment=VERTICAL_ALIGNMENT_BOTTOM
						holder.add_child(heading)
					if item.get("flow","")=="row":
						tiles=HBoxContainer.new(); tiles.add_theme_constant_override("separation",int(item.get("gap",9)))
					else:
						tiles=GridContainer.new(); tiles.columns=int(item.get("columns",2)); tiles.add_theme_constant_override("h_separation",int(item.get("gap",8))); tiles.add_theme_constant_override("v_separation",6)
					holder.add_child(tiles)
					if item.has("below"):
						# Space under a pinned group, so it ends where the help window begins.
						var spacer := Control.new(); spacer.custom_minimum_size.y=int(item.below); spacer.mouse_filter=Control.MOUSE_FILTER_IGNORE
						holder.add_child(spacer)
				parent=tiles
				item["tile_index"]=int(tile_numbers.get(named,0)); item["tile_count"]=int(tile_counts[named]); item["tile_columns"]=int(item.get("columns",2))
				tile_numbers[named]=int(item.tile_index)+1
			# Rows can ask for columns of their own (the Achievements page's cards).
			var grid_columns: int = int(item.get("grid_columns", 0))
			if grid_columns > 1 or (mode in ["games", "recent", "favourites", "most_played","added"] and host.game_list_columns > 1 and item.get("layout", "") == "game" and item.has("rom_path")):
				if grid_columns <= 1: grid_columns = host.game_list_columns
				if game_grid == null:
					game_grid = GridContainer.new(); game_grid.columns = grid_columns
					game_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					game_grid.add_theme_constant_override("h_separation", 8); game_grid.add_theme_constant_override("v_separation", 6)
					column.add_child(game_grid)
				parent = game_grid
				item["game_grid"] = true; item["tile_index"] = game_grid_index
				item["tile_count"] = game_grid_count; item["tile_columns"] = grid_columns
				if not item.has("min_height"): item["min_height"] = 104 if grid_columns == 2 else 96
				game_grid_index += 1
			if item.get("layout","")=="key":
				if keyboard==null:
					keyboard=VBoxContainer.new(); keyboard.add_theme_constant_override("separation",8); column.add_child(keyboard)
				if key_line==null or int(item.key_row)!=key_line_row:
					key_line=HBoxContainer.new(); key_line.add_theme_constant_override("separation",8); keyboard.add_child(key_line); key_line_row=int(item.key_row)
				parent=key_line
				item["nav_row"]=int(item.key_row); item["nav_col"]=float(item.key_x)+float(item.key_w)*.5
			elif item.get("layout","")=="letter":
				if grid==null:
					grid=GridContainer.new(); grid.columns=6; grid.add_theme_constant_override("h_separation",8); grid.add_theme_constant_override("v_separation",8); column.add_child(grid)
				parent=grid
				item["nav_row"]=group_index/grid.columns; item["nav_col"]=group_index%grid.columns; group_index+=1
			if item.has("section") and item.section!=section and item.get("layout","")!="card":
				if not section.is_empty():
					var gap := Control.new(); gap.custom_minimum_size.y=6; column.add_child(gap)
				section=item.section
				var header := Label.new(); header.text=section; header.add_theme_font_size_override("font_size",16); MenuSkin.weigh(header,MenuSkin.BOLD); header.add_theme_color_override("font_color",MenuSkin.MUTED)
				header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				column.add_child(header)
			if item.has("section_detail"):
				var detail := Label.new()
				detail.text = item.section_detail
				detail.add_theme_font_size_override("font_size",16)
				detail.add_theme_color_override("font_color",MenuSkin.MUTED)
				detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				column.add_child(detail)
			if item.has("accordion_group"):
				if accordion_group != item.accordion_group:
					accordion_group = item.accordion_group
					accordion_body = null
					var group_panel := PanelContainer.new()
					group_panel.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
					group_panel.add_child(MenuSkin.pixel_panel("well"))
					accordion_layout = VBoxContainer.new()
					accordion_layout.add_theme_constant_override("separation",2)
					group_panel.add_child(accordion_layout)
					column.add_child(group_panel)
				parent = accordion_layout
				if item.get("accordion_child",false):
					if accordion_body == null:
						var inset := MarginContainer.new()
						inset.add_theme_constant_override("margin_left",10)
						inset.add_theme_constant_override("margin_right",10)
						inset.add_theme_constant_override("margin_top",6)
						inset.add_theme_constant_override("margin_bottom",10)
						accordion_layout.add_child(inset)
						accordion_body = VBoxContainer.new()
						accordion_body.add_theme_constant_override("separation",2)
						inset.add_child(accordion_body)
					parent = accordion_body
			if item.id in ["exit","home.exit"] and item.get("layout","")!="tile":
				var divider := HSeparator.new()
				column.add_child(divider)
			var row = HomeTile.new() if item.has("tile_look") else MusicIcon.new() if item.get("layout","")=="transport" else (MusicTimeline.new() if item.kind=="seek" else (LibraryCard.new() if item.get("layout","")=="card" else (GameRow.new() if item.get("layout","")=="game" else (ActionRow.new() if item.kind=="action" else Row.new()))))
			# Build the row while detached so each child/theme change does not
			# repeatedly invalidate the live menu layout. Attach the finished row once.
			row.configure(item)
			parent.add_child(row)
			if item.get("layout","")=="tile":
				# Home and Pause tiles have their own widths: three 278 px columns, four Actions
				# slots, a row that fills what its small tiles leave. Other grids share the width.
				if item.has("min_width"):
					row.custom_minimum_size.x=float(item.min_width)
					row.size_flags_horizontal=Control.SIZE_EXPAND_FILL if item.get("fill",false) else Control.SIZE_SHRINK_BEGIN
				else: row.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			row.selected.connect(select)
			row.adjust_requested.connect(func(id,delta):
				select(id,false)
				if selected_id==id: adjust(delta))
			row.pressed.connect(func(): select(item.id,false); activate())
			if item.get("layout","") in ["letter","key"]:
				var units := float(item.get("key_w",1.0))
				row.custom_minimum_size=Vector2(58*units+8*(units-1) if item.get("layout","")=="key" else 84,46); row.value_label.hide()
				if item.get("layout","")=="key":
					for child in row.get_children(): child.hide()
					row.text=item.label; row.add_theme_font_size_override("font_size",18)
			rows.append(row)
		if not pause_key.is_empty():
			pause_cache = {"key": pause_key, "children": column.get_children(), "pinned": pinned.get_children(), "rows": rows.duplicate(), "music_heading": music_heading, "deck_detail": deck_detail, "deck_text": deck_text}
	profile_stages["rows_us"] = Time.get_ticks_usec() - profile_stage
	profile_stage = Time.get_ticks_usec()
	sidebar.visible = settings_view()
	sidebar_panel.visible = sidebar.visible
	# Reserve the same tab and context space on every settings page. Single-page
	# categories must not move the rail, content or help when switching.
	section_bar.visible = settings_view()
	section_block.visible = section_bar.visible
	apply_settings_layout(settings_view())
	for i in range(sidebar_buttons.size()):
		var chosen := i == category
		sidebar_buttons[i].add_theme_stylebox_override("normal",rail_box(chosen))
		sidebar_buttons[i].add_theme_stylebox_override("pressed",rail_box(chosen))
		sidebar_buttons[i].add_theme_stylebox_override("hover",rail_box(chosen,true))
		sidebar_buttons[i].add_theme_color_override("icon_normal_color",MenuSkin.TEXT if chosen else MenuSkin.MUTED)
		var caption: Label = sidebar_buttons[i].get_node("CategoryCaption")
		caption.add_theme_color_override("font_color", MenuSkin.TEXT if chosen else MenuSkin.MUTED)
		MenuSkin.weigh(caption,MenuSkin.SEMIBOLD if chosen else MenuSkin.REGULAR)
	if mode=="settings":
		var pages: Array = catalog.pages(category)
		for child in section_tabs.get_children(): section_tabs.remove_child(child);child.queue_free()
		for i in range(pages.size()):
			var index: int = i
			var tab := Button.new()
			tab.text = str(pages[i].title)
			tab.focus_mode=Control.FOCUS_NONE
			tab.add_theme_font_size_override("font_size",20 if host.menu_large_text else 18)
			style_tab(tab,i==subsection)
			tab.pressed.connect(func(): switch_section(index-subsection))
			section_tabs.add_child(tab)
			if i==subsection: reveal_section_tab.call_deferred(tab)
		heading.text = CATEGORIES[category]
		tab_position.text = "%d / %d" % [subsection + 1, pages.size()]
		tab_position.visible = pages.size() > 1
	else: heading.text = {"help":help_title,"launch":("Welcome back" if games.launch_origin.get("mode", "pause")=="pause" and not host.emulator.loaded else "Continue playing") if games.has_saves(games.launch_path) else "Choose a version","recent":"Recently played","favourites":"Favourites","most_played":"Most played","diary":"Play diary","added":"Recently added","alphabet":"Jump to letter","music_browser":"Music & albums","pause":"CRT XR","library":"Game Library","library_tools":"Game sources","videos":"Video Library","video_search":"Search videos","game_search":"Search games","plugin":plugins.title_text() if mode=="plugin" else "","plugin_text":str(plugins.text_prompt.get("title","Enter text")),"video_folder":"Choose a video folder","video_launch":"Continue or start over?","games":str(library.Registry.SYSTEMS.get(games.library_system, {}).get("name", "Games")),"browser":"Browse games","volumes":"SD card volumes","drives":"Computer drives","slot":setup_name() if mode=="slot" else "","folder_path":"Open a folder", "rename":"Name your scene","welcome":welcome.title(),"confirm":str(confirmation.get("title","Please confirm")) if mode=="confirm" else "","my_room":host.rooms.name(my_room) if mode=="my_room" else "","states":"Save state" if play.states_saving else "Load state","changed":"Changed settings","activity":"Activity","storage":"Storage","sources":sources.heading()}.get(mode,"CRT XR")
	confirm_panel.visible = mode=="confirm"
	if mode=="confirm":
		state_previews.request(confirmation.get("preview", ""))
		confirm_panel.describe("",confirmation.detail,confirmation.get("preview",""))
	rename_field.visible = mode in keys.ENTRY_MODES
	# Passwords (RetroAchievements sign-in) show as dots.
	rename_field.secret = mode=="plugin_text" and bool(plugins.text_prompt.get("secret", false))
	rename_field.max_length=2048 if mode in ["radio_url","folder_path","plugin_text"] else (64 if mode in ["video_search","game_search"] else 32)
	rename_field.placeholder_text="D:/roms or //server/share/roms" if mode=="folder_path" else "Direct MP3 stream URL" if mode=="radio_url" else (str(plugins.text_prompt.get("placeholder","Type here")) if mode=="plugin_text" else "Part of a video's name" if mode=="video_search" else "Part of a game's name" if mode=="game_search" else "Name · Use on-screen keys or type")
	if mode=="rename" and not entry_initialized:
		rename_field.text = host.display_settings.look_name(rename_look) if not rename_look.is_empty() else (host.rooms.name(rename_room) if rename_room>=0 else (pictures.my_preset_name(rename_preset) if rename_preset>=0 else str(draft_names.get(host.selected_profile,setup_name())))); entry_initialized=true
	if mode=="rename" and rename_preset>=0: heading.text="Name your preset"
	if mode=="rename" and rename_room>=0: heading.text="Name your room"
	if mode=="my_preset": heading.text=pictures.my_preset_name(pictures.my_preset)
	if mode=="rename" and not rename_look.is_empty(): heading.text="Name your look"
	if mode=="look": heading.text=looks.heading()
	if mode=="plugin_settings": heading.text=plugin_settings.heading()
	if mode=="this_game": heading.text=this_game.heading()
	if mode=="game_info": heading.text=games.info_heading()
	if mode=="achievements": heading.text=achievements_page.heading()
	if mode=="look_games": heading.text=looks.chooser_heading()
	search_field.visible = input_kind=="keyboard" and mode in ["games","recent","favourites","most_played","videos"] and (mode!="videos" or videos.videos_shown()) and not preview
	search_field.placeholder_text="Search videos…  (Ctrl+F)" if mode=="videos" else "Search games…  (Ctrl+F)"
	if not search_field.visible and search_field.has_focus(): search_field.release_focus()
	body.visible = not preview
	compact.visible = preview
	var place: String = {"browser":library.current_dir,"music_browser":music.music_dir,"videos":videos.video_view_dir,"video_folder":videos.video_folder_dir}.get(mode,"")
	location_bar.visible = not place.is_empty() and not preview
	if location_bar.visible: location_bar.show_path(place,library.home_folder(),library.cards())
	subtitle.visible = not preview and not location_bar.visible
	fit_panel()
	help_label.visible = not preview and not mode in ["help","library","games","launch","game_info","achievements","plugin"] and not (mode=="welcome" and welcome.step=="welcome") # These pages use the room for content.
	# The Welcome page is the boot logo's landing place: no title bar above it.
	heading.get_parent().visible = not (mode=="welcome" and welcome.step=="welcome")
	help_frame.visible = help_label.visible and not settings_view()
	if preview: heading.add_theme_font_size_override("font_size",22)
	else: heading.add_theme_font_size_override("font_size",32)
	# A game's name steps down a size or two before it is trimmed, so it reads
	# whole in the heading's own space (beside the clock and battery).
	if not preview and mode in ["game_info","achievements"]: fit_heading()
	profile_stages["chrome_us"] = Time.get_ticks_usec() - profile_stage
	profile_stage = Time.get_ticks_usec()
	var saved: Dictionary = memory.get(state_key(),{})
	var preferred: String = selected_id if preview else str(saved.get("id",""))
	if mode=="library" and not scan_preferred_id.is_empty(): preferred=scan_preferred_id
	# Setup's results land on Next, so A carries on; the rows above are optional.
	if preferred.is_empty() and mode=="welcome" and welcome.step=="found": preferred="welcome.next"
	# Typing starts on the letters, not the number row above them: names and
	# searches are mostly letters, and Q is where a typist's hand expects to be.
	if preferred.is_empty() and keys.active(): preferred="key.q"
	if preferred.is_empty() and mode in ["games","recent","favourites","most_played","added","diary"]:
		# Land on the first game rather than the Jump to letter tool above it.
		for row in rows:
			if row.item.get("layout","")=="game": preferred=row.item.id; break
	selected_id = ""
	for row in rows:
		# The remembered row may be a greyed one Settings lets you rest on (for its
		# help); otherwise the first enabled row.
		if (row.item.id==preferred and selectable(row)) or (selected_id.is_empty() and not row.disabled):
			selected_id = row.item.id
			if row.item.id==preferred: break
	rendering = false
	if not rows.any(func(row): return row.item.id==editing_id): editing_id=""
	for row in rows: row.editing = not editing_id.is_empty() and row.item.id==editing_id
	select(selected_id,false)
	style_rows()
	# With the drawer open it holds the only focus mark: the page keeps its place but shows no selection.
	if settings_view() and drawer_open:
		for row in rows: row.set_selected(false)
	if mode=="launch": decorate_launch()
	if mode=="help":
		column.add_child(HelpArticle.build(help_copy,host.menu_large_text))
	if mode=="welcome": welcome.decorate()
	if mode=="game_info": games.decorate_info(column); select(selected_id,false)
	if mode=="achievements": achievements_page.decorate_list(column)
	if mode=="diary": games.decorate_diary(column)
	pinned.visible = pinned.get_child_count()>0 and not preview
	if mode=="library" and not rom_index.scanning: scan_preferred_id=""
	if saved.has("scroll") and not preview: restore_scroll.call_deferred(int(saved.scroll),layout_revision)
	elif not preview: reveal_after_layout.call_deferred(layout_revision)
	fit_panel.call_deferred()
	refresh_labels()
	hold_frames = SETTLE_FRAMES
	if host.emulator.profile_frames:
		profile_stages["incremental"] = incremental
		profile_stages["finish_us"] = Time.get_ticks_usec() - profile_stage
		profile_stages["total_us"] = Time.get_ticks_usec() - profile_start
		print("PROFILE_MENU ", mode, " ", JSON.stringify(profile_stages))

## How far the canvas is taller than the usual 720 lines (Flat view on a 16:10
## display): the page grows by this much.
func extra_height() -> int:
	# The standard TV's taller canvas is margin round the page, not more page.
	return maxi(host.menu_view.size.y-720,0) if host.flat_screen else 0

func fit_panel() -> void:
	# The reading area keeps its width; only the backdrop grows with a wide feed.
	# A canvas taller than 720 (flat view on a 16:10 display) lengthens the page.
	var extra: int=extra_height()
	if settings_view(): body.custom_minimum_size.y = RAIL_HEIGHT + extra
	if reading_frame!=null: reading_frame.custom_minimum_size=Vector2(888,170 if preview else 664+extra)
	# The backdrop fills the whole canvas wherever it is the picture itself (on
	# the TV, in Flat view, or any canvas wider than 4:3); only the menu floating
	# in the room is a framed card with the room showing round it.
	var wide: bool=not preview and (host.menu_view.size.x>960 or host.flat_screen or (is_instance_valid(host.get("tv_menu")) and host.tv_menu.active))
	position = Vector2.ZERO if wide else (Vector2(36,522) if preview else Vector2(36,28))
	size = Vector2(host.menu_view.size) if wide else Vector2(888,170 if preview else 664)

func restore_scroll(value: int, revision: int) -> void:
	# Let wrapped text establish row heights before restoring the saved viewport.
	await get_tree().process_frame
	await get_tree().process_frame
	if revision!=layout_revision: return
	scroll.scroll_vertical = value

func reveal_after_layout(revision: int) -> void:
	# New rows only have final positions once wrapped text has laid out.
	await get_tree().process_frame
	await get_tree().process_frame
	if revision==layout_revision: reveal_selected()

## Where the menu's depth layers sit, in menu-viewport pixels, for
## scripts/ui/menu_depth.gd: the page and the selected row (clipped to it).
func depth_layout() -> Dictionary:
	var layout := {"page": Rect2(), "lift": Rect2(), "page_key": state_key() + ("|preview" if preview else ""), "selected": selected_id}
	if not visible: return layout
	if body.visible:
		var clip := scroll.get_global_rect()
		# Home and Pause's pinned Actions belong to the page: they float with it, and lift when selected.
		if pinned.visible and pinned.get_child_count() > 0: clip = clip.merge(pinned.get_global_rect())
		layout.page = clip
		var row = selected_row()
		if row != null and row.is_visible_in_tree() and not drawer_open:
			layout.lift = row.get_global_rect().intersection(clip)
		# The About page's logo floats in front of its page, as a selected row does.
		var logo := column.find_child("BrandLogo", true, false) as Control if mode == "help" else null
		if logo != null and logo.is_visible_in_tree():
			layout.lift = logo.get_global_rect().intersection(clip)
	return layout

func selected_row():
	if exit_selected or chip_selected: return null
	for row in rows:
		if row.item.id==selected_id: return row
	return null

## Moving from a tile into another grid of tiles lands on the tile nearest
## across, not always the first: down from a middle tile stays in the middle.
func aligned(candidate: int, from_row) -> int:
	var row = rows[candidate]
	if row.item.get("layout","")!="tile" or from_row==null or from_row.item.get("layout","")!="tile": return candidate
	var columns: int=int(row.item.get("tile_columns",2))
	var first: int=candidate-int(row.item.tile_index)
	var line: int=int(row.item.tile_index)/columns
	var across: float=from_row.get_global_rect().get_center().x
	var best := candidate
	var gap := INF
	for option in range(line*columns, mini(line*columns+columns, int(row.item.tile_count))):
		var other = rows[first+option]
		if other.disabled: continue
		var distance := absf(other.get_global_rect().get_center().x-across)
		if distance<gap: gap=distance; best=first+option
	return best

## A quick tile (Room, Picture, Volume on the pause menu) is adjusted in place:
## A starts and finishes, left and right change it, B or moving away finishes.
func start_editing(row) -> void:
	editing_id=str(row.item.id)
	for each in rows: each.editing=each.item.id==editing_id; each.update_selection_style(); each.refresh()
	refresh_hints(row)

func finish_editing() -> void:
	if editing_id.is_empty(): return
	editing_id=""
	for each in rows:
		if each.editing: each.editing=false; each.update_selection_style(); each.refresh()
	refresh_hints(selected_row())

## A greyed-out Settings row can still be focused, so the help panel can say why it is
## unavailable; activate, adjust and reset all skip a disabled row. Elsewhere it is skipped.
func selectable(row) -> bool:
	return not row.disabled or (mode == "settings" and bool(row.item.get("settings_row", false)))

func select(id: String, user_action := true) -> void:
	if rendering or selecting: return
	var chip_was := chip_selected
	exit_selected=false; footer_flat=false; chip_selected=false
	if chip_was: update_activity_chip()
	if user_action:
		scan_preferred_id=""; notification_time=0
	var candidate = null
	for row in rows:
		if row.item.id==id and selectable(row): candidate=row
	if candidate==null: return
	if not editing_id.is_empty() and editing_id!=id: finish_editing()
	selecting = true
	if user_action and selected_id!=id:
		play_menu_sound()
		host.menu_vibrate(0.56, 0.04)
	selected_id = id
	for row in rows: row.set_selected(row==candidate)
	if not preview and not search_field.has_focus() and not rename_field.has_focus() and get_viewport().gui_get_focus_owner()!=candidate: candidate.grab_focus()
	if is_instance_valid(focus_tween): focus_tween.kill()
	for row in rows: row.modulate=Color.WHITE
	if user_action and not host.menu_reduced_motion:
		candidate.modulate=Color("d8d5cc")
		focus_tween=create_tween(); focus_tween.tween_property(candidate,"modulate",Color.WHITE,.10)
	selecting = false
	reveal_selected.call_deferred()
	refresh_labels()

func reveal_selected() -> void:
	var row = selected_row()
	if row==null or preview: return
	# Pinned rows stay in view below the page; nothing to scroll.
	if not column.is_ancestor_of(row): return
	# The first row of a section brings its header with it, so the section's
	# name is never scrolled just out of view; the top row scrolls fully home.
	# Rows inside a panel (Now playing, the music player) count as the panel:
	# reaching its first row shows the whole panel, header included.
	var block: Control=row
	while block.get_parent()!=column and block.get_parent() is Control: block=block.get_parent()
	var position: int=rows.find(row)
	var shown := within_column(row)
	var top := shown.position.y
	# The first row that can be selected scrolls fully home too: greyed-out rows
	# above it (a setting a running game locks) can't be reached to reveal them.
	if position==0 or rows.slice(0, position).all(func(other): return other.disabled): top=0.0
	elif block!=row:
		if not block.is_ancestor_of(rows[position-1]): top=within_column(block).position.y
	elif row.get_index()>0 and column.get_child(row.get_index()-1) is Label: top=within_column(column.get_child(row.get_index()-1)).position.y
	# One scroll that shows the lead-in and the row. (Two ensure_control_visible
	# calls in a row overshot: the second measured positions the first had
	# already scrolled away from, leaving the selected row out of view.)
	var view := scroll.size.y
	var bottom := shown.end.y
	if bottom - top > view: top = bottom - view
	var at := float(scroll.scroll_vertical)
	if top < at: at = top
	elif bottom > at + view: at = bottom - view
	scroll.scroll_vertical = int(at)

## A control's place inside the scrolled column, which does not move as it scrolls.
func within_column(control: Control) -> Rect2:
	return Rect2(control.get_global_position() - column.get_global_position(), control.size)

## Labels that cost real work (a catalog rebuilt, a file read) are worked out
## once per render, not on every label refresh (ten a second).
var render_labels := {}
func once_per_render(key: String, make: Callable) -> String:
	if not render_labels.has(key): render_labels[key] = str(make.call())
	return render_labels[key]

func refresh_labels() -> void:
	if is_instance_valid(music_heading) and deck_text.is_valid():
		var lines: PackedStringArray=deck_text.call()
		music_heading.text=lines[0]; deck_detail.text=lines[1] if lines.size()>1 else ""
		deck_detail.visible=not deck_detail.text.is_empty()
	var row = selected_row()
	if mode=="pause":
		if host.video.loaded: subtitle.text = "Video · paused" if host.video.paused else "Video"
		elif host.emulator.loaded: subtitle.text = library.Registry.SYSTEMS.get(host.emulator.system_id, {}).get("name", "Game") + " · paused"
		else: subtitle.text = status_title
		subtitle.tooltip_text=GlyphText.plain(status_detail)
	elif mode=="help": subtitle.text="Game Library" if help_title=="Full game title" else "CRT XR · Help"
	elif mode=="music_browser": subtitle.text=music.music_dir+" · Page %d" % [music.music_page+1]
	elif mode=="videos": subtitle.text=videos.video_view_dir+(" · Page %d" % [videos.video_page+1] if videos.video_page>0 else "")
	elif mode=="video_folder": subtitle.text=videos.video_folder_dir
	elif mode=="plugin": subtitle.text=plugins.subtitle_text()
	elif mode=="activity": subtitle.text=activity.subtitle_text()
	elif mode=="storage": subtitle.text=storage_page.subtitle_text()
	elif mode=="sources": subtitle.text=sources.subtitle_text()
	elif mode=="plugin_text": subtitle.text=str(plugins.text_prompt.get("hint","On-screen keys or keyboard"))
	elif mode=="radio_url": subtitle.text="Direct MP3 streams · On-screen keys or keyboard"
	elif mode=="browser": subtitle.text = library.current_dir
	elif mode=="library":
		subtitle.text = ("Finding your games… %d found · You can browse while we look" % rom_index.total()) if rom_index.scanning else (count_caption(rom_index.total(),"game")+" · "+count_caption(rom_index.games.values().filter(func(found): return not found.is_empty()).size(),"console") if rom_index.total()>0 else "%d consoles supported · Your files stay where they are" % library.Registry.SYSTEMS.size())
	elif mode=="games":
		var count: int = games.game_entries().size()
		subtitle.text = count_caption(count,"game")
		if count>games.GAMES_PER_PAGE: subtitle.text += " · Page %d of %d · %s" % [games.game_page+1,ceili(float(count)/games.GAMES_PER_PAGE),games.page_letters()]
	elif mode in ["recent","favourites","most_played","added"]:
		subtitle.text = count_caption(games.history_paths().size(),"game")
	elif mode=="diary": subtitle.text = games.diary_subtitle()
	elif mode=="launch": subtitle.text = ""
	elif mode=="library_tools": subtitle.text = "Folders, SD cards and plugins such as RomM · Your files stay put"
	elif mode=="settings":
		# Only Picture has a context line: the scope being edited.
		subtitle.text = str(current_page.get("subtitle", ""))
	elif mode=="changed":
		var count: int = items.filter(func(item): return not item.get("disabled", false)).size()
		subtitle.text = count_caption(count, "setting") + " changed from their defaults"
	elif mode=="states": subtitle.text = GameTitle.of(host.emulator.rom_path)+" · %d slots" % play.STATE_SLOTS
	elif mode=="my_room": subtitle.text = "Room %d · %s" % [my_room+1,"✓ In use" if host.rooms.active()=="mine.%d" % my_room else ("Saved" if host.rooms.saved(my_room) else "Empty")]
	elif mode=="look": subtitle.text = looks.subtitle()
	elif mode=="plugin_settings": subtitle.text = plugin_settings.subtitle()
	elif mode=="this_game": subtitle.text = once_per_render("this_game", this_game.subtitle)
	elif mode=="game_info": subtitle.text = games.info_subtitle()
	elif mode=="achievements": subtitle.text = achievements_page.subtitle()
	elif mode=="look_games": subtitle.text = looks.chooser_subtitle()
	elif mode=="my_preset": subtitle.text = "Picture preset %d · %s" % [pictures.my_preset+1,"✓ Active" if pictures.applied_preset()=="mine.%d" % pictures.my_preset else ("Saved" if pictures.my_preset_saved(pictures.my_preset) else "Empty")]
	elif mode=="welcome": subtitle.text = welcome.subtitle()
	elif mode=="slot": subtitle.text = once_per_render("slot", func(): return "Scene %d  ·  %s" % [host.selected_profile+1,str(draft_names[host.selected_profile]) if draft_names.has(host.selected_profile) else setup_name()])
	else: subtitle.text = ""
	# Highlighted when Picture changes belong to one game or to videos, not everything.
	subtitle.add_theme_color_override("font_color",MenuSkin.AMBER if mode=="settings" and category==1 and not host.display_settings.content.is_empty() else MenuSkin.MUTED)
	# The context line only appears when it says something; on Settings a tab
	# without a scope or an editing note gives its rows the room instead.
	subtitle.visible = not preview and not subtitle.text.is_empty() and not location_bar.visible and mode != "pause"
	subtitle_row.visible = subtitle.visible
	# A scoped tab shows its strip in the context line's place, at the same height.
	refresh_scope_strip()
	if scope_strip.visible:
		if not settings_view(): subtitle_row.custom_minimum_size.y = subtitle.get_combined_minimum_size().y
		subtitle.visible = false
		subtitle_row.visible = true
	show_step_marks(welcome.number() if mode=="welcome" and subtitle.visible else 0)
	scan_icon.visible = mode=="library" and rom_index.scanning
	if mode in ["games","recent","favourites","most_played","added"] and not search_query.is_empty(): subtitle.text += " · Search: "+search_query
	if notification_time>0 and notification_context==state_key(): help_label.text = notification
	elif mode=="help": help_label.text=""
	elif mode=="favourites" and items.is_empty(): help_label.text = "No favourites yet. Select a game in any console list and press {X}."
	elif mode=="diary" and not items.any(func(item): return item.get("layout","")=="game"): help_label.text = games.diary_empty_text()
	elif mode=="library" and not rom_index.message.is_empty(): help_label.text=rom_index.message
	elif mode=="library": help_label.text=""
	elif exit_selected and footer_flat: help_label.text = ("Back to the room and the TV." if host.flat_screen else "Shows the game full-screen without the room or the TV, for playing without glasses.") + " Also F3, or View & glasses → Stereo & comfort."
	elif exit_selected: help_label.text = "Exit CRT XR. Your settings will be saved."
	elif chip_selected: help_label.text = "See what's downloading, waiting or needs you."
	elif row!=null: help_label.text = str(row.item.get("help",""))
	else: help_label.text = library.message if mode=="browser" else "Nothing here yet. {B} goes back."
	if mode=="library":
		help_frame.visible = not preview and not help_label.text.is_empty()
		help_label.visible = help_frame.visible
	elif mode=="diary":
		# The footer names the buttons: the box shows only for an empty page or a confirmation.
		help_frame.visible = not preview and ((notification_time>0 and notification_context==state_key()) or not items.any(func(item): return item.get("layout","")=="game"))
		help_label.visible = help_frame.visible
	elif mode=="games" or mode=="plugin":
		# Keep the list expanded (the footer already names the buttons), but show temporary action confirmations.
		help_frame.visible = not preview and notification_time>0 and notification_context==state_key()
		help_label.visible = help_frame.visible
	help_frame.modulate.a = 0.0 if help_label.text.is_empty() else 1.0
	if preview and row!=null: compact.text = "▸  %s    ‹  %s  ›" % [row.item.label,row.formatted_value()]
	update_settings_help(row)
	refresh_hints(row)

## The Settings help panel for the focused row: its name, its own help text and
## where its value comes from. A passing message ("Changed · Saved when you close
## the menu", "Editing All SNES games") has its own line, so it never replaces the help.
func update_settings_help(row) -> void:
	if not settings_view() or info_panel == null: return
	var origin := setting_origin(row)
	info_title.text = str(row.item.label).to_upper() if row != null else ""
	info_from.text = str(origin[0]) if not origin.is_empty() else ""
	info_source.text = str(origin[1]) if not origin.is_empty() else ""
	info_from.get_parent().visible = not origin.is_empty()
	info_notice.text = GlyphText.plain(notification) if notification_time>0 and notification_context==state_key() else ""
	info_notice.visible = not info_notice.text.is_empty()
	var help := str(row.item.get("help","")) if row != null else "Nothing here yet. {B} goes back."
	# An unavailable row leads with why; some reasons are already part of the help.
	var reason := str(row.item.get("disabled_reason","")) if row != null and row.disabled else ""
	if not reason.is_empty() and not help.contains(reason): help = reason + "\n\n" + help
	var key := "%s|%s" % [help, input_kind]
	if key == info_key: return
	info_key = key
	info_text.font_size = 20
	info_text.text = help
	fit_info_text.call_deferred(key)

## A long explanation drops to a smaller size before it is clipped at the slot's edge.
func fit_info_text(key: String) -> void:
	await get_tree().process_frame
	if key != info_key or not is_instance_valid(info_text) or not info_panel.is_visible_in_tree(): return
	if info_text.get_combined_minimum_size().y > info_slot.size.y: info_text.font_size = 16

## Where a setting's value comes from, as [caption, source]: a picture setting says
## which scope it is set at or inherited from; a changed setting names the default Y
## restores. Empty when there is nothing to add: a setting at its default already
## shows that value in its row, and actions and pages have none.
func setting_origin(row) -> Array:
	if row == null: return []
	var item: Dictionary = row.item
	if item.has("picture_field"): return catalog.picture_origin(str(item.picture_field))
	if item.has("detail_getter"): return ["SOURCE", str(item.detail_getter.call())]
	if item.has("default") and item.has("getter") and Row.differs(item):
		return ["DEFAULT", Row.format_value(item, true, item.default)]
	return []

func preview_available() -> bool:
	if mode in ["pause","welcome"]: return items.any(func(item): return item.get("quick_preview",false))
	if mode!="settings": return false
	return items.any(func(item): return item.get("visual",false) and not item.get("disabled",false) and item.kind!="action")

func count_caption(count: int, noun: String) -> String:
	return "%d %s%s" % [count,noun,"" if count==1 else "s"]

## Welcome back: the picked save large beside the buttons, the game above, and
## the strip of saves below (L1 / R1 picks; A on one continues from it).
func decorate_launch() -> void:
	var path: String = games.launch_path
	var header := HBoxContainer.new(); header.add_theme_constant_override("separation",16)
	if host.library_box_art: header.add_child(games.cover_panel(path, Vector2(88, 64)))
	var words := VBoxContainer.new(); words.add_theme_constant_override("separation",0); words.size_flags_vertical=Control.SIZE_SHRINK_CENTER; words.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var title := Label.new(); title.text = GameTitle.of(path)
	title.add_theme_font_size_override("font_size",30 + (3 if host.menu_large_text else 0)); MenuSkin.weigh(title,MenuSkin.BOLD)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; title.max_lines_visible = 2
	words.add_child(title)
	var meta := Label.new()
	var system: String = library.Registry.identify(path)
	var parts: Array = [str(library.Registry.SYSTEMS.get(system, {}).get("name", "Game"))]
	var played: String = games.play_label(path)
	if not played.is_empty(): parts.append(played)
	var last: int = host.play_history.last_played(path)
	if last > 0: parts.append("last played " + ago(last))
	meta.text = " · ".join(parts)
	meta.add_theme_font_size_override("font_size",17); meta.add_theme_color_override("font_color",MenuSkin.MUTED)
	words.add_child(meta); header.add_child(words)
	var hero := HBoxContainer.new(); hero.add_theme_constant_override("separation",22)
	var saves: Array = games.launch_saves(path)
	if not saves.is_empty():
		var pick: Dictionary = games.picked_save(path)
		var frame := Panel.new(); frame.custom_minimum_size = Vector2(432, 324)
		frame.add_theme_stylebox_override("panel", MenuSkin.box(Color("0b1640"), MenuSkin.AMBER, 3, 0))
		var picture := TextureRect.new(); picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.position = Vector2(4, 4); picture.size = frame.custom_minimum_size - Vector2(8, 8); picture.texture = play.state_picture(str(pick.path))
		frame.add_child(picture)
		if picture.texture == null:
			var none := Label.new(); none.text = "No picture with this save"; none.add_theme_color_override("font_color",MenuSkin.MUTED)
			none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; none.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			none.position = Vector2.ZERO; none.size = frame.custom_minimum_size; frame.add_child(none)
		var tag := Label.new(); tag.text = "%s · %s" % [games.save_name(int(pick.slot)), saved_when(int(pick.stamp))]
		tag.add_theme_font_size_override("font_size",18); tag.add_theme_color_override("font_color",Color("ffd27a"))
		tag.add_theme_stylebox_override("normal", MenuSkin.box(Color(0.02,0.04,0.14,0.85), Color.TRANSPARENT, 0, 6))
		tag.position = Vector2(10, frame.custom_minimum_size.y - 40); frame.add_child(tag)
		hero.add_child(frame)
	elif host.library_box_art:
		hero.add_child(games.cover_panel(path, Vector2(200, 228)))
	var actions := VBoxContainer.new(); actions.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("separation",10); hero.add_child(actions)
	var strip: Control = null
	for row in rows.duplicate():
		if str(row.item.id).begins_with("launch.save."):
			strip = row.get_parent(); continue
		row.get_parent().remove_child(row); actions.add_child(row)
	if not saves.is_empty():
		var note := Label.new(); note.text = "Continue starts from the save picked below. Fresh boot keeps in-game saves."
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; note.add_theme_font_size_override("font_size",16); note.add_theme_color_override("font_color",MenuSkin.MUTED)
		actions.add_child(note)
	var top: Array[Control] = [header, hero]
	if strip != null:
		var heading_label := Label.new(); heading_label.text = "YOUR SAVES · L1 / R1 TO PICK" if input_kind=="controller" else "YOUR SAVES · Q / E TO PICK"
		heading_label.add_theme_font_size_override("font_size",15); MenuSkin.weigh(heading_label,MenuSkin.BOLD); heading_label.add_theme_color_override("font_color",MenuSkin.MUTED)
		strip.get_parent().remove_child(strip)
		top.append_array([heading_label, strip])
	for i in range(top.size()):
		column.add_child(top[i]); column.move_child(top[i], i)
	select(selected_id,false)

## The pause menu's heading: the game or video by name, or a welcome.
func playing_title() -> String:
	if host.video.loaded: return host.video.title()
	if host.emulator.loaded: return GameTitle.of(host.emulator.rom_path)
	return "Welcome to CRT XR"

## Y on Home and the pause menu switches Flat view (not while a tile is being
## adjusted or previewed, where Y resets the value).
func flat_shortcut_available() -> bool:
	if mode != "pause" or preview: return false
	var row = selected_row()
	return row == null or editing_id != str(row.item.id)

## Flat view: flat screen on or off. Y on Home and the pause menu, F3, or the
## footer chip (with a pointer); the chip shows which view is in use.
func toggle_flat_view() -> void:
	var keep := exit_selected and footer_flat
	play_menu_sound(true)
	host.transition.around(func():
		host.set_flat_screen(not host.flat_screen)
		notify("Flat view on · the room is off" if host.flat_screen else "Flat view off · back in the room")
		if keep: reselect_flat_view.call_deferred())

func reselect_flat_view() -> void:
	if mode != "pause" or not flat_footer.visible: return
	exit_selected=true; footer_flat=true
	for row in rows: row.set_selected(false)
	refresh_labels()

func request_exit() -> void:
	if mode!="pause": return
	var detail := "Your place in this video and your settings will be saved." if host.video.loaded else ("An automatic resume point, settings and cartridge SRAM will be saved." if host.emulator.loaded else "Your settings will be saved.")
	ask("Exit CRT XR?",detail,host.request_exit)

## First-run setup's progress: one mark per step, the steps reached lit amber.
func show_step_marks(reached: int) -> void:
	step_marks.visible = reached > 0
	if reached <= 0: return
	var count: int = welcome.STEP_COUNT
	if step_marks.get_child_count() != count:
		for old in step_marks.get_children(): old.free()
		for i in range(count):
			var mark := Panel.new(); mark.custom_minimum_size = Vector2(26, 8)
			mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
			step_marks.add_child(mark)
	for i in range(count):
		var lit := i < reached
		step_marks.get_child(i).add_theme_stylebox_override("panel", MenuSkin.box(MenuSkin.AMBER if lit else Color("152763"), Color("fff0b0") if lit else Color("526fd0"), 2, 0))

func refresh_hints(row) -> void:
	var pad := input_kind=="controller"
	hints.controller=pad
	exit_footer.visible=mode=="pause" and not preview
	exit_footer.text="Exit"
	var exit_lit := exit_selected and not footer_flat
	exit_footer.add_theme_stylebox_override("normal",MenuSkin.box(Color("982830") if exit_lit else Color("701c28"),Color("ffc0a8") if exit_lit else Color("e87870"),2,6))
	# Flat view: amber edge while flat screen is on, bright when selected.
	flat_footer.visible=exit_footer.visible
	# The chip is the indicator: which view is in use, amber while flat. Y switches.
	# Names the view in use, like Room view; the amber edge marks Flat view as on.
	# The same length both ways, so the hints beside it keep their width.
	flat_footer.text="Flat view" if host.flat_screen else "Room view"
	var flat_lit := false
	var flat_edge: Color = MenuSkin.AMBER if host.flat_screen else Color("88a8e8")
	flat_footer.add_theme_stylebox_override("normal",MenuSkin.box(Color("4a3a10") if host.flat_screen else Color("142852"),Color("ffffff") if flat_lit else flat_edge,2,6))
	flat_footer.add_theme_stylebox_override("hover",MenuSkin.box(Color("2a3f8a"),Color("ffffff"),2,6))
	var back_caption := ("Return to visualiser" if host.visualizer.active else ("Return to game" if host.emulator.loaded else "Close menu")) if mode=="pause" else "Back"
	back_button.text=back_caption+("" if pad else "  [Backspace]")
	# One place for prompts: the footer. The header keeps the title and clock.
	back_button.visible=false
	back_glyph.visible=false
	for chip in category_keys: chip.visible=not pad
	category_pad_hint.visible=pad
	section_hint.text="Z / C"; section_hint.visible=not pad; section_pad_hint.visible=pad
	preview_button.visible=false
	preview_button.text="Preview" if pad else "Preview  [X]"
	preview_glyph.visible=false
	# One vocabulary everywhere: Deck glyphs for the pad, key names for the keyboard.
	var parts: Array=["D-pad Select" if mode in ["games","recent","favourites","most_played","added"] and host.game_list_columns>1 else "↑↓ Select"]
	var open := "A Open" if pad else "Enter Open"
	var go_back := "B Back" if pad else "Backspace Back"
	if mode=="pause" and preview:
		parts = ["↑↓ Setting", "←→ Adjust", "Y Reset", "B Quick settings" if pad else "Backspace Quick settings"]
	elif mode=="settings" and drawer_open:
		parts=["A Done" if pad else "Enter Done", "B Back" if pad else "Backspace Back"]
	elif mode=="settings":
		# Up and down need no saying here; the footer keeps room for what changes.
		parts=[]
		if row!=null and row.disabled: parts.append("Unavailable")
		elif row!=null:
			if row.item.kind=="toggle": parts.append("←→ Change")
			elif row.item.kind!="action": parts.append("←→ Adjust")
			elif str(row.item.get("value",""))=="Apply": parts.append("A Apply" if pad else "Enter Apply")
			else: parts.append(open)
			# Say what Y gives back: the default, the inherited picture, the console's value.
			if row.item.get("reach_actions") is Callable and not row.item.reach_actions.call().is_empty(): parts.append("Y Apply to…")
			elif row.item.has("default"): parts.append("Y " + str(row.item.get("reset_label", "Default")))
		if preview_available() and not preview: parts.append("X Preview")
		parts.append(("B Settings" if pad else "Backspace Settings") if preview else go_back)
	elif mode in ["games","recent","favourites","most_played","added"]:
		parts.append(open)
		if row!=null and row.item.has("rom_path"): parts.append_array(["X Favourite","Y Details" if search_query.is_empty() else "Y Clear search"])
		parts.append(go_back)
	elif mode=="browser": parts.append_array([open,go_back,"R1 Use folder"] if pad else [open,go_back])
	elif mode=="help": parts=["↑↓ Scroll",go_back]
	elif mode=="library":
		parts.append_array([open,go_back])
		if row!=null and str(row.item.get("id","")).begins_with("library.system."): parts.append("Y Console settings")
		if not host.default_rom_dir.is_empty(): parts.append("R1 Refresh" if pad else "R Refresh")
	elif mode=="pause":
		# While a quick tile is being adjusted, A and B both finish adjusting.
		if row!=null and editing_id==str(row.item.id): parts=["←→ Change", "A Done" if pad else "Enter Done", "B Done" if pad else "Backspace Done"]
		else:
			if row!=null and row.item.get("quick_preview",false): parts.append("A Preview" if pad else "Enter Preview")
			elif row!=null and row.item.get("quick",false): parts.append("A Adjust" if pad else "Enter Adjust")
			elif row!=null and row.item.kind in ["choice","number"]: parts.append("←→ Adjust")
			elif exit_selected: parts.append(("A " if pad else "Enter ") + ("Switch" if footer_flat else "Exit"))
			elif chip_selected: parts.append(("A " if pad else "Enter ") + "Activity")
			else: parts.append(open)
			if flat_shortcut_available(): parts.append("Y " + ("Room view" if host.flat_screen else "Flat view"))
			parts.append(("B " if pad else "Backspace ")+back_caption)
	elif mode=="diary":
		if row!=null and row.item.has("rom_path"): parts.append_array([open,"Y Details"])
		else: parts.append(open)
		parts.append_array(["←→ Earlier/later","L1/R1 Week·Month·Year" if pad else "Q/E Week·Month·Year",go_back])
	elif mode=="launch":
		parts.append_array(["A Select" if pad else "Enter Select"])
		if games.launch_saves(games.launch_path).size() > 1: parts.append("L1/R1 Pick save" if pad else "Q/E Pick save")
		parts.append(("B " if pad else "Backspace ") + games.launch_return_label())
	elif mode=="achievements": parts=achievements_page.hints(pad)
	elif mode=="game_info":
		parts.append(open)
		if games.info_sections().size() > 1: parts.append("L1/R1 Section" if pad else "Q/E Section")
		parts.append(go_back)
	elif mode=="confirm": parts.append_array(["A Choose" if pad else "Enter Choose","B Cancel" if pad else "Backspace Cancel"])
	elif mode=="welcome": parts=welcome.hints(row,pad)
	elif keys.active():
		var on_key: bool = row!=null and row.item.get("layout","")=="key"
		if pad: parts=["A Type" if on_key else open,keys.b_hint(),"X Space","Y Shift","L2 Symbols","Start Done"]
		else: parts=["Type or click keys","Enter Submit"]+([go_back] if rename_field.text.is_empty() else [])
	elif mode=="videos" and row!=null and row.item.has("continue_path"): parts.append_array([open,"Y Remove",go_back])
	elif mode=="plugin" and row!=null and row.item.has("alt_call"): parts.append_array([open,"Y "+str(row.item.alt_label),go_back])
	elif row!=null and row.item.has("alt_run"): parts.append_array([open,"Y "+str(row.item.get("alt_label","")),go_back])
	else: parts.append_array([open,go_back])
	hints.text=" · ".join(parts)

## A footer prompt clicked with the mouse does what its button would.
func footer_pressed(action: String) -> void:
	var control := action.get_slice(" ",0)
	if control in ["A","Enter"]: activate()
	elif control in ["B","Backspace"] and keys.active(): keys.press_b()
	elif control in ["B","Backspace"]: back()
	elif keys.active() and control in ["X","Y","Start"]: keys.button({"X":JOY_BUTTON_X,"Y":JOY_BUTTON_Y,"Start":JOY_BUTTON_START}[control])
	elif keys.active() and control=="L2": keys.trigger(JOY_AXIS_TRIGGER_LEFT)
	elif control=="X" and action.ends_with("Preview"): toggle_preview()
	elif control=="Y" and selected_row()!=null and selected_row().item.has("alt_run"): selected_row().item.alt_run.call()
	elif control=="Y" and mode=="plugin" and selected_row()!=null and selected_row().item.has("alt_call"): plugins.run_alt(selected_row().item)
	elif control=="Y" and not action.ends_with("Full title") and not action.ends_with("Clear search"): reset_option()
	elif control=="X" and action.ends_with("Skip setup"): welcome.skip()

func navigate_library(next: Vector2i) -> void:
	var row=selected_row()
	if row==null: return
	var x: int=row.item.nav_col
	var y: int=row.item.nav_row
	if next.x!=0:
		var closest=null
		for candidate in rows:
			if candidate.disabled or candidate.item.nav_row!=y: continue
			var dx:int=candidate.item.nav_col-x
			if signi(dx)!=next.x: continue
			if closest==null or absi(dx)<absi(int(closest.item.nav_col)-x): closest=candidate
		if closest!=null: select(closest.item.id)
	elif next.y!=0:
		var target := y+next.y
		var last_row := 0
		for candidate in rows: last_row=maxi(last_row,candidate.item.nav_row)
		while target>=0 and target<=last_row:
			var closest=null
			for candidate in rows:
				if candidate.disabled or candidate.item.nav_row!=target: continue
				if closest==null or abs(candidate.item.nav_col-x)<abs(closest.item.nav_col-x): closest=candidate
			if closest!=null: select(closest.item.id); return
			target+=next.y

func navigate(next: Vector2i) -> void:
	# The open drawer takes the D-pad: up and down step categories, right is Done.
	if settings_view() and drawer_open:
		if next.y!=0: step_category(next.y)
		elif next.x>0: close_drawer(true)
		return
	if exit_selected:
		if next.y<0: select(selected_id)
		return
	if chip_selected:
		if next.y>0: select(selected_id)
		return
	if mode=="help": scroll.scroll_vertical+=next.y*80; return
	if mode=="game_info" and next.y<0 and games.info_scrolled_past_selection(): scroll.scroll_vertical-=80; return
	if mode in ["library","alphabet"]: navigate_library(next); return
	if keys.active():
		keys.navigate_keys(next); return
	var index := -1
	for i in range(rows.size()):
		if rows[i].item.id==selected_id: index=i
	if index<0: return
	var from_row = rows[index]
	if rows[index].item.get("layout","")=="transport" and editing_id==selected_id:
		if next.x!=0: adjust(next.x); return
		finish_editing()
	if rows[index].item.get("layout","")=="tile" or rows[index].item.get("game_grid",false):
		var position: int=rows[index].item.tile_index
		var count: int=rows[index].item.tile_count
		var columns: int=int(rows[index].item.get("tile_columns",2))
		var first: int=index-position
		# A quick tile being adjusted takes left and right; up or down finishes.
		if editing_id==selected_id:
			if next.x!=0: adjust(next.x); return
			finish_editing()
		if next.x!=0:
			var beside := position+next.x
			while beside>=0 and beside<count and beside/columns==position/columns:
				if not rows[first+beside].disabled:
					select(rows[first+beside].item.id); break
				beside+=next.x
			return
		if next.y!=0:
			# Step a grid row at a time; prefer the same column, else the nearest.
			var line := position/columns+next.y
			while line>=0 and line*columns<count:
				var options: Array = range(line*columns, mini(line*columns+columns, count))
				options.sort_custom(func(a, b): return absi(a%columns-position%columns) < absi(b%columns-position%columns))
				for option in options:
					if not rows[first+option].disabled:
						select(rows[first+option].item.id); return
				line+=next.y
			# Past the grid: carry on from its first or last tile.
			index=first if next.y<0 else first+count-1
	if next.y!=0:
		var candidate := index+next.y
		if rows[index].item.get("layout","")=="transport":
			while candidate>=0 and candidate<rows.size() and rows[candidate].item.get("layout","")=="transport": candidate+=next.y
		while candidate>=0 and candidate<rows.size():
			if selectable(rows[candidate]):
				if rows[candidate].item.get("layout","")=="transport": select(lead_key(candidate))
				else: select(rows[aligned(candidate, from_row)].item.id)
				return
			candidate+=next.y
		# Setup pages with little to select, and a game's page, scroll their content instead.
		if mode in ["welcome","game_info"]: scroll.scroll_vertical+=next.y*80; return
		if mode=="pause" and next.y<0 and is_instance_valid(activity_chip) and activity_chip.visible:
			select_activity_chip(); return
		if mode=="pause" and next.y>0 and exit_footer.visible:
			finish_editing(); exit_selected=true
			for row in rows: row.set_selected(false)
			play_menu_sound(); refresh_labels()
	elif next.x!=0:
		if mode=="pause" and rows[index].item.get("layout","")=="transport":
			var candidate := index+next.x
			while candidate>=0 and candidate<rows.size() and rows[candidate].item.get("layout","")=="transport":
				if not rows[candidate].disabled: select(rows[candidate].item.id); return
				candidate+=next.x
		elif mode=="diary": games.step_diary(next.x)
		elif mode in ["browser","games","recent","favourites","most_played","added"]: jump_entries(next.x*10)
		elif mode=="settings" and next.x<0 and rows[index].item.kind=="action": return
		else: adjust(next.x)

## The key a row of deck keys is entered at: the one marked "lead", else the first.
func lead_key(index: int) -> String:
	var first := index
	while first>0 and rows[first-1].item.get("layout","")=="transport": first-=1
	var last := index
	while last<rows.size()-1 and rows[last+1].item.get("layout","")=="transport": last+=1
	for i in range(first,last+1):
		if rows[i].item.get("lead",false) and not rows[i].disabled: return str(rows[i].item.id)
	return str(rows[first].item.id)

func jump_entries(amount: int) -> void:
	if mode=="games":
		var listed := games.game_entries()
		if listed.is_empty(): return
		var current := games.game_page*games.GAMES_PER_PAGE
		for i in range(listed.size()):
			if "game:"+str(listed[i].path)==selected_id: current=i; break
		var target := clampi(current+amount,0,listed.size()-1)
		var target_id := "game:"+str(listed[target].path)
		var page := target/games.GAMES_PER_PAGE
		# Same page: just move, and the list follows as it does for up/down.
		if page==games.game_page: select(target_id); return
		remember(); games.game_page=page; games.system_pages[games.library_system]=games.game_page
		# New page: no saved offset, so the rebuilt list scrolls to the target
		# instead of restoring a stale position over it.
		memory[state_key()]={"id":target_id}
		render(); return
	var candidates: Array = []
	for row in rows:
		if row.disabled: continue
		if mode=="browser" and not str(row.item.id).begins_with("file:"): continue
		if mode in ["recent","favourites","most_played","added"] and row.item.get("layout","")!="game": continue
		candidates.append(row.item.id)
	if candidates.is_empty(): return
	var current := candidates.find(selected_id)
	var target := clampi((current if current>=0 else 0)+amount,0,candidates.size()-1)
	select(candidates[target])

func adjust(delta: int) -> void:
	var row = selected_row()
	if row != null and row.item.get("quick_preview",false) and mode in ["pause","welcome"] and not preview:
		toggle_preview()
		return
	if row!=null and row.item.kind=="seek":
		row.item.setter.call(float(row.item.getter.call())+10*delta); row.refresh(); return
	if row==null or row.disabled: return
	# The Welcome back page's Version row picks which copy of a game to play.
	var version_row: bool = mode=="launch" and str(row.item.id)=="launch.version"
	if mode!="settings" and mode!="welcome" and not version_row and not (mode=="pause" and (str(row.item.id).begins_with("video.") or row.item.get("quick",false))): return
	var item: Dictionary = row.item
	match item.kind:
		"number": item.setter.call(clampf(snappedf(float(item.getter.call())+delta*float(item.step),float(item.step)),item.min,item.max))
		"choice": item.setter.call(posmod(int(item.getter.call())+delta,item.choices.size()))
		"toggle": item.setter.call(delta>0)
	if version_row: return # choose_version re-renders the page
	row.refresh(); notify("Changed · Saved when you finish setup" if mode=="welcome" else "Changed · Saved when you close the menu")

func activate() -> void:
	if chip_selected: chip_selected=false; activity.open(); return
	if exit_selected and footer_flat: toggle_flat_view(); return
	if exit_selected: request_exit(); return
	# A with the drawer open is Done, and nothing more: the setting behind it is not touched.
	if settings_view() and drawer_open: close_drawer(true); return
	var row=selected_row()
	if row==null or row.disabled: return
	if row.item.get("quick",false):
		play_menu_sound(true)
		if row.item.get("quick_preview",false):
			if preview: adjust(1)
			else: toggle_preview()
			return
		if editing_id==str(row.item.id): finish_editing()
		else: start_editing(row)
		return
	if row.item.kind=="action":
		play_menu_sound(true)
		host.menu_vibrate(1.0, 0.07)
		row.item.action.call()
	elif row.item.kind=="seek": pass
	elif row.item.kind=="toggle": adjust(-1 if bool(row.item.getter.call()) else 1)
	elif row.item.get("visual",false) and not preview: toggle_preview()
	else: adjust(1)
	refresh_labels()

func reset_option() -> void:
	if drawer_open: return
	var row = selected_row()
	if row==null or row.disabled: return
	var reach: Array = row.item.reach_actions.call() if row.item.get("reach_actions") is Callable else []
	if not reach.is_empty():
		choose(str(row.item.label), "Where should this apply? Changes during play are for this game until you choose more.", reach)
		return
	if not row.item.has("default"): return
	if row.item.has("reset"): row.item.reset.call()
	else: row.item.setter.call(row.item.default)
	row.refresh(); notify("Selected option restored to its default")

func toggle_preview() -> void:
	if mode not in ["settings", "pause", "welcome"] or drawer_open: return
	if preview:
		remember(); keep_position_tile(); preview=false; clear_input(); render(); return
	if not preview_available(): return
	var row=selected_row()
	# On Home and the pause menu, X previews only the tile you are on; it never
	# jumps to another tile (it used to land on TV position from anywhere).
	if mode=="pause" and (row==null or row.disabled or not row.item.get("quick_preview",false)): return
	if row==null or row.disabled or not row.item.get("quick_preview" if mode in ["pause","welcome"] else "visual",false):
		for candidate in rows:
			if not candidate.disabled and candidate.item.get("quick_preview" if mode in ["pause","welcome"] else "visual",false):
				select(candidate.item.id,false); break
	finish_editing(); remember(); preview=true; clear_input(); render()

## The pause menu's height tile exists only in the preview: leaving it from
## there comes back to the TV position tile it opened from.
func keep_position_tile() -> void:
	if mode == "pause" and selected_id == "pause.view.height_offset":
		selected_id = "pause.view.distance"
		memory[state_key()] = {"id":selected_id, "scroll":memory.get(state_key(), {}).get("scroll", 0)}

## Everything on its way (jobs.gd), owned by the main scene; null before it exists.
func jobs() -> Node:
	var list = host.get("jobs") if host != null else null
	return list if list != null and is_instance_valid(list) else null

func connect_activity() -> void:
	if chip_connected or jobs() == null: return
	chip_connected = true
	jobs().changed.connect(update_activity_chip)
	jobs().moved.connect(func(_job): update_activity_chip())
	update_activity_chip()

## The chip shows the count and the lead job's progress; amber when something needs you.
func update_activity_chip() -> void:
	if not is_instance_valid(activity_chip): return
	var text: String = jobs().chip_text() if jobs() != null else ""
	activity_chip.text = " %s " % text
	activity_chip.visible = not text.is_empty()
	var alert := text.begins_with("!")
	var lit := chip_selected and activity_chip.visible
	var ink := MenuSkin.AMBER if alert else Color("68e8f8")
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]: activity_chip.add_theme_color_override(state, ink)
	activity_chip.add_theme_stylebox_override("normal", MenuSkin.box(Color("000c20"), Color("ffffff") if lit else (Color("a88820") if alert else Color("3858a0")), 2, 4))
	activity_chip.add_theme_stylebox_override("hover", MenuSkin.box(Color("001a40"), Color("ffffff"), 2, 4))
	activity_chip.add_theme_stylebox_override("pressed", MenuSkin.box(Color("001a40"), Color("ffffff"), 2, 4))
	if chip_selected and not activity_chip.visible:
		chip_selected = false
		select(selected_id)

func select_activity_chip() -> void:
	finish_editing(); chip_selected = true
	for row in rows: row.set_selected(false)
	update_activity_chip(); play_menu_sound(); refresh_labels()

## While a game is loaded the library is only scanned if you're looking at it:
## the pause menu must not touch the SD card behind the game's back (a scan
## started then, after a download say, carries on when the game closes).
func scan_allowed() -> bool:
	return not host.emulator.loaded or mode in ["library","library_tools","games"]

## Only the subtitle and chip: a job's progress moved on the Activity page.
func refresh_subtitle_only() -> void:
	if mode == "activity" and is_instance_valid(subtitle): subtitle.text = activity.subtitle_text()

func notify(message: String) -> void:
	notification = message; notification_time=4.0; notification_context=state_key()
	refresh_labels()

func show_error(message: String) -> void:
	error_label.text=message; error_label.show()

func clear_input() -> void:
	direction=Vector2i.ZERO; repeat_remaining=0
	dpad.clear()
	for button in held:
		if held[button]: blocked[button]=true
	stick_blocked = stick.length()>.55
	default_armed=false

func release_input(event: InputEvent) -> void:
	# Releases can arrive after an action closes the menu. Keep the latch honest
	# without dispatching actions to a hidden screen.
	if event is InputEventJoypadButton and not event.pressed:
		held[event.button_index]=false
		blocked.erase(event.button_index)
	if not visible and event is InputEventJoypadMotion:
		if event.axis in [JOY_AXIS_TRIGGER_LEFT,JOY_AXIS_TRIGGER_RIGHT] and event.axis_value<.25:
			triggers[event.axis]=false
		if event.axis==JOY_AXIS_LEFT_X: stick.x=event.axis_value
		if event.axis==JOY_AXIS_LEFT_Y: stick.y=event.axis_value

func note_input(event: InputEvent) -> void:
	if (event is InputEventJoypadButton and event.pressed) or (event is InputEventJoypadMotion and absf(event.axis_value)>.55):
		set_input_kind("controller")
	elif event is InputEventKey and event.pressed:
		set_input_kind("keyboard")
	elif event is InputEventMouse:
		# The Deck's trackpad can emit mouse events while using its controls.
		if not deck_controls: set_input_kind("keyboard")

func handle(event: InputEvent) -> bool:
	note_input(event)
	# A console button waiting for its new control takes the next press.
	if controls.handle(event): return true
	if event is InputEventMouse: return false
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if device!=event.device:
			clear_input(); held.clear(); blocked.clear(); stick=Vector2.ZERO; stick_blocked=false; triggers.clear()
			device=event.device
	if event is InputEventJoypadButton:
		held[event.button_index]=event.pressed
		if not event.pressed:
			blocked.erase(event.button_index)
			if mode=="browser" and event.button_index==JOY_BUTTON_RIGHT_SHOULDER:
				if default_armed:
					if games.set_default(library.current_dir): play_navigation_click()
				default_armed=false
		elif blocked.has(event.button_index): return true
		if event.button_index in [JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_DOWN,JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_DPAD_RIGHT]:
			dpad[event.button_index]=event.pressed; update_direction(); return true
		if not event.pressed: return true
		if keys.active() and keys.button(event.button_index): return true
		match event.button_index:
			JOY_BUTTON_A: activate()
			JOY_BUTTON_B: back()
			JOY_BUTTON_Y:
				if selected_row()!=null and selected_row().item.has("alt_run"): selected_row().item.alt_run.call()
				elif mode=="plugin" and selected_row()!=null and selected_row().item.has("alt_call"): plugins.run_alt(selected_row().item)
				elif mode=="videos" and selected_row()!=null and selected_row().item.has("continue_path"): videos.remove_continue(str(selected_row().item.continue_path))
				elif flat_shortcut_available(): toggle_flat_view()
				elif mode=="browser": games.open_default()
				elif mode in ["games","recent","favourites","most_played","added","diary"]: games.game_title_action()
				elif mode=="library" and selected_row()!=null and str(selected_row().item.get("id","")).begins_with("library.system."): games.open_console_page(str(selected_row().item.id).trim_prefix("library.system."))
				else: reset_option()
			JOY_BUTTON_X:
				if mode=="welcome": welcome.skip()
				elif mode=="browser": games.open_cards()
				elif mode in ["games","recent","favourites","most_played","added"]: games.toggle_favourite()
				else: toggle_preview()
			JOY_BUTTON_RIGHT_STICK: host.recenter()
			JOY_BUTTON_BACK: change_scope(1)
			JOY_BUTTON_START:
				if mode in ["settings", "changed"]: open_changed()
			JOY_BUTTON_LEFT_SHOULDER:
				if mode=="browser":
					var before: String = library.current_dir
					default_armed=false; games.open_folder(library.current_dir.get_base_dir())
					if library.current_dir != before: play_navigation_click()
				elif mode=="games": games.change_game_page(-1)
				elif mode=="launch": games.pick_save(-1)
				elif mode=="game_info": games.step_info_section(-1)
				elif mode=="achievements": achievements_page.step_group(-1)
				elif mode=="diary": games.step_diary_view(-1)
				else: step_category(-1)
			JOY_BUTTON_RIGHT_SHOULDER:
				if mode=="browser": default_armed=not held.get(JOY_BUTTON_LEFT_SHOULDER,false)
				elif mode=="games": games.change_game_page(1)
				elif mode=="library": games.refresh_library(); play_navigation_click()
				elif mode=="launch": games.pick_save(1)
				elif mode=="game_info": games.step_info_section(1)
				elif mode=="achievements": achievements_page.step_group(1)
				elif mode=="diary": games.step_diary_view(1)
				else: step_category(1)
		return true
	if event is InputEventJoypadMotion:
		if event.axis in [JOY_AXIS_TRIGGER_LEFT,JOY_AXIS_TRIGGER_RIGHT]:
			if event.axis_value<.25: triggers[event.axis]=false
			elif event.axis_value>.65 and not triggers.get(event.axis,false):
				triggers[event.axis]=true
				if keys.active(): keys.trigger(event.axis); return true
				switch_section(-1 if event.axis==JOY_AXIS_TRIGGER_LEFT else 1)
		elif event.axis in [JOY_AXIS_LEFT_X,JOY_AXIS_LEFT_Y]:
			if event.axis==JOY_AXIS_LEFT_X: stick.x=event.axis_value
			else: stick.y=event.axis_value
			if stick.length()<.25: stick_blocked=false
			update_direction()
		return true
	if event is InputEventKey:
		if mode in ["games","recent","favourites","most_played","videos"]:
			if event.pressed and not event.echo and event.ctrl_pressed and event.physical_keycode==KEY_F:
				clear_input(); search_field.grab_focus(); return true
			if search_field.has_focus():
				if event.pressed and event.physical_keycode in [KEY_DOWN,KEY_UP,KEY_ENTER,KEY_KP_ENTER]:
					search_field.release_focus(); select(selected_id,false); return true
				return false
		if keys.active():
			# Keys always reach the field, even after the pad or the mouse had the focus.
			if get_viewport().gui_get_focus_owner()!=rename_field: keys.focus_entry()
			if event.pressed and event.physical_keycode==KEY_BACKSPACE and keys.physical_backspace(event.echo): return true
			if event.pressed and event.physical_keycode in [KEY_ENTER,KEY_KP_ENTER] and mode=="video_search": videos.run_video_search(); return true
			if event.pressed and event.physical_keycode in [KEY_ENTER,KEY_KP_ENTER] and mode=="plugin_text": plugins.submit_text(); return true
			if event.pressed and event.physical_keycode in [KEY_ENTER,KEY_KP_ENTER] and mode=="game_search": games.run_game_search(); return true
			if event.pressed and event.physical_keycode==KEY_DOWN:
				select(keys.SUBMIT.get(mode,"rename.save")); return true
			return false
		var moves := {KEY_UP:Vector2i.UP,KEY_DOWN:Vector2i.DOWN,KEY_LEFT:Vector2i.LEFT,KEY_RIGHT:Vector2i.RIGHT}
		if moves.has(event.physical_keycode):
			if event.pressed and not event.echo: direction=moves[event.physical_keycode]; repeat_remaining=.35; navigate(direction)
			elif not event.pressed: direction=Vector2i.ZERO
			return true
		if event.pressed and not event.echo:
			match event.physical_keycode:
				KEY_ENTER,KEY_SPACE: activate()
				KEY_BACKSPACE: back()
				KEY_Y:
					if selected_row()!=null and selected_row().item.has("alt_run"): selected_row().item.alt_run.call()
					elif mode=="plugin" and selected_row()!=null and selected_row().item.has("alt_call"): plugins.run_alt(selected_row().item)
					elif mode=="videos" and selected_row()!=null and selected_row().item.has("continue_path"): videos.remove_continue(str(selected_row().item.continue_path))
					elif flat_shortcut_available(): toggle_flat_view()
					elif mode in ["games","recent","favourites","most_played","added","diary"]: games.game_title_action()
					elif mode=="library" and selected_row()!=null and str(selected_row().item.get("id","")).begins_with("library.system."): games.open_console_page(str(selected_row().item.id).trim_prefix("library.system."))
					else: reset_option()
				KEY_X:
					if mode=="welcome": welcome.skip()
					elif mode in ["games","recent","favourites","most_played","added"]: games.toggle_favourite()
					else: toggle_preview()
				KEY_J:
					if mode in ["games","recent","favourites","most_played","added"]: games.open_alphabet()
				KEY_R:
					if mode=="library": games.refresh_library()
				KEY_TAB:
					step_category(-1 if event.shift_pressed else 1)
				KEY_Q:
					if mode=="launch": games.pick_save(-1)
					elif mode=="game_info": games.step_info_section(-1)
					elif mode=="achievements": achievements_page.step_group(-1)
					elif mode=="diary": games.step_diary_view(-1)
					else: step_category(-1)
				KEY_E:
					if mode=="launch": games.pick_save(1)
					elif mode=="game_info": games.step_info_section(1)
					elif mode=="achievements": achievements_page.step_group(1)
					elif mode=="diary": games.step_diary_view(1)
					else: step_category(1)
				KEY_S:
					change_scope(-1 if event.shift_pressed else 1)
				KEY_F:
					if mode in ["settings", "changed"]: open_changed()
				KEY_Z:
					switch_section(-1)
				KEY_C:
					switch_section(1)
		return true
	return false

func update_direction() -> void:
	var next := Vector2i(int(dpad.get(JOY_BUTTON_DPAD_RIGHT,false))-int(dpad.get(JOY_BUTTON_DPAD_LEFT,false)),int(dpad.get(JOY_BUTTON_DPAD_DOWN,false))-int(dpad.get(JOY_BUTTON_DPAD_UP,false)))
	if next==Vector2i.ZERO and not stick_blocked and stick.length()>.55:
		next = Vector2i(int(signf(stick.x)),0) if absf(stick.x)>absf(stick.y) else Vector2i(0,int(signf(stick.y)))
	if next!=direction:
		direction=next; repeat_remaining=.35
		if next!=Vector2i.ZERO: navigate(next)

func _process(delta: float) -> void:
	keys.tick(delta)
	# The drawer's one timer: it counts down from the last shoulder press.
	if drawer_open:
		drawer_time -= delta
		if drawer_time <= 0.0: close_drawer()
	if screensaver_allowed():
		idle_time += delta
		if idle_time >= host.menu_screensaver_delay:
			# Or switch the TV off, like leaving a set on standby.
			if host.menu_screensaver_style == 1:
				idle_time = 0.0
				host.sleep_tv(false)
			else: begin_screensaver()
	else:
		idle_time = 0.0
		if is_instance_valid(screensaver): end_screensaver()
	if is_instance_valid(boot) and boot.active: return
	scan_refresh_elapsed+=delta
	var welcome_found := mode=="welcome" and welcome.step=="found"
	if (mode=="library" or welcome_found) and rom_index.scanning and scan_refresh_elapsed>.25 and scan_revision!=rom_index.revision:
		scan_refresh_elapsed=0; scan_revision=rom_index.revision; remember(); render()
	if rom_index.scanning and scan_allowed() and rom_index.step():
		if mode in ["library","games"] or welcome_found:
			remember(); render()
	if preview and size.y>190: fit_panel()
	if direction!=Vector2i.ZERO:
		repeat_remaining-=delta
		if repeat_remaining<=0: navigate(direction); repeat_remaining=.10
	notification_time=maxf(0,notification_time-delta)
	refresh_elapsed+=delta
	if refresh_elapsed>=.1:
		refresh_elapsed=0
		for row in rows: row.refresh()
		refresh_labels()

func set_input_kind(kind: String) -> void:
	if kind==input_kind: return
	input_kind=kind
	help_label.controller=kind=="controller"; error_label.controller=kind=="controller"; info_text.controller=kind=="controller"
	search_field.visible=kind=="keyboard" and mode in ["games","recent","favourites","most_played","videos"] and (mode!="videos" or videos.videos_shown())
	if keys.active(): keys.focus_entry()
	if kind=="controller" and search_field.has_focus():
		search_field.release_focus(); select(selected_id,false)
	refresh_labels()

func update_search(value: String) -> void:
	remember(); clear_input(); search_query=value; games.game_page=0; videos.video_page=0; render()


























func open_help(title: String, copy: String) -> void:
	remember(); help_origin=snapshot(); help_title=title; help_copy=copy
	mode="help"; clear_input()
	if not memory.has(state_key()): memory[state_key()]={"id":"","scroll":0}
	render()


func apply_accessibility() -> void:
	host.power_on.reduced_motion=host.menu_reduced_motion
	host.world.set_reduced_motion(host.menu_reduced_motion)
	MenuSkin.set_motion(not host.menu_reduced_motion)
	if host.menu_reduced_motion and is_instance_valid(focus_tween): focus_tween.kill()
	refresh()

func style_rows() -> void:
	for row in rows:
		if row.item.get("layout","") in ["transport","card"] or row.item.has("tile_look"): continue
		# Settings rows use the compact sizes so a label, its meter and its value share one 56 px row.
		var compact: bool = row.item.get("compact",false) or row.item.get("settings_row",false)
		var hero: bool=row.item.get("hero",false)
		row.title_label.add_theme_font_size_override("font_size",(23 if host.menu_large_text else 20) if compact else ((32 if host.menu_large_text else 29) if hero else (27 if host.menu_large_text else 24)))
		if row.item.get("plain",false): row.title_label.add_theme_font_size_override("font_size",20 if host.menu_large_text else 18)
		if row.item.has("title_size"): row.title_label.add_theme_font_size_override("font_size", int(row.item.title_size) + (3 if host.menu_large_text else 0))
		row.value_label.add_theme_font_size_override("font_size",(21 if host.menu_large_text else 18) if compact else (25 if host.menu_large_text else 22))
		# A row built off-screen keeps reporting its labels' old font height after
		# the size changes here, until they measure again: re-read with the stale
		# 22 px value, a compact tile set itself 1 px taller than the same tile
		# built on screen, and the page shifted as tiles came and went.
		row.title_label.update_minimum_size(); row.value_label.update_minimum_size()
		row.sync_content_height()
		if host.menu_high_contrast:
			row.title_label.add_theme_color_override("font_color",Color.WHITE)
			row.value_label.add_theme_color_override("font_color",Color.WHITE)
			row.unavailable_label.add_theme_color_override("font_color",Color("dddddd"))
	# Stronger contrast trades the space backdrop for plain black and a light frame.
	if host.menu_high_contrast: add_theme_stylebox_override("panel",MenuSkin.box(Color("000000"),Color("cccccc"),2,0))
	else: remove_theme_stylebox_override("panel")
	backdrop.visible=not host.menu_high_contrast
	reading_shade.visible = mode == "settings" and not preview and not host.menu_high_contrast






func play_navigation_click() -> void:
	if not host.menu_sounds or sound_player == null: return
	sound_player.stream = NAV_CLICK
	sound_player.play()

func play_menu_sound(confirm := false) -> void:
	if not host.menu_sounds or sound_player==null: return
	var samples := PackedByteArray()
	var count := 1323 if confirm else 660
	samples.resize(count*2)
	for i in range(count):
		var wave := sin(float(i)*TAU*(660.0 if confirm else 440.0)/22050.0)*.25*(1.0-float(i)/count)
		samples.encode_s16(i*2,int(wave*32767))
	var sound := AudioStreamWAV.new(); sound.format=AudioStreamWAV.FORMAT_16_BITS; sound.mix_rate=22050; sound.data=samples
	sound_player.stream=sound; sound_player.play()
