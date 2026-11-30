extends SubViewport
## RetroAchievements' notices, drawn into the game's picture before it reaches
## the CRT, like a 90s console's on-screen display: a bar low on the screen
## with the badge, a heading, the title and the points. Being part of the
## picture, it gets the tube's scanlines, mask, curve and glow, in the room,
## in flat view and in screenshots.
##
## The picture only passes through here while a notice shows; the rest of the
## time the game goes straight to the CRT and this viewport doesn't draw. The
## game's pixels stay sharp (nearest); the text is drawn about 1024 pixels
## across, on the game's own lines, so it reads smoothly without making the
## CRT's passes any taller.
const FONT := preload("res://assets/fonts/DotGothic16.ttf")
const SECONDS := 4.5
const FADE := 0.25
## The text's resolution: about this many pixels across.
const TARGET_WIDTH := 1024.0
const BLUE := Color(0.02, 0.05, 0.42, 0.9)
const EDGE := Color(0.72, 0.8, 1.0)
const YELLOW := Color(1.0, 0.86, 0.25)
const CYAN := Color(0.55, 0.95, 1.0)
var host: Node
var picture := TextureRect.new()
var stage := Control.new()
var bar := Panel.new()
var badge := TextureRect.new()
var heading := Label.new()
var title := Label.new()
var detail := Label.new()
var queue: Array = []
var current := {}
var left := 0.0
var game_texture: Texture2D

func _init() -> void:
	disable_3d = true
	transparent_bg = false
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(picture)
	add_child(stage)
	var style := StyleBoxFlat.new()
	style.bg_color = BLUE
	style.border_color = EDGE
	style.set_border_width_all(3)
	bar.add_theme_stylebox_override("panel", style)
	stage.add_child(bar)
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	badge.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	bar.add_child(badge)
	for label in [heading, title, detail]:
		label.add_theme_font_override("font", FONT)
		label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		label.add_theme_constant_override("shadow_offset_x", 2)
		label.add_theme_constant_override("shadow_offset_y", 2)
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		bar.add_child(label)
	heading.add_theme_color_override("font_color", YELLOW)
	title.add_theme_color_override("font_color", Color.WHITE)
	detail.add_theme_color_override("font_color", CYAN)

func setup(main: Node) -> void:
	host = main

## {heading, title, detail, badge_url, badge (optional Texture2D)}: shown in turn.
func add(item: Dictionary) -> void:
	queue.append(item)

func clear() -> void:
	queue.clear()
	current = {}
	left = 0.0

func badge_arrived(url: String, texture: Texture2D) -> void:
	for item in queue:
		if str(item.get("badge_url", "")) == url: item["badge"] = texture
	if str(current.get("badge_url", "")) == url:
		current["badge"] = texture
		badge.texture = texture

func showing() -> bool:
	return not current.is_empty()

## Notices wait while the menu or anything else is on the TV.
func can_show() -> bool:
	if host == null or not is_instance_valid(host.world) or host.emulator == null or not host.emulator.loaded or host.emulator.texture == null: return false
	if host.settings_panel.visible: return false
	var source: Texture2D = host.world.picture.source_texture
	return source == host.emulator.texture or source == get_texture()

func _process(delta: float) -> void:
	if host == null or not is_instance_valid(host.world): return
	var picture_node = host.world.picture
	var mine := get_texture()
	var ready := can_show()
	if current.is_empty() and not queue.is_empty() and ready: begin(queue.pop_front())
	if not current.is_empty() and ready and not host.emulator.paused:
		left -= delta
		stage.modulate.a = clampf(minf(left, SECONDS - left) / FADE, 0.0, 1.0)
		if left <= 0.0: current = {}
	var wanted := not current.is_empty() and ready
	var game: Texture2D = host.emulator.texture if host.emulator != null else null
	if wanted and picture_node.source_texture == game and game != null: take(picture_node, game)
	elif wanted and picture_node.source_texture == mine and game != game_texture and game != null: take(picture_node, game)
	elif not wanted and picture_node.source_texture == mine:
		# Hand the picture back. (A menu that saved this viewport as the
		# picture and put it back later is handed back here too.)
		if game != null: picture_node.set_source(game, true, Vector2.ZERO, host.emulator.rotation)
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if picture_node.source_texture == mine else SubViewport.UPDATE_DISABLED

func begin(item: Dictionary) -> void:
	current = item
	left = SECONDS
	heading.text = str(item.get("heading", ""))
	title.text = str(item.get("title", ""))
	detail.text = str(item.get("detail", ""))
	badge.texture = item.get("badge", null)
	badge.visible = not str(item.get("badge_url", "")).is_empty() or badge.texture != null
	stage.modulate.a = 0.0
	if game_texture != null: arrange()

## Routes the game through this viewport, at a few times its resolution; the
## CRT keeps the game's own line count (raster) for its scanlines.
func take(picture_node, texture: Texture2D) -> void:
	game_texture = texture
	var width := maxi(1, texture.get_width())
	var height := maxi(1, texture.get_height())
	# Wider for the text, but the game's own height: the CRT's passes size
	# themselves from the source, and its height is the line count anyway.
	var scale := clampi(ceili(TARGET_WIDTH / width), 1, 8)
	size = Vector2i(width * scale, height)
	picture.texture = texture
	picture.size = Vector2(size)
	arrange()
	picture_node.set_source(get_texture(), true, Vector2(width, height), host.emulator.rotation)

## Lays the bar out in display space (square pixels), then squashes it to the
## frame's pixel shape, as the VCR's text is.
func arrange() -> void:
	var aspect: float = host.emulator.shown_aspect() if host != null and host.emulator != null else 4.0 / 3.0
	var display := Vector2(size.x, size.x / maxf(aspect, 0.2))
	stage.size = display
	stage.scale = Vector2(1.0, size.y / display.y)
	var margin := display.x * 0.07
	var bar_height := display.y * 0.2
	bar.position = Vector2(margin, display.y * 0.92 - bar_height)
	bar.size = Vector2(display.x - margin * 2.0, bar_height)
	var pad := bar_height * 0.12
	var icon := bar_height - pad * 2.0 if badge.visible else 0.0
	badge.position = Vector2(pad, pad)
	badge.size = Vector2(icon, icon)
	var text_x := pad + icon + (pad if icon > 0.0 else 0.0)
	var text_width := bar.size.x - text_x - pad
	var rows := [[heading, 0.2], [title, 0.3], [detail, 0.2]]
	var y := pad * 0.6
	for row in rows:
		var label: Label = row[0]
		var font_size := maxi(8, int(bar_height * row[1]))
		label.add_theme_font_size_override("font_size", font_size)
		label.position = Vector2(text_x, y)
		label.size = Vector2(text_width, font_size * 1.25)
		y += font_size * 1.25
