extends Node
## The game's fixed content, extracted from the HD edition (data/game.json): the 13 cities,
## the Brasil campaign, the story chapters, the cast, and the HIIT presets.

var cities := {}
var city_order: Array = []
var missions: Array = []
var story: Array = []
var people := {}
var hiit := {}


func _ready() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/game.json"))
	cities = d.cities
	city_order = d.city_order
	missions = d.missions
	story = d.story
	people = d.people
	hiit = d.hiit


## A city can be flown once its map has been baked into data/.
func available(city: String) -> bool:
	return FileAccess.file_exists("res://data/%s_level.json" % city)


func city(key: String) -> Dictionary:
	return cities.get(key, {"name": key, "region": "", "sky": ["#5f90bf", "#efe0c4"], "fog": "#e2dacb", "cards": []})


func is_story(def: Dictionary) -> bool:
	return def.has("id") and story.any(func(m): return m.id == def.id)


## The opening line for a free flight (HD freeLines).
func free_lines(def: Dictionary) -> Array:
	var n: String = city(def.city).name
	match def.get("mode", "normal"):
		"hiit":
			return [["bento", "Intervals over %s: %s. When the whistle blows, sprint for the high rings. Between whistles, spin easy." % [n, hiit[def.get("preset", "30/30")].label]]]
		"chase":
			return [["bento", "O Corvo is out over %s! Follow his smoke trail — match his height and stay on his tail." % n]]
		"hill":
			return [["bento", "A mountain climb over %s. When the banner says CLIMB, add resistance and hold the cadence. On the ridges, ease it off." % n]]
	return [["bento", "Free flight over %s. Follow the rings, enjoy the view, and keep those legs turning!" % n]]


func portrait(who: String, ex := "") -> Texture2D:
	var p := "res://assets/art/portraits/%s%s.jpg" % [who, ex]
	if ex != "" and ResourceLoader.exists(p):
		return load(p)
	return load("res://assets/art/portraits/%s.jpg" % who)


func stamp(city_key: String, k: int) -> Texture2D:
	var p := "res://assets/art/stamps/%s_%d.jpg" % [city_key, k]
	return load(p) if ResourceLoader.exists(p) else null
