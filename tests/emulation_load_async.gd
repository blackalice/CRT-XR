extends SceneTree
var failures := 0
var ticks := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var session = preload("res://scripts/emulation/emulation_session.gd").new()
	root.add_child(session)
	session.set_process(false)
	process_frame.connect(func(): ticks += 1)
	var rom := ProjectSettings.globalize_path("res://build/crt-xr-probe.sfc")
	check(await session.load_rom_async(rom), "background load publishes a ready game")
	check(ticks > 0 and not session.transition_busy, "scene updates continue through native loading")
	for i in range(5): session.core.run_frame(0)
	session.update_texture(true)
	check(await session.save_state_async(2), "manual state saves in the background")
	check(not session.state_metadata(session.state_path(2)).is_empty(), "manual save publishes lightweight metadata")
	check(await session.reset_game_async() and await session.load_state_async(2), "manual reset and load run through guarded background jobs")
	session.auto_saved = false
	var automatic: String = session.auto_path()
	var directory: String = session.save_directory
	check(await session.stop_for_launch(), "automatic save and core shutdown finish in the background")
	check(not session.loaded and session.core == null and not session.transition_busy, "shutdown publishes an empty session")
	check(not session.state_details(automatic).get("state", PackedByteArray()).is_empty(), "automatic resume is committed before unloading")
	check(await session.load_rom_async(rom) and await session.load_auto_async(), "background Continue restores the saved game")
	check(session.loaded and not session.transition_busy, "Continue publishes a usable session")
	# A save from an older version of the same core still loads (core updates
	# used to strand every save); one from another copy of the game is refused,
	# and copied aside before this session writes over it.
	var Store = preload("res://scripts/emulation/state_store.gd")
	var envelope: Dictionary = session.state_details(automatic)
	envelope["core"] = "Snes9x 0.1 (older build)"
	Store.write_state(automatic, envelope)
	check(await session.load_auto_async(), "a save from an older version of the core loads")
	envelope["rom"] = "not-this-game"
	Store.write_state(automatic, envelope)
	check(not await session.load_auto_async() and session.status.contains("different copy"), "a save from another copy of the game is refused, saying why: " + session.status)
	session.auto_saved = false
	check(await session.stop_for_launch() and FileAccess.file_exists(automatic + ".kept") and session.state_details(automatic + ".kept").get("rom") == "not-this-game", "the refused resume point is kept aside before it's written over")
	DirAccess.remove_absolute(automatic + ".kept")
	check(await session.load_rom_async(rom), "the game loads again after the refused save")
	# A battery save that won't restore (wrong size) is left as it is, and this
	# session's saves go beside it instead of being dropped.
	var battery: String = session.battery_path()
	var ram_size: int = session.core.save_ram().size()
	await session.stop_for_launch()
	var junk := FileAccess.open(battery, FileAccess.WRITE); junk.store_buffer(PackedByteArray([1, 2, 3])); junk.close()
	check(await session.load_rom_async(rom) and not session.sram_restore_ok, "a battery save of the wrong size isn't restored")
	session.flush_sram()
	check(FileAccess.get_file_as_bytes(battery) == PackedByteArray([1, 2, 3]), "the unrestorable battery save is left untouched")
	check(ram_size == 0 or FileAccess.file_exists(battery + ".session"), "this session's battery saves go beside it (%d bytes of RAM)" % ram_size)
	check(session.status.contains(".session"), "the player is told where saves go: " + session.status)
	DirAccess.remove_absolute(battery); DirAccess.remove_absolute(battery + ".session")
	session.save_directory = "user://nonexistent-async-test-parent/saves"
	session.auto_saved = false
	check(not await session.stop_for_launch(), "failed automatic save cancels teardown")
	check(session.loaded and session.core != null and not session.transition_busy and FileAccess.file_exists(automatic), "failed save retains the playing core and previous resume")
	session.save_directory = directory
	session.stop()
	session.queue_free()
	await process_frame
	print("ASYNC LOAD COMPLETE failures=", failures)
	quit(1 if failures else 0)
