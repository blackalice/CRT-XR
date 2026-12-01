extends SceneTree
## A game's page: cover, details from the gamelist, and a description, article
## sections and facts that are looked up online only when asked.
const Info = preload("res://scripts/content/game_info.gd")
var failures := 0
func check(ok: bool, text: String):
	print("PASS: " if ok else "FAIL: ", text)
	if not ok: failures += 1
func _initialize(): call_deferred("run")
func settle(frames := 6) -> void:
	for i in range(frames): await process_frame

func statement(id: String, qualifiers := {}) -> Dictionary:
	var snaks: Dictionary = {}
	for property in qualifiers: snaks[property] = qualifiers[property].map(func(q): return {"datavalue": {"value": {"id": q}}})
	return {"rank": "normal", "mainsnak": {"datavalue": {"value": {"id": id}}}, "qualifiers": snaks}

func dated(time: String, qualifiers := {}) -> Dictionary:
	var made := statement("", qualifiers)
	made.mainsnak.datavalue.value = {"time": time, "precision": 11}
	return made

func page_text(m) -> String:
	var text := ""
	for node in m.column.find_children("*", "Label", true, false): text += node.text + "\n"
	for node in m.column.find_children("*", "Button", true, false): text += node.text + "\n"
	return text

func run():
	# Choosing the article: a game, preferably on this console.
	var pages := [{"key": "F-Zero", "description": "Video game series"}, {"key": "F-Zero_(film)", "description": "2001 film"},
		{"key": "F-Zero_(video_game)", "description": "1990 video game for the Super Nintendo Entertainment System"}]
	check(Info.pick(pages, ["Super Nintendo"]).key == "F-Zero_(video_game)", "The article naming the console is chosen")
	check(Info.pick([{"key": "F-Zero_(film)", "description": "2001 film"}], ["SNES"]).is_empty(), "A film is never taken for the game")
	# A sequel is not the game, nor the game its sequel.
	var flash := [{"key": "Jumping_Flash!", "title": "Jumping Flash!", "description": "1995 video game"}, {"key": "Jumping_Flash!_2", "title": "Jumping Flash! 2", "description": "1996 video game"}]
	check(Info.candidates(flash, [], "Jumping Flash! 2").map(func(p): return p.key) == ["Jumping_Flash!_2", "Jumping_Flash!"], "Jumping Flash! 2 tries its own article first")
	var turbo := [{"key": "Street_Fighter_II_Turbo", "title": "Street Fighter II Turbo", "description": "1992 video game"}, {"key": "Super_Street_Fighter_II_Turbo", "title": "Super Street Fighter II Turbo", "description": "1994 video game"}]
	check(Info.candidates(turbo, [], "Super Street Fighter II Turbo")[0].key == "Super_Street_Fighter_II_Turbo", "The article named exactly as the game comes first")
	var arcade := Info.read_facts({"P577": [dated("+1991-02-06T00:00:00Z"), dated("+1992-06-10T00:00:00Z", {"P400": ["Q183259"]})]}, ["Q192851"])
	check(arcade.dates.size() == 1 and arcade.dates[0].date == "1991-02-06", "A date naming no console stays; another console's goes")
	var board := Info.read_facts({"P577": [dated("+1991-02-06T00:00:00Z"), dated("+1992-06-10T00:00:00Z", {"P400": ["Q183259"]})]}, [])
	check(board.dates.size() == 1, "With no console ids (arcade), home versions' dates go too")
	check(Info.candidates([{"key": "Yoshi's_Island", "title": "Yoshi's Island", "description": "1995 video game"}], [], "Super Mario World 2 - Yoshi's Island").size() == 1, "An article dropping the game's number is still tried")
	check(Info.candidates([{"key": "Gimmick!_2", "title": "Gimmick! 2", "description": "2024 video game"}], [], "Gimmick!").is_empty(), "Gimmick! is not taken for Gimmick! 2")
	check(Info.numbers("Street Racer (1977 video game)") == [] and Info.numbers("Final Fantasy III") == ["iii"] and Info.numbers("Super Mario 64") == ["64"], "Sequel numbers ignore the article's (year video game)")
	# Wikidata's platforms rule out other consoles' games.
	var snes := ["Q183259"]
	check(not Info.platform_matches({"P400": [statement("Q206261")]}, snes), "An Atari 2600 game is not the SNES game")
	check(Info.platform_matches({"P400": [statement("Q206261"), statement("Q183259")]}, snes), "A game on several consoles including this one matches")
	check(Info.platform_matches({}, snes) and Info.platform_matches({"P400": [statement("Q206261")]}, []), "No platforms on either side: it can't be ruled out")
	# Facts: dates for this console only, when the item says which console.
	var claims := {"P577": [dated("+1994-08-12T00:00:00Z", {"P400": ["Q183259"], "P291": ["Q17"]}), dated("+1995-07-01T00:00:00Z", {"P400": ["Q183259"], "P291": ["Q49"]}),
		dated("+2016-12-20T00:00:00Z", {"P400": ["Q5014725"], "P291": ["Q49"]})], "P178": [statement("Q1"), statement("Q2")], "P136": [statement("Q3")], "P404": [statement("Q4")],
		"P852": [{"rank": "deprecated", "mainsnak": {"datavalue": {"value": {"id": "Q9"}}}}]}
	var facts := Info.read_facts(claims, snes)
	check(facts.dates.size() == 2 and facts.dates[0].date == "1994-08-12" and facts.dates[1].region == "Q49", "Only this console's release dates are kept, oldest first: %s" % [facts.dates])
	check(facts.developer == ["Q1", "Q2"] and not facts.has("esrb"), "Deprecated statements are left out")
	check(Info.fact_ids(facts).has("Q17") and Info.fact_ids(facts).has("Q3"), "Every id is named in one request")
	var named := Info.name_facts(facts, {"Q17": "Japan", "Q49": "North America", "Q1": "Natsume", "Q3": "puzzle video game", "Q4": "single-player video game"})
	check(named.developer == ["Natsume"] and named.genre == ["Puzzle"] and named.modes == ["Single-player"], "Ids become names; unnamed ones go; genres lose “video game”: %s" % [named])
	check(Info.release_text(named.dates) == "1994 JP · 1995 NA", "Release dates by region: %s" % Info.release_text(named.dates))
	check(Info.release_text([{"date": "1993-00-00", "region": ""}, {"date": "2019-08-23", "region": ""}]) == "1993", "With no regions, the first year")
	var unqualified := Info.read_facts({"P577": [dated("+1997-02-28T00:00:00Z"), dated("+1994-12-23T00:00:00Z")]}, snes)
	check(unqualified.dates[0].date == "1994-12-23", "Dates naming no console are all kept, oldest first")
	# The article, in parts.
	var article := "Opening paragraph about the game, long enough to keep as its own part.\n\n== Gameplay ==\nThe player jumps over many things and collects stars along the way.\n\n=== Modes ===\nTwo players can take turns at the controller here.\n\n== References ==\nA source.\n\n== Reception ==\nCritics praised the game's colourful graphics and music."
	var parts := Info.sections(article)
	check(parts.map(func(p): return p.title) == ["About", "Gameplay", "Reception"], "Sections, without the references: %s" % [parts.map(func(p): return p.title)])
	check(parts[1].text.contains("MODES\nTwo players") and parts[1].text.contains("way.\n\nMODES"), "Paragraphs are set apart; a subheading stays as a capitalised line: %s" % [parts[1].text])
	check(not Info.current({"description": "x"}) and Info.current({"version": Info.VERSION}), "Saved summaries from before sections are looked up again")

	# The gamelist's description and details, read for one game.
	var roms := ProjectSettings.globalize_path("user://info-roms")
	DirAccess.make_dir_recursive_absolute(roms.path_join("snes"))
	var rom := roms.path_join("snes/Super Metroid (Japan, USA) (En,Ja).sfc")
	var f := FileAccess.open(rom, FileAccess.WRITE); f.store_string("x"); f.close()
	f = FileAccess.open(roms.path_join("snes/gamelist.xml"), FileAccess.WRITE)
	f.store_string("<gameList><game><path>./Super Metroid (Japan, USA) (En,Ja).sfc</path><name>Super Metroid</name><desc>Samus returns to Zebes.</desc><releasedate>19940319T000000</releasedate><genre>Action</genre><players>1</players><developer>Nintendo R&amp;D1</developer></game></gameList>")
	f.close()
	var local := Info.from_gamelist(rom, roms)
	check(local.get("description") == "Samus returns to Zebes." and local.get("year") == "1994" and local.get("developer") == "Nintendo R&D1", "The gamelist gives the description and details: %s" % [local])
	# The page.
	var app = load("res://scenes/main.tscn").instantiate(); root.add_child(app)
	await settle(10)
	app.apply_settings(ConfigFile.new()); app.use_tracking(false)
	var m = app.menu
	if not app.settings_panel.visible: app.toggle_settings()
	app.default_rom_dir = roms
	m.games.library_system = "snes"; m.mode = "games"; m.rom_index.games["snes"] = [{"path": rom, "label": "Super Metroid", "sort": "super metroid"}]
	m.render(); await settle()
	m.select("game:" + rom, false)
	check(m.hints.text.contains("Y Details"), "The footer offers Y Details")
	m.games.game_title_action(); await settle()
	check(m.mode == "game_info" and m.heading.text == "Super Metroid", "Y opens the game's page")
	check(m.games.info_sections()[0].get("details", false) and m.games.info_section == 0, "The page opens on its Details: facts and pictures")
	m.games.step_info_section(1); await settle()
	var text := page_text(m)
	check(text.contains("Samus returns to Zebes.") and text.contains("From your gamelist") and text.contains("1994"), "The next part shows the description, its source and the year")
	var ids: Array = m.items.map(func(item): return item.id)
	check(ids.has("game_info.play") and ids.has("game_info.favourite") and ids.has("game_info.lookup"), "With only the gamelist's text, it offers to look up more: %s" % [ids])
	var settings_item: Dictionary = m.items.filter(func(item): return item.id == "game_info.settings")[0]
	check(settings_item.label == "Settings", "The settings button is one word, so it fits on one line")
	m.select("game_info.play", false); m.navigate(Vector2i.RIGHT)
	check(m.selected_id == "game_info.favourite", "Play and Favourite sit side by side")
	m.select("game_info.settings", false); m.navigate(Vector2i.DOWN)
	check(m.selected_id == "game_info.lookup", "Down from the buttons reaches Look up, in the text panel")
	check(not app.library_info_online, "Online look-ups are off unless turned on")
	m.back(); await settle()
	check(m.mode == "games" and m.selected_id == "game:" + rom, "Back returns to the same game")
	# A game Wikipedia had no article for: said so, not asked again by itself.
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Info.CACHE))
	f = FileAccess.open(Info.cache_path(rom), FileAccess.WRITE); f.store_string(JSON.stringify({"version": Info.VERSION, "missing": true})); f.close()
	app.library_info_online = true
	m.select("game:" + rom, false); m.games.game_title_action(); await settle()
	check(m.games.info_source().busy.is_empty(), "A known miss isn't looked up again on opening the page")
	m.games.step_info_section(1); await settle()
	check(page_text(m).contains(Info.MISSING) and page_text(m).contains("Samus returns to Zebes."), "It says so, under your gamelist's description")
	var again: Array = m.items.filter(func(item): return item.id == "game_info.lookup")
	check(again.size() == 1 and again[0].label == "Look it up again", "It can still be looked up by hand")
	app.library_info_online = false
	m.back(); await settle()
	# A looked-up game: its article in parts and its facts beside the cover.
	var online := {"version": Info.VERSION, "description": "Super Metroid is a 1994 action-adventure game.", "title": "Super Metroid",
		"sections": [{"title": "About", "text": "Super Metroid is a 1994 action-adventure game."}, {"title": "Gameplay", "text": "Samus explores the planet Zebes for upgrades."}, {"title": "Reception", "text": "It is often named one of the greatest games."}],
		"facts": {"dates": [{"date": "1994-03-19", "precision": 11, "region": "Japan"}, {"date": "1994-04-18", "precision": 11, "region": "North America"}],
			"publisher": ["Nintendo"], "series": ["Metroid"], "composer": ["Kenji Yamamoto", "Minako Hamano"], "director": ["Yoshio Sakamoto"], "esrb": ["Kids to Adults"], "pegi": ["PEGI 7"]}}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Info.CACHE))
	f = FileAccess.open(Info.cache_path(rom), FileAccess.WRITE); f.store_string(JSON.stringify(online)); f.close()
	m.select("game:" + rom, false); m.games.game_title_action(); await settle()
	text = page_text(m)
	ids = m.items.map(func(item): return item.id)
	check(not ids.has("game_info.lookup"), "With a full look-up saved, nothing more to look up")
	check(text.contains("1994 JP, NA") and text.contains("Metroid") and text.contains("Yoshio Sakamoto") and text.contains("ESRB Kids to Adults · PEGI 7"), "Wikidata's facts fill the details")
	check(text.contains("Nintendo R&D1") and text.contains("Action"), "Your gamelist's details still come first")
	m.games.step_info_section(1); await settle()
	text = page_text(m)
	check(text.contains("Details") and text.contains("Overview") and text.contains("Gameplay") and text.contains("Reception") and text.contains("Samus returns to Zebes."), "Details, your description, then the article's parts as tabs")
	check(m.hints.text.contains("Section"), "The footer says L1 / R1 change section: %s" % m.hints.text)
	m.games.step_info_section(1); await settle()
	check(page_text(m).contains("Super Metroid is a 1994 action-adventure game.") and page_text(m).contains("Facts from Wikidata"), "The next part is Wikipedia's overview, credited")
	m.games.step_info_section(1); await settle()
	check(page_text(m).contains("Samus explores the planet Zebes"), "Then Gameplay")
	m.games.step_info_section(-2); await settle()
	check(page_text(m).contains("Samus returns to Zebes."), "Back to your description")
	m.games.step_info_section(-1); await settle()
	check(m.games.info_section == 0 and not m.games.info_words.visible and m.games.info_details.visible, "Then the Details")
	m.games.step_info_section(-1); await settle()
	check(page_text(m).contains("often named one of the greatest"), "Before the Details, it wraps round to the last part")
	var before: int = m.scroll.scroll_vertical
	m.select("game_info.settings", false); m.navigate(Vector2i.DOWN); await settle()
	check(m.selected_id == "game_info.settings" and (m.scroll.scroll_vertical > before or m.scroll.get_v_scroll_bar().max_value <= m.scroll.size.y), "Down past the buttons scrolls the page")
	app.free(); await settle()
	print("GAME INFO: %d failures" % failures)
	quit(1 if failures else 0)
