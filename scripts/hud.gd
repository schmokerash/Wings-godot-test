class_name Hud
extends CanvasLayer
## Menus and flight HUD, built in code. 1920s airmail styling: cream card, ink-brown text, gold accents.

signal start_pressed
signal again_pressed
signal pause_pressed
signal quit_pressed
signal quality_changed(high: bool)
signal music_toggled(on: bool)
signal film_changed

const INK := Color("#2b2118")
const CREAM := Color("#f3ead6")
const GOLD := Color("#e0a92e")
const RED := Color("#b0402a")
const SKY := Color("#5f90bf")

var theme_: Theme
var menu: Control
var flight: FlightHud
var pause_panel: Control
var results: Control

var fps_label: Label
var sensor_status: Label
var device_list: VBoxContainer
var disconnect_b: Button
var results_grid: GridContainer
var results_head: Label
var results_sub: Label
var results_stars: Label
var free_def := {"mode": "normal", "mins": 10, "preset": "30/30", "sky": "day"}



func _ready() -> void:
	layer = 10
	theme_ = _make_theme()
	_build_flight()
	_build_menu()
	_build_pause()
	_build_results()
	fps_label = _label("", 11, Color.WHITE)
	fps_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	fps_label.offset_top = 92
	fps_label.offset_left = -40
	fps_label.offset_right = 40
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fps_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	add_child(fps_label)
	Cadence.device_found.connect(_on_device_found)
	Cadence.sensor_changed.connect(_refresh_sensor)
	Cadence.status_changed.connect(func(t: String): sensor_status.text = t)
	_refresh_sensor()


# ---------------------------------------------------------------- helpers
func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 14
	var card := StyleBoxFlat.new()
	card.bg_color = Color(CREAM, 0.94)
	card.border_color = Color("#8a6a3a")
	card.set_border_width_all(2)
	card.set_corner_radius_all(10)
	card.set_content_margin_all(12)
	card.shadow_color = Color(0, 0, 0, 0.35)
	card.shadow_size = 8
	t.set_stylebox("panel", "PanelContainer", card)
	var bn := StyleBoxFlat.new()
	bn.bg_color = Color("#4a3a28")
	bn.set_corner_radius_all(8)
	bn.set_content_margin_all(7)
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


func _button(text: String, cb: Callable, size := 14) -> Button:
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
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(menu)
	var card := _card()
	card.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	card.offset_left = 12
	card.offset_top = 12
	card.offset_bottom = -12
	card.custom_minimum_size.x = 400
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

	var title := _label("Wings over Brasil", 24, INK)
	v.add_child(title)
	v.add_child(_label("Nova York · 1926 · Godot test level", 13, Color("#7a5a30")))
	v.add_child(HSeparator.new())

	v.add_child(_label("CADENCE SENSOR", 12, RED))
	sensor_status = _label("", 12, Color("#4a3a28"))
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

	v.add_child(_label("RIDE", 12, RED))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 16)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	free_def.mins = Cadence.minutes
	g.add_child(_label("Mode", 13))
	var mo := OptionButton.new()
	var modes := ["normal", "hill", "hiit", "chase"]
	for m in modes:
		mo.add_item(Session.MODE_NAMES[m])
	g.add_child(mo)
	g.add_child(_label("Flight length", 13))
	var ob := OptionButton.new()
	var mins := [5, 10, 15, 20, 30, 45]
	for m in mins:
		ob.add_item("%d min" % m)
	ob.selected = maxi(0, mins.find(Cadence.minutes))
	ob.item_selected.connect(func(i: int): Cadence.minutes = mins[i]; free_def.mins = mins[i]; Cadence.save_settings())
	g.add_child(ob)
	var hl := _label("Intervals", 13)
	g.add_child(hl)
	var hb2 := OptionButton.new()
	var presets := Session.HIIT.keys()
	for k in presets:
		hb2.add_item(Session.HIIT[k].label)
	hb2.selected = presets.find(free_def.preset)
	hb2.item_selected.connect(func(i: int): free_def.preset = presets[i])
	g.add_child(hb2)
	var sync := func():
		var hiit: bool = free_def.mode == "hiit"
		hl.visible = hiit
		hb2.visible = hiit
		ob.disabled = hiit
	mo.item_selected.connect(func(i: int): free_def.mode = modes[i]; sync.call())
	sync.call()
	g.add_child(_label("Low cadence (bottom of sky)", 13))
	g.add_child(_spin(Cadence.low, 30, 90, func(x: float): Cadence.low = x))
	g.add_child(_label("High cadence (top of sky)", 13))
	g.add_child(_spin(Cadence.high, 70, 160, func(x: float): Cadence.high = x))
	g.add_child(_label("Sky", 13))
	var sk := OptionButton.new()
	var skies := Looks.NAMES.keys()
	for k in skies:
		sk.add_item(Looks.NAMES[k])
	sk.item_selected.connect(func(i: int): free_def.sky = skies[i])
	g.add_child(sk)
	g.add_child(_label("Film look", 13))
	var fo := OptionButton.new()
	var films := ["color", "tinted", "silent"]
	for k in ["Colour", "Tinted", "Silent"]:
		fo.add_item(k)
	fo.selected = films.find(Cadence.film)
	fo.item_selected.connect(func(i: int): Cadence.film = films[i]; Cadence.save_settings(); film_changed.emit())
	g.add_child(fo)
	g.add_child(_label("Film grain", 13))
	var gr := CheckButton.new()
	gr.button_pressed = Cadence.grain
	gr.toggled.connect(func(on: bool): Cadence.grain = on; Cadence.save_settings(); film_changed.emit())
	g.add_child(gr)
	g.add_child(_label("Graphics", 13))
	var q := OptionButton.new()
	q.add_item("HD (shadows, glow)")
	q.add_item("Fast")
	q.selected = 0 if Cadence.gfx == "hd" else 1
	q.item_selected.connect(func(i: int):
		Cadence.gfx = "hd" if i == 0 else "fast"
		Cadence.save_settings()
		quality_changed.emit(i == 0))
	g.add_child(q)
	g.add_child(_label("Music", 13))
	var mu := CheckButton.new()
	mu.button_pressed = Cadence.music
	mu.toggled.connect(func(on: bool): music_toggled.emit(on))
	g.add_child(mu)

	var note := _label("Rings ask for a cadence: match it and you thread them. No sensor? Use ↑ / ↓ or the on-screen ▲ / ▼.", 11, Color("#6a5a48"))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var start := _button("TAKE OFF", func(): start_pressed.emit(), 20)
	start.custom_minimum_size.y = 42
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
	var b := _button(n + ("  · cadence" if is_csc else ""), func(): Cadence.connect_sensor(address), 13)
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


# ---------------------------------------------------------------- flight HUD
func _build_flight() -> void:
	flight = FlightHud.new()
	add_child(flight)
	flight.pause_pressed.connect(func(): pause_pressed.emit())
	flight.visible = false
	fps_label = null


func update_fps() -> void:
	if fps_label and fps_label.visible:
		fps_label.text = "%d fps" % Engine.get_frames_per_second()


func pop(text: String, style := "") -> void:
	flight.pop(text, style)


func toast(_text: String) -> void:
	pass


# ---------------------------------------------------------------- pause & results
func _build_pause() -> void:
	pause_panel = _card()
	pause_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	pause_panel.custom_minimum_size = Vector2(260, 0)
	pause_panel.offset_left = -130
	pause_panel.offset_right = 130
	pause_panel.offset_top = -90
	pause_panel.offset_bottom = 90
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	pause_panel.add_child(v)
	var t := _label("Paused", 24)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	v.add_child(_button("Keep flying", func(): pause_pressed.emit(), 16))
	v.add_child(_button("Back to menu", func(): quit_pressed.emit(), 14))
	pause_panel.visible = false
	add_child(pause_panel)


func _build_results() -> void:
	results = _card()
	results.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	results.offset_left = -220
	results.offset_right = 220
	results.offset_top = -205
	results.offset_bottom = 205
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	results.add_child(v)
	results_head = _label("", 18)
	results_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	results_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	results_head.add_theme_font_override("font", WOB.font("deco"))
	v.add_child(results_head)
	results_sub = _label("", 12, Color("#6a5a48"))
	results_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	results_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(results_sub)
	results_stars = _label("", 26, Color("#8a5a10"))
	results_stars.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(results_stars)
	v.add_child(HSeparator.new())
	results_grid = GridContainer.new()
	results_grid.columns = 2
	results_grid.add_theme_constant_override("h_separation", 40)
	v.add_child(results_grid)
	v.add_child(HSeparator.new())
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 16)
	hb.add_child(_button("Fly again", func(): again_pressed.emit(), 15))
	hb.add_child(_button("Menu", func(): quit_pressed.emit(), 15))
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


func show_results(rows: Array, head: Array = ["", ""], stars := 0) -> void:
	results_head.text = head[0]
	results_sub.text = head[1]
	results_stars.text = "★".repeat(stars) + "☆".repeat(3 - stars)
	for c in results_grid.get_children():
		c.queue_free()
	for r in rows:
		results_grid.add_child(_label(r[0], 13, Color("#6a5a48")))
		var val := _label(r[1], 14, INK)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		results_grid.add_child(val)
	flight.visible = false
	results.visible = true
