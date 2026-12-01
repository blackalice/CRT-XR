extends RefCounted
## The on-screen keyboard for names, paths, radio addresses and searches.
## QWERTY on a grid you walk around with the D-pad (it wraps at the edges),
## with the pad's buttons as shortcuts: A types the key, B deletes (or goes
## back while nothing has been typed), X is Space, Y is Shift, L1/R1 move the
## cursor, L2 swaps to symbols and Start uses the text.
var host: Node
var menu: Control

## The screens that type with these keys.
const ENTRY_MODES := ["rename","folder_path","radio_url","video_search","plugin_text","game_search"]
## Screens that list what matches as you type.
const LIVE_MODES := ["video_search","game_search"]
## Each screen's button that uses the text (Start, and Down from the field).
const SUBMIT := {"rename":"rename.save","folder_path":"folder_path.open","radio_url":"radio.save","video_search":"video_search.go","plugin_text":"plugin_text.go","game_search":"game_search.go"}

const LETTERS := [
	["1","2","3","4","5","6","7","8","9","0"],
	["q","w","e","r","t","y","u","i","o","p"],
	["a","s","d","f","g","h","j","k","l","-"],
	["z","x","c","v","b","n","m","."],
]
const SYMBOLS := [
	["1","2","3","4","5","6","7","8","9","0"],
	["!","@","#","$","%","&","*","(",")","_"],
	["~",":",";","\"","'","/","\\","?","=","+"],
	[",","<",">","[","]","{","}","|"],
]
## Whole pieces of an address or path, a key each, above the letters.
const QUICK := {
	"radio_url": ["https://","www.",".com","/",".mp3"],
	"folder_path": ["//","/","\\",":","_"],
}
const REPEAT_DELAY := .40
const REPEAT_RATE := .06

## "" types lower case, "once" capitalises the next letter, "lock" all of them.
var shift := ""
var symbols := false
## Set by the first change on this screen; until then B goes back.
var edited := false
var entry_mode := ""
## The column Up and Down aim for, so passing over Space comes back to the same key.
var aim_x := -1.0
## A held button that repeats: "erase", "left" or "right".
var repeat_action := ""
var repeat_button := -1
var repeat_time := 0.0
## On live searches, the best matches so far: the keys' help line shows them
## while you type, since the result rows sit below the keys.
var live_summary := ""

func active() -> bool:
	return menu.mode in ENTRY_MODES

## Called on every render: a fresh entry screen starts unedited and in letters.
func update_mode(mode: String) -> void:
	if mode==entry_mode: return
	entry_mode=mode if mode in ENTRY_MODES else ""
	edited=false; symbols=false; shift=""; aim_x=-1.0; repeat_action=""
	# Typing carries on from the end of what is already there; callers fill
	# the field around this render, so it waits until they have.
	if not entry_mode.is_empty(): menu.rename_field.set_deferred("caret_column",1<<20)

func focus_entry() -> void:
	# The field keeps the focus with either input, so its cursor shows and a
	# physical keyboard (or Steam's own keys) types straight in.
	menu.rename_field.grab_focus()

func cased(character: String) -> String:
	return character.to_upper() if not shift.is_empty() else character

func shift_label() -> String:
	return {"":"abc","once":"Abc","lock":"ABC"}[shift]

func key(id: String, label: String, callback: Callable, row: int, x: float, width := 1.0, help := "") -> Dictionary:
	if help.is_empty() and menu.mode in LIVE_MODES: help=live_summary
	var item: Dictionary = menu.catalog.action("key."+id,label,callback,help,false,"")
	item.layout="key"; item.key_row=row; item.key_x=x; item.key_w=width
	return item

func text_keys() -> Array:
	var result: Array=[]
	var top := 0
	var quick: Array = QUICK.get(menu.mode,[])
	for i in range(quick.size()):
		var piece: String=quick[i]
		result.append(key("quick.%d" % i,piece,func(): insert_text(piece),0,i*2.0,2.0,"Types “%s”." % piece))
	if not quick.is_empty(): top=1
	var page: Array = SYMBOLS if symbols else LETTERS
	for r in range(page.size()):
		var x := 0.0
		if r==3:
			if symbols: result.append(key("caret","^",func(): insert_text("^"),top+r,0.0))
			else: result.append(key("shift",shift_label(),func(): edit_text("shift"),top+r,0.0,1.0,"Capitals for the next letter; again for all of them. {Y} on the pad."))
			x=1.0
		for character in page[r]:
			var typed: String=character
			var item := key(("sym." if symbols else "")+key_name(typed),cased(typed) if not symbols else typed,func(): type_key(typed),top+r,x)
			if not symbols and typed.to_upper()!=typed: item["char"]=typed
			result.append(item); x+=1.0
		if r==3: result.append(key("erase","Del",func(): edit_text("erase"),top+r,x,1.0,"Deletes before the cursor. {B} on the pad."))
	var bottom := top+page.size()
	result.append(key("page","ABC" if symbols else "#+=",func(): edit_text("page"),bottom,0.0,2.0,"Symbols and letters. {L2} on the pad."))
	result.append(key("left","←",func(): edit_text("left"),bottom,2.0,1.0,"Moves the cursor. {L1} on the pad."))
	result.append(key("space","Space",func(): edit_text("space"),bottom,3.0,4.0,"{X} on the pad."))
	result.append(key("right","→",func(): edit_text("right"),bottom,7.0,1.0,"Moves the cursor. {R1} on the pad."))
	result.append(key("paste","Paste",func(): edit_text("paste"),bottom,8.0,2.0,"Types what you last copied."))
	return result

## A key's id: its letter or digit, or the symbol's code so ids stay plain.
func key_name(character: String) -> String:
	return character if character.is_valid_identifier() or character.is_valid_int() else "u%d" % character.unicode_at(0)

func type_key(character: String) -> void:
	insert_text(cased(character) if not symbols else character)
	if shift=="once" and not symbols:
		shift=""; refresh_labels()

func insert_text(value: String) -> void:
	var field: LineEdit = menu.rename_field
	var start := field.get_selection_from_column() if field.has_selection() else field.caret_column
	var end := field.get_selection_to_column() if field.has_selection() else start
	var available := field.max_length-(field.text.length()-(end-start)) if field.max_length>0 else value.length()
	var inserted := value.left(maxi(0,available))
	field.text=field.text.left(start)+inserted+field.text.substr(end)
	field.caret_column=start+inserted.length()
	changed()

func edit_text(command: String) -> void:
	var field: LineEdit = menu.rename_field
	match command:
		"space": insert_text(" ")
		"erase":
			if field.has_selection(): insert_text("")
			elif field.caret_column>0: field.delete_char_at_caret(); changed()
		"left": field.caret_column=maxi(0,field.caret_column-1)
		"right": field.caret_column=mini(field.text.length(),field.caret_column+1)
		"paste":
			var copied := DisplayServer.clipboard_get().strip_edges().replace("\n"," ")
			if not copied.is_empty(): insert_text(copied)
		"shift":
			shift={"":"once","once":"lock","lock":""}[shift]
			if symbols: symbols=false; swap_page()
			else: refresh_labels()
		"page":
			symbols=not symbols; swap_page()
	focus_entry()

## The text changed on this screen: B deletes from now on, and live searches update.
func changed() -> void:
	edited=true
	if menu.mode in LIVE_MODES:
		var cursor: int=menu.rename_field.caret_column
		menu.render(); menu.rename_field.caret_column=cursor

## Shift changes the letters' labels in place, without rebuilding the menu.
func refresh_labels() -> void:
	for row in menu.rows:
		var item: Dictionary=row.item
		if item.get("layout","")!="key": continue
		if item.has("char"): item.label=cased(str(item.char)); row.text=item.label
		elif item.id=="key.shift": item.label=shift_label(); row.text=item.label

## Letters and symbols swap; the selection stays where it was on the grid.
func swap_page() -> void:
	var row = menu.selected_row()
	var spot := Vector2(-1,-1)
	if row!=null and row.item.get("layout","")=="key": spot=Vector2(float(row.item.nav_col),float(row.item.nav_row))
	var cursor: int=menu.rename_field.caret_column
	menu.render(); menu.rename_field.caret_column=cursor
	if spot.x>=0: select_nearest(int(spot.y),spot.x)

# ── The pad ────────────────────────────────────────────────────────────────

## What B does here: back out while nothing has been typed (or all of it is
## gone), otherwise delete before the cursor.
func b_leaves() -> bool:
	return not edited or menu.rename_field.text.is_empty()

func b_hint() -> String:
	return "B Back" if b_leaves() else "B Delete"

func press_b() -> void:
	if b_leaves(): menu.back(); return
	edit_text("erase"); start_repeat("erase",JOY_BUTTON_B)

## A pad button on an entry screen; true when it was used here.
func button(index: int) -> bool:
	match index:
		JOY_BUTTON_B: press_b()
		JOY_BUTTON_X: edit_text("space")
		JOY_BUTTON_Y: edit_text("shift")
		JOY_BUTTON_LEFT_SHOULDER: edit_text("left"); start_repeat("left",index)
		JOY_BUTTON_RIGHT_SHOULDER: edit_text("right"); start_repeat("right",index)
		JOY_BUTTON_START: submit()
		_: return false
	return true

## A trigger on an entry screen: L2 swaps letters and symbols.
func trigger(axis: int) -> bool:
	if axis!=JOY_AXIS_TRIGGER_LEFT: return false
	edit_text("page"); return true

func submit() -> void:
	var id: String=SUBMIT.get(menu.mode,"")
	if id.is_empty(): return
	menu.select(id); menu.activate()

func start_repeat(action: String, index: int) -> void:
	repeat_action=action; repeat_button=index; repeat_time=REPEAT_DELAY

## Held B, L1 or R1 keep going; deleting stops at an empty field rather than leaving.
func tick(delta: float) -> void:
	if repeat_action=="": return
	if not active() or not menu.held.get(repeat_button,false): repeat_action=""; return
	repeat_time-=delta
	while repeat_time<=0.0:
		repeat_time+=REPEAT_RATE
		if repeat_action=="erase" and menu.rename_field.caret_column==0 and not menu.rename_field.has_selection(): repeat_action=""; return
		edit_text(repeat_action)

## A physical Backspace always edits; only a fresh press on an empty field goes
## back (holding it to clear the text stops there). True when it went back.
func physical_backspace(echo: bool) -> bool:
	if echo or not menu.rename_field.text.is_empty(): return false
	menu.back(); return true

# ── Moving around the grid ────────────────────────────────────────────────

func key_rows() -> Array:
	return menu.rows.filter(func(row): return row.item.get("layout","")=="key")

func center(row) -> float:
	return float(row.item.nav_col)

func select_nearest(target_row: int, x: float) -> void:
	var best=null
	for candidate in key_rows():
		if int(candidate.item.nav_row)!=target_row: continue
		if best==null or absf(center(candidate)-x)<absf(center(best)-x): best=candidate
	if best!=null: menu.select(best.item.id)

func navigate_keys(next: Vector2i) -> void:
	var keys := key_rows()
	var row = menu.selected_row()
	if row==null or keys.is_empty(): return
	var last_row := 0
	for candidate in keys: last_row=maxi(last_row,int(candidate.item.nav_row))
	if row.item.get("layout","")!="key":
		# Below the keys the buttons and results go one per line; up from the first returns to Space.
		var index: int=menu.rows.find(row)
		if next.y<0:
			if index>0 and menu.rows[index-1].item.get("layout","")=="key": select_nearest(last_row,aim_x if aim_x>=0 else 5.0)
			elif index>0: menu.select(menu.rows[index-1].item.id)
		elif next.y>0 and index+1<menu.rows.size(): menu.select(menu.rows[index+1].item.id)
		return
	var line := int(row.item.nav_row)
	if next.x!=0:
		var same: Array=keys.filter(func(candidate): return int(candidate.item.nav_row)==line)
		same.sort_custom(func(a,b): return center(a)<center(b))
		var target=same[posmod(same.find(row)+next.x,same.size())]
		aim_x=center(target); menu.select(target.item.id); return
	# Aim from this key unless it spans the column already aimed for (Space, Paste).
	if aim_x<float(row.item.key_x) or aim_x>float(row.item.key_x)+float(row.item.key_w): aim_x=center(row)
	var to := line+next.y
	if to>last_row:
		# Down from the bottom row reaches the screen's buttons.
		for candidate in menu.rows:
			if candidate.item.get("layout","")!="key": menu.select(candidate.item.id); return
		to=0
	if to<0: to=last_row
	select_nearest(to,aim_x)
