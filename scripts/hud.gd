class_name Hud
extends CanvasLayer
## Menus and flight HUD, built in code. 1920s airmail styling: cream card, ink-brown text, gold accents.

signal start_pressed
signal again_pressed
signal pause_pressed
signal quit_pressed
signal quality_changed(high: bool)
signal music_toggled(on: bool)

const INK := Color("#2b2118")
const CREAM := Color("#f3ead6")
const GOLD := Color("#e0a92e")
const RED := Color("#b0402a")
const SKY := Color("#5f90bf")

var theme_: Theme
var menu: Control
var flight: Control
var pause_panel: Control
var results: Control

var score_l: Label
var combo_l: Label
var time_l: Label
var dist_l: Label
var rpm_l: Label
var target_l: Label
var source_l: Label
var pop_l: Label
var cap_name: Label
var cap_sub: Label
var toast_l: Label
var fps_label: Label
var alt_bar: Control
var alt_me: ColorRect
var alt_ring: ColorRect
var sim_box: Control
var sensor_status: Label
var device_list: VBoxContainer
var disconnect_b: Button
var results_grid: GridContainer

var _pop_tw: Tween
var _cap_tw: Tween
var _toast_tw: Tween


func _ready() -> void:
	layer = 10
	theme_ = _make_theme()
	_build_flight()
	_build_menu()
	_build_pause()
	_build_results()
	fps_label = _label("", 16, Color.WHITE)
	fps_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	fps_label.position += Vector2(-110, -30)
	fps_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	add_child(fps_label)
	Cadence.device_found.connect(_on_device_found)
	Cadence.sensor_changed.connect(_refresh_sensor)
	Cadence.status_changed.connect(func(t: String): sensor_status.text = t)
	_refresh_sensor()


# ---------------------------------------------------------------- helpers
func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 22
	var card := StyleBoxFlat.new()
	card.bg_color = Color(CREAM, 0.94)
	card.border_color = Color("#8a6a3a")
	card.set_border_width_all(2)
	card.set_corner_radius_all(10)
	card.set_content_margin_all(18)
	card.shadow_color = Color(0, 0, 0, 0.35)
	card.shadow_size = 8
	t.set_stylebox("panel", "PanelContainer", card)
	var bn := StyleBoxFlat.new()
	bn.bg_color = Color("#4a3a28")
	bn.set_corner_radius_all(8)
	bn.set_content_margin_all(10)
	var bh := bn.duplicate() as StyleBoxFlat
	bh.bg_color = Color("#6a5234")
	var bp := bn.duplicate() as StyleBoxFlat
	bp.bg_color = GOLD
	for s in ["normal", "focus"]:
		t.set_stylebox(s, "Button", bn)
	t.set_stylebox("hover", "Button", bh)
	t.set_stylebox("pressed", "Button", bp)
	t.set_color("font_color", "Button", CREAM)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", INK)
	t.set_color("font_color", "Label", INK)
	t.set_color("font_color", "CheckButton", INK)
	t.set_color("font_color", "OptionButton", CREAM)
	return t


func _label(text: String, size: int, col := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _shadowed(l: Label) -> Label:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	return l


func _button(text: String, cb: Callable, size := 22) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(cb)
	b.focus_mode = Control.FOCUS_NONE
	return b


func _card() -> PanelContainer:
	var p := PanelContainer.new()
	p.theme = theme_
	return p


# ---------------------------------------------------------------- menu
func _build_menu() -> void:
	menu = Control.new()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(menu)
	var card := _card()
	card.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	card.offset_left = 24
	card.offset_top = 24
	card.offset_bottom = -24
	card.custom_minimum_size.x = 560
	menu.add_child(card)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	card.add_child(outer)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	sc.add_child(v)

	var title := _label("Wings over Brasil", 36, INK)
	v.add_child(title)
	v.add_child(_label("Nova York · 1926 · Godot test level", 20, Color("#7a5a30")))
	v.add_child(HSeparator.new())

	v.add_child(_label("CADENCE SENSOR", 18, RED))
	sensor_status = _label("", 18, Color("#4a3a28"))
	sensor_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sensor_status)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.add_child(_button("Find sensor", _on_scan))
	disconnect_b = _button("Disconnect", func(): Cadence.disconnect_sensor(); _refresh_sensor())
	hb.add_child(disconnect_b)
	v.add_child(hb)
	device_list = VBoxContainer.new()
	v.add_child(device_list)
	v.add_child(HSeparator.new())

	v.add_child(_label("RIDE", 18, RED))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 16)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	g.add_child(_label("Flight length", 20))
	var ob := OptionButton.new()
	var mins := [5, 10, 15, 20, 30, 45]
	for m in mins:
		ob.add_item("%d min" % m)
	ob.selected = maxi(0, mins.find(Cadence.minutes))
	ob.item_selected.connect(func(i: int): Cadence.minutes = mins[i]; Cadence.save_settings())
	g.add_child(ob)
	g.add_child(_label("Low cadence (bottom of sky)", 20))
	g.add_child(_spin(Cadence.low, 30, 90, func(x: float): Cadence.low = x))
	g.add_child(_label("High cadence (top of sky)", 20))
	g.add_child(_spin(Cadence.high, 70, 160, func(x: float): Cadence.high = x))
	g.add_child(_label("Graphics", 20))
	var q := OptionButton.new()
	q.add_item("HD (shadows, glow)")
	q.add_item("Fast")
	q.selected = 0 if Cadence.gfx == "hd" else 1
	q.item_selected.connect(func(i: int):
		Cadence.gfx = "hd" if i == 0 else "fast"
		Cadence.save_settings()
		quality_changed.emit(i == 0))
	g.add_child(q)
	g.add_child(_label("Music", 20))
	var mu := CheckButton.new()
	mu.button_pressed = Cadence.music
	mu.toggled.connect(func(on: bool): music_toggled.emit(on))
	g.add_child(mu)

	var note := _label("Rings ask for a cadence: match it and you thread them. No sensor? Use ↑ / ↓ or the on-screen + / −.", 16, Color("#6a5a48"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var start := _button("TAKE OFF", func(): start_pressed.emit(), 30)
	start.custom_minimum_size.y = 66
	outer.add_child(start)


func _spin(val: float, lo: float, hi: float, cb: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 5
	s.value = val
	s.suffix = "rpm"
	s.value_changed.connect(func(x: float): cb.call(x); Cadence.save_settings())
	return s


func _on_scan() -> void:
	for c in device_list.get_children():
		c.queue_free()
	if not Cadence.has_ble():
		sensor_status.text = "Bluetooth sensors work in the Android build. Here, use ↑ / ↓ or + / −."
		return
	Cadence.scan()


func _on_device_found(n: String, address: String, is_csc: bool) -> void:
	var b := _button(("🚲 " if is_csc else "") + n + ("  · cadence" if is_csc else ""), func(): Cadence.connect_sensor(address), 20)
	if is_csc:
		device_list.add_child(b)
		device_list.move_child(b, 0)
	else:
		b.modulate = Color(1, 1, 1, 0.6)
		device_list.add_child(b)


func _refresh_sensor() -> void:
	if not sensor_status:
		return
	if Cadence.connected:
		sensor_status.text = "Connected: %s" % Cadence.device_name
		for c in device_list.get_children():
			c.queue_free()
	elif not Cadence.has_ble():
		sensor_status.text = "No Bluetooth on this build: ↑ / ↓ or + / − set a simulated cadence."
	elif Cadence.last_address != "":
		sensor_status.text = "Looking for %s… spin the cranks to wake it." % Cadence.last_name
	else:
		sensor_status.text = "Tap Find sensor, then spin the cranks."
	disconnect_b.visible = Cadence.has_ble() and (Cadence.connected or Cadence.last_address != "")
	if sim_box:
		sim_box.visible = flight.visible and not Cadence.connected
	if source_l:
		source_l.text = ("● " + Cadence.device_name) if Cadence.connected else "SIM"


# ---------------------------------------------------------------- flight HUD
func _build_flight() -> void:
	flight = Control.new()
	flight.set_anchors_preset(Control.PRESET_FULL_RECT)
	flight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flight)

	score_l = _shadowed(_label("0", 44, Color.WHITE))
	score_l.position = Vector2(28, 16)
	flight.add_child(score_l)
	combo_l = _shadowed(_label("", 22, GOLD))
	combo_l.position = Vector2(30, 72)
	flight.add_child(combo_l)

	time_l = _shadowed(_label("0:00", 40, Color.WHITE))
	time_l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	time_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	time_l.offset_left = -100
	time_l.offset_right = 100
	time_l.offset_top = 14
	flight.add_child(time_l)
	dist_l = _shadowed(_label("", 20, Color(1, 1, 1, 0.9)))
	dist_l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	dist_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dist_l.offset_left = -100
	dist_l.offset_right = 100
	dist_l.offset_top = 62
	flight.add_child(dist_l)

	var pb := _button("II", func(): pause_pressed.emit(), 28)
	pb.theme = theme_
	pb.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	pb.offset_left = -88
	pb.offset_right = -24
	pb.offset_top = 20
	pb.offset_bottom = 84
	flight.add_child(pb)

	# altimeter: where you are (white) and where the next ring is (gold)
	alt_bar = ColorRect.new()
	alt_bar.color = Color(0, 0, 0, 0.28)
	alt_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	alt_bar.offset_left = 30
	alt_bar.offset_right = 52
	alt_bar.offset_top = -170
	alt_bar.offset_bottom = 170
	flight.add_child(alt_bar)
	alt_ring = ColorRect.new()
	alt_ring.color = GOLD
	alt_ring.size = Vector2(40, 8)
	alt_ring.position = Vector2(-9, 0)
	alt_bar.add_child(alt_ring)
	alt_me = ColorRect.new()
	alt_me.color = Color.WHITE
	alt_me.size = Vector2(30, 4)
	alt_me.position = Vector2(-4, 0)
	alt_bar.add_child(alt_me)

	rpm_l = _shadowed(_label("0", 64, Color.WHITE))
	rpm_l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	rpm_l.offset_left = 28
	rpm_l.offset_top = -150
	flight.add_child(rpm_l)
	target_l = _shadowed(_label("", 24, GOLD))
	target_l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	target_l.offset_left = 30
	target_l.offset_top = -70
	flight.add_child(target_l)
	source_l = _shadowed(_label("SIM", 18, Color(1, 1, 1, 0.8)))
	source_l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	source_l.offset_left = 30
	source_l.offset_top = -38
	flight.add_child(source_l)

	sim_box = HBoxContainer.new()
	sim_box.theme = theme_
	sim_box.add_theme_constant_override("separation", 16)
	sim_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	sim_box.offset_left = -260
	sim_box.offset_top = -120
	sim_box.offset_right = -28
	sim_box.offset_bottom = -28
	for d in [-5, 5]:
		var b := Button.new()
		b.text = "−" if d < 0 else "+"
		b.add_theme_font_size_override("font_size", 40)
		b.custom_minimum_size = Vector2(100, 90)
		b.focus_mode = Control.FOCUS_NONE
		b.button_down.connect(func(): Cadence.adjust_sim(d))
		sim_box.add_child(b)
	flight.add_child(sim_box)

	pop_l = _shadowed(_label("", 54, Color.WHITE))
	pop_l.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pop_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pop_l.offset_left = -400
	pop_l.offset_right = 400
	pop_l.offset_top = -150
	pop_l.offset_bottom = -80
	pop_l.modulate.a = 0
	add_child(pop_l)

	cap_name = _shadowed(_label("", 34, Color.WHITE))
	cap_sub = _shadowed(_label("", 20, Color(1, 0.95, 0.85)))
	for l in [cap_name, cap_sub]:
		l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.offset_left = -500
		l.offset_right = 500
		l.modulate.a = 0
		add_child(l)
	cap_name.offset_top = 110
	cap_sub.offset_top = 156

	toast_l = _shadowed(_label("", 18, Color(1, 1, 1, 0.9)))
	toast_l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	toast_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_l.offset_left = -400
	toast_l.offset_right = 400
	toast_l.offset_top = -46
	toast_l.modulate.a = 0
	add_child(toast_l)
	flight.visible = false


func set_flight(rpm: float, target: float, score: int, combo: int, mult: int, left: float, km: float,
		alt_k: float, ring_k: float, sensor: bool) -> void:
	score_l.text = str(score)
	combo_l.text = ("COMBO %d  ×%d" % [combo, mult]) if combo >= 2 else ""
	var s := int(ceil(left))
	time_l.text = "%d:%02d" % [s / 60, s % 60]
	dist_l.text = "%.1f km" % km
	rpm_l.text = "%d" % roundi(rpm)
	target_l.text = ("ring %d rpm" % roundi(target)) if target > 0 else ""
	var h := alt_bar.size.y
	alt_me.position.y = h * (1.0 - clampf(alt_k, 0, 1)) - 2
	alt_ring.visible = ring_k >= 0
	alt_ring.position.y = h * (1.0 - clampf(ring_k, 0, 1)) - 4
	source_l.text = ("● " + Cadence.device_name) if sensor else "SIM %d" % roundi(Cadence.sim)
	sim_box.visible = not sensor


func update_fps() -> void:
	if fps_label.visible:
		fps_label.text = "%d fps" % Engine.get_frames_per_second()


func pop(text: String, style := "") -> void:
	pop_l.text = text
	var col := Color.WHITE
	var size := 54
	if style == "small":
		size = 34
		col = GOLD
	elif style == "bad":
		size = 34
		col = Color("#ffb0a0")
	pop_l.add_theme_font_size_override("font_size", size)
	pop_l.add_theme_color_override("font_color", col)
	if _pop_tw:
		_pop_tw.kill()
	pop_l.modulate.a = 1
	pop_l.scale = Vector2.ONE
	_pop_tw = create_tween()
	_pop_tw.tween_interval(0.7)
	_pop_tw.tween_property(pop_l, "modulate:a", 0.0, 0.4)


func caption(n: String, sub: String) -> void:
	cap_name.text = n
	cap_sub.text = sub
	if _cap_tw:
		_cap_tw.kill()
	_cap_tw = create_tween().set_parallel(true)
	for l in [cap_name, cap_sub]:
		l.modulate.a = 0
		_cap_tw.tween_property(l, "modulate:a", 1.0, 0.6)
	_cap_tw.chain().tween_interval(3.5)
	_cap_tw.chain().tween_property(cap_name, "modulate:a", 0.0, 0.8)
	_cap_tw.parallel().tween_property(cap_sub, "modulate:a", 0.0, 0.8)


func toast(text: String) -> void:
	toast_l.text = text
	if _toast_tw:
		_toast_tw.kill()
	toast_l.modulate.a = 0
	_toast_tw = create_tween()
	_toast_tw.tween_property(toast_l, "modulate:a", 1.0, 0.5)
	_toast_tw.tween_interval(3.0)
	_toast_tw.tween_property(toast_l, "modulate:a", 0.0, 0.8)


# ---------------------------------------------------------------- pause & results
func _build_pause() -> void:
	pause_panel = _card()
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pause_panel.custom_minimum_size = Vector2(360, 0)
	pause_panel.offset_left = -180
	pause_panel.offset_right = 180
	pause_panel.offset_top = -120
	pause_panel.offset_bottom = 120
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	pause_panel.add_child(v)
	var t := _label("Paused", 34)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	v.add_child(_button("Keep flying", func(): pause_pressed.emit(), 26))
	v.add_child(_button("Back to menu", func(): quit_pressed.emit(), 22))
	pause_panel.visible = false
	add_child(pause_panel)


func _build_results() -> void:
	results = _card()
	results.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	results.offset_left = -300
	results.offset_right = 300
	results.offset_top = -300
	results.offset_bottom = 300
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	results.add_child(v)
	var t := _label("Flight complete · Nova York", 32)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	v.add_child(HSeparator.new())
	results_grid = GridContainer.new()
	results_grid.columns = 2
	results_grid.add_theme_constant_override("h_separation", 40)
	v.add_child(results_grid)
	v.add_child(HSeparator.new())
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 16)
	hb.add_child(_button("Fly again", func(): again_pressed.emit(), 26))
	hb.add_child(_button("Menu", func(): quit_pressed.emit(), 26))
	v.add_child(hb)
	results.visible = false
	add_child(results)


func show_menu() -> void:
	menu.visible = true
	flight.visible = false
	pause_panel.visible = false
	results.visible = false
	_refresh_sensor()


func show_flight(_sim: bool) -> void:
	menu.visible = false
	flight.visible = true
	pause_panel.visible = false
	results.visible = false
	_refresh_sensor()


func show_pause(on: bool) -> void:
	pause_panel.visible = on


func show_results(rows: Array) -> void:
	for c in results_grid.get_children():
		c.queue_free()
	for r in rows:
		results_grid.add_child(_label(r[0], 22, Color("#6a5a48")))
		var val := _label(r[1], 24, INK)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		results_grid.add_child(val)
	flight.visible = false
	results.visible = true
