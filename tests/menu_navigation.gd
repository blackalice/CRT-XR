extends SceneTree
var app
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
    print("PASS: " if ok else "FAIL: ",label)
    if not ok: failures+=1
func settle():
    for i in range(4): await process_frame
func button(code:int):
    for down in [true,false]:
        var e:=InputEventJoypadButton.new();e.device=7;e.button_index=code;e.pressed=down
        Input.parse_input_event(e);Input.flush_buffered_events();await settle()
func key(code:int,unicode:=0,ctrl:=false):
    for down in [true,false]:
        var e:=InputEventKey.new();e.physical_keycode=code;e.unicode=unicode;e.pressed=down;e.ctrl_pressed=ctrl
        Input.parse_input_event(e);Input.flush_buffered_events();await settle()
func page(cat:int,section:int):
    app.menu.preview=false;app.menu.category=cat;app.menu.subsection=section;app.menu.mode="settings";app.menu.render()
func row(id:String):
    for item in app.menu.rows:
        if item.item.id==id:return item
    return null
func run():
    for action in ["ui_up","ui_down","ui_left","ui_right","ui_accept"]:
        for e in InputMap.action_get_events(action):
            if e is InputEventJoypadButton or e is InputEventJoypadMotion:InputMap.action_erase_event(action,e)
    app=load("res://scenes/main.tscn").instantiate();root.add_child(app);app.use_tracking(false);await settle()
    var m=app.menu
    check(m.items.map(func(i):return i.id)==["home.library","home.videos","media.music","pause.preset","pause.room","pause.tv","pause.view.distance","pause.fit","pause.game_volume","home.settings","home.glasses"],"Startup offers Games, Videos and Music, six quick settings and Settings and glasses actions")
    check(m.selected_id=="home.library","No-game startup hides Continue and selects Library")
    # The first-run Actions are Settings and Using glasses, pinned below the quick settings.
    var tiled=m.items.filter(func(i):return i.get("group","")=="actions").map(func(i):return i.id)
    check(tiled==["home.settings","home.glasses"],"First run puts Settings and Using glasses in Actions: %s"%[tiled])
    m.select("home.library",false);m.navigate(Vector2i(0,1))
    check(m.selected_id=="pause.preset","Down from the Media tiles enters the grid in the same column")
    m.navigate(Vector2i(1,0))
    check(m.selected_id=="pause.room","Right moves to the tile beside it")
    m.navigate(Vector2i(1,0));m.navigate(Vector2i(1,0))
    check(m.selected_id=="pause.tv","Right stops at the edge of the grid")
    m.navigate(Vector2i(0,1))
    check(m.selected_id=="pause.game_volume","Down into the next grid row keeps to the same column (%s)"%m.selected_id)
    m.navigate(Vector2i(-1,0));m.navigate(Vector2i(0,-1))
    check(m.selected_id=="pause.room","Up from a middle tile lands on the middle tile above (%s)"%m.selected_id)
    m.navigate(Vector2i(0,-1))
    check(m.selected_id=="home.videos","Up out of the grid returns to the row above it (%s)"%m.selected_id)
    m.select("pause.preset",false);m.navigate(Vector2i(0,1));m.navigate(Vector2i(0,1))
    check(m.selected_id=="home.settings","Down through the quick settings reaches the pinned Actions (%s)"%m.selected_id)
    m.navigate(Vector2i(0,-1))
    check(m.selected_id=="pause.view.distance","Up from the first Action returns to the quick tile above it (%s)"%m.selected_id)
    # A quick tile is adjusted in place: A starts, left and right change it, B finishes.
    m.select("pause.game_volume",false); var volume: float=app.music.game_volume
    m.activate(); m.navigate(Vector2i(-1,0))
    check(m.editing_id=="pause.game_volume" and m.selected_id=="pause.game_volume" and app.music.game_volume<volume,"Adjusting a quick tile changes it without moving the selection")
    m.back()
    check(m.editing_id.is_empty() and app.settings_panel.visible,"B finishes adjusting and keeps the menu open")
    app.music.game_volume=volume
    m.select("home.library",false)
    m.open_settings();page(0,1);m.select("view.distance",false);app.distance=3.0
    await button(JOY_BUTTON_DPAD_RIGHT)
    check(is_equal_approx(app.distance,3.1) and m.category==0,"Right adjusts immediately")
    var held_right:=InputEventJoypadButton.new();held_right.device=7;held_right.button_index=JOY_BUTTON_DPAD_RIGHT;held_right.pressed=true
    m.handle(held_right);m._process(.4);m._process(.11);held_right.pressed=false;m.handle(held_right)
    check(app.distance>3.2 and m.direction==Vector2i.ZERO,"Held adjustment repeats and releases cleanly")
    await button(JOY_BUTTON_DPAD_DOWN)
    check(m.selected_id=="view.height_offset" and not m.preview,"Down moves to another option without an edit lock")
    await button(JOY_BUTTON_A)
    check(m.preview and not m.body.visible,"A opens preview for placement, without hiding the menu during navigation")
    var cat=m.category;await button(JOY_BUTTON_RIGHT_SHOULDER)
    check(m.category==cat,"Preview ignores category switches")
    await button(JOY_BUTTON_DPAD_RIGHT);await button(JOY_BUTTON_Y)
    check(is_zero_approx(app.height_offset-app.Showcase.VIEW.height_offset),"Preview reset affects the selected option")
    await button(JOY_BUTTON_B)
    check(not m.preview and m.selected_id=="view.height_offset","Back restores the preview selection")
    await button(JOY_BUTTON_RIGHT_SHOULDER)
    check(m.category==1,"RB changes category")
    await button(JOY_BUTTON_LEFT_SHOULDER)
    check(m.category==0 and m.selected_id=="view.height_offset","Category focus is restored")
    # The drawer the shoulders opened ignores the triggers until its timer closes it.
    check(m.drawer_open,"Shoulder presses leave the category drawer open")
    m._process(m.DRAWER_TIME+.1)
    check(not m.drawer_open and m.selected_id=="view.height_offset","The drawer closes itself and focus returns to the same row")
    for value in [.9,.95]:
        var e:=InputEventJoypadMotion.new();e.device=7;e.axis=JOY_AXIS_TRIGGER_RIGHT;e.axis_value=value;Input.parse_input_event(e);Input.flush_buffered_events();await settle()
    check(m.subsection==2,"Holding a trigger advances only one subsection")
    var release:=InputEventJoypadMotion.new();release.device=7;release.axis=JOY_AXIS_TRIGGER_RIGHT;release.axis_value=0;Input.parse_input_event(release);Input.flush_buffered_events()
    page(0,1);m.select("controls.distance",false);var before:bool=app.right_stick_distance;await button(JOY_BUTTON_A)
    check(app.right_stick_distance!=before,"A toggles immediately")
    page(1,2);app.world.picture.mode=0;m.render();await settle();m.select("picture.connection",false)
    var disabled=row("picture.composite_strength")
    check(disabled.disabled and disabled.adjust_buttons.all(func(b):return b.disabled),"Composite controls and their arrows are disabled in RGB")
    m.select("picture.composite_strength",false);await settle()
    check(not disabled.unavailable_label.visible and m.info_text.text.contains(str(disabled.item.disabled_reason)),"Disabled reason is visible in the help panel");m.select("picture.connection",false)
    disabled.adjust_buttons[1].pressed.emit()
    check(app.world.picture.mode==0,"Disabled arrows cannot change another selected control")
    await button(JOY_BUTTON_DPAD_RIGHT)
    check(app.world.picture.mode==1 and not row("picture.composite_strength").disabled,"Changing connection immediately enables composite controls")
    page(2,1);app.emulator.tv_audio.mode=0;app.emulator.tv_audio.apply();m.render();await settle()
    check(row("audio.room_amount").disabled and row("audio.speaker_character").disabled and row("audio.directional_strength").disabled,"Original audio mode disables bypassed controls")
    check(row("audio.preview")!=null and app.emulator.tv_audio.preview_player.bus=="Master","Sound preview uses the selected audio route")
    if DisplayServer.get_name()!="headless":
        app.emulator.tv_audio.preview_sample()
        check(app.emulator.tv_audio.preview_player.playing,"Preview starts while the game menu remains open")
        app.emulator.tv_audio.preview_player.stop()
    page(3,1);m.select("room.ambient",false);await button(JOY_BUTTON_X)
    check(m.preview,"Room lighting has working compact preview")
    await button(JOY_BUTTON_B)
    m.games.open_library();m.rom_index.cancel()
    var games:Array=[{"path":"/test/1942.sfc","label":"1942"}]
    for i in range(115):games.append({"path":"/test/Alpha%03d.sfc"%i,"label":"Alpha%03d"%i})
    games.append({"path":"/test/Zelda.sfc","label":"Zelda"});m.rom_index.games={"snes":games};m.games.open_system("snes");await settle()
    m.select("game:/test/Alpha000.sfc",false);await key(KEY_X,120)
    check("/test/Alpha000.sfc" in app.play_history.favourites and m.search_query.is_empty(),"X still favourites instead of entering search")
    await key(KEY_F,102,true);await key(KEY_Z,122)
    check(m.search_query=="z" and m.games.game_entries().size()==1 and m.search_field.has_focus(),"First typed search character filters immediately and retains focus")
    await key(KEY_DOWN)
    check(not m.search_field.has_focus(),"Down returns from search to controller-style list navigation")
    m.update_search("");m.search_field.text="";m.select("games.jump",false);await key(KEY_J,106)
    check(m.mode=="alphabet" and row("letter.#")!=null,"J opens the controller-friendly alphabet, including numbers")
    m.select("letter.#",false);await button(JOY_BUTTON_DPAD_RIGHT)
    check(m.selected_id=="letter.A","Alphabet controller navigation skips unavailable letters")
    await button(JOY_BUTTON_DPAD_DOWN)
    check(m.selected_id=="letter.Z","Alphabet navigation reaches a populated row past empty rows")
    if DisplayServer.get_name()!="headless":
        await RenderingServer.frame_post_draw
        DirAccess.make_dir_recursive_absolute("res://build/ui-notes-review")
        app.menu_view.get_texture().get_image().save_png("res://build/ui-notes-review/alphabet.png")
    m.select("letter.Z",false);await button(JOY_BUTTON_A)
    check(m.mode=="games" and m.games.game_page==2 and m.selected_id=="game:/test/Zelda.sfc","Letter jump reaches games beyond the first page")
    await button(JOY_BUTTON_B);m.open_settings()
    var unique:Dictionary={};var count:=0
    for cat_index in m.SETTINGS_ORDER:
        var pages:Array=m.catalog.pages(cat_index)
        for section in range(pages.size()):
            page(cat_index,section);await settle()
            for item in m.items:
                check(not unique.has(item.id),"Unique setting ID: "+item.id);unique[item.id]=true;count+=1
            for kind in ["keyboard","controller"]:
                m.set_input_kind(kind);await settle()
                check(m.get_rect().end.x<=app.menu_view.size.x and m.get_rect().end.y<=app.menu_view.size.y,"Page fits the shared canvas: %d/%d %s"%[cat_index,section,kind])
            if DisplayServer.get_name()!="headless":
                await RenderingServer.frame_post_draw
                DirAccess.make_dir_recursive_absolute("res://build/ui-notes-review")
                app.menu_view.get_texture().get_image().save_png("res://build/ui-notes-review/%d-%d.png"%[cat_index,section])
    check(count>80 and unique.has("system.reset"),"All settings remain reachable, including General reset")
    page(0,1);m.select("view.distance",false)
    var motion:=InputEventJoypadMotion.new();motion.device=7;motion.axis=JOY_AXIS_LEFT_Y;motion.axis_value=1;m.handle(motion)
    Input.joy_connection_changed.emit(7,false)
    check(m.direction==Vector2i.ZERO,"Disconnect stops held movement")
    app._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
    check(m.direction==Vector2i.ZERO,"Focus loss clears held navigation")
    m.open_pause();m.select("home.settings",false);m.exit_footer.pressed.emit();await settle();await button(JOY_BUTTON_B)
    check(m.mode=="pause" and m.selected_id=="home.settings","Exit footer cancellation restores selection")
    m.open_settings();page(6,2);m.select("system.reset",false);await button(JOY_BUTTON_A)
    check(m.mode=="confirm" and m.selected_id=="cancel","Reset-all confirmation defaults to Cancel")
    await button(JOY_BUTTON_B)
    check(m.mode=="settings" and m.selected_id=="system.reset","Cancelling reset restores selection")
    # Something to save (settings already saved on focus loss above), then a blocked write.
    app.menu_sounds = not app.menu_sounds
    DirAccess.make_dir_absolute(ProjectSettings.globalize_path("user://settings.cfg.tmp"));app.close_settings()
    check(m.visible and m.error_label.visible,"Failed save keeps the menu open and error visible")
    DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg.tmp"));app.close_settings()
    check(not m.visible,"Closing retries after storage recovers")
    app.load_game(ProjectSettings.globalize_path("res://build/crt-xr-probe.sfc"));await settle()
    app.close_settings();app.toggle_settings();await settle()
    check(app.emulator.paused and m.selected_id=="resume","Menu pauses a running game and selects Resume")
    var load_row=m.rows.filter(func(row):return row.item.id=="load_state")[0]
    check(load_row.disabled,"Load state is unavailable until a state exists")
    m.select("save_state");m.navigate(Vector2i.RIGHT)
    check(m.selected_id=="reset_game","Right skips unavailable Load state")
    m.navigate(Vector2i.LEFT)
    check(m.selected_id=="save_state","Left skips unavailable Load state")
    m.select("save_state");await button(JOY_BUTTON_A)
    check(m.mode=="states" and m.items.size()==4 and m.items[0].detail=="Empty","Save state opens four slots, empty at first")
    m.select("state.1");await button(JOY_BUTTON_A)
    check(FileAccess.file_exists(app.emulator.state_path(1)) and m.mode=="states" and str(m.items[1].detail).begins_with("Saved"),"Saving into an empty slot needs no confirmation and shows when it was saved")
    check(m.rows[1].thumbnail!=null and m.rows[1].thumbnail.texture!=null,"Each saved slot shows its picture")
    m.select("state.1");await button(JOY_BUTTON_A)
    check(m.mode=="confirm" and m.items[1].label=="Overwrite","Saving over a slot asks first")
    await button(JOY_BUTTON_B);await button(JOY_BUTTON_B)
    load_row=m.rows.filter(func(row):return row.item.id=="load_state")[0]
    check(m.mode=="pause" and not load_row.disabled,"A saved slot enables Load state")
    m.select("load_state");await button(JOY_BUTTON_A)
    check(m.mode=="states" and m.rows[0].disabled and not m.rows[1].disabled,"Loading offers only the slots with saves")
    m.select("state.1");await button(JOY_BUTTON_A)
    check(m.mode=="confirm","Loading a slot asks first")
    m.select("confirm");await button(JOY_BUTTON_A)
    check(not m.visible and not app.emulator.paused,"Loading a save returns straight to the game")
    app.toggle_settings();await settle()
    m.select("reset_game");await button(JOY_BUTTON_A)
    check(m.mode=="confirm" and m.selected_id=="cancel" and m.items[1].label=="Reset","Reset asks first, defaulting to Cancel")
    await button(JOY_BUTTON_B)
    check(m.mode=="pause" and m.selected_id=="reset_game","Cancelling reset leaves the game as it was")
    m.select("reset_game");await button(JOY_BUTTON_A);m.select("confirm");await button(JOY_BUTTON_A)
    check(not m.visible and app.emulator.loaded and not app.emulator.paused,"Confirming reset restarts the game and returns to play")
    app.toggle_settings();await settle()
    m.select("resume");await button(JOY_BUTTON_A)
    check(not m.visible and not app.emulator.paused,"Resume restores gameplay")
    await settle()
    check(app.menu_view.render_target_update_mode==SubViewport.UPDATE_DISABLED,"Closed menu stops rendering")
    app.emulator.set_paused(true);app.toggle_settings();app.close_settings()
    check(app.emulator.paused,"A previously paused game stays paused")
    app.toggle_settings()
    app.distance+=.1
    DirAccess.make_dir_absolute(ProjectSettings.globalize_path("user://settings.cfg.tmp"))
    app.close_settings()
    check(m.visible and m.error_label.visible and app.emulator.paused,"Save failure retains the open menu, error and paused game")
    DirAccess.remove_absolute(ProjectSettings.globalize_path("user://settings.cfg.tmp"))
    app.close_settings()
    check(not m.visible,"Retrying after storage recovery saves and closes normally")
    app.distance_save_delay=-1;app.free();await settle()
    print("MENU USABILITY COMPLETE: ",failures," failures")
    quit.call_deferred(1 if failures else 0)
