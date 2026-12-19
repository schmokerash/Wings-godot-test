class_name Session
extends RefCounted
## One flight (the HD makeSession): its ride plan (segments of target cadence), phases for the banner,
## rings, postcards, the chase, headwind gusts, and the running score and statistics.

const SPEED := 34.0
const RING_DT := 2.6
const HIT_TOL := 4.9
const PERFECT := 1.6
const CARD_TOL := 3.2
const ALT_LO := 12.0
const ALT_SPAN := 50.0
const ALT_MIN := 9.0
const ALT_MAX := 68.0
const WIND_RPM := 10.0
const HIIT := {
	"tabata": {"w": 20, "r": 10, "n": 8, "label": "Tabata 20/10 ×8"},
	"30/30": {"w": 30, "r": 30, "n": 8, "label": "30/30 ×8"},
	"40/20": {"w": 40, "r": 20, "n": 8, "label": "40/20 ×8"},
	"60/60": {"w": 60, "r": 60, "n": 6, "label": "60/60 ×6"},
}
const MODE_NAMES := {"normal": "Normal", "hill": "Hill Climb", "hiit": "HIIT", "chase": "Chase"}

# what was asked for: city, mode, mins, preset, sky, look, id, title, en, obj, lines, after, news, win, escort, ch
var def: Dictionary
var city := "newyork"
var mode := "normal"
var demo := false
var d0 := 60.0
var t := 0.0
var dur := 1e9
var seed := 1

var segs: Array = []
var phases: Array = []
var base_arr := PackedFloat32Array([0.0])
var rings: Array = []
var cards: Array = []
var chase: Variant = null
var wind_segs: Array = []
var wind := 0.0

var next := 0
var score := 0
var combo := 0
var best_combo := 0
var hits := 0
var perfects := 0
var misses := 0
var cards_got := 0
var new_cards := 0
var rpm_sum := 0.0
var rpm_n := 0
var rpm_max := 0.0
var revs := 0.0
var phase_i := -1

var alt := 0.0
var vs := 0.0
var bank := 0.0
var cam_y: Variant = null
var cam_h := 0.0
var npc_alt: Variant = null
var g_alt0 := 3.9
var deck := true

var finished := false
var landing := false
var land_d := 0.0
var land_t := 0.0
var land_done := false
var alt_at_land: Variant = null
var end_top := 0.0
var logged := false
var res: Dictionary = {}

var cap: Variant = null       # landmark caption {name, sub, until}
var card_msg: Variant = null  # postcard banner {main, sub, cls, until}
var shown := {}               # sight index -> lap it was captioned on


static func alt_from_rpm(r: float) -> float:
	return clampf(ALT_LO + (r - Cadence.low) / (Cadence.high - Cadence.low) * ALT_SPAN, ALT_MIN, ALT_MAX)


static func rpm_from_alt(a: float) -> float:
	return Cadence.low + (a - ALT_LO) / ALT_SPAN * (Cadence.high - Cadence.low)


## The HD hashStr: a stable seed from the flight's description.
static func hash_str(s: String) -> int:
	var h := 2166136261
	for i in s.length():
		h = (h ^ s.unicode_at(i)) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return h % 999983 + 1


## level: the Level (for flight length, bridges and sights); d: the flight definition
func _init(level: Level, d: Dictionary) -> void:
	def = d
	city = d.get("city", "newyork")
	mode = d.get("mode", "normal")
	demo = d.get("demo", false)
	deck = level.info.get("deck", true)
	g_alt0 = (2.0 if deck else 0.3) + 1.9
	seed = d.get("seed", 0)
	if seed == 0:
		seed = hash_str(str(d.get("id", "|".join([city, mode, str(d.get("mins", "")), str(d.get("preset", "")), str(d.get("sky", ""))]))))
	alt = alt_from_rpm(70.0)
	if demo:
		return
	d0 = float(level.info.start)
	alt = g_alt0
	var mins: float = d.get("mins", 6)
	# a story or campaign mission can name where on the loop it should finish (Belém, the Nile...);
	# it then starts that far back for whatever mission length the rider picked
	if d.has("end_at") and mode != "hiit":
		d0 = fposmod(float(d.end_at) - mins * 60.0 * SPEED, level.length)
	if mode != "hiit":
		mins = level.flight_minutes(mins, d0)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed + 7
	match mode:
		"hiit":
			_build_hiit(HIIT[d.get("preset", "30/30")])
		"hill":
			_build_hill(mins * 60.0)
		_:
			_build_normal(mins * 60.0, rnd)
	if mode == "chase":
		chase = {"gap": 200.0, "min_gap": 45.0, "close_t": 0.0, "lost_t": 0.0, "min_seen": 999.0, "caught": false,
			"lost": false, "win": d.get("win", "tail"), "warned": false, "on_tail": false, "tired": false, "smoke_t": 0.0, "acc": 0.0}
	else:
		var tt := 9.0
		while tt < dur - 0.5:
			var r = rpm_at(tt)
			if r != null:
				rings.append({"t": tt, "d": d0 + tt * SPEED, "rpm": roundf(clampf(r, Cadence.low + 3, Cadence.high - 3)),
					"mesh": null, "state": 0, "anim": 0.0})
			tt += RING_DT
	_make_cards(level)
	rings = rings.filter(func(r): return not cards.any(func(c): return absf(c.t - r.t) < 1.4))
	_rings_over_bridges(level)
	var look: Dictionary = d.get("look", {})
	if look.get("storm", false):
		var w := 50.0
		while w < dur - 60:
			wind_segs.append([w, w + 20.0])
			w += 75.0


# ---------------------------------------------------------------- ride plans
func _seg(t0: float, t1: float, type: String, a: float, b := 0.0, p := 10.0) -> void:
	if t1 - t0 > 0.5:
		segs.append({"t0": t0, "t1": t1, "type": type, "a": a, "b": b, "p": p})


func _phase(t0: float, t1: float, label: String, kind: String, rate := 0.0) -> void:
	phases.append({"t0": t0, "t1": t1, "label": label, "kind": kind, "rate": rate})


func rpm_at(tt: float) -> Variant:
	for g in segs:
		if tt >= g.t0 and tt < g.t1:
			var u: float = tt - g.t0
			match g.type:
				"hold":
					return g.a
				"ramp":
					return lerpf(g.a, g.b, u / (g.t1 - g.t0))
				"wave":
					return g.a + g.b * sin(u / g.p * TAU)
				"steps":
					return g.a + g.b * minf(2.0, floorf(u / ((g.t1 - g.t0) / 3.0)))
	return null


## The planned cadence even between segments: the last one that ended (HD rpmHold).
func rpm_hold(tt: float) -> float:
	var r = rpm_at(tt)
	if r != null:
		return r
	var bestg = null
	for g in segs:
		if g.t1 <= tt and (bestg == null or g.t1 > bestg.t1):
			bestg = g
	if bestg != null:
		return rpm_at(bestg.t1 - 0.01)
	if segs.size() > 0:
		return rpm_at(segs[0].t0)
	return 70.0


func wind_at(tt: float) -> float:
	for w in wind_segs:
		var a: float = w[0]
		var b: float = w[1]
		if tt >= a - 2 and tt < b + 2:
			return clampf(minf(tt - (a - 2), (b + 2) - tt) / 2.0, 0.0, 1.0)
	return 0.0


func _build_normal(dd: float, rnd: RandomNumberGenerator) -> void:
	var lo := Cadence.low + 6
	var hi := Cadence.high - 6
	var span := hi - lo
	dur = dd
	var cur := lo + span * 0.22
	_seg(0, 38, "hold", cur)
	_phase(0, 40, "WARM-UP", "warm")
	var tt := 40.5
	var cool := maxf(60.0, dd - 35.0)
	var types := ["hold", "ramp", "wave", "steps", "ramp", "wave", "hold"]
	while tt < cool - 8:
		var ty: String = types[int(rnd.randf() * types.size())]
		var len := minf(cool - tt, 9.0 + rnd.randf() * 9.0)
		if len < 7:
			break
		match ty:
			"hold":
				var a := clampf(cur + (rnd.randf() - 0.5) * span * 0.45, lo, hi)
				_seg(tt, tt + len, "hold", a)
				cur = a
			"ramp":
				var b := clampf(cur + (rnd.randf() - 0.5) * span * 0.9, lo, hi)
				_seg(tt, tt + len, "ramp", cur, b)
				cur = b
			"wave":
				var amp := span * (0.14 + rnd.randf() * 0.12)
				var c := clampf(cur, lo + amp, hi - amp)
				var per := 8.0 + rnd.randf() * 4.0
				len = minf(cool - tt, per * 2)
				_seg(tt, tt + len, "wave", c, amp, per)
				cur = c
			_:
				var dir := -1.0 if cur > lo + span / 2 else 1.0
				var stp := span * 0.16
				len = minf(cool - tt, 15.0)
				_seg(tt, tt + len, "steps", cur, dir * stp)
				cur += dir * stp * 2
		tt += len + 2.6
	_phase(40, cool, "", "main")
	_seg(cool + 2, dd, "hold", lo + span * 0.18)
	_phase(cool, dd, "COOL-DOWN", "cool")


func _build_hiit(P: Dictionary) -> void:
	var warm := 120.0
	var cool := 90.0
	_seg(0, 60, "ramp", Cadence.low + 5, Cadence.recover)
	_seg(62, warm - 0.3, "hold", Cadence.recover + 4)
	_phase(0, warm, "WARM-UP", "warm")
	var tt := warm
	var n: int = P.n
	for i in n:
		_phase(tt, tt + P.w, "SPRINT %d / %d" % [i + 1, n], "sprint")
		_seg(tt + 2.4, tt + P.w - 0.3, "hold", Cadence.sprint)
		tt += P.w
		_phase(tt, tt + P.r, "RECOVER" if i < n - 1 else "LAST ONE DONE!", "rest")
		_seg(tt + 2.6, tt + P.r - 0.3, "hold", Cadence.recover)
		tt += P.r
	_phase(tt, tt + cool, "COOL-DOWN", "cool")
	_seg(tt + 2.6, tt + cool, "ramp", Cadence.recover, Cadence.low + 6)
	dur = tt + cool


func _build_hill(dd: float) -> void:
	var mid := (Cadence.low + Cadence.high) / 2.0
	dur = dd
	_seg(0, 58, "hold", mid - 14)
	_phase(0, 60, "WARM-UP", "warm", 0.4)
	var tt := 60.0
	var n := 1
	while tt < dd - 100:
		var L := minf(120.0, dd - 90 - tt)
		if L < 40:
			break
		_phase(tt, tt + L, "CLIMB %d" % n, "climb", 2.4)
		_seg(tt + 2.4, tt + L * 0.4, "hold", mid - 8)
		_seg(tt + L * 0.4 + 2.4, tt + L * 0.75, "hold", mid - 3)
		_seg(tt + L * 0.75 + 2.4, tt + L - 0.3, "hold", mid + 5)
		tt += L
		var R := minf(45.0, dd - 90 - tt)
		if R > 12:
			_phase(tt, tt + R, "RIDGE", "ridge", -0.5)
			_seg(tt + 2.6, tt + R - 0.3, "hold", mid - 16)
			tt += R
		n += 1
	_phase(tt, dd, "DESCENT", "cool", -4)
	_seg(tt + 2.6, dd, "hold", mid - 16)
	# the mountain under the climbs: the floor of the sky rises at each phase's rate
	var base := 0.0
	base_arr = PackedFloat32Array([0.0])
	for sec in int(dd + 120):
		var rate := -4.0
		for ph in phases:
			if sec >= ph.t0 and sec < ph.t1:
				rate = ph.rate
				break
		base = maxf(0.0, base + rate)
		base_arr.append(base)


## Extra height under the plane in Hill Climb, eased away before the landing.
func hill_lift(d: float) -> float:
	if mode != "hill" or base_arr.size() < 2:
		return 0.0
	var f := clampf((d - d0) / SPEED, 0.0, base_arr.size() - 2)
	var i := int(f)
	var k := 1.0 - smoothstep(dur - 50, dur - 6, f)
	return lerpf(base_arr[i], base_arr[i + 1], f - i) * k


# ---------------------------------------------------------------- postcards
static func _norm(s: String) -> String:
	var out := ""
	for ch in s.to_lower():
		var c := ch
		match ch:
			"á", "à", "â", "ã", "ä":
				c = "a"
			"é", "è", "ê", "ë":
				c = "e"
			"í", "ì", "î", "ï":
				c = "i"
			"ó", "ò", "ô", "õ", "ö":
				c = "o"
			"ú", "ù", "û", "ü":
				c = "u"
			"ç":
				c = "c"
		if c >= "a" and c <= "z":
			out += c
	return out


## Three postcard rings, new ones first, each placed at its landmark when the flight passes it (HD makeSession).
func _make_cards(level: Level) -> void:
	var names: Array = level.info.get("cards", [])
	if names.is_empty():
		return
	var all := range(names.size())
	var fresh := all.filter(func(i): return not Save.cards.has(city + ":" + str(i)))
	var had := all.filter(func(i): return Save.cards.has(city + ":" + str(i)))
	had.shuffle()
	var ks: Array = (fresh + had).slice(0, 3)
	ks.sort()
	var fr := [0.22, 0.5, 0.8]
	for j in ks.size():
		var k: int = ks[j]
		var nm: String = names[k]
		var b := _norm(nm)
		var ct := maxf(14.0, fr[j] * dur)
		for sg in level.sights:
			var a := _norm(sg.name)
			var rel := float(sg.s) - d0
			if rel < 0.0 and d0 != float(level.info.start):
				rel += level.length      # a mission that starts late in the loop meets these after the wrap
			var tt: float = rel / SPEED
			if (a == b or a.contains(b) or b.contains(a)) and tt > 12 and tt < dur - 14:
				ct = tt - 0.6
				break
		cards.append({"k": k, "id": city + ":" + str(k), "name": nm, "t": ct, "d": d0 + ct * SPEED,
			"rpm": roundf(clampf(rpm_hold(ct), Cadence.low + 3, Cadence.high - 3)), "mesh": null, "state": 0, "anim": 0.0})


## Rings near a bridge ask for enough height to clear it (HD ringsOverBridges).
func _rings_over_bridges(level: Level) -> void:
	var L := level.length
	for r in rings:
		for b in level.bridges:
			var dd := fposmod(float(r.d) - float(b.s), L)
			if dd > L / 2:
				dd -= L
			var ad := absf(dd)
			if ad > 420:
				continue
			var want := rpm_from_alt(float(b.top) + 7.0 - level.base_at(r.d))
			var k := 1.0 if ad < 200 else 1.0 - (ad - 200) / 220.0
			r.rpm = roundf(clampf(lerpf(r.rpm, want, k), Cadence.low + 3, Cadence.high - 3))


func cards_state() -> Array:
	return cards.map(func(c): return c.state)


func title() -> String:
	var m: String = MODE_NAMES.get(mode, "Normal")
	if def.has("title"):
		return "%s · %s" % [def.title, m]
	return "Voo Livre · %s" % m


## Stars and the results summary (HD computeResults); records stars, best score and the city stamp.
func compute_results() -> Dictionary:
	var stars_n := 0
	var acc := 0.0
	var pct := 0.0
	if chase != null:
		pct = chase.close_t / t if t > 0 else 0.0
		if chase.lost:
			stars_n = 0
		elif chase.win == "catch":
			stars_n = (3 if pct >= 0.6 else 2) if chase.caught else (1 if pct >= 0.45 else 0)
		else:
			stars_n = 3 if pct >= 0.8 else 2 if pct >= 0.6 else 1 if pct >= 0.4 else 0
	else:
		var total := rings.size()
		acc = float(hits) / total if total > 0 else 0.0
		stars_n = 3 if acc >= 0.9 else 2 if acc >= 0.75 else 1 if acc >= 0.6 else 0
	if def.has("id"):
		Save.stars[def.id] = maxi(int(Save.stars.get(def.id, 0)), stars_n)
		Save.best[def.id] = maxi(int(Save.best.get(def.id, 0)), score)
	if not (chase != null and chase.lost):
		if not Save.stamps.has(city):
			Save.stamps[city] = Save.now_ms()
	Save.persist()
	res = {"stars": stars_n, "acc": acc, "pct": pct}
	return res


func log_flight(city_name: String) -> void:
	if demo or logged or t < 30:
		return
	logged = true
	Save.log_flight({"city": city_name, "mode": mode, "title": def.get("title", "Voo Livre"), "secs": roundi(t),
		"km": snappedf(t * SPEED / 1000.0, 0.1), "avg": roundi(rpm_sum / rpm_n) if rpm_n > 0 else 0, "max": roundi(rpm_max),
		"score": score, "stars": res.get("stars", null), "revs": roundi(revs), "combo": best_combo})
