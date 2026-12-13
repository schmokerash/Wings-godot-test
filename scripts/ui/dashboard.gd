class_name Dashboard
extends Control
## The walnut-and-brass instrument panel across the top of the screen (HD #dash).
## Left: city, flight title, progress and time, the tune playing.
## Centre: the split-flap board (phases, landmarks, postcards, landing).
## Right: odometer score, rings and postcard stamps, combo. Then the pause button.

signal pause_pressed

const H := 88.0
const LEATHER := 0.0
const STATE_COLS := {
	"": [Color("#1c130c"), Color("#0c0705")],
	"sprint": [Color("#8a2414"), Color("#4a0f08")],
	"climb": [Color("#33502a"), Color("#16240f")],
	"loc": [Color("#4a3418"), Color("#1e1408")],
	"card": [Color("#1f6a64"), Color("#0c2e2b")],
	"cardmiss": [Color("#5a2a1c"), Color("#1e0c08")],
}

var wood: ColorRect
var city_l: Label
var title_l: Label
var time_l: Label
var tune_l: Label
var tune_plate: Control
var bar: ProgressStrip
var inset: ColorRect
var inset_mat: ShaderMaterial
var flap: SplitFlap
var flap_time: Label
var sub_l: Label
var odo: Odometer
var rings_l: Label
var stamps: HBoxContainer
var combo_l: Label
var combo_plate: Control
var rings_win: Control
var cards_win: Control
var gap_bar: ProgressStrip
var pause_b: IconBtn

var _key := ""
var _cells: Array[Control] = []
var _col_tween: Tween
var _sub_col := WOB.GOLD2


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_WIDE)
	offset_left = 6
	offset_right = -6
	offset_top = 6
	offset_bottom = 6 + H

	var shadow := Panel.new()
	var sh := WOB.box(Color(0, 0, 0, 0))
	sh.shadow_color = Color(0, 0, 0, 0.7)
	sh.shadow_size = 12
	sh.shadow_offset = Vector2(0, 5)
	shadow.add_theme_stylebox_override("panel", sh)
	shadow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shadow)

	wood = ColorRect.new()
	wood.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wood.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wm := ShaderMaterial.new()
	wm.shader = load("res://shaders/walnut.gdshader")
	wm.set_shader_parameter("wood", load("res://assets/ui/wood.jpg"))
	wm.set_shader_parameter("screw", load("res://assets/ui/screw.png"))
	wm.set_shader_parameter("leather_h", LEATHER)
	wood.material = wm
	add_child(wood)

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_bottom = -LEATHER
	row.add_theme_constant_override("separation", 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)

	# ---- left: city, title, progress, tune
	var left := _cell(17, 9, 1.3)
	row.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 1)
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(lv)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lv.add_child(top)
	var plate := _plate(28, 7)
	plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	top.add_child(plate)
	city_l = WOB.label("", "deco", 13, Color("#241808"), 0.06)
	city_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.add_child(city_l)
	title_l = WOB.engrave(WOB.label("", "type", 10, WOB.CREAM))
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_l.size_flags_vertical = Control.SIZE_FILL
	title_l.clip_text = true
	title_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top.add_child(title_l)
	var pr := HBoxContainer.new()
	pr.add_theme_constant_override("separation", 8)
	pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lv.add_child(pr)
	bar = ProgressStrip.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.custom_minimum_size.y = 5
	pr.add_child(bar)
	time_l = WOB.engrave(WOB.label("", "type", 11, WOB.CREAM))
	pr.add_child(time_l)
	# the gramophone window: what's playing, clearly a song
	tune_plate = _window("♫ NOW PLAYING")
	tune_plate.size_flags_horizontal = Control.SIZE_FILL
	tune_plate.visible = false
	lv.add_child(tune_plate)
	tune_l = WOB.label("", "type", 10, WOB.FLAP_TEXT)
	tune_l.clip_text = true
	tune_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tune_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tune_plate.get_child(0).add_child(tune_l)

	# ---- centre: the display window with the split-flap board
	var mid := _cell(2, 2, 1.3)
	mid.add_theme_constant_override("margin_top", 4)
	mid.add_theme_constant_override("margin_bottom", 4)
	row.add_child(mid)
	var frame := NinePatchRect.new()
	frame.texture = load("res://assets/ui/brass_bar.png")
	frame.patch_margin_left = 12
	frame.patch_margin_right = 12
	frame.patch_margin_top = 12
	frame.patch_margin_bottom = 12
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(frame)
	var im := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		im.add_theme_constant_override("margin_" + side, 5)
	im.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(im)
	inset = ColorRect.new()
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset_mat = ShaderMaterial.new()
	inset_mat.shader = load("res://shaders/inset.gdshader")
	inset.material = inset_mat
	im.add_child(inset)
	var mv := VBoxContainer.new()
	mv.alignment = BoxContainer.ALIGNMENT_CENTER
	mv.add_theme_constant_override("separation", 3)
	mv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_child(mv)
	mv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mainrow := HBoxContainer.new()
	mainrow.alignment = BoxContainer.ALIGNMENT_CENTER
	mainrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mv.add_child(mainrow)
	flap = SplitFlap.new()
	flap.font_size = 15
	mainrow.add_child(flap)
	flap_time = WOB.label("", "type", 13, Color(WOB.FLAP_TEXT, 0.85))
	mainrow.add_child(flap_time)
	sub_l = WOB.label("", "type", 11, WOB.GOLD2)
	sub_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_l.clip_text = true
	sub_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mv.add_child(sub_l)

	# ---- right: score, rings and postcards, combo
	var right := _cell(9, 14, 1.0)
	row.add_child(right)
	var rv := VBoxContainer.new()
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_theme_constant_override("separation", 2)
	rv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(rv)
	odo = Odometer.new(5, 16)
	odo.size_flags_horizontal = Control.SIZE_SHRINK_END
	rv.add_child(odo)
	# small brass-rimmed counter windows: rings (or O Corvo's distance) and the postcard slots
	var rr := HBoxContainer.new()
	rr.alignment = BoxContainer.ALIGNMENT_END
	rr.add_theme_constant_override("separation", 5)
	rr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rv.add_child(rr)
	rings_win = _window("RINGS")
	rr.add_child(rings_win)
	rings_l = WOB.label("", "type", 12, WOB.FLAP_TEXT)
	rings_win.get_child(0).add_child(rings_l)
	cards_win = _window("POSTAIS")
	rr.add_child(cards_win)
	stamps = HBoxContainer.new()
	stamps.add_theme_constant_override("separation", 3)
	stamps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cards_win.get_child(0).add_child(stamps)
	gap_bar = ProgressStrip.new()
	gap_bar.custom_minimum_size = Vector2(110, 4)
	gap_bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	gap_bar.visible = false
	rv.add_child(gap_bar)
	# the combo appears on a brass tag only while you're on one
	combo_plate = _window("COMBO")
	combo_plate.size_flags_horizontal = Control.SIZE_SHRINK_END
	combo_plate.visible = false
	rv.add_child(combo_plate)
	combo_l = WOB.label("", "type", 12, WOB.COMBO)
	combo_plate.get_child(0).add_child(combo_l)

	# ---- pause
	var pc := CenterContainer.new()
	pc.custom_minimum_size.x = 52
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(pc)
	pause_b = IconBtn.new(IconBtn.Icon.PAUSE, Vector2(40, 40), true)
	pause_b.pressed.connect(func(): pause_pressed.emit())
	pc.add_child(pause_b)

	resized.connect(_layout)
	# each panel's shader needs its own pixel size; on phones the centre window is sized after the
	# dashboard, so update on each one's own resize too (a zero size made the window transparent)
	wood.resized.connect(_layout)
	inset.resized.connect(_layout)
	_layout.call_deferred()
	set_banner("", "", "", "")


## A small dark instrument window with a brass rim and an engraved gold caption on the left.
func _window(caption: String) -> PanelContainer:
	var pc := PanelContainer.new()
	var sb := WOB.box(Color("#0c0806"), Color("#a8823a"), 1, 2)
	sb.content_margin_left = 6
	sb.content_margin_right = 7
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 2
	sb.shadow_offset = Vector2(0, 1)
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(h)
	var cap := WOB.label(caption, "menu_bold", 8, WOB.GOLD, 0.12)
	cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap.size_flags_vertical = Control.SIZE_FILL
	h.add_child(cap)
	pc.set_meta("cap", cap)
	return pc


## A brass nameplate (assets/ui/plate.png) that holds a label, its screw-hole ends kept intact.
func _plate(side: int, vpad: int) -> Control:
	var pc := PanelContainer.new()
	var st := StyleBoxTexture.new()
	st.texture = load("res://assets/ui/plate_sm.png")
	st.texture_margin_left = 22
	st.texture_margin_right = 22
	st.texture_margin_top = 8
	st.texture_margin_bottom = 8
	st.modulate_color = Color(1.3, 1.24, 1.12)
	st.content_margin_left = side
	st.content_margin_right = side
	st.content_margin_top = vpad
	st.content_margin_bottom = vpad
	pc.add_theme_stylebox_override("panel", st)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pc


func _cell(pl: int, pr: int, ratio: float) -> MarginContainer:
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.size_flags_stretch_ratio = ratio
	m.add_theme_constant_override("margin_left", pl)
	m.add_theme_constant_override("margin_right", pr)
	m.add_theme_constant_override("margin_top", 5)
	m.add_theme_constant_override("margin_bottom", 5)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.clip_contents = true
	_cells.append(m)
	return m


func _layout() -> void:
	(wood.material as ShaderMaterial).set_shader_parameter("px", size)
	inset_mat.set_shader_parameter("px", inset.size)
	queue_redraw()


func _draw() -> void:
	# the engraved seams between the cells
	for i in range(1, _cells.size()):
		var x := _cells[i].position.x
		draw_rect(Rect2(x, 3, 1, size.y - 6), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(x + 1, 3, 1, size.y - 6), Color(0.85, 0.7, 0.35, 0.4))


# ---------------------------------------------------------------- what the game sets
func set_flight(city: String, title: String) -> void:
	city_l.text = city.to_upper()
	title_l.text = title


func set_progress(t: float, dur: float, text: String) -> void:
	bar.value = clampf(t / maxf(dur, 0.001), 0.0, 1.0)
	time_l.text = text


func set_tune(text: String) -> void:
	var t := text.trim_prefix("♪ ")
	t = ("“%s”" % t) if t != "" else ""
	if tune_l.text != t:
		tune_l.text = t
	tune_plate.visible = t != ""


func set_score(v: int) -> void:
	odo.set_value(v)


func set_rings(text: String, cards: Array) -> void:
	var cap := "RINGS"
	var val := text.trim_prefix("◯ ")
	if text.begins_with("O CORVO · "):
		cap = "O CORVO"
		val = text.trim_prefix("O CORVO · ")
	(rings_win.get_meta("cap") as Label).text = cap
	rings_l.text = val
	cards_win.visible = cards.size() > 0
	if stamps.get_child_count() != cards.size():
		for c in stamps.get_children():
			c.queue_free()
		for i in cards.size():
			stamps.add_child(Stamp.new())
	for i in cards.size():
		var s := stamps.get_child(i) as Stamp
		if s and s.state != int(cards[i]):
			s.state = int(cards[i])
			s.queue_redraw()


## The chase: how close O Corvo is (1 = on his tail), coloured red when he's getting away.
func set_chase(on: bool, frac := 0.0, col := Color(0, 0, 0, 0)) -> void:
	gap_bar.visible = on
	if on:
		gap_bar.value = frac
		gap_bar.tint = col


func set_combo(text: String) -> void:
	# "combo 4 · ×1" -> caption COMBO, value "4 · ×1"; chase lines keep their own caption
	var cap := "COMBO"
	var val := text
	if text.begins_with("combo "):
		val = text.trim_prefix("combo ")
	elif text != "":
		cap = "O CORVO"
	(combo_plate.get_meta("cap") as Label).text = cap
	combo_l.text = val
	combo_plate.visible = text != ""


## Centre board. Changing main text or style flips the letters; sub and timer just update.
func set_banner(main: String, sub: String, cls: String, tim: String) -> void:
	var key := main + "|" + cls
	if key != _key:
		_key = key
		if main == "":
			flap.font_size = 13
			flap.show_text("◆ ◇ ◆", true)
			for l in flap.get_children():
				(l as Label).add_theme_color_override("font_color", Color(WOB.GOLD, 0.47))
		else:
			flap.font_size = 15
			flap.show_text(main.to_upper(), false)
		var cols: Array = STATE_COLS.get(cls, STATE_COLS[""])
		if _col_tween:
			_col_tween.kill()
		_col_tween = create_tween().set_parallel(true)
		_col_tween.tween_method(func(c: Color): inset_mat.set_shader_parameter("centre", c),
			inset_mat.get_shader_parameter("centre") if inset_mat.get_shader_parameter("centre") else cols[0], cols[0], 0.4)
		_col_tween.tween_method(func(c: Color): inset_mat.set_shader_parameter("edge", c),
			inset_mat.get_shader_parameter("edge") if inset_mat.get_shader_parameter("edge") else cols[1], cols[1], 0.4)
		sub_l.add_theme_color_override("font_color", Color("#c8f0e8") if cls == "card" else WOB.GOLD2)
	flap_time.text = ("  " + tim) if tim != "" else ""
	if sub_l.text != sub:
		sub_l.text = sub


# ---------------------------------------------------------------- small parts
class ProgressStrip extends Control:
	var value := 0.0:
		set(v):
			value = v
			queue_redraw()
	var tint := Color(0, 0, 0, 0):
		set(v):
			tint = v
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#1a0f08"))
		var w := (size.x - 2) * value
		if w > 0:
			var h := size.y - 2
			if tint.a > 0:
				draw_rect(Rect2(1, 1, w, h), tint)
			else:
				draw_rect(Rect2(1, 1, w, h * 0.5), Color("#fbe6a6").lerp(Color("#c9a54a"), 0.4))
				draw_rect(Rect2(1, 1 + h * 0.5, w, h * 0.5), Color("#c9a54a").lerp(Color("#8a6020"), 0.5))
		draw_rect(Rect2(Vector2.ZERO, size), Color("#b0802e"), false, 1.0)


## A postcard slot on the dashboard: dashed outline, a teal stamp once collected, a red cross if missed.
class Stamp extends Control:
	var state := 0

	func _init() -> void:
		custom_minimum_size = Vector2(19, 14)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		match state:
			1:
				draw_rect(r.grow(1.5), Color(0.25, 0.69, 0.66, 0.4))
				draw_rect(r, Color("#2f9a92"))
				draw_rect(r, Color("#c8f0e8"), false, 1.0)
				# a tiny envelope
				var a := Vector2(3, 3)
				var b := size - Vector2(3, 3)
				draw_rect(Rect2(a, b - a), Color.WHITE, false, 1.0)
				draw_polyline(PackedVector2Array([a, Vector2(size.x * 0.5, size.y * 0.55), Vector2(b.x, a.y)]), Color.WHITE, 1.0)
			2:
				draw_rect(r, Color("#1a0f08"))
				draw_rect(r, Color("#6a4a3a"), false, 1.0)
				draw_line(Vector2(4, 2), size - Vector2(4, 2), Color("#b0402a"), 1.5)
				draw_line(Vector2(size.x - 4, 2), Vector2(4, size.y - 2), Color("#b0402a"), 1.5)
			_:
				var c := Color(0.79, 0.65, 0.29, 0.6)
				var x := 0.0
				while x < size.x:
					draw_line(Vector2(x, 0.5), Vector2(minf(x + 2, size.x), 0.5), c)
					draw_line(Vector2(x, size.y - 0.5), Vector2(minf(x + 2, size.x), size.y - 0.5), c)
					x += 4
				var y := 0.0
				while y < size.y:
					draw_line(Vector2(0.5, y), Vector2(0.5, minf(y + 2, size.y)), c)
					draw_line(Vector2(size.x - 0.5, y), Vector2(size.x - 0.5, minf(y + 2, size.y)), c)
					y += 4
