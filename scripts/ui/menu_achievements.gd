extends RefCounted
## RetroAchievements in the menu: its tab under Settings → Games (sign in,
## what shows while you play, this game's list), a card on each game's page
## (Y on a game) and the game's own Achievements page that the card opens.
## The work is in scripts/achievements/retro_achievements.gd.
const MenuSkin = preload("res://scripts/ui/menu_theme.gd")
const GameTitle = preload("res://scripts/content/game_title.gd")
var host: Node
var menu: Control
var typed_username := ""
var watching := false
## The Achievements page: which game, its name, and the page it was opened from.
var list_path := ""
var list_system := ""
var list_label := ""
var list_origin: Dictionary = {}
## The page's tabs (L1 / R1), each a group of achievements, and the one showing.
const TABS := [["going", "In progress"], ["left", "To earn"], ["have", "Unlocked"]]
var list_tab := ""
## The tabs this game has, with how many each holds: [[key, name, count], …].
var tabs_shown: Array = []

func ra() -> Node:
	return host.get("achievements") if host != null else null

## Re-draws the page when something changes, if it is showing.
func watch() -> void:
	if watching or ra() == null: return
	watching = true
	# refresh() keeps the page where it was scrolled; a plain render would jump to the top.
	ra().changed.connect(func(): if menu.visible and menu.mode in ["settings", "achievements"]: menu.refresh())
	ra().summary_ready.connect(func(path):
		if not menu.visible: return
		if (menu.mode == "game_info" and str(menu.games.info_path) == path) or (menu.mode == "achievements" and list_path == path): menu.refresh())
	# Badges drop into their rows as they arrive, without redrawing the page.
	ra().badge_loaded.connect(func(url: String, texture: Texture2D):
		if not menu.visible or not menu.mode in ["achievements", "game_info"]: return
		for row in menu.rows:
			if str(row.item.get("thumbnail_path", "")) == url: row.set_thumbnail(texture))

func info(id: String, text: String, value := "", section := "") -> Dictionary:
	var row: Dictionary = menu.catalog.unavailable(menu.catalog.action(id, text, func(): pass, "", true, value), "")
	if not section.is_empty(): row["section"] = section
	return row

func rows() -> Array:
	watch()
	var c = menu.catalog
	var achievements := ra()
	var result: Array = []
	if achievements == null or not achievements.available():
		result.append(info("ra.missing", "RetroAchievements needs the native emulation module.", "", "ACCOUNT"))
		return result
	var account: Array = []
	match str(achievements.status):
		"signed_in", "offline":
			var name := str(achievements.display_name) if not str(achievements.display_name).is_empty() else str(achievements.username)
			account.append(info("ra.account", "Signed in as " + name, "Offline" if achievements.status == "offline" else "%d points" % int(achievements.score)))
			account.append(c.action("ra.sign_out", "Sign out", func(): achievements.sign_out(); menu.refresh(),
				"Forgets this device's sign-in. Unlocks not yet sent stay, and go when you sign in again.", false, ""))
		"signing_in":
			account.append(info("ra.account", "Signing in…", ""))
		_:
			account.append(c.action("ra.sign_in", "Sign in", ask_username,
				"Earn achievements in your games with your RetroAchievements account (free at retroachievements.org). Your password is sent once, to sign in. CRT XR keeps only the sign-in token RetroAchievements gives back, never your password.", false, "›"))
	if not str(achievements.status_message).is_empty(): account.append(info("ra.status", str(achievements.status_message)))
	account[0]["section"] = "ACCOUNT"
	result.append_array(account)
	var play: Array = [
		c.toggle("ra.notices", "Show unlocks on the TV", achievements, "show_notices", true,
			"A bar on the TV picture when you earn an achievement, with its badge and points, and a note of how many you have when a game starts.", Callable(achievements, "save_settings"), false),
		c.toggle("ra.sound", "Unlock sound", achievements, "unlock_sound", true, "A short chime from the TV with each unlock.", Callable(achievements, "save_settings"), false)]
	play[0]["section"] = "WHILE YOU PLAY"
	result.append_array(play)
	var this_game := game_rows()
	if not this_game.is_empty():
		this_game[0]["section"] = "THIS GAME"
		result.append_array(this_game)
	var about: Array = []
	if not achievements.unsent.is_empty():
		about.append(info("ra.unsent", "Unlocks waiting to be sent", str(achievements.unsent.size())))
	about.append(c.action("ra.about", "About RetroAchievements", func(): menu.open_help("RetroAchievements", about_text()),
		"Which consoles work, Casual mode, and what is sent to RetroAchievements.", false, "›"))
	about[0]["section"] = "ABOUT"
	result.append_array(about)
	return result

func game_rows() -> Array:
	var achievements := ra()
	var emulator = host.emulator
	if emulator == null or not emulator.loaded: return []
	var console: String = str(emulator.Registry.SYSTEMS.get(emulator.system_id, {}).get("name", "This console"))
	if not achievements.supports(str(emulator.system_id)):
		return [info("ra.game", "Not for %s games yet" % console, "")]
	if not achievements.signed_in(): return [info("ra.game", "Sign in to earn achievements in this game", "")]
	var game: Dictionary = achievements.game
	match str(achievements.game_status):
		"identifying": return [info("ra.game", "Looking this game up…", "")]
		"unknown": return [info("ra.game", "RetroAchievements doesn't know this version of the game", "")]
		"empty": return [info("ra.game", "This game has no achievements yet", "")]
		"offline", "failed": return [info("ra.game", "Achievements are off for this game: RetroAchievements couldn't be reached when it started", "")]
		"ready":
			var path := str(emulator.rom_path)
			return [menu.catalog.action("ra.list", str(game.get("title", "Achievements")), func(): open_list(path, str(emulator.system_id), GameTitle.of(path)),
				"Every achievement in this game, what you have and how close you are.", false, "%d of %d ›" % [int(game.get("unlocked", 0)), int(game.get("achievements", 0))])]
	return []

# --- Signing in -----------------------------------------------------------------

func ask_username() -> void:
	var origin: Dictionary = menu.snapshot()
	menu.plugins.open_text({"title": "RetroAchievements username", "placeholder": "Username", "button": "Next",
		"hint": "Your RetroAchievements username · On-screen keys or keyboard", "initial": str(ra().username),
		"origin": origin, "callback": func(text: String): typed_username = text; ask_password(origin)})

func ask_password(origin: Dictionary) -> void:
	menu.plugins.open_text({"title": "Password for " + typed_username, "placeholder": "Password", "button": "Sign in", "secret": true,
		"hint": "Sent once to RetroAchievements to sign in · CRT XR never keeps it",
		"origin": origin, "callback": func(text: String): ra().sign_in(typed_username, text); menu.refresh()})

# --- A game's achievements ----------------------------------------------------------

## What there is to show for a game: {state, list, game, offline, live}.
## While the game is running, the live list (with progress and unlock times);
## otherwise the summary looked up for its page.
func source(path: String, system: String) -> Dictionary:
	var achievements := ra()
	if achievements == null or not achievements.available() or not achievements.supports(system) or not achievements.signed_in(): return {"state": "hidden"}
	watch()
	if host.emulator.loaded and str(host.emulator.rom_path) == path and not achievements.game.is_empty():
		return {"state": "ready", "list": achievements.playing_list(), "game": achievements.game, "offline": bool(achievements.game.get("offline", false)), "live": true}
	var summary: Dictionary = achievements.summary_for(path, system)
	var state := str(summary.get("state", ""))
	if state != "ready": return {"state": state}
	return {"state": "ready", "list": summary.get("achievements", []), "game": summary.get("game", {}), "offline": bool(summary.get("offline", false)), "live": false}

## {have, count, earned, points} for a list.
static func totals(list: Array) -> Dictionary:
	var result := {"have": 0, "count": list.size(), "earned": 0, "points": 0}
	for entry in list:
		result.points += int(entry.get("points", 0))
		if entry.get("unlocked", false):
			result.have += 1
			result.earned += int(entry.get("points", 0))
	return result

static func summary_line(list: Array) -> String:
	var t := totals(list)
	return "%d of %d unlocked · %d of %d points" % [t.have, t.count, t.earned, t.points]

## A thin progress bar, filled to `fraction`.
static func bar(fraction: float, height := 8.0) -> Control:
	var track := HBoxContainer.new(); track.add_theme_constant_override("separation", 0)
	track.custom_minimum_size.y = height; track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var done := ColorRect.new(); done.color = MenuSkin.AMBER; done.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := ColorRect.new(); left.color = Color(0.45, 0.55, 0.85, 0.25); left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for part in [done, left]: part.size_flags_horizontal = Control.SIZE_EXPAND_FILL; track.add_child(part)
	done.size_flags_stretch_ratio = maxf(fraction, 0.0001); left.size_flags_stretch_ratio = maxf(1.0 - fraction, 0.0001)
	done.visible = fraction > 0.0; left.visible = fraction < 1.0
	return track

## A badge from the cache, asking for it if it isn't there yet.
func badge(url: String) -> Texture2D:
	if url.is_empty(): return null
	var achievements := ra()
	if achievements.badges.has(url): return achievements.badges[url]
	achievements.fetch_badge(url)
	return achievements.badges.get(url)

# --- The card on a game's page --------------------------------------------------------

## The game page's Achievements card, or {} when RetroAchievements has nothing
## to say about this game (signed out, or a console it doesn't cover).
func card(path: String, system: String) -> Dictionary:
	var found := source(path, system)
	var state := str(found.state)
	if state in ["hidden", "unsupported", "signed_out", ""]: return {}
	var c = menu.catalog
	var detail := ""
	var value := ""
	var ready: bool = state == "ready" and not found.list.is_empty()
	match state:
		"loading": detail = "Looking this game up on RetroAchievements…"
		"unknown": detail = "RetroAchievements doesn't know this version of the game."
		"failed": detail = "RetroAchievements couldn't be reached. Open this page again later."
		"ready":
			if found.list.is_empty(): detail = "This game has no achievements yet."
			else:
				var t := totals(found.list)
				value = "%d of %d ›" % [t.have, t.count]
				detail = "%d of %d points" % [t.earned, t.points] + (" · as last seen online" if found.offline else "") + (" · playing now" if found.live else "")
	var item: Dictionary = c.action("game_info.achievements", "Achievements", func(): open_list(path, system, menu.games.info_label),
		"Every achievement in this game, what you have and how close you are.", not ready, value)
	item["detail_getter"] = func(): return detail
	item["detail_wraps"] = true
	var game_badge := str(found.get("game", {}).get("badge_url", "")) if ready else ""
	item["thumbnail_path"] = game_badge; item["thumbnail"] = badge(game_badge)
	item["thumbnail_size"] = Vector2(56, 56); item["thumbnail_well"] = true; item["thumbnail_icon"] = "check"
	if ready: item["progress"] = float(totals(found.list).have) / maxf(found.list.size(), 1.0)
	return item

# --- The Achievements page ------------------------------------------------------------

func open_list(path: String, system: String, label: String) -> void:
	menu.remember(); list_origin = menu.snapshot()
	list_path = path; list_system = system; list_label = label; list_tab = ""
	menu.clear_input(); menu.mode = "achievements"
	# A fresh visit starts at the top, on the first achievement.
	menu.memory[menu.state_key()] = {"id": "", "scroll": 0}
	menu.render()

func back() -> void:
	menu.restore(list_origin if not list_origin.is_empty() else {"mode": "pause", "category": menu.category, "subsection": menu.subsection})

func heading() -> String:
	return list_label

func subtitle() -> String:
	return "Achievements · Casual"

## The achievements of the tab showing, two to a row. A game opens on what
## you're working towards: In progress while you play, else To earn.
func list_items() -> Array:
	var found := source(list_path, list_system)
	tabs_shown = []
	if found.state != "ready":
		return [info("ra.page.state", "Looking this game up…" if found.state == "loading" else "RetroAchievements has no list for this game.", "")]
	var groups := {
		"going": found.list.filter(func(e): return not e.get("unlocked", false) and float(e.get("percent", 0.0)) > 0.0),
		"left": found.list.filter(func(e): return not e.get("unlocked", false) and float(e.get("percent", 0.0)) <= 0.0),
		"have": found.list.filter(func(e): return e.get("unlocked", false))}
	groups.have.sort_custom(func(a, b): return int(a.get("unlock_time", 0)) > int(b.get("unlock_time", 0)))
	for tab in TABS:
		if not groups[tab[0]].is_empty(): tabs_shown.append([tab[0], tab[1], groups[tab[0]].size()])
	if tabs_shown.is_empty(): return [info("ra.page.state", "This game has no achievements yet.", "")]
	if not tabs_shown.any(func(t): return t[0] == list_tab): list_tab = str(tabs_shown[0][0])
	var result: Array = []
	for entry in groups[list_tab]:
		var row := achievement_row(entry)
		row["grid_columns"] = 2; row["min_height"] = 96
		result.append(row)
	return result

func achievement_row(entry: Dictionary) -> Dictionary:
	var unlocked: bool = entry.get("unlocked", false)
	var points := int(entry.get("points", 0))
	var item: Dictionary = menu.catalog.action("ra.a:%s" % str(entry.get("id", "")), str(entry.get("title", "")), func(): pass, "", false, "%d pt%s" % [points, "" if points == 1 else "s"])
	var parts := PackedStringArray()
	var progress := str(entry.get("progress", ""))
	if not unlocked and not progress.is_empty(): parts.append(progress)
	if unlocked and int(entry.get("unlock_time", 0)) > 0: parts.append("Unlocked " + menu.ago(int(entry.unlock_time)))
	var description := str(entry.get("description", ""))
	if not description.is_empty(): parts.append(description)
	var detail := " · ".join(parts)
	item["detail_getter"] = func(): return detail
	item["detail_wraps"] = true
	var url := str(entry.get("badge_url" if unlocked else "badge_locked_url", ""))
	if url.is_empty(): url = str(entry.get("badge_url", ""))
	item["thumbnail_path"] = url; item["thumbnail"] = badge(url)
	# Until its badge arrives: a tick only for one you have.
	item["thumbnail_size"] = Vector2(48, 48); item["thumbnail_well"] = true; item["thumbnail_icon"] = "check" if unlocked else "help"
	if not unlocked and float(entry.get("percent", 0.0)) > 0.0: item["progress"] = clampf(float(entry.percent) / 100.0, 0.0, 1.0)
	return item

## L1 / R1: the previous or next tab, from its first achievement.
func step_group(step: int) -> void:
	if tabs_shown.size() < 2: return
	var at := 0
	for i in range(tabs_shown.size()):
		if tabs_shown[i][0] == list_tab: at = i
	list_tab = str(tabs_shown[posmod(at + step, tabs_shown.size())][0])
	menu.memory[menu.state_key()] = {"id": "", "scroll": 0}
	menu.play_navigation_click(); menu.render()

## The page around its rows: the game's badge and totals at the top, and a
## progress bar under each row that has one.
func decorate_list(column: VBoxContainer) -> void:
	add_row_bars()
	var found := source(list_path, list_system)
	if found.state != "ready": return
	var t := totals(found.list)
	var box := PanelContainer.new(); box.add_theme_stylebox_override("panel", MenuSkin.box(Color("0b1a48"), Color("3858a0"), 2, 10))
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 18); box.add_child(line)
	var picture := TextureRect.new(); picture.custom_minimum_size = Vector2(56, 56); picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; picture.texture = badge(str(found.game.get("badge_url", "")))
	picture.visible = picture.texture != null
	line.add_child(picture)
	var words := VBoxContainer.new(); words.add_theme_constant_override("separation", 6); words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER; line.add_child(words)
	var count := Label.new(); count.text = "%d of %d unlocked" % [t.have, t.count]
	count.add_theme_font_size_override("font_size", 21); MenuSkin.weigh(count, MenuSkin.SEMIBOLD); MenuSkin.shadow(count)
	words.add_child(count)
	words.add_child(bar(float(t.have) / maxf(t.count, 1.0), 10.0))
	var note := Label.new(); note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.text = "%d of %d points · Casual" % [t.earned, t.points] + (" · As last seen online: RetroAchievements can't be reached now." if found.offline else "") + ("" if found.live else " · Progress shows while you play.")
	note.add_theme_font_size_override("font_size", 16); note.add_theme_color_override("font_color", MenuSkin.MUTED)
	words.add_child(note)
	column.add_child(box); column.move_child(box, 0)
	if not tabs_shown.is_empty():
		var strip := tab_strip()
		column.add_child(strip); column.move_child(strip, 1)

## The tabs under the totals, in Settings' own strip: each group with its count.
func tab_strip() -> Control:
	var at := 0
	for i in range(tabs_shown.size()):
		if tabs_shown[i][0] == list_tab: at = i
	var strip: Dictionary = menu.tab_strip(tabs_shown.map(func(tab): return "%s · %d" % [tab[1], tab[2]]), at, func(index: int):
		list_tab = str(tabs_shown[index][0]); menu.memory[menu.state_key()] = {"id": "", "scroll": 0}; menu.render(), 17)
	# Clear of the page's scroll bar.
	var gap := Control.new(); gap.custom_minimum_size.x = 12; strip.bar.add_child(gap)
	return strip.bar

## Rows with progress get a bar under their words.
func add_row_bars() -> void:
	for row in menu.rows:
		if row.item.has("progress") and row.words != null:
			row.words.add_child(bar(float(row.item.progress)))

func hints(pad: bool) -> Array:
	var parts: Array = ["D-pad Browse" if pad else "Arrows Browse"]
	if tabs_shown.size() > 1: parts.append("L1/R1 Tab" if pad else "Q/E Tab")
	parts.append("B Back" if pad else "Backspace Back")
	return parts

static func about_text() -> String:
	return "\n".join(PackedStringArray([
		"RetroAchievements adds achievements to classic games. Sign in with your free account from retroachievements.org, then play: when you earn one, it shows on the TV and is added to your profile.",
		"## Consoles",
		"- SNES, Game Boy and Game Boy Color, Game Boy Advance, Mega Drive, Master System, Game Gear, PC Engine, Atari 2600, Atari Lynx, Neo Geo Pocket and Vectrex.",
		"- Not yet: disc consoles, Nintendo 64 and arcade games. NES and PlayStation aren't offered because RetroAchievements doesn't accept the emulators CRT XR uses for them.",
		"## Casual mode",
		"CRT XR plays in Casual mode: save states, rewind and Continue all work, and unlocks count as Casual (softcore) on your profile. Hardcore mode needs RetroAchievements to approve CRT XR first.",
		"## Offline",
		"An unlock made offline is written down at once and sent when RetroAchievements can be reached again, even after a restart. A game started offline uses its achievements from the last time it was played online.",
		"## What is sent",
		"- Your username and password, once, to sign in. Only the sign-in token that comes back is kept on this device.",
		"- A fingerprint (MD5 hash) of each supported game you play or open the page of, to find its achievements. Never the game itself.",
		"- Each unlock, and while you play, that you are playing that game.",
		"- What RetroAchievements does with these is in its own privacy policy, at retroachievements.org.",
	]))
