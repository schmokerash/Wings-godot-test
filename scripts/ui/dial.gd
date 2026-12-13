class_name Dial
extends Control
## The R.P.M. gauge and the altimeter, styled after a 1920s instrument panel: black face with cream
## numerals, a brass bezel on four screwed lugs, a glint on the glass, and an engraved brass nameplate.
## Logic as the HD drawDial() / drawAlti(). Drawn on a 220 x 220 grid and scaled to the control.

enum Kind { RPM, ALT }

const TARGET_COL := Color("#d9a43a")
const CARD_COL := Color("#3fb0a8")
const INKC := Color("#1b1410")
const NUMERAL := Color("#efe4c8")
const NEEDLE := Color("#f2ead6")
const BRASS_HI := Color("#f3dc98")
const BRASS := Color("#c9a54a")
const BRASS_LO := Color("#7a5a1e")
const FACE_IN := Color("#22211e")
const FACE_OUT := Color("#0b0b0a")
const ON_LINE := Color("#8fd07a")
const OFF_LINE := Color("#f08a64")

const CX := 110.0
const CY := 104.0
const R := 80.0

var kind := Kind.RPM
var value := 0.0            # rpm, or altitude on the 0-200 scale
var target := -1.0          # same scale as value; < 0 = no target band
var tol := 0.0
var card := false
var big_text := ""          # RPM: the number under the needle
var status := ""            # ALT: ON LINE / ▲ FASTER / ▼ EASIER
var status_col := ON_LINE
var foot := ""              # ALT: "123 m a.s.l."

var _deco: Font
var _type: Font
var _menu: Font


func _init(k := Kind.RPM) -> void:
	kind = k
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deco = WOB.font("deco")
	_type = WOB.font("type")
	_menu = WOB.font("menu_bold")


func set_state(v: float, tgt: float, tl: float, is_card := false) -> void:
	value = v
	target = tgt
	tol = tl
	card = is_card
	queue_redraw()


func _k() -> float:
	return minf(size.x, size.y) / 220.0


func _p(x: float, y: float) -> Vector2:
	return Vector2(x, y) * _k()


func _max() -> float:
	return 140.0 if kind == Kind.RPM else 200.0


func _ang(v: float) -> float:
	return deg_to_rad(135.0 + clampf(v, 0.0, _max()) / _max() * 270.0)


func _text(f: Font, s: String, size_px: float, at: Vector2, col: Color) -> void:
	var fs := maxi(6, roundi(size_px * _k()))
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var asc := f.get_ascent(fs)
	var desc := f.get_descent(fs)
	draw_string(f, _p(at.x, at.y) + Vector2(-w.x * 0.5, (asc - desc) * 0.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## A slotted brass screw head.
func _screw(at: Vector2, r: float, slot_ang: float) -> void:
	var k := _k()
	var c := _p(at.x, at.y)
	draw_circle(c + Vector2(0.6, 0.9) * k, r * k, Color(0, 0, 0, 0.45))
	draw_circle(c, r * k, BRASS_LO)
	draw_circle(c - Vector2(0.5, 0.5) * k, (r - 0.9) * k, BRASS)
	draw_circle(c - Vector2(1.0, 1.0) * k, (r - 2.4) * k, BRASS_HI.lerp(BRASS, 0.5))
	var d := Vector2(cos(slot_ang), sin(slot_ang)) * (r - 0.8) * k
	draw_line(c - d, c + d, Color("#3a2a10"), 1.3 * k, true)


## Brass bezel: four lugs with screws, a graded ring, and the black face.
func _bezel() -> void:
	var k := _k()
	var c := _p(CX, CY)
	# lugs on the diagonals
	for i in 4:
		var a := deg_to_rad(45.0 + 90.0 * i)
		var lc := Vector2(CX, CY) + Vector2(cos(a), sin(a)) * 101.0
		draw_circle(_p(lc.x + 1, lc.y + 2), 13 * k, Color(0, 0, 0, 0.35))
		draw_circle(_p(lc.x, lc.y), 13 * k, BRASS_LO)
		draw_circle(_p(lc.x - 0.6, lc.y - 0.6), 12 * k, BRASS)
	# drop shadow of the ring on the wood
	draw_circle(c + Vector2(1.5, 3) * k, (R + 16) * k, Color(0, 0, 0, 0.4))
	# the ring: dark outer edge, bright crown, dark inner lip
	var bands := [[R + 16, BRASS_LO], [R + 14.5, BRASS], [R + 12, BRASS_HI], [R + 9, BRASS], [R + 5, BRASS_LO], [R + 2.5, Color("#2a2010")]]
	for b in bands:
		draw_circle(c, float(b[0]) * k, b[1])
	# a highlight across the top of the ring
	draw_arc(c, (R + 11.5) * k, deg_to_rad(200), deg_to_rad(320), 32, Color(1, 0.96, 0.82, 0.55), 2.2 * k, true)
	for i in 4:
		var a := deg_to_rad(45.0 + 90.0 * i)
		_screw(Vector2(CX, CY) + Vector2(cos(a), sin(a)) * 103.0, 4.4, a + 0.6 * i)
	# black face, a touch lighter towards the top
	var steps := 22
	for i in steps + 1:
		var t := 1.0 - float(i) / steps
		var rr := lerpf(8.0, R, t)
		draw_circle(_p(CX, lerpf(CY - 18.0, CY, t)), rr * k, FACE_IN.lerp(FACE_OUT, t))


## Light on the glass: a soft crescent upper left.
func _glass() -> void:
	var k := _k()
	draw_arc(_p(CX, CY), (R - 6) * k, deg_to_rad(198), deg_to_rad(262), 24, Color(1, 1, 1, 0.13), 7 * k, true)
	draw_arc(_p(CX, CY), (R - 12) * k, deg_to_rad(210), deg_to_rad(240), 16, Color(1, 1, 1, 0.08), 3 * k, true)


func _needle(a: float) -> void:
	var k := _k()
	var c := _p(CX, CY)
	var d := Vector2(cos(a), sin(a))
	var n := Vector2(-d.y, d.x)
	var tip := c + d * (R - 8) * k
	var tail := c - d * 14 * k
	draw_colored_polygon(PackedVector2Array([tail + n * 2.4 * k, tip, tail - n * 2.4 * k]), Color(0, 0, 0, 0.35))
	draw_colored_polygon(PackedVector2Array([tail + n * 2.0 * k - Vector2(1, 1) * k, tip - Vector2(1, 1) * k, tail - n * 2.0 * k - Vector2(1, 1) * k]), NEEDLE)
	draw_circle(c, 8 * k, BRASS_LO)
	draw_circle(c - Vector2(0.6, 0.6) * k, 6.5 * k, BRASS)
	draw_circle(c - Vector2(1.5, 1.5) * k, 2.5 * k, BRASS_HI)


func _ticks(stp: float, big_every: float) -> void:
	var k := _k()
	var c := _p(CX, CY)
	var v := 0.0
	while v <= _max() + 0.01:
		var a := _ang(v)
		var big := is_zero_approx(fmod(v, big_every))
		var d := Vector2(cos(a), sin(a))
		var inner := R - (14.0 if big else 8.0)
		draw_line(c + d * (R - 3) * k, c + d * inner * k, NUMERAL, (2.4 if big else 1.0) * k, true)
		if big:
			_text(_menu, str(int(v)), 13, Vector2(CX, CY) + d * (R - 27), NUMERAL)
		v += stp


## The engraved brass label screwed below the gauge.
func _nameplate(s: String) -> void:
	var k := _k()
	var w := 92.0
	var h := 17.0
	var r := Rect2(_p(CX - w * 0.5, 199), Vector2(w, h) * k)
	draw_rect(Rect2(r.position + Vector2(1, 2) * k, r.size), Color(0, 0, 0, 0.45))
	draw_rect(r, BRASS_LO)
	draw_rect(r.grow(-1.0 * k), BRASS)
	draw_rect(Rect2(r.position + Vector2(1, 1) * k, Vector2(r.size.x - 2 * k, r.size.y * 0.42)), Color(BRASS_HI, 0.55))
	_text(_menu, s, 10.5, Vector2(CX, 199 + h * 0.5 + 0.5), Color("#2a1c08"))
	for x in [CX - w * 0.5 + 6, CX + w * 0.5 - 6]:
		draw_circle(_p(x, 199 + h * 0.5), 2.0 * k, BRASS_LO)
		draw_circle(_p(x - 0.4, 199 + h * 0.5 - 0.4), 1.4 * k, BRASS_HI)


func _draw() -> void:
	var k := _k()
	_bezel()
	if target >= 0.0:
		var col := CARD_COL if card else TARGET_COL
		var a0 := _ang(target - tol)
		var a1 := _ang(target + tol)
		if a1 > a0:
			draw_arc(_p(CX, CY), (R - 11) * k, a0, a1, 24, Color(col, 0.9), 11 * k, true)
	if kind == Kind.RPM:
		_ticks(5, 20)
		_text(_deco, big_text, 19, Vector2(CX, CY + 33), NUMERAL)
		_text(_type, "R.P.M.", 9, Vector2(CX, CY + 50), Color(NUMERAL, 0.8))
	else:
		_ticks(10, 40)
		_text(_type, "ALTITUDE", 9, Vector2(CX, CY - 30), Color(NUMERAL, 0.8))
		if status != "":
			_text(_deco, status, 12, Vector2(CX, CY + 24), status_col)
		_text(_type, foot, 9, Vector2(CX, CY + 50), Color(NUMERAL, 0.8))
	_needle(_ang(value))
	_glass()
	_nameplate("R.P.M." if kind == Kind.RPM else "ALTIMETER")
