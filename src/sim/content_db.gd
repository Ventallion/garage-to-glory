extends RefCounted
## Loads the game's content and balance numbers from JSON data files.
## Keeping content in data files lets mods add or rename topics, genres,
## platforms and outlets without touching code.

var topics: Array = []
var genres: Array = []
var platforms: Array = []
var outlets: Array = []
var research: Array = []
var balance: Dictionary = {}
var cpi: Dictionary = {}
var rooms: Dictionary = {}
var furniture: Array = []
var computers: Array = []
var room_types: Array = []
var studio_rules: Dictionary = {}

var _topic_by_id := {}
var _genre_by_id := {}
var _platform_by_id := {}
var _research_by_id := {}
var _furniture_by_id := {}


func load_dir(dir: String) -> bool:
	var files := {
		"topics": dir.path_join("topics.json"),
		"genres": dir.path_join("genres.json"),
		"platforms": dir.path_join("platforms.json"),
		"outlets": dir.path_join("outlets.json"),
		"research": dir.path_join("research.json"),
		"balance": dir.path_join("balance.json"),
		"cpi": dir.path_join("cpi_us.json"),
		"studios": dir.path_join("studios.json"),
	}
	var data := {}
	for key in files:
		var parsed = _read_json(files[key])
		if parsed == null:
			return false
		data[key] = parsed
	topics = data.topics.topics
	genres = data.genres.genres
	platforms = data.platforms.platforms
	outlets = data.outlets.outlets
	research = data.research.research
	balance = data.balance
	cpi = data.cpi.annual_average
	rooms = data.studios.rooms
	furniture = data.studios.furniture
	computers = data.studios.computers
	room_types = data.studios.room_types
	studio_rules = data.studios
	_index()
	return true


func _index() -> void:
	for t in topics:
		_topic_by_id[t.id] = t
	for g in genres:
		_genre_by_id[g.id] = g
	for p in platforms:
		_platform_by_id[p.id] = p
	for r in research:
		_research_by_id[r.id] = r
	for f in furniture:
		_furniture_by_id[f.id] = f


func topic(id: String) -> Dictionary:
	return _topic_by_id.get(id, {})


func genre(id: String) -> Dictionary:
	return _genre_by_id.get(id, {})


func platform(id: String) -> Dictionary:
	return _platform_by_id.get(id, {})


func research_item(id: String) -> Dictionary:
	return _research_by_id.get(id, {})


## Price multiplier from 1972 dollars to the given year's dollars,
## from the US consumer price index.
func inflation(year: int) -> float:
	var first := 1972
	var last := first
	for k in cpi:
		last = max(last, int(k))
	var y: int = clamp(year, first, last)
	return float(cpi[str(y)]) / float(cpi[str(first)])


func _read_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Missing data file: %s" % path)
		return null
	var json := JSON.new()
	var err := json.parse(f.get_as_text())
	if err != OK:
		push_error("Bad JSON in %s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data


func furniture_item(id: String) -> Dictionary:
	return _furniture_by_id.get(id, {})


## The computer every desk has in a given year: computers upgrade by themselves.
func computer_for(year: int) -> Dictionary:
	var out: Dictionary = computers[0]
	for c in computers:
		if year >= int(c.from):
			out = c
	return out


func room_type(id: String) -> Dictionary:
	for r in room_types:
		if r.id == id:
			return r
	return {}
