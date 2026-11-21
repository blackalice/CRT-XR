extends SceneTree
## A video started from the menu (which is on the TV) must keep its own shape
## once the menu closes, so Fit, Fill and Stretch mean something on a 4:3 TV.
## Needs FFmpeg and the clips from tests/make_video_fixtures.py.
const CLIP := "res://build/video-fixtures/demo_169_25.mp4"
var failures := 0
var app

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func frames(count: int) -> void:
	for index in range(count): await process_frame

func run() -> void:
	var Session := preload("res://scripts/video/video_session.gd")
	var clip := ProjectSettings.globalize_path(CLIP)
	if not Session.available() or not FileAccess.file_exists(clip):
		print("CHECKS SKIPPED: needs FFmpeg and tests/make_video_fixtures.py clips")
		quit(0)
		return
	app = load("res://scenes/main.tscn").instantiate()
	root.add_child(app)
	await frames(4)
	if not app.settings_panel.visible: app.toggle_settings()
	await frames(10)
	app.display_settings.data.defaults.video = "standard"
	check(app.tv_menu != null and app.tv_menu.active, "The menu is on the TV when the video is chosen")
	check(app.play_video(clip, 0.0), "The 16:9 clip starts")
	app.close_settings()
	await frames(30)
	var picture = app.world.picture
	check(not app.world.widescreen, "The video is on the 4:3 TV")
	check(absf(picture.source_aspect - 16.0 / 9.0) < 0.01, "After the menu closes the picture knows the video is 16:9 (%.3f), not the menu's shape" % picture.source_aspect)
	var sizes := {}
	for choice in [0, 1, 2]:
		app.display_settings.choose_display(choice)
		await frames(5)
		sizes[choice] = picture.picture_rect().size
	check(sizes[0].y < sizes[0].x * 0.8 and sizes[0].x > 0.85, "Fit letterboxes a 16:9 picture on the 4:3 tube: %s" % [sizes[0]])
	check(sizes[1].x > 1.1 and sizes[1].y > 0.85, "Fill crops the sides so the picture fills the tube: %s" % [sizes[1]])
	check(sizes[2].x > 0.85 and sizes[2].y > 0.85 and sizes[2].x <= 1.0 and sizes[2].y <= 1.0, "Stretch fills the tube by reshaping it: %s" % [sizes[2]])
	check(sizes[0] != sizes[1] and sizes[1] != sizes[2] and sizes[0] != sizes[2], "The three fits are different")
	# The same when the video's pictures arrive while the menu is still up, and it closes later.
	app.stop_video()
	await frames(10)
	if not app.settings_panel.visible: app.toggle_settings()
	await frames(10)
	check(app.tv_menu.active and app.play_video(clip, 0.0), "The clip starts again from the open menu")
	await frames(40)
	app.close_settings()
	await frames(30)
	check(absf(picture.source_aspect - 16.0 / 9.0) < 0.01, "Closing the menu after the first pictures arrived keeps the video's shape (%.3f)" % picture.source_aspect)
	quit(1 if failures > 0 else 0)
