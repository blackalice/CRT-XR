extends SceneTree
const Locations=preload("res://scripts/content/rom_locations.gd")
var failures:=0
var app
func check(ok:bool,message:String):
 if ok: print("PASS: ",message)
 else: push_error(message);failures+=1
func _initialize():call_deferred("run")
func settle():
 for i in range(4):await process_frame
func edge(code:int,down:bool):
 var e:=InputEventJoypadButton.new();e.device=7;e.button_index=code;e.pressed=down
 Input.parse_input_event(e);Input.flush_buffered_events()
func press(code:int):
 edge(code,true);await settle();edge(code,false);await settle()
func run():
 check(Locations.normalize_windows_path("D:")=="D:/","Drive letters become explicit absolute roots")
 var slash:=String.chr(92)
 check(Locations.normalize_windows_path(slash+slash+"haruna"+slash+"elements"+slash+"roms")=="//haruna/elements/roms","UNC paths preserve their server and share")
 var mounts:="11 1 179:1 / /run/media/deck/My\\040SD rw - ext4 /dev/mmcblk0p1 rw\n12 1 259:1 / /home rw - ext4 /dev/nvme0n1p1 rw\n13 1 8:1 / /run/media/deck/USB rw - vfat /dev/sda1 rw\n14 1 179:1 / /run/media/deck/My\\040SD rw - ext4 /dev/mmcblk0p1 rw"
 check(Locations.parse_sd_mounts(mounts)==PackedStringArray(["/run/media/deck/My SD"]),"SD mount parser decodes spaces and filters internal/USB/duplicates")
 check(Locations.parse_sd_mounts("bad line\n").is_empty(),"Malformed mount data handled safely")
 var fixture:=ProjectSettings.globalize_path("user://rom-browser-fixtures")
 var folder_a:=fixture.path_join("My SD/SNES Games")
 var folder_b:=fixture.path_join("Other Games")
 DirAccess.make_dir_recursive_absolute(folder_a.path_join("Subfolder"))
 DirAccess.make_dir_recursive_absolute(folder_b)
 for i in range(65):
  var f:=FileAccess.open(folder_a.path_join("%02d-example.sfc"%i),FileAccess.WRITE)
  f.store_string("fixture only, never executed");f.close()
 var f:=FileAccess.open(folder_a.path_join("ignore.txt"),FileAccess.WRITE);f.store_string("not a ROM");f.close()
 app=load("res://scenes/main.tscn").instantiate();root.add_child(app)
 app.menu_on_tv=false # the canvas check is for the floating menu; menu_on_tv.gd has its own
 app.use_tracking(false);app.set_stereo(true);app.choose_rom()
 var menu=app.menu
 if OS.get_name()=="Windows":
  menu.games.open_library_tools()
  menu.select("library.drives");await press(JOY_BUTTON_A)
  check(menu.mode=="drives" and not menu.rows.is_empty(),"Windows drive chooser exposes all local drives")
  await press(JOY_BUTTON_B)
  check(menu.mode=="library_tools" and menu.selected_id=="library.drives","Drive chooser restores its library selection")
 DirAccess.make_dir_recursive_absolute(fixture.path_join("Emulation/roms"))
 DirAccess.make_dir_recursive_absolute(fixture.path_join("My SD/retrodeck/roms"))
 var detected=Locations.library_candidates(fixture,PackedStringArray([fixture.path_join("My SD")]))
 check(detected.size()==2,"EmuDeck and RetroDECK libraries discovered on home and card roots")
 app.default_rom_dir="";menu.games.open_library();await settle()
 check(menu.items[0].id=="library.setup","First-time library setup is the first visible action")
 menu.games.open_folder(folder_a);await settle()
 menu.select("file:"+folder_a.path_join("00-example.sfc"))
 await press(JOY_BUTTON_DPAD_RIGHT)
 check(menu.selected_id=="file:"+folder_a.path_join("10-example.sfc"),"Right jumps ten browser entries")
 await press(JOY_BUTTON_DPAD_LEFT)
 check(menu.selected_id=="file:"+folder_a.path_join("00-example.sfc"),"Left jumps back ten browser entries")
 edge(JOY_BUTTON_DPAD_DOWN,true);await settle();menu._process(.4);menu._process(.11)
 check(menu.selected_id=="file:"+folder_a.path_join("03-example.sfc"),"Held down continues scrolling without repeated presses")
 edge(JOY_BUTTON_DPAD_DOWN,false);await settle()
 menu.games.set_default(folder_a);menu.games.open_library()
 while menu.rom_index.scanning:await process_frame
 # Two-column lists (the default) use left/right between columns; the ten-game
 # jump is for one-column lists.
 app.game_list_columns=1
 menu.games.open_system("snes");menu.select("game:"+folder_a.path_join("45-example.sfc"))
 edge(JOY_BUTTON_DPAD_RIGHT,true);await settle()
 check(menu.games.game_page==1 and menu.selected_id=="game:"+folder_a.path_join("55-example.sfc"),"Ten-game jump crosses page boundaries")
 menu._process(.4)
 check(menu.selected_id=="game:"+folder_a.path_join("64-example.sfc"),"Held jump continues across page redraw and clamps at end")
 edge(JOY_BUTTON_DPAD_RIGHT,false);await settle()
 menu.games.open_folder(folder_a);await settle()
 check(menu.library.entries.size()==66,"Folder browser filters unsupported files")
 await press(JOY_BUTTON_RIGHT_SHOULDER)
 var config:=ConfigFile.new();config.load("user://recent.cfg")
 check(app.default_rom_dir==folder_a and config.get_value("library","default_rom_dir","")==folder_a,"R1 immediately persists current default")
 check(app.stereo and menu.visible and menu.get_rect().end.y<=720,"Browser stays within shared SBS canvas")
 var cards:=Locations.sd_cards()
 await press(JOY_BUTTON_X)
 check(menu.error_label.visible if cards.is_empty() else menu.mode in ["browser","volumes"],"X opens SD cards or explains missing card")
 menu.games.open_folder(folder_b);await press(JOY_BUTTON_Y)
 check(menu.library.current_dir==folder_a,"Y opens saved default")
 var child:=folder_a.path_join("Subfolder")
 menu.select("file:"+child);await press(JOY_BUTTON_A)
 check(menu.library.current_dir==child,"A opens selected folder")
 await press(JOY_BUTTON_LEFT_SHOULDER)
 check(menu.library.current_dir==folder_a and menu.selected_id=="file:"+child,"L1 returns to parent and restores folder selection")
 menu.select("file:"+folder_a.path_join("14-example.sfc"));await settle()
 var selected:String=menu.selected_id;var offset:int=menu.scroll.scroll_vertical
 menu.games.open_folder(child);menu.games.open_folder(folder_a);await settle()
 check(menu.selected_id==selected and menu.scroll.scroll_vertical==offset and offset>0,"Folder return restores selection and scroll position")
 var before:String=menu.library.current_dir
 menu.games.open_folder(fixture.path_join("missing"));await settle()
 check(menu.library.current_dir==before and menu.subtitle.text==before and menu.error_label.visible,"Missing folder preserves path and shows actionable error")
 menu.games.select_file(fixture.path_join("missing.sfc"))
 check(menu.error_label.text.contains("Reconnect"),"Missing ROM offers reconnect recovery")
 menu.games.set_default("");config.load("user://recent.cfg")
 check(app.default_rom_dir.is_empty() and config.get_value("library","default_rom_dir","wrong")=="","Clearing default preserves files")
 menu.games.open_folder(folder_a)
 menu.games.enter_folder_path();await settle()
 menu.rename_field.text=fixture.path_join("not-present")
 menu.games.submit_folder_path()
 check(menu.mode=="folder_path" and menu.error_label.visible,"Bad entered path remains editable with an error")
 menu.rename_field.text=folder_b;menu.games.submit_folder_path();await settle()
 check(menu.mode=="browser" and menu.library.current_dir==folder_b,"Entered local folder opens in the ROM browser")
 if OS.get_name()=="Windows":
  menu.games.open_drives();await settle()
  check(menu.selected_row()!=null and not Locations.computer_drives().is_empty(),"Windows drive picker is reachable")
  for drive in Locations.computer_drives(): check(drive.ends_with("/"),"Drive root is absolute: "+drive)
 menu.games.open_folder(folder_a)
 menu.games.set_default(folder_a);menu.games.open_folder(folder_b)
 for code in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER,JOY_BUTTON_START]:edge(code,true);await settle()
 check(app.default_rom_dir==folder_a and not menu.visible,"Menu chord closes browser without saving a different default")
 for code in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER,JOY_BUTTON_START]:edge(code,false)
 app.distance_save_delay=-1;app.free()
 app=load("res://scenes/main.tscn").instantiate();root.add_child(app)
 check(app.default_rom_dir==folder_a,"Default folder survives restart")
 app.distance_save_delay=-1;app.free();quit(1 if failures else 0)
