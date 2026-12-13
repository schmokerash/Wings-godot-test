class_name Dial
extends Control
## The brass R.P.M. dial and the ALTÍMETRO, ported from the HD drawDial() / drawAlti().
## Drawn on a 220 x 220 design grid (centre 110,114, radius 94) and scaled to the control.

enum Kind { RPM, ALT }

const TARGET_COL := Color("#c9922a")
const CARD_COL := Color("#2f9a92")
const INKC := Color("#1b1410")
const NEEDLE := Color("#8c2f1f")
const RIM := Color("#c9a54a")
const FACE_IN := Color("#f6ecd2")
const FACE_OUT := Color("#d8c79c")

var kind := Kind.RPM
var value := 0.0            # rpm, or altitude on the 0-200 scale
var target := -1.0          # same scale as value; < 0 = no target band
var tol := 0.0              # half-width of the target band, same scale
var card := false           # postcard target (teal band)
var big_text := ""          # RPM: the number under the needle
var status := ""            # ALT: ON LINE / ▲ FASTER / ▼ EASIER
var status_col := INKC
var foot := ""              # ALT: "123 m a.s.l."

var _deco: Font
var _type: Font


func _init(k := Kind.RPM) -> void:
	kind = k
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deco = WOB.font("deco")
	_type = WOB.font("type")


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
	# canvas textAlign centre + textBaseline middle
	var fs := maxi(6, roundi(size_px * _k()))
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var asc := f.get_ascent(fs)
	var desc := f.get_descent(fs)
	draw_string(f, _p(at.x, at.y) + Vector2(-w.x * 0.5, (asc - desc) * 0.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _face(cx: float, cy: float, r: float) -> void:
	var k := _k()
	draw_circle(_p(cx, cy), (r + 8) * k, Color("#120c08"))
	draw_arc(_p(cx, cy), (r + 6) * k, 0, TAU, 72, RIM, 3 * k, true)
	draw_arc(_p(cx, cy), (r + 1) * k, 0, TAU, 72, RIM, 1 * k, true)
	# radial gradient from a small circle 20 px above centre out to the rim
	var steps := 28
	for i in steps + 1:
		var t := 1.0 - float(i) / steps
		var rr := lerpf(10.0, r - 2.0, t)
		var c := Vector2(cx, lerpf(cy - 20.0, cy, t))
		draw_circle(_p(c.x, c.y), rr * k, FACE_IN.lerp(FACE_OUT, t))


func _needle(cx: float, cy: float, r: float, a: float) -> void:
	var k := _k()
	var d := Vector2(cos(a), sin(a))
	draw_line(_p(cx, cy) - d * 12 * k, _p(cx, cy) + d * (r - 12) * k, NEEDLE, 3.5 * k, true)
	draw_circle(_p(cx, cy), 7 * k, RIM)
	draw_circle(_p(cx, cy), 3 * k, INKC)


func _ticks(cx: float, cy: float, r: float, step: float, big_every: float) -> void:
	var k := _k()
	var v := 0.0
	while v <= _max() + 0.01:
		var a := _ang(v)
		var big := is_zero_approx(fmod(v, big_every))
		var d := Vector2(cos(a), sin(a))
		var inner := r - (16.0 if big else 10.0)
		draw_line(_p(cx, cy) + d * (r - 4) * k, _p(cx, cy) + d * inner * k, INKC, (2.5 if big else 1.0) * k, true)
		if big:
			_text(_deco, str(int(v)), 13, Vector2(cx, cy) + d * (r - 30), INKC)
		v += step


func _draw() -> void:
	var cx := 110.0
	var cy := 114.0
	var r := 94.0
	var k := _k()
	_face(cx, cy, r)
	if target >= 0.0:
		var col := CARD_COL if card else TARGET_COL
		var a0 := _ang(target - tol)
		var a1 := _ang(target + tol)
		if a1 > a0:
			draw_arc(_p(cx, cy), (r - 14) * k, a0, a1, 24, col, 14 * k, true)
	if kind == Kind.RPM:
		_ticks(cx, cy, r, 5, 20)
		_text(_deco, big_text, 20, Vector2(cx, cy + 40), INKC)
		_text(_type, "R.P.M.", 10, Vector2(cx, cy + 58), INKC)
	else:
		_ticks(cx, cy, r, 10, 40)
		_text(_type, "ALTÍMETRO", 10, Vector2(cx, cy - 34), INKC)
		if status != "":
			_text(_deco, status, 13, Vector2(cx, cy + 26), status_col)
		_text(_type, foot, 10, Vector2(cx, cy + 62), INKC)
	_needle(cx, cy, r, _ang(value))
