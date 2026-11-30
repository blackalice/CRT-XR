extends Node
## What CRT XR can tell you about one game, for the game's info page.
##
## First from what you already have: your ES-DE / EmuDeck / RetroDECK
## gamelist.xml (description, year, genre, players, developer, publisher), and
## the name in the file. Then, only when you ask (or turn on online look-ups):
##  - the game's Wikipedia article, split into its sections (CC BY-SA);
##  - facts from Wikidata, the article's linked data (CC0): release dates by
##    region, developer, publisher, people, series, ratings;
##  - its title screen and a screenshot from libretro's thumbnail collection.
## None needs an account. Results are kept in user://game-info, so each game is
## looked up once. Requests go one at a time and wait when a server says so.

signal looked_up(rom_path: String, info: Dictionary)
## A title screen or screenshot has been saved for this game.
signal picture_ready(rom_path: String, file: String)

const GameList = preload("res://scripts/content/game_list.gd")
const BoxArtFetch = preload("res://scripts/content/box_art_fetch.gd")
const CACHE := "user://game-info"
## Saved results older than this lack sections and facts: looked up again.
const VERSION := 2
const SEARCH := "https://en.wikipedia.org/w/rest.php/v1/search/page?limit=6&q="
const SUMMARY := "https://en.wikipedia.org/api/rest_v1/page/summary/"
const ARTICLE := "https://en.wikipedia.org/w/api.php?format=json&formatversion=2&action=query&prop=extracts&explaintext=1&exsectionformat=wiki&redirects=1&titles="
const ENTITY := "https://www.wikidata.org/w/api.php?format=json&action=wbgetentities&props=claims&ids="
## Many items (consoles among them) have only a language-neutral ("mul") name.
const LABELS := "https://www.wikidata.org/w/api.php?format=json&action=wbgetentities&props=labels&languages=en%7Cmul&languagefallback=1&ids="
## Words Wikipedia uses in a game article's short description.
const GAME_WORDS := ["video game", "game for", "game developed", "game published", "platform game", "role-playing", "shooter", "racing game", "puzzle game", "fighting game"]
## Wikidata properties shown on the page, by the name the page uses.
const FACTS := {"P178": "developer", "P123": "publisher", "P57": "director", "P287": "designer", "P86": "composer",
	"P179": "series", "P136": "genre", "P404": "modes", "P852": "esrb", "P908": "pegi"}
## Article sections that are lists of sources rather than reading.
const SKIP_SECTIONS := ["references", "external links", "notes", "see also", "further reading", "citations", "bibliography", "sources", "footnotes", "notes and references"]
## Each section is kept to about this many characters, ending at a paragraph.
const MAX_SECTION := 6000
## Search results tried before giving up (each costs two requests).
const MAX_TRIES := 3
const ROMAN := ["ii", "iii", "iv", "v", "vi", "vii", "viii", "ix"]
## A server's "wait": honoured up to this long, twice per request.
const MAX_WAIT := 30.0

var request: HTTPRequest
var busy := ""
var pending: Array = [] # [rom_path, query, console words, platform ids, pictures]

static func cache_path(rom_path: String) -> String:
	return ProjectSettings.globalize_path(CACHE).path_join(rom_path.md5_text() + ".json")

## A description saved earlier for this game, or {}.
static func cached(rom_path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(cache_path(rom_path))
	if text.is_empty(): return {}
	var data = JSON.parse_string(text)
	return data if data is Dictionary else {}

## True for a result with sections and facts, or a game Wikipedia had no
## article for (`missing`); older results only had a summary.
static func current(info: Dictionary) -> bool:
	return int(info.get("version", 1)) >= VERSION

const MISSING := "Wikipedia has no article that looks like this game."

static func save(rom_path: String, info: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE))
	var file := FileAccess.open(cache_path(rom_path), FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(info)); file.close()

## The game's gamelist.xml entry, description included: read when the page
## opens (the library scan skips descriptions to stay quick).
static func from_gamelist(rom_path: String, rom_root: String) -> Dictionary:
	var folder := rom_path.get_base_dir()
	var system_folder := folder
	if not rom_root.is_empty() and folder.begins_with(rom_root):
		var parts := folder.substr(rom_root.length()).trim_prefix("/").trim_prefix("\\").replace("\\", "/").split("/", false)
		if not parts.is_empty(): system_folder = rom_root.path_join(parts[0])
	var wanted := GameList.key(rom_path)
	for candidate in GameList.candidates(rom_root, system_folder, folder):
		var found := read_entry(str(candidate[0]), str(candidate[1]), rom_root, wanted)
		if not found.is_empty(): return found
	return {}

## One game's entry from a gamelist file, with its description.
static func read_entry(file: String, base: String, rom_root: String, wanted: String) -> Dictionary:
	if not FileAccess.file_exists(file): return {}
	var parser := XMLParser.new()
	if parser.open(file) != OK: return {}
	var game: Dictionary = {}
	var field := ""
	while parser.read() == OK:
		match parser.get_node_type():
			XMLParser.NODE_ELEMENT:
				var tag := parser.get_node_name()
				if parser.is_empty(): continue
				if tag == "game": game = {}; field = ""
				elif tag in ["path", "desc"] or tag in GameList.FIELDS: field = tag
			XMLParser.NODE_TEXT, XMLParser.NODE_CDATA:
				if not field.is_empty(): game[field] = str(game.get(field, "")) + parser.get_node_data()
			XMLParser.NODE_ELEMENT_END:
				if parser.get_node_name() == "game":
					var path := GameList.resolve(str(game.get("path", "")).strip_edges(), base, rom_root)
					if not path.is_empty() and GameList.key(path) == wanted:
						var tidy := GameList.tidy(game)
						var desc := str(game.get("desc", "")).xml_unescape().strip_edges()
						if not desc.is_empty(): tidy["description"] = desc
						return tidy
					game = {}
				field = ""
	return {}

## Picks the game's article from Wikipedia search results: the first whose
## short description says it is a game, preferring one naming the console.
static func pick(pages: Array, console_words: Array) -> Dictionary:
	var found := candidates(pages, console_words, "")
	return found[0] if not found.is_empty() else {}

## The search results worth trying, best first: games only; those numbered as
## the game is first ("Jumping Flash! 2" before "Jumping Flash!"), then those
## naming the console. An article with a number the game lacks is a sequel and
## never tried ("Gimmick! 2" for "Gimmick!"); one only dropping the game's
## number may be its article ("Yoshi's Island" for "Super Mario World 2").
## An empty title skips the numbers.
static func candidates(pages: Array, console_words: Array, title: String) -> Array:
	var games: Array = pages.filter(func(page): return page is Dictionary and is_game(str(page.get("description", ""))))
	var wanted := numbers(title)
	var page_numbers := func(page: Dictionary) -> Array: return numbers(str(page.get("title", page.get("key", ""))))
	if not title.is_empty():
		games = games.filter(func(page): return page_numbers.call(page).all(func(number): return number in wanted))
	var names_console := func(page: Dictionary) -> bool:
		var description := str(page.get("description", "")).to_lower()
		return console_words.any(func(word): return description.contains(str(word).to_lower()))
	# The article named exactly as the game ("Super Street Fighter II Turbo",
	# not "Street Fighter II Turbo") before others with the same numbers.
	var same_name := func(page: Dictionary) -> bool: return not title.is_empty() and plain(str(page.get("title", page.get("key", "")))) == plain(title)
	var ranked: Array = []
	for exact in [true, false]:
		var group: Array = games.filter(func(page): return title.is_empty() or (page_numbers.call(page) == wanted) == exact)
		ranked.append_array(group.filter(func(page): return same_name.call(page)))
		group = group.filter(func(page): return not same_name.call(page))
		ranked.append_array(group.filter(func(page): return names_console.call(page)))
		ranked.append_array(group.filter(func(page): return not names_console.call(page)))
		if title.is_empty(): break
	return ranked

## A title as letters and digits only, before any "(…)": for comparing names.
static func plain(title: String) -> String:
	var bare := title.to_lower()
	var open := bare.find("(")
	if open > 0: bare = bare.left(open)
	var result := ""
	for character in bare:
		if character.is_valid_identifier() or character.is_valid_int(): result += character
	return result.replace("_", "")

## A title's sequel numbers ("2", "III"), ignoring "(1977 video game)" and the like.
static func numbers(title: String) -> Array:
	var bare := title.to_lower()
	var open := bare.find("(")
	if open > 0: bare = bare.left(open)
	var result: Array = []
	var word := ""
	for character in bare + " ":
		if character.is_valid_identifier() or character.is_valid_int(): word += character; continue
		if word.is_valid_int() or word in ROMAN: result.append(word)
		word = ""
	result.sort()
	return result

static func is_game(description: String) -> bool:
	var lower := description.to_lower()
	return GAME_WORDS.any(func(word): return lower.contains(word))

## Wikidata's platforms for an item agree with this console, or say nothing.
## `platforms` are the console's own Wikidata ids (its "metadata": {"wikidata"}).
static func platform_matches(claims: Dictionary, platforms: Array) -> bool:
	if platforms.is_empty(): return true
	var listed := item_ids(claims.get("P400", []))
	return listed.is_empty() or listed.any(func(id): return id in platforms)

## The item ids a property's statements name, deprecated ones left out.
static func item_ids(statements: Array) -> Array:
	var result: Array = []
	for statement in statements:
		if not statement is Dictionary or str(statement.get("rank", "")) == "deprecated": continue
		var value = statement.get("mainsnak", {}).get("datavalue", {}).get("value")
		if value is Dictionary and value.has("id") and not str(value.id) in result: result.append(str(value.id))
	return result

## A qualifier's item ids on one statement ("P291": where it was released).
static func qualifier_ids(statement: Dictionary, property: String) -> Array:
	var result: Array = []
	for snak in statement.get("qualifiers", {}).get(property, []):
		var value = snak.get("datavalue", {}).get("value") if snak is Dictionary else null
		if value is Dictionary and value.has("id"): result.append(str(value.id))
	return result

## The facts the page shows, still as Wikidata ids: {"dates": [{date, region}],
## "developer": [ids], …}. Release dates on other consoles (ports, remakes) are
## left out when the item says which console each date was for.
static func read_facts(claims: Dictionary, platforms: Array) -> Dictionary:
	var facts: Dictionary = {}
	var dated: Array = []
	var any_platform := false
	for statement in claims.get("P577", []):
		if not statement is Dictionary or str(statement.get("rank", "")) == "deprecated": continue
		var value = statement.get("mainsnak", {}).get("datavalue", {}).get("value")
		if not value is Dictionary or not value.has("time"): continue
		var on := qualifier_ids(statement, "P400")
		if not on.is_empty(): any_platform = true
		var regions := qualifier_ids(statement, "P291")
		dated.append({"date": str(value.time).substr(1, 10), "precision": int(value.get("precision", 9)), "region": regions[0] if not regions.is_empty() else "", "on": on})
	# Dates for other consoles go; dates naming no console stay (an arcade
	# original's often names none while its home ports each name theirs).
	# With no console ids (arcade boards), the dates naming none are the original's.
	if any_platform:
		var ours: Array = dated.filter(func(entry): return entry.on.is_empty() or entry.on.any(func(id): return id in platforms))
		if not ours.is_empty(): dated = ours
	dated = dated.filter(func(entry): return str(entry.date).left(4).is_valid_int())
	dated.sort_custom(func(a, b): return str(a.date) < str(b.date))
	if not dated.is_empty(): facts["dates"] = dated.map(func(entry): return {"date": entry.date, "precision": entry.precision, "region": entry.region})
	for property in FACTS:
		var ids := item_ids(claims.get(property, []))
		if not ids.is_empty(): facts[FACTS[property]] = ids.slice(0, 4)
	return facts

## Every Wikidata id the facts name, for one label request.
static func fact_ids(facts: Dictionary) -> Array:
	var ids: Array = []
	for key in facts:
		if key == "dates":
			for entry in facts.dates:
				if not str(entry.region).is_empty() and not entry.region in ids: ids.append(entry.region)
		else:
			for id in facts[key]:
				if not id in ids: ids.append(id)
	return ids

## The facts in words: ids become names, unnamed ones are dropped, and genre and
## mode names lose "video game" ("Puzzle", "Single-player").
static func name_facts(facts: Dictionary, labels: Dictionary) -> Dictionary:
	var named: Dictionary = {}
	for key in facts:
		if key == "dates":
			named["dates"] = facts.dates.map(func(entry): return {"date": entry.date, "precision": entry.precision, "region": str(labels.get(entry.region, ""))})
			continue
		var words: Array = []
		for id in facts[key]:
			var label := str(labels.get(id, ""))
			if label.is_empty(): continue
			if key in ["genre", "modes"]:
				label = label.trim_suffix(" video game").trim_suffix(" game").strip_edges()
				label = label.left(1).to_upper() + label.substr(1)
			if not label in words: words.append(label)
		if not words.is_empty(): named[key] = words
	return named

## Regions as release dates usually name them, short enough to fit beside the cover.
const REGION_CODES := {"Japan": "JP", "North America": "NA", "Europe": "EU", "United States": "US", "United States of America": "US",
	"Australia": "AU", "United Kingdom": "UK", "worldwide": "World", "Worldwide": "World", "South Korea": "KR", "Brazil": "BR", "PAL region": "PAL"}

## Release dates as a line: "1994 JP, NA · 1996 EU", or the first year when
## the dates say nowhere.
static func release_text(dates: Array) -> String:
	if dates.is_empty(): return ""
	var years: Dictionary = {}
	for entry in dates:
		var region := str(entry.get("region", ""))
		if region.is_empty(): continue
		var year := str(entry.date).left(4)
		var code := str(REGION_CODES.get(region, region))
		if not years.has(year): years[year] = []
		if not code in years[year]: years[year].append(code)
	if years.is_empty(): return str(dates[0].date).left(4)
	var parts: Array = []
	for year in years: parts.append(year + " " + ", ".join(PackedStringArray(years[year])))
	# Two years fit beside the cover: the first release, and the next.
	return " · ".join(parts.slice(0, 2))

## An article's plain text as its sections: [{title, text}], the opening
## paragraphs as "About". Source lists are dropped; paragraphs are set apart by
## a blank line, and subheadings kept as capitalised lines.
static func sections(text: String) -> Array:
	var result: Array = []
	var title := "About"
	var lines: PackedStringArray = []
	var skipping := false
	for line in text.split("\n"):
		var heading := line.strip_edges()
		if heading.begins_with("==") and heading.ends_with("=="):
			var level := 0
			while level < heading.length() and heading[level] == "=": level += 1
			var name := heading.strip_edges().trim_prefix("=".repeat(level)).trim_suffix("=".repeat(level)).strip_edges()
			if level <= 2:
				add_section(result, title, lines, skipping)
				title = name; lines = PackedStringArray(); skipping = name.to_lower() in SKIP_SECTIONS
			elif not skipping: lines.append(""); lines.append(name.to_upper())
			continue
		if not skipping and not line.strip_edges().is_empty(): lines.append(line.strip_edges()); lines.append("")
	add_section(result, title, lines, skipping)
	return result

static func add_section(into: Array, title: String, lines: PackedStringArray, skipping: bool) -> void:
	if skipping: return
	var body := "\n".join(lines).strip_edges()
	while body.contains("\n\n\n"): body = body.replace("\n\n\n", "\n\n")
	if body.length() < 40: return
	if body.length() > MAX_SECTION:
		var cut := body.left(MAX_SECTION)
		var stop := cut.rfind("\n\n")
		body = (cut.left(stop) if stop > MAX_SECTION / 2 else cut.left(cut.rfind(" "))) + " …"
	into.append({"title": title, "text": body})

static func user_agent() -> String:
	return BoxArtFetch.user_agent()

## One JSON answer, or null. A server asking to wait ("429" / "503") is waited
## for, up to twice; anything else is a failure.
func fetch(url: String) -> Variant:
	if request == null:
		request = HTTPRequest.new(); request.timeout = 15.0; add_child(request)
	var headers := PackedStringArray(["User-Agent: " + user_agent(), "Accept: application/json"])
	for attempt in range(3):
		if request.request(url, headers) != OK: return null
		var answer: Array = await request.request_completed
		var code := int(answer[1])
		if int(answer[0]) == HTTPRequest.RESULT_SUCCESS and code == 200:
			return JSON.parse_string((answer[3] as PackedByteArray).get_string_from_utf8())
		if code in [429, 503] and attempt < 2 and is_inside_tree():
			await get_tree().create_timer(minf(BoxArtFetch.retry_after(answer[2]), MAX_WAIT)).timeout
			continue
		return null
	return null

## Looks a game up. `title` is the game's clean name; console words ("SNES",
## "Super Nintendo") help choose between same-named articles, and `platforms`
## (the console's Wikidata ids) rule out articles about other consoles' games.
## `pictures` is [libretro list, [names…], folder name] for its title screen and
## screenshot, or [] for none. looked_up follows with the result or {error}.
func look_up(rom_path: String, title: String, console_words: Array, platforms: Array = [], pictures: Array = []) -> void:
	if not busy.is_empty():
		pending.append([rom_path, title, console_words, platforms, pictures]); return
	busy = rom_path
	var found = await fetch(SEARCH + (title + " video game").uri_encode())
	if not found is Dictionary: finish({"error": "Couldn't reach Wikipedia. Check the internet connection and try again."}); return
	var summary: Dictionary = {}
	var claims: Dictionary = {}
	var item := ""
	for page in candidates(found.get("pages", []), console_words, title).slice(0, MAX_TRIES):
		var read = await fetch(SUMMARY + str(page.get("key", "")).uri_encode())
		if not read is Dictionary: finish({"error": "Couldn't read the Wikipedia article. Try again later."}); return
		if str(read.get("extract", "")).is_empty(): continue
		var id := str(read.get("wikibase_item", ""))
		var these: Dictionary = {}
		if not id.is_empty():
			var entity = await fetch(ENTITY + id)
			if entity is Dictionary: these = entity.get("entities", {}).get(id, {}).get("claims", {})
		# Wikidata says the article's game is on other consoles: not this one.
		if not platform_matches(these, platforms): continue
		summary = read; claims = these; item = id
		break
	if summary.is_empty():
		# Remembered, so automatic look-ups don't ask again each time the page
		# opens; an older summary saved for it stays. Asking by hand still can.
		var miss := cached(rom_path)
		miss.merge({"version": VERSION, "missing": true, "fetched": int(Time.get_unix_time_from_system())}, true)
		save(rom_path, miss)
		finish({"error": MISSING, "missing": true}); return
	var page_title := str(summary.get("title", ""))
	var info := {"version": VERSION, "description": str(summary.extract), "source": "Wikipedia", "title": page_title,
		"url": str(summary.get("content_urls", {}).get("desktop", {}).get("page", "")), "licence": "CC BY-SA 4.0",
		"fetched": int(Time.get_unix_time_from_system())}
	# The whole article, by section.
	var article = await fetch(ARTICLE + page_title.uri_encode())
	if article is Dictionary:
		var pages: Array = article.get("query", {}).get("pages", [])
		if not pages.is_empty(): info["sections"] = sections(str(pages[0].get("extract", "")))
	# The facts, named.
	if not claims.is_empty():
		var facts := read_facts(claims, platforms)
		var ids := fact_ids(facts).slice(0, 50)
		var labels: Dictionary = {}
		if not ids.is_empty():
			var named = await fetch(LABELS + "%7C".join(PackedStringArray(ids)))
			if named is Dictionary:
				for id in named.get("entities", {}):
					var entry: Dictionary = named.entities[id].get("labels", {})
					var label: Dictionary = entry.get("en", entry.get("mul", {}))
					if label.has("value"): labels[id] = str(label.value)
		info["facts"] = name_facts(facts, labels)
		info["wikidata"] = item
	save(rom_path, info)
	if pictures.size() == 3: await fetch_pictures(rom_path, str(pictures[0]), pictures[1], str(pictures[2]))
	finish(info)

## Where a downloaded title screen ("titles") or screenshot ("snaps") is kept.
static func picture_path(kind: String, folder_name: String, rom_path: String) -> String:
	return ProjectSettings.globalize_path(BoxArtFetch.FOLDER).path_join(folder_name).path_join(kind).path_join(rom_path.get_file().get_basename() + ".png")

## Where pictures came from last: libretro's server, or its GitHub copy when the
## server answers "not found" for files it has (as box_art_fetch.gd finds too).
var picture_source := ""

## The title screen and a screenshot from libretro's collection, by the first
## of `names` it has. Missing ones are simply not shown.
func fetch_pictures(rom_path: String, list: String, names: Array, folder_name: String) -> void:
	if list.is_empty() or names.is_empty(): return
	for kind in [["Named_Titles", "titles"], ["Named_Snaps", "snaps"]]:
		var target := picture_path(kind[1], folder_name, rom_path)
		if FileAccess.file_exists(target): continue
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		var saved := false
		for name in names:
			var places: Array = [picture_source == "github"] if not picture_source.is_empty() else [false, true]
			for github in places:
				var answer: Array = await download(BoxArtFetch.address(list, kind[0], str(name), github), target + ".part")
				# No connection: the other names won't fare better.
				if answer[0] != HTTPRequest.RESULT_SUCCESS: return
				if answer[1] == 200 and BoxArtFetch.valid_image(target + ".part"):
					DirAccess.rename_absolute(target + ".part", target)
					picture_source = "github" if github else "server"
					picture_ready.emit(rom_path, target)
					saved = true
					break
				DirAccess.remove_absolute(target + ".part")
			if saved: break

## One file saved to `file`: [result, response code].
func download(url: String, file: String) -> Array:
	var getter := HTTPRequest.new(); getter.timeout = 20.0; getter.download_file = file; add_child(getter)
	var answer: Array = [HTTPRequest.RESULT_CANT_CONNECT, 0]
	if getter.request(url, PackedStringArray(["User-Agent: " + user_agent()])) == OK:
		answer = await getter.request_completed
	getter.queue_free()
	return answer

func finish(info: Dictionary) -> void:
	var path := busy
	busy = ""
	looked_up.emit(path, info)
	if not pending.is_empty():
		var next: Array = pending.pop_front()
		look_up.call_deferred(next[0], next[1], next[2], next[3], next[4])
