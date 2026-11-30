extends Node
## Softens changes of scene: a different TV or the arcade cabinet, Flat view and
## back. Rebuilding the room takes a frame or two (tens of milliseconds here,
## more on the Deck), which in glasses shows as a jerk; so the change happens in
## the dark.
##
## - around(swap): switches you make yourself (the TV tile, Fit & TV, Flat
##   view). Everything fades to black (see-through in glasses: the room dissolves
##   into your own), the swap runs, two frames pass in the dark, then it fades up.
## - power_down() / power_up(): a game starting on another screen. The old tube
##   collapses to a line and a dot with its click as the room dims; the new
##   screen warms up with its own power-on as the room comes back.
##
## The darkness multiplies each eye's image in the copy that already happens
## (shaders/eye_fade.gdshader) and dims Flat view's picture: no extra pass.
## Reduced animation, and headless runs, swap at once as before.

const FADE_OUT := 0.25
const FADE_IN := 0.35
const POWER_FADE := 0.55

var host: Node
## 0 clear, 1 black.
var darkness := 0.0:
	set(value):
		darkness = clampf(value, 0.0, 1.0)
		_show()
## A change is under way: a second request runs at once instead of queuing a fade.
var busy := false
var tween: Tween
## Each fade's end, also when a newer fade cuts it short: a killed tween never
## says it finished, and whoever awaited it would wait for ever.
signal fade_done

func enabled() -> bool:
	return host != null and not bool(host.get("menu_reduced_motion")) and DisplayServer.get_name() != "headless" and is_inside_tree()

## Runs `swap` in the dark: fade out, swap, two frames, fade in.
func around(swap: Callable) -> void:
	if not enabled() or busy:
		swap.call()
		return
	busy = true
	await fade_to(1.0, FADE_OUT)
	swap.call()
	for i in range(2): await get_tree().process_frame
	await fade_to(0.0, FADE_IN)
	busy = false

## A game is about to start on another screen: the tube powers off as the room
## dims. Await it before the switch.
func power_down() -> void:
	if not enabled(): return
	busy = true
	host.tv_effects.play("power_off")
	await fade_to(1.0, POWER_FADE)

## The new screen powers on as the room comes back.
func power_up() -> void:
	if not enabled():
		# Switched off mid-launch (Reduced animation, say): never leave the room
		# dark or the tube switched off.
		if tween != null and tween.is_valid(): tween.kill(); fade_done.emit()
		darkness = 0.0
		_show()
		if host != null and host.get("tv_effects") != null: host.tv_effects.clear()
		busy = false
		return
	host.tv_effects.clear()
	host.power_on.begin(true)
	for i in range(2): await get_tree().process_frame
	await fade_to(0.0, POWER_FADE)
	busy = false

func fade_to(target: float, seconds: float) -> void:
	if tween != null and tween.is_valid():
		tween.kill()
		fade_done.emit()
	if is_equal_approx(darkness, target): return
	tween = create_tween()
	tween.tween_property(self, "darkness", target, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.finished.connect(func(): fade_done.emit(), CONNECT_ONE_SHOT)
	await fade_done

func _show() -> void:
	if host == null: return
	var material: ShaderMaterial = host.get("fade_material")
	if material != null: material.set_shader_parameter("darkness", darkness)
	var flat = host.get("flat")
	if flat != null:
		var shade := Color(1.0 - darkness, 1.0 - darkness, 1.0 - darkness)
		# modulate, not self_modulate: the picture is the layer's child, and
		# self_modulate would dim only the black backing behind it.
		for layer in flat.layers: layer.modulate = shade
