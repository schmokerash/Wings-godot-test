extends Node
## Progress that survives between flights (the HD save object): mission stars and best scores,
## postcards, city stamps, the flight logbook and minutes flown per day.

const PATH := "user://progress.json"

var stars := {}        # mission id -> 0..3
var best := {}         # mission id -> best score
var cards := {}        # "city:index" -> unix ms collected
var stamps := {}       # city -> unix ms first visited
var log: Variant = null   # {rides: [], tot: {flights, secs, km, revs}, best: {...}}
var days := {}         # "YYYY-MM-DD" -> seconds flown


func _ready() -> void:
	load_data()


func load_data() -> void:
	if not FileAccess.file_exists(PATH):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(d) != TYPE_DICTIONARY:
		return
	stars = d.get("stars", {})
	best = d.get("best", {})
	cards = d.get("cards", {})
	stamps = d.get("stamps", {})
	log = d.get("log", null)
	days = d.get("days", {})


func persist() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"stars": stars, "best": best, "cards": cards, "stamps": stamps, "log": log, "days": days}))


func reset_progress() -> void:
	stars = {}
	best = {}
	cards = {}
	stamps = {}
	log = null
	days = {}
	persist()


static func now_ms() -> float:
	return Time.get_unix_time_from_system() * 1000.0


static func day_key(unix := -1.0) -> String:
	var d := Time.get_date_dict_from_unix_time(int(unix if unix >= 0 else Time.get_unix_time_from_system()))
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]


## One ride into the logbook (HD logFlight). r: city, mode, title, secs, km, avg, max, score, stars, revs, combo
func log_flight(r: Dictionary) -> void:
	if log == null:
		log = {"rides": [], "tot": {"flights": 0, "secs": 0, "km": 0.0, "revs": 0}, "best": {}}
	r["d"] = now_ms()
	var rides: Array = log.rides
	rides.push_front(r)
	log.rides = rides.slice(0, 60)
	var T: Dictionary = log.tot
	T.flights += 1
	T.secs += r.secs
	T.km += r.km
	T.revs += r.revs
	var B: Dictionary = log.best
	B.longest = maxi(int(B.get("longest", 0)), int(r.secs))
	B.avg = maxi(int(B.get("avg", 0)), int(r.avg))
	B.max = maxi(int(B.get("max", 0)), int(r.max))
	B.combo = maxi(int(B.get("combo", 0)), int(r.get("combo", 0)))
	B.km = maxf(float(B.get("km", 0.0)), float(r.km))
	B.score = maxi(int(B.get("score", 0)), int(r.score))
	var dk := day_key()
	days[dk] = int(days.get(dk, 0)) + int(r.secs)
	persist()


## Current and longest day streaks, and seconds flown in the last week (HD streaks).
func streaks() -> Dictionary:
	var have := {}
	for k in days:
		have[k] = true
	var cur := 0
	var t := Time.get_unix_time_from_system()
	if not have.has(day_key(t)):
		t -= 86400
	while have.has(day_key(t)):
		cur += 1
		t -= 86400
	var keys: Array = days.keys()
	keys.sort()
	var longest := 0
	var run := 0
	var prev := -1.0
	for k in keys:
		var u := Time.get_unix_time_from_datetime_string(str(k) + "T12:00:00")
		run = run + 1 if (prev >= 0 and (u - prev) / 86400.0 < 1.5) else 1
		longest = maxi(longest, run)
		prev = u
	var week := 0
	var now := Time.get_unix_time_from_system()
	for k in days:
		if (now - Time.get_unix_time_from_datetime_string(str(k) + "T12:00:00")) / 86400.0 < 7:
			week += int(days[k])
	return {"cur": cur, "longest": longest, "week": week}
