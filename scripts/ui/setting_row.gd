extends Button
signal selected(id: String)
signal adjust_requested(id: String, direction: int)
const MenuSkin = preload("res://scripts/ui/menu_theme.gd")
const InputGlyph = preload("res://scripts/ui/input_glyph.gd")
const GlyphText = preload("res://scripts/ui/glyph_text.gd")
const RowIcon = preload("res://scripts/ui/row_icon.gd")
const SegmentBar = preload("res://scripts/ui/segment_bar.gd")
## Values read in the yellow the console menus used for numbers.
const VALUE := MenuSkin.VALUE
## Optional item keys: "row_icon" (see row_icon.gd) leads the row; "emphasis" is
## "primary" for a screen's main action or "danger" for one that forgets
## something; "compact" draws a smaller row for secondary places. Settings pages
## set "settings_row": one 56 px line with a label, its meter inline and the value
## (arrows appear on the focused row only), and "plain" for a quiet note line.
const DANGER := Color("f87860")
var item: Dictionary
var setting_detail_label: Label
var title_label: Label
var unavailable_label: Label
var value_label: Label
var marker: Label
var track: ProgressBar
var range_min_label: Label
var range_max_label: Label
var selected_now := false
var adjust_buttons: Array[Button] = []
var content_margin: MarginContainer
var content: VBoxContainer
var words: VBoxContainer
var value_group: HBoxContainer
var meter: HBoxContainer
var descriptive_value := false
## Video rows lead with a small picture; it arrives later, so the video icon
## holds its place until set_thumbnail() is called.
var thumbnail: TextureRect
## The row's pixel panel, drawn behind everything; the marquee when selected.
var panel: ColorRect
var segments: Control
## A quick tile being adjusted: its arrows show and its marquee turns amber.
var editing := false
## A Settings row (see the item keys above).
var tight := false

func configure(definition: Dictionary) -> void:
	item=definition
	tight=bool(item.get("settings_row",false))
	name="Row_"+str(item.id).sha256_text().left(12)
	custom_minimum_size=Vector2(0,56)
	size_flags_horizontal=Control.SIZE_EXPAND_FILL
	focus_mode=Control.FOCUS_ALL
	content_margin=MarginContainer.new()
	content_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# An inline quick tile (Home and Pause: icon, name left, value right) keeps its margins slim.
	var inline: bool = item.get("inline",false)
	for side in ["left","right"]: content_margin.add_theme_constant_override("margin_"+side,(14 if side == "left" else 8) if tight else (12 if inline else 16 + (int(item.get("indent", 0)) if side == "left" else 0)))
	for side in ["top","bottom"]: content_margin.add_theme_constant_override("margin_"+side,2 if item.get("plain",false) else (6 if item.get("compact",false) or tight else 10))
	content_margin.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(content_margin)
	content=VBoxContainer.new(); content.add_theme_constant_override("separation",8)
	content.mouse_filter=Control.MOUSE_FILTER_IGNORE; content_margin.add_child(content)
	if item.get("hero",false) or tight: content.alignment=BoxContainer.ALIGNMENT_CENTER
	# A save card centres its name over its time; other stacked tiles (quick
	# settings) keep their icon beside the name and put only the value below.
	var stacked: bool = item.get("no_value", false)
	var line: BoxContainer = VBoxContainer.new() if stacked else HBoxContainer.new()
	line.add_theme_constant_override("separation",6 if stacked else (10 if tight or inline else 16))
	line.mouse_filter=Control.MOUSE_FILTER_IGNORE; content.add_child(line)
	# The outline carries focus; do not reserve a competing arrow column.
	# Keep the changed-value dot outside the title's wrapping/layout bounds.
	marker=Label.new(); marker.text="•"; marker.mouse_filter=Control.MOUSE_FILTER_IGNORE
	marker.add_theme_font_size_override("font_size",14)
	marker.add_theme_color_override("font_color",VALUE)
	add_child(marker)
	# Top-left, in the row's padding: the value is right-aligned, so a dot in the
	# top-right corner sat on the last letter of short values ("On").
	marker.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	marker.position=Vector2(3,-1)
	if item.has("disclosure"):
		var disclosure := Label.new()
		disclosure.text = item.disclosure
		disclosure.custom_minimum_size.x = 20
		disclosure.add_theme_font_size_override("font_size",20)
		disclosure.add_theme_color_override("font_color",MenuSkin.AMBER)
		disclosure.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(disclosure)
	var emphasis := str(item.get("emphasis",""))
	var is_exit := str(item.get("id", "")) in ["exit", "home.exit"]
	var tint := MenuSkin.TEXT if is_exit else (MenuSkin.AMBER if emphasis=="primary" else (DANGER if emphasis=="danger" else MenuSkin.MUTED))
	if item.has("thumbnail_path"):
		# Video frames fill a 4:3 slot; box art and saves fit theirs whole.
		var slot_size: Vector2 = item.get("thumbnail_size",Vector2(64,48))
		var slot := Control.new(); slot.custom_minimum_size=slot_size; slot.size_flags_vertical=Control.SIZE_SHRINK_CENTER
		slot.mouse_filter=Control.MOUSE_FILTER_IGNORE; line.add_child(slot)
		if stacked: slot.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
		if item.get("thumbnail_well", false):
			# Game covers sit in a recessed well, so every row lines up whether or
			# not it has art; without art the well shows the console instead.
			var well := Panel.new(); well.size=slot_size; well.mouse_filter=Control.MOUSE_FILTER_IGNORE
			well.add_theme_stylebox_override("panel",MenuSkin.box(Color(0.02,0.04,0.12,0.75),Color(0.45,0.55,0.85,0.35),1,0))
			slot.add_child(well)
		if item.has("thumbnail_console"):
			var glyph = preload("res://scripts/ui/console_glyph.gd").new()
			glyph.kind=str(item.thumbnail_console); glyph.custom_minimum_size=Vector2(48,48); glyph.size=Vector2(48,48)
			glyph.position=(slot_size-Vector2(48,48))*0.5; glyph.modulate=Color(1,1,1,0.55); glyph.mouse_filter=Control.MOUSE_FILTER_IGNORE
			slot.add_child(glyph)
		else:
			var placeholder := RowIcon.new(str(item.get("thumbnail_icon","video")),tint); placeholder.position=(slot_size-Vector2(30,30))*0.5; slot.add_child(placeholder)
		thumbnail=TextureRect.new(); thumbnail.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		thumbnail.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED if item.has("thumbnail_size") else TextureRect.STRETCH_SCALE
		var inset: float = 3.0 if item.get("thumbnail_well", false) else 0.0
		thumbnail.size=slot_size-Vector2(inset,inset)*2; thumbnail.position=Vector2(inset,inset); thumbnail.mouse_filter=Control.MOUSE_FILTER_IGNORE; slot.add_child(thumbnail)
		set_thumbnail(item.get("thumbnail"))
	elif item.has("row_icon") and not stacked: line.add_child(RowIcon.new(str(item.row_icon),tint))
	words=VBoxContainer.new(); words.add_theme_constant_override("separation",3)
	words.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	words.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	words.mouse_filter=Control.MOUSE_FILTER_IGNORE; line.add_child(words)
	title_label=Label.new(); title_label.text=item.label
	if stacked: title_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size",22 if item.has("disclosure") else 24); MenuSkin.weigh(title_label,MenuSkin.SEMIBOLD)
	title_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	title_label.max_lines_visible=3
	# An inline tile is one 44 px line: a long name is trimmed, not wrapped onto a second.
	if inline: title_label.autowrap_mode=TextServer.AUTOWRAP_OFF; title_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.mouse_filter=Control.MOUSE_FILTER_IGNORE; words.add_child(title_label)
	MenuSkin.shadow(title_label)
	if emphasis in ["primary","danger"]: title_label.add_theme_color_override("font_color",tint)
	# On Settings the help panel names where a value comes from; the row stays one line.
	if item.has("detail_getter") and not tight:
		setting_detail_label = Label.new()
		if stacked: setting_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		setting_detail_label.add_theme_font_size_override("font_size",16)
		setting_detail_label.add_theme_color_override("font_color",MenuSkin.MUTED)
		setting_detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# A sentence (an achievement's description) wraps instead of widening the row.
		if item.get("detail_wraps", false):
			setting_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			setting_detail_label.add_theme_font_size_override("font_size",17)
		words.add_child(setting_detail_label)
	value_group=HBoxContainer.new(); value_group.add_theme_constant_override("separation",int(item.get("value_gap",8)))
	value_group.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	value_group.mouse_filter=Control.MOUSE_FILTER_IGNORE; line.add_child(value_group)
	value_label=Label.new(); value_label.add_theme_font_size_override("font_size",22)
	value_label.add_theme_color_override("font_color",VALUE)
	MenuSkin.shadow(value_label)
	value_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	value_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	value_label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	descriptive_value=item.kind=="action" and str(item.get("value","")).length()>16
	if descriptive_value:
		value_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
		value_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		value_label.add_theme_color_override("font_color",MenuSkin.MUTED)
		words.add_child(value_label)
	else: value_group.add_child(value_label)
	# A stacked tile puts its value under its name: ‹ value › across the tile.
	if item.get("stacked",false):
		line.remove_child(value_group); content.add_child(value_group)
		value_group.alignment=BoxContainer.ALIGNMENT_CENTER
		value_group.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		content.add_theme_constant_override("separation",2)
		# A stacked action (a save card) has no value line to keep room for.
		if item.get("no_value", false): value_group.visible=false
	for input in item.get("value_inputs", []): value_group.add_child(InputGlyph.new(input))
	# A small mark in place of a value, such as the heart on a favourite game.
	if item.has("value_icon"): value_group.add_child(RowIcon.new(str(item.value_icon), VALUE))
	if item.kind in ["number", "choice"]:
		value_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT if inline else HORIZONTAL_ALIGNMENT_CENTER
	if item.kind=="choice":
		value_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		# An inline tile keeps to one 44 px line, so a long value ("Whole display") is trimmed.
		if inline: value_label.autowrap_mode=TextServer.AUTOWRAP_OFF; value_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	# Under a stacked tile's name, the value keeps to one line across the tile.
	if item.get("stacked",false):
		value_label.custom_minimum_size.x=0
		value_label.autowrap_mode=TextServer.AUTOWRAP_OFF
		value_label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		value_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		value_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	if item.kind in ["number","choice"]:
		# ‹ value › reads as a selector and fills the row's edge like toggle values.
		for direction in [-1,1]:
			var arrow := Button.new(); arrow.text="‹" if direction<0 else "›"
			arrow.custom_minimum_size=Vector2(float(item.get("arrow_width",14 if tight else 30)),30)
			# The dot font's taller lines would push a 22 px arrow past the row's bounds.
			arrow.add_theme_font_size_override("font_size",18)
			arrow.size_flags_vertical=Control.SIZE_SHRINK_CENTER
			arrow.focus_mode=Control.FOCUS_NONE
			for style in ["normal","hover","pressed","disabled"]:
				arrow.add_theme_stylebox_override(style,MenuSkin.box(Color("44403a") if style in ["hover","pressed"] else Color.TRANSPARENT,Color.TRANSPARENT,0,2))
			arrow.pressed.connect(func():
				if not disabled: adjust_requested.emit(item.id,direction))
			value_group.add_child(arrow); adjust_buttons.append(arrow)
			if direction<0: value_group.move_child(arrow,0)
	# Actions, toggles and compact quick controls never display a meter.
	# Retain the public hidden track, but avoid constructing its unused subtree.
	track = ProgressBar.new()
	if item.kind == "number" and item.get("meter", true):
		meter=HBoxContainer.new(); meter.add_theme_constant_override("separation",10)
		meter.mouse_filter=Control.MOUSE_FILTER_IGNORE
		# A Settings row keeps its meter on the same line, a fixed 170 px so the
		# bars of a page line up; the range labels are left off.
		if tight:
			meter.custom_minimum_size.x=170; meter.size_flags_vertical=Control.SIZE_SHRINK_CENTER
			line.add_child(meter); line.move_child(meter,value_group.get_index())
		else: content.add_child(meter)
		range_min_label=Label.new(); range_max_label=Label.new()
		for label in [range_min_label,range_max_label]:
			label.add_theme_font_size_override("font_size",16)
			label.add_theme_color_override("font_color",MenuSkin.MUTED)
			label.mouse_filter=Control.MOUSE_FILTER_IGNORE
		meter.add_child(range_min_label)
		track.custom_minimum_size.y=16; track.max_value=1
		track.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		track.size_flags_vertical=Control.SIZE_SHRINK_CENTER
		track.show_percentage=false; track.mouse_filter=Control.MOUSE_FILTER_IGNORE
		track.add_theme_stylebox_override("background",MenuSkin.box(Color("42464c"),Color.TRANSPARENT,0,0))
		track.add_theme_stylebox_override("fill",MenuSkin.box(MenuSkin.AMBER,Color.TRANSPARENT,0,0))
		# The bar is drawn as segments; the ProgressBar keeps the value and the fill style.
		track.self_modulate.a=0.0
		segments=SegmentBar.new(); track.add_child(segments)
		meter.add_child(track)
		meter.add_child(range_max_label)
		if tight: range_min_label.hide(); range_max_label.hide()
	else:
		track.hide()
		add_child(track)
	unavailable_label=Label.new(); unavailable_label.add_theme_font_size_override("font_size",16)
	unavailable_label.add_theme_color_override("font_color",MenuSkin.MUTED)
	unavailable_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	unavailable_label.mouse_filter=Control.MOUSE_FILTER_IGNORE; content.add_child(unavailable_label)
	# A quiet note ("2 advanced settings hidden · Show ›") has no row, until it is focused.
	if item.get("plain",false):
		title_label.add_theme_color_override("font_color",MenuSkin.MUTED); value_label.add_theme_color_override("font_color",MenuSkin.AMBER)
	content_margin.minimum_size_changed.connect(sync_content_height)
	if item.kind == "choice" and not item.get("stacked", false):
		resized.connect(sync_content_height)
	pressed.connect(func(): selected.emit(item.id))
	focus_entered.connect(func(): selected.emit(item.id))
	refresh()

func sync_content_height() -> void:
	if content_margin==null or not content_margin.visible: return
	if item.kind == "choice" and not item.get("stacked", false):
		sync_choice_width()
	# Read the containers' natural minimum, never their allocated height.
	# This lets wrapped titles and descriptions grow the row without a size loop.
	# A hero row (Resume) stands taller than the rows around it.
	custom_minimum_size.y=maxf(float(item.get("min_height", 44 if item.get("compact",false) else (72 if item.get("hero",false) else 56))),content_margin.get_combined_minimum_size().y)

func single_line_width(label: Label) -> float:
	var font := label.get_theme_font("font")
	return ceilf(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x) + 4.0

func sync_choice_width() -> void:
	var line := words.get_parent() as BoxContainer
	var available := size.x - content_margin.get_theme_constant("margin_left") - content_margin.get_theme_constant("margin_right")
	available -= line.get_theme_constant("separation") * (line.get_child_count() - 1)
	available -= value_group.get_theme_constant("separation") * (value_group.get_child_count() - 1)
	for child in line.get_children():
		if child != words and child != value_group: available -= child.get_combined_minimum_size().x
	for child in value_group.get_children():
		if child != value_label: available -= child.get_combined_minimum_size().x
	# Rows are initially built off-screen and receive their real width at layout.
	if available <= 0: return
	var value_width := single_line_width(value_label)
	var title_width := maxf(single_line_width(title_label), words.get_combined_minimum_size().x)
	var room_beside_title := available - title_width
	if value_width <= room_beside_title:
		# Some selectors reserve extra space so the arrows stay fixed as values change.
		value_width = minf(maxf(value_width, float(item.get("value_width", 0))), room_beside_title)
	else:
		# Share the available width when the two strings genuinely cannot fit.
		value_width = minf(value_width, maxf(room_beside_title, floorf(available * 0.45)))
		value_width = minf(value_width, maxf(0.0, available - words.get_combined_minimum_size().x))
	value_label.custom_minimum_size.x = value_width

# Shared: refresh() runs ten times a second per row while the menu is open.
static var FILL_SELECTED := MenuSkin.box(MenuSkin.AMBER,Color.TRANSPARENT,0,0)
static var FILL_IDLE := MenuSkin.box(Color("92969c"),Color.TRANSPARENT,0,0)

func refresh() -> void:
	disabled=item.get("disabled",false)
	value_label.text=formatted_value()
	if setting_detail_label != null: setting_detail_label.text = item.detail_getter.call()
	if item.kind == "number" and not item.get("stacked",false):
		# Settings rows give every value the same room so their meters line up.
		value_label.custom_minimum_size.x = maxf(single_line_width(value_label), 76.0 if tight else 0.0)
	title_label.text=str(item.label)
	# A quick tile shows its arrows only while it is being adjusted.
	var lit := (editing and selected_now) if item.get("quick",false) else selected_now
	for button in adjust_buttons:
		# An inline tile gives the room back to its value until then.
		button.visible=lit or not item.get("inline",false); button.disabled=disabled
		button.modulate.a=0.0 if disabled and tight else (1.0 if lit else (0.0 if item.get("quick",false) or tight else 0.35))
		button.mouse_filter=Control.MOUSE_FILTER_STOP if selected_now else Control.MOUSE_FILTER_IGNORE
	# A compact control on the pause menu shows its value without the bar.
	track.visible=item.kind=="number" and item.get("meter",true)
	if meter!=null: meter.visible=track.visible
	if track.visible:
		track.add_theme_stylebox_override("fill",FILL_SELECTED if selected_now else FILL_IDLE)
		segments.bright=selected_now
		track.value=inverse_lerp(float(item.min),float(item.max),float(item.getter.call()))
		if range_min_label!=null:
			range_min_label.text=format_limit(float(item.min))
			range_max_label.text=format_limit(float(item.max))
	if unavailable_label!=null:
		unavailable_label.text=str(item.get("disabled_reason","")) if disabled else ""
		# Tiles stay one line; greyed out says enough beside its neighbour.
		# A Settings row stays one 56 px line; its reason is in the help panel when focused.
		unavailable_label.visible=not unavailable_label.text.is_empty() and item.get("layout","")!="tile" and not tight
	tooltip_text=GlyphText.plain(str(item.get("disabled_reason",item.get("help",""))))
	title_label.modulate=Color("85878b") if disabled else Color.WHITE
	value_label.modulate=title_label.modulate
	if marker!=null: marker.self_modulate.a=1.0 if changed_from_default() else 0.0
	sync_content_height()

func formatted_value() -> String:
	return format_value(item)

## A row's value as the menus write it ("70%", "2.30 m", "On"); also used by
## the changed-settings list. value_override shows another value (a default).
static func format_value(row: Dictionary, use_override := false, value_override = null) -> String:
	if row.kind == "action": return row.get("value","›")
	var value = value_override if use_override else row.getter.call()
	if row.kind == "toggle": return "On" if value else "Off"
	if row.kind == "choice": return str(row.choices[clampi(int(value), 0, row.choices.size() - 1)])
	match row.get("unit",""):
		"percent": return "%d%%" % roundi(float(value)*100)
		# Share of the allowed range, so the strongest setting reads 100%.
		"strength": return "%d%%" % roundi(float(value)/float(row.max)*100)
		"m": return "%.2f m" % value
		"m/s": return "%.1f m/s" % value
		"mm": return "%d mm" % roundi(float(value)*1000)
		"ms": return "%d ms" % roundi(float(value)*1000)
		"degrees": return "%.1f°" % value
		"x": return "%.2f×" % value
	return ("%.2f" if float(row.step)<1 else "%d") % value

## True when a row's value differs from its default: the changed-value dot.
static func differs(row: Dictionary) -> bool:
	if not row.has("default") or not row.has("getter"): return false
	var value = row.getter.call()
	if value is float or value is int: return not is_equal_approx(float(value),float(row.default))
	return value != row.default

func set_selected(value: bool) -> void:
	selected_now=value
	refresh(); update_selection_style()

func _ready() -> void:
	update_selection_style()

func update_selection_style() -> void:
	if panel==null:
		panel=MenuSkin.pixel_panel("row"); add_child(panel); move_child(panel,0)
		for style in ["normal","hover","pressed","disabled","focus"]: add_theme_stylebox_override(style,StyleBoxEmpty.new())
	panel.visible = not (item.get("plain",false) and not selected_now)
	var kind := ("editing" if editing else "selected") if selected_now else "row"
	if item.get("skin", "") == "music": kind = "music_selected" if selected_now else "music_row"
	if str(item.get("id", "")) in ["exit", "home.exit"]: kind = "exit_selected" if selected_now else "exit_row"
	if item.get("skin", "") == "inset" and not selected_now: kind = "well"
	if item.get("expanded", false) and not selected_now: kind = "chosen"
	panel.material=MenuSkin.panel_material(kind)

func changed_from_default() -> bool:
	return differs(item)

func format_limit(value: float) -> String:
	match item.get("unit",""):
		"percent": return compact_number(value*100.0)+"%"
		"strength": return compact_number(value/float(item.max)*100.0)+"%"
		"mm", "ms": return compact_number(value*1000.0)+" "+str(item.unit)
		"degrees": return compact_number(value)+"°"
		"x": return compact_number(value)+"×"
	return compact_number(value)+(" "+str(item.get("unit","")) if not str(item.get("unit","")).is_empty() else "")

func compact_number(value: float) -> String:
	var result := "%.3f" % value
	while result.ends_with("0"): result=result.trim_suffix("0")
	return result.trim_suffix(".")

func set_thumbnail(texture: Texture2D) -> void:
	if thumbnail == null: return
	thumbnail.texture = texture
	thumbnail.visible = texture != null
	# The console placeholder steps aside once the cover arrives.
	for child in thumbnail.get_parent().get_children():
		if child != thumbnail and not child is Panel: child.visible = texture == null
