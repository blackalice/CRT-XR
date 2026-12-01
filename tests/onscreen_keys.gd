extends SceneTree
## The on-screen keyboard: QWERTY grid, pad shortcuts, B in context, physical
## keys reaching the field, quick keys and live game search.
var app
var m
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ",title)
	if not ok: failures+=1
func settle():
	for i in range(6): await process_frame
func pad(button: int):
	for down in [true,false]:
		var event:=InputEventJoypadButton.new(); event.button_index=button; event.pressed=down; m.handle(event)
func trigger_left():
	for value in [1.0,0.0]:
		var event:=InputEventJoypadMotion.new(); event.axis=JOY_AXIS_TRIGGER_LEFT; event.axis_value=value; m.handle(event)
func type_key(id: String):
	m.select(id); m.activate()
func open_rename():
	m.open_slot(0); m.select("slot.rename"); m.activate(); await settle()
func run():
	app=load("res://scenes/main.tscn").instantiate(); root.add_child(app); app.use_tracking(false)
	await settle()
	m=app.menu
	m.set_input_kind("controller")
	await open_rename()
	check(m.mode=="rename" and m.rename_field.has_focus(),"The field keeps the focus with the pad, so its cursor shows")
	var ids: Array=m.items.map(func(i): return str(i.id))
	check(ids.slice(0,10)==["key.1","key.2","key.3","key.4","key.5","key.6","key.7","key.8","key.9","key.0"] and ids[10]=="key.q" and ids[20]=="key.a","Keys run QWERTY under a number row")
	check(m.keys.b_hint()=="B Back","Before any typing B is Back")
	pad(JOY_BUTTON_B); await settle()
	check(m.mode=="slot","B on an untouched name leaves without changing it")

	await open_rename()
	m.rename_field.text=""; m.rename_field.caret_column=0
	type_key("key.h"); type_key("key.i")
	check(m.rename_field.text=="hi" and m.keys.b_hint()=="B Delete","Typing makes B delete")
	pad(JOY_BUTTON_B)
	check(m.mode=="rename" and m.rename_field.text=="h","B deletes the letter before the cursor")
	pad(JOY_BUTTON_B)
	check(m.mode=="rename" and m.rename_field.text.is_empty(),"B deletes down to an empty field")
	pad(JOY_BUTTON_B); await settle()
	check(m.mode=="slot","B on an empty field goes back")

	await open_rename()
	m.rename_field.text=""; m.rename_field.caret_column=0
	pad(JOY_BUTTON_Y); type_key("key.m"); type_key("key.a")
	check(m.rename_field.text=="Ma","Y capitalises the next letter only")
	pad(JOY_BUTTON_X); type_key("key.x")
	check(m.rename_field.text=="Ma x","X types a space")
	pad(JOY_BUTTON_Y); pad(JOY_BUTTON_Y); type_key("key.r"); type_key("key.t")
	check(m.rename_field.text=="Ma xRT" and m.keys.shift=="lock","Y twice locks capitals")
	pad(JOY_BUTTON_Y)
	check(m.keys.shift=="" and m.selected_row()!=null,"Y again goes back to lower case")
	pad(JOY_BUTTON_LEFT_SHOULDER); pad(JOY_BUTTON_LEFT_SHOULDER); type_key("key.u45")
	check(m.rename_field.text=="Ma x-RT","L1 moves the cursor back and typing inserts there")
	pad(JOY_BUTTON_RIGHT_SHOULDER); pad(JOY_BUTTON_RIGHT_SHOULDER)
	check(m.rename_field.caret_column==m.rename_field.text.length(),"R1 moves the cursor forward")
	m.select("key.q"); trigger_left(); await settle()
	check(m.items.any(func(i): return i.id=="key.sym.u33") and m.selected_id=="key.sym.u33","L2 swaps to symbols and keeps the selection's place")
	type_key("key.sym.u33"); trigger_left(); await settle()
	check(m.rename_field.text.ends_with("!") and m.items.any(func(i): return i.id=="key.q"),"A symbol types and L2 returns to letters")

	# The grid wraps and keeps its column through the wide Space bar.
	m.select("key.q"); m.navigate(Vector2i.LEFT)
	check(m.selected_id=="key.p","Left from the row's first key wraps to its last")
	m.select("key.1"); m.navigate(Vector2i.UP)
	check(str(m.selected_row().item.key_row)==str(4),"Up from the top row wraps to the bottom row")
	m.select("key.v"); m.navigate(Vector2i.DOWN)
	check(m.selected_id=="key.space","Down from V lands on Space")
	m.navigate(Vector2i.UP)
	check(m.selected_id=="key.v","Up from Space returns to the same column")
	m.select("key.space"); m.navigate(Vector2i.DOWN)
	check(m.selected_id=="rename.save","Down from the bottom row reaches Use this name")
	m.navigate(Vector2i.UP)
	check(m.selected_id=="key.space","Up from the buttons returns to the keys")

	var named: String=m.rename_field.text
	pad(JOY_BUTTON_START); await settle()
	check(m.draft_names.get(0,"")==named,"Start uses the name")

	# A physical keyboard: its keys reach the field even after the pad was used.
	await open_rename()
	m.set_input_kind("controller"); m.rename_field.release_focus()
	var key:=InputEventKey.new(); key.physical_keycode=KEY_BACKSPACE; key.keycode=KEY_BACKSPACE; key.pressed=true
	check(not m.handle(key) and m.mode=="rename","Backspace on a pre-filled name edits it rather than leaving")
	m.rename_field.text=""
	key=InputEventKey.new(); key.physical_keycode=KEY_BACKSPACE; key.keycode=KEY_BACKSPACE; key.pressed=true; key.echo=true
	check(not m.handle(key) and m.mode=="rename","A held Backspace stops at an empty field")
	key.echo=false
	m.handle(key); await settle()
	check(m.mode=="slot","A fresh Backspace on an empty field goes back")
	await open_rename()
	m.rename_field.release_focus()
	key=InputEventKey.new(); key.physical_keycode=KEY_A; key.keycode=KEY_A; key.unicode=97; key.pressed=true
	check(not m.handle(key) and m.rename_field.has_focus() and m.mode=="rename","A typed key passes to the field and takes the focus back")
	m.back(); await settle()

	m.music.edit_radio_url(); await settle()
	m.rename_field.text=""; m.rename_field.caret_column=0
	type_key("key.quick.0")
	check(m.rename_field.text=="https://","Radio addresses have whole-piece keys")
	m.back(); await settle()

	# Search with the pad: matches appear under the keys as you type.
	app.play_history.favourites.assign(["C:/roms/snes/Super Mario World (USA).sfc","C:/roms/snes/Legend of Zelda, The (USA).sfc","C:/roms/nes/Mario Bros. (World).nes"])
	m.search_query=""; m.mode="favourites"; m.render(); await settle()
	m.games.open_game_search(); await settle()
	check(m.mode=="game_search" and m.heading.text=="Search games","Search games opens the keys")
	m.keys.insert_text("mario"); await settle()
	var results: Array=m.items.filter(func(i): return str(i.id).begins_with("game_search.result:"))
	check(results.size()==2,"Two games match as you type: %d" % results.size())
	check(m.items.filter(func(i): return i.id=="game_search.go")[0].label=="Show 2 games","The button counts the matches")
	m.select("game_search.go"); m.activate(); await settle()
	check(m.mode=="favourites" and m.search_query=="mario","Show returns to the list, filtered")

	if failures==0: print("ON-SCREEN KEYS: all passed")
	quit(1 if failures>0 else 0)
