class_name Odometer
extends PanelContainer
## The score counter: rolling typewriter digits in a brass-edged slot (HD setOdo).
## Leading zeros are dimmed; each digit drum rolls with a little overshoot.

var digits := 5
var font_size := 16
var _drums: Array[Control] = []
var _cols: Array[VBoxContainer] = []
var _shown: Array[int] = []
var _tweens: Array = []
var _h := 0.0


func _init(n := 5, fs := 16) -> void:
	digits = n
	font_size = fs
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := WOB.box(Color("#0a0604"), WOB.BRASS, 1, 2)
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	_h = roundf(font_size * 1.2)
	var w := roundf(font_size * 0.8)
	var f := WOB.font("type")
	for i in digits:
		var drum := Panel.new()
		drum.clip_contents = true
		drum.custom_minimum_size = Vector2(w, _h)
		drum.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg := StyleBoxTexture.new()
		bg.texture = _drum_tex()
		drum.add_theme_stylebox_override("panel", bg)
		row.add_child(drum)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		drum.add_child(col)
		for d in 10:
			var l := Label.new()
			l.text = str(d)
			l.custom_minimum_size = Vector2(w, _h)
			l.size = Vector2(w, _h)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.add_theme_font_override("font", f)
			l.add_theme_font_size_override("font_size", font_size)
			l.add_theme_color_override("font_color", WOB.FLAP_TEXT)
			col.add_child(l)
		_drums.append(drum)
		_cols.append(col)
		_shown.append(0)
		_tweens.append(null)
	set_value(0, true)


static var _tex: GradientTexture2D


static func _drum_tex() -> GradientTexture2D:
	if _tex:
		return _tex
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 0.55, 1.0])
	g.colors = PackedColorArray([Color("#000000"), Color("#2a2018"), Color("#1a120c"), Color("#000000")])
	_tex = GradientTexture2D.new()
	_tex.gradient = g
	_tex.fill_to = Vector2(0, 1)
	_tex.width = 4
	_tex.height = 32
	return _tex


func set_value(v: int, instant := false) -> void:
	var s := str(maxi(0, v)).pad_zeros(digits)
	if s.length() > digits:
		s = s.right(digits)
	var lead := true
	for i in digits:
		var d := int(s[i])
		if d != 0:
			lead = false
		var dim := lead and i < digits - 1
		for l in _cols[i].get_children():
			(l as Label).add_theme_color_override("font_color", Color("#6a5a44") if dim else WOB.FLAP_TEXT)
		if d == _shown[i] and not instant:
			continue
		_shown[i] = d
		var y := -d * _h
		if _tweens[i]:
			(_tweens[i] as Tween).kill()
		if instant:
			_cols[i].position.y = y
		else:
			var t := create_tween()
			t.tween_property(_cols[i], "position:y", y, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_tweens[i] = t
