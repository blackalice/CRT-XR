extends RefCounted
## RetroAchievements in the menu: its tab under Settings → Games (sign in,
## what shows while you play, this game's list) and a section on each game's
## page (Y on a game). The work is in scripts/achievements/retro_achievements.gd.
var host: Node
var menu: Control
var typed_username := ""
var watching := false

func ra() -> Node:
	return host.get("achievements") if host != null else null

## Re-draws the page when something changes, if it is showing.
func watch() -> void:
	if watching or ra() == null: return
	watching = true
	ra().changed.connect(func(): if menu.visible and menu.mode == "settings": menu.refresh())
	ra().summary_ready.connect(func(path):
		if menu.visible and menu.mode == "game_info" and str(menu.games.info_path) == path: menu.render())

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
			return [menu.catalog.action("ra.list", str(game.get("title", "Achievements")), func(): menu.open_help(str(game.get("title", "Achievements")), list_text(achievements.playing_list(), game)),
				"Every achievement in this game, what you have and how close you are.", false, "%d of %d" % [int(game.get("unlocked", 0)), int(game.get("achievements", 0))])]
	return []

## A list as help markup: a summary, then what you have and what's left.
static func list_text(list: Array, game: Dictionary) -> String:
	var lines := PackedStringArray()
	var have := list.filter(func(entry): return entry.get("unlocked", false))
	var left := list.filter(func(entry): return not entry.get("unlocked", false))
	var points := 0
	var earned := 0
	for entry in list:
		points += int(entry.get("points", 0))
		if entry.get("unlocked", false): earned += int(entry.get("points", 0))
	lines.append("Unlocked := %d of %d" % [have.size(), list.size()])
	lines.append("Points := %d of %d" % [earned, points])
	if game.get("offline", false): lines.append("> As last seen online: RetroAchievements can't be reached now.")
	for group in [["Unlocked", have], ["Still to earn", left]]:
		if group[1].is_empty(): continue
		lines.append("")
		lines.append("## %s (%d)" % [group[0], group[1].size()])
		for entry in group[1]:
			var progress := str(entry.get("progress", ""))
			lines.append("- %s · %d point%s%s · %s" % [str(entry.get("title", "")), int(entry.get("points", 0)), "" if int(entry.get("points", 0)) == 1 else "s",
				(" · " + progress) if not progress.is_empty() else "", str(entry.get("description", ""))])
	return "\n".join(lines)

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

# --- A game's page ----------------------------------------------------------------

## The game page's Achievements section ({title, text, source}), or none.
func info_section(path: String, system: String) -> Array:
	var achievements := ra()
	if achievements == null or not achievements.available() or not achievements.supports(system) or not achievements.signed_in(): return []
	watch()
	var playing: bool = host.emulator.loaded and str(host.emulator.rom_path) == path and not achievements.game.is_empty()
	if playing: return [{"title": "Achievements", "text": section_text(achievements.playing_list(), achievements.game), "source": "From RetroAchievements"}]
	var summary: Dictionary = achievements.summary_for(path, system)
	match str(summary.get("state", "")):
		"loading": return [{"title": "Achievements", "text": "Looking this game up on RetroAchievements…", "source": "RetroAchievements"}]
		"unknown": return [{"title": "Achievements", "text": "RetroAchievements doesn't know this version of the game, so it has no achievements here. Another version of it might.", "source": "RetroAchievements"}]
		"failed": return [{"title": "Achievements", "text": "RetroAchievements couldn't be reached. Open this page again later.", "source": "RetroAchievements"}]
		"ready":
			var list: Array = summary.get("achievements", [])
			if list.is_empty(): return [{"title": "Achievements", "text": "This game has no achievements yet.", "source": "From RetroAchievements"}]
			return [{"title": "Achievements", "text": section_text(list, summary.get("game", {}).merged({"offline": summary.get("offline", false)})), "source": "From RetroAchievements" + (" · as last seen online" if summary.get("offline", false) else "")}]
	return []

## Plain text for the page's reading panel.
static func section_text(list: Array, _game: Dictionary) -> String:
	var have := 0
	var points := 0
	var earned := 0
	for entry in list:
		points += int(entry.get("points", 0))
		if entry.get("unlocked", false):
			have += 1
			earned += int(entry.get("points", 0))
	var lines := PackedStringArray(["%d of %d unlocked · %d of %d points" % [have, list.size(), earned, points], ""])
	var ordered := list.filter(func(entry): return entry.get("unlocked", false)) + list.filter(func(entry): return not entry.get("unlocked", false))
	for entry in ordered:
		var mark := "■" if entry.get("unlocked", false) else "□"
		var progress := str(entry.get("progress", ""))
		lines.append("%s %s (%d)%s" % [mark, str(entry.get("title", "")), int(entry.get("points", 0)), (" · " + progress) if not progress.is_empty() else ""])
		var description := str(entry.get("description", ""))
		if not description.is_empty(): lines.append("    " + description)
	return "\n".join(lines)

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
