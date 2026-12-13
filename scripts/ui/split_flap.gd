class_name SplitFlap
extends HBoxContainer
## The dashboard's split-flap letters (HD flapTo): each letter spins through random characters
## and settles left to right, ticking as it goes. quiet = show at once, without flap tiles.

const CHARS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

var font_size := 15
var tick: AudioStreamPlayer

var _chars: Array[String] = []
var _settle: Array[float] = []
var _labels: Array[Label] = []
var _t := 0.0
var _busy := false
var _last_tick := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	add_theme_constant_override("separation", 1)
	alignment = BoxContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _tile() -> StyleBox:
	var s := StyleBoxTexture.new()
	s.texture = _flap_texture()
	s.content_margin_left = 1
	s.content_margin_right = 1
	return s


static var _tex: GradientTexture2D


## Top half #2e2620, a black hinge line, bottom half #1e1914 (the .fl background)
static func _flap_texture() -> GradientTexture2D:
	if _tex:
		return _tex
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.48, 0.48, 0.52, 0.52, 1.0])
	g.colors = PackedColorArray([Color("#2e2620"), Color("#2e2620"), Color("#0a0806"), Color("#0a0806"), Color("#1e1914"), Color("#1e1914")])
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	_tex = GradientTexture2D.new()
	_tex.gradient = g
	_tex.fill_from = Vector2(0, 0)
	_tex.fill_to = Vector2(0, 1)
	_tex.width = 4
	_tex.height = 64
	return _tex


func show_text(text: String, quiet := false) -> void:
	for c in get_children():
		c.queue_free()
	_labels.clear()
	_chars.clear()
	_settle.clear()
	var n := text.length()
	var fs := font_size
	if n > 18:
		fs = roundi(font_size * 0.78)
	elif n > 13:
		fs = roundi(font_size * 0.9)
	var f := WOB.font("deco")
	for i in n:
		var ch := text[i]
		var l := Label.new()
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", f)
		l.add_theme_font_size_override("font_size", fs)
		l.add_theme_color_override("font_color", WOB.FLAP_TEXT)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if ch == " ":
			l.custom_minimum_size.x = fs * 0.38
		else:
			l.custom_minimum_size.x = fs * 0.68
			if not quiet:
				l.add_theme_stylebox_override("normal", _tile())
		add_child(l)
		_labels.append(l)
		_chars.append(ch)
		_settle.append(0.0 if (ch == " " or quiet) else (0.18 + i * 0.045 + _rng.randf() * 0.09))
		if quiet or ch == " ":
			l.text = ch
		else:
			l.text = CHARS[_rng.randi() % CHARS.length()]
			l.add_theme_color_override("font_color", WOB.GOLD)
	_t = 0.0
	_last_tick = 0.0
	_busy = not quiet


func _process(dt: float) -> void:
	if not _busy:
		return
	_t += dt
	var busy := false
	for i in _labels.size():
		if _chars[i] == " " or _settle[i] == 0.0:
			continue
		var l := _labels[i]
		if _t < _settle[i]:
			busy = true
			l.text = CHARS[_rng.randi() % CHARS.length()]
		elif l.text != _chars[i] or l.get_theme_color("font_color") != WOB.FLAP_TEXT:
			l.text = _chars[i]
			l.add_theme_color_override("font_color", WOB.FLAP_TEXT)
	if busy and _t - _last_tick > 0.055 and tick:
		_last_tick = _t
		tick.pitch_scale = _rng.randf_range(0.86, 1.14)
		tick.play()
	_busy = busy
