class_name Screens
extends Control
## Every menu screen of the HD game: title, main menu, story and campaign, free flight, passport,
## logbook, sensor, settings, cutscenes, pause and the newspaper results.
## The game listens to the signals; the 3D demo flight keeps playing behind the menus.

signal fly(def: Dictionary)        # start a flight (mission, chapter or free flight)
signal resume_pressed
signal restart_pressed
signal quit_pressed
signal retry_pressed
signal next_pressed
signal film_changed
signal quality_changed(high: bool)
signal music_toggled(on: bool)
signal click

var current := ""
var screens := {}
var dim: ColorRect
var sensor_pill: Button
var free_def := {"city": "newyork", "mode": "normal", "mins": 10, "preset": "30/30", "sky": "day"}

# cutscene state
var cs_lines: Array = []
var cs_i := -1
var cs_full := ""
var cs_typed := 0.0
var cs_done: Callable
var cs_portrait: TextureRect
var cs_name: Label
var cs_text: Label
var cs_chapter: Label
var cs_title: Label

# widgets refreshed on show
var live_rpm: Label
var sensor_status: Label
var device_list: VBoxContainer
var results_box: Dictionary = {}
var lightbox: Control
var _blink_t := 0.0
var _press: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim = ColorRect.new()
	dim.color = Color(0.07, 0.047, 0.031, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	for id in ["title", "menu", "story", "campaign", "free", "passport", "logbook", "sensor", "settings", "about", "cutscene", "pause", "results"]:
		var c := Control.new()
		c.name = id
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.visible = false
		add_child(c)
		screens[id] = c
	sensor_pill = Button.new()
	sensor_pill.focus_mode = Control.FOCUS_NONE
	sensor_pill.add_theme_font_override("font", WOB.font("type"))
	sensor_pill.add_theme_font_size_override("font_size", 11)
	var ps := WOB.box(Color("#120c08d8"), WOB.GOLD, 1, 0, 6)
	sensor_pill.add_theme_stylebox_override("normal", ps)
	sensor_pill.add_theme_stylebox_override("hover", ps)
	sensor_pill.add_theme_stylebox_override("pressed", ps)
	sensor_pill.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE)
	sensor_pill.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	sensor_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	sensor_pill.offset_right = -10
	sensor_pill.offset_bottom = -10
	sensor_pill.pressed.connect(func(): go("sensor"))
	add_child(sensor_pill)
	_build_title()
	_build_menu()
	_build_cutscene()
	_build_pause()
	_build_lightbox()
	Cadence.sensor_changed.connect(_refresh_sensor)
	Cadence.status_changed.connect(func(t: String): if sensor_status: sensor_status.text = t)
	Cadence.device_found.connect(_on_device_found)
	_refresh_sensor()


func _process(dt: float) -> void:
	if current == "title" and _press:
		_blink_t += dt
		_press.modulate.a = 0.25 + 0.75 * (0.5 + 0.5 * cos(_blink_t / 1.4 * TAU))
	if current == "sensor" and live_rpm:
		live_rpm.text = str(roundi(Cadence.input_rpm()))
	if current == "cutscene" and cs_typed < cs_full.length():
		cs_typed = minf(cs_full.length(), cs_typed + dt / 0.022)
		cs_text.text = cs_full.substr(0, int(cs_typed))


# ---------------------------------------------------------------- navigation
func go(id: String) -> void:
	click.emit()
	match id:
		"story":
			_build_list("story")
		"campaign":
			_build_list("campaign")
		"free":
			_build_free()
		"passport":
			_build_passport()
		"logbook":
			_build_logbook()
		"settings":
			_build_settings()
		"sensor":
			_build_sensor()
		"about":
			_build_about()
	show_screen(id)


func show_screen(id: String) -> void:
	current = id
	for k in screens:
		(screens[k] as Control).visible = k == id
	dim.visible = id != "" and id != "cutscene"
	dim.color = Color("#0d0906") if id == "cutscene" else Color(0.07, 0.047, 0.031, 0.55)
	if id == "cutscene":
		dim.visible = true
	sensor_pill.visible = id in ["menu", "campaign", "story", "free", "settings"]
	mouse_filter = Control.MOUSE_FILTER_IGNORE if id == "" else Control.MOUSE_FILTER_STOP


func hide_all() -> void:
	show_screen("")


func _clear(id: String) -> Control:
	var c: Control = screens[id]
	for k in c.get_children():
		k.queue_free()
	return c


## A card centred on screen, holding a vertical box; tall content scrolls.
func _card_page(id: String, max_w := 760.0) -> VBoxContainer:
	var root := _clear(id)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cc)
	var card := WOB.Card.new(24, 16)
	cc.add_child(card)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(max_w, 0)
	card.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	sc.add_child(v)
	# the card grows with its content up to 92% of the screen height
	v.resized.connect(func(): sc.custom_minimum_size.y = minf(v.size.y, get_viewport_rect().size.y * 0.92 - 36))
	return v


func _row(parent: Control, sep := 4) -> HFlowContainer:
	var r := HFlowContainer.new()
	r.alignment = FlowContainer.ALIGNMENT_CENTER
	r.add_theme_constant_override("h_separation", sep)
	r.add_theme_constant_override("v_separation", sep)
	parent.add_child(r)
	return r


func _back(parent: Control, to := "menu") -> Button:
	var b := WOB.btn("◂ Back", func(): go(to))
	parent.add_child(b)
	return b


# ---------------------------------------------------------------- title
func _build_title() -> void:
	var root := _clear("title")
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cc)
	var card := WOB.Card.new(22, 18)
	cc.add_child(card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	card.add_child(h)
	var art := TextureRect.new()
	art.texture = load("res://assets/art/group.jpg")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.custom_minimum_size = Vector2(268, 268)
	var frame := PanelContainer.new()
	var fs := WOB.box(Color(0, 0, 0, 0), WOB.GOLD, 1, 0, 3)
	frame.add_theme_stylebox_override("panel", fs)
	frame.add_child(art)
	h.add_child(frame)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 6)
	v.custom_minimum_size.x = 330
	h.add_child(v)
	v.add_child(WOB.sub("PEDAL POWER GAMES · APRESENTA", 11))
	v.add_child(WOB.orn())
	var t := WOB.label("WINGS\nOVER\nBRASIL", "deco", 46, WOB.GOLD2, 0.1)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_constant_override("line_spacing", -6)
	v.add_child(t)
	v.add_child(WOB.sub("ASAS SOBRE O BRASIL · 1926", 12))
	v.add_child(WOB.orn())
	_press = WOB.sub("— tap or press any key —", 12)
	v.add_child(_press)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	# version and map credit, small in the corners
	var ver := WOB.label("v" + str(ProjectSettings.get_setting("application/config/version", "")), "type", 10, Color(WOB.CREAM, 0.45))
	ver.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.offset_left = -120; ver.offset_top = -22; ver.offset_right = -10; ver.offset_bottom = -6
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(ver)
	var osm := WOB.label("Map data © OpenStreetMap contributors", "type", 9, Color(WOB.CREAM, 0.4))
	osm.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	osm.offset_left = 10; osm.offset_top = -22; osm.offset_right = 360; osm.offset_bottom = -6
	root.add_child(osm)


## The title takes a tap anywhere on the screen, before any control can swallow it.
func _input(e: InputEvent) -> void:
	if current != "title":
		return
	if (e is InputEventScreenTouch and e.pressed) or (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		get_viewport().set_input_as_handled()
		go("menu")


func _unhandled_key_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	if current == "title":
		go("menu")
		get_viewport().set_input_as_handled()
	elif current == "cutscene" and e.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
		cs_next()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- main menu
func _build_menu() -> void:
	var v := _card_page("menu", 330)
	v.add_child(WOB.h2("WINGS OVER BRASIL", 26))
	v.add_child(WOB.orn())
	var items := [["História · Story", "story", true], ["Campanha · Brasil", "campaign", false], ["Voo Livre · Free Flight", "free", false],
		["Passaporte · Postcards", "passport", false], ["Diário de Bordo · Logbook", "logbook", false], ["Sensor", "sensor", false],
		["Settings", "settings", false], ["Sobre · About", "about", false]]
	for it in items:
		var id: String = it[1]
		v.add_child(WOB.btn(it[0], func(): go(id), it[2]))
	if OS.has_feature("mobile"):
		v.add_child(WOB.btn("Sair · Exit", func(): get_tree().quit()))


# ---------------------------------------------------------------- story and campaign
func _build_list(kind: String) -> void:
	var story := kind == "story"
	var arr: Array = GameData.story if story else GameData.missions
	var v := _card_page(kind, 820)
	v.add_child(WOB.h2("OS PLANOS ROUBADOS" if story else "A GRANDE TURNÊ"))
	v.add_child(WOB.sub("The Stolen Plans · a chase around the world · 1927" if story else "Fly the Libélula across Brasil · earn ★ to unlock the next city"))
	var g := GridContainer.new()
	g.columns = 4 if arr.size() > 8 else 3
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	for i in arr.size():
		var m: Dictionary = arr[i]
		var C := GameData.city(m.city)
		var st := int(Save.stars.get(m.id, 0))
		var locked: bool = i > 0 and not (int(Save.stars.get(arr[i - 1].id, 0)) > 0)
		var no_map := not GameData.available(m.city)
		var len_s: String = GameData.hiit[m.preset].label if m.mode == "hiit" else "%d min" % Cadence.mission_mins
		var kind_s: String = ("CATCH HIM" if m.get("win", "") == "catch" else "CHASE") if m.mode == "chase" else str(Session.MODE_NAMES[m.mode]).to_upper()
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(186 if g.columns == 4 else 250, 96)
		var sb := WOB.box(Color(1, 1, 1, 0.024), Color(WOB.GOLD, 0.6), 2, 0, 0)
		var sh := sb.duplicate() as StyleBoxFlat
		sh.bg_color = Color(WOB.GOLD, 0.1)
		sh.border_color = WOB.GOLD2
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sh)
		b.add_theme_stylebox_override("pressed", sh)
		b.add_theme_stylebox_override("disabled", sb)
		var inner := VBoxContainer.new()
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 10
		inner.offset_top = 7
		inner.offset_right = -8
		inner.offset_bottom = -6
		inner.add_theme_constant_override("separation", 1)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(inner)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(top)
		var nm := WOB.label(("Cap. %d · " % m.ch if story else "") + str(C.name), "menu", 14, WOB.GOLD2, 0.04)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		top.add_child(nm)
		top.add_child(WOB.label("🔒" if locked else "★".repeat(st) + "☆".repeat(3 - st), "type", 12, WOB.GOLD2))
		inner.add_child(WOB.label(C.region, "type", 9, Color(WOB.CREAM, 0.75)))
		var t := WOB.label("%d. %s" % [i + 1, m.title], "type", 10, WOB.CREAM)
		t.clip_text = true
		inner.add_child(t)
		var en := WOB.label(m.en, "type", 9, Color(WOB.CREAM, 0.7))
		en.clip_text = true
		inner.add_child(en)
		var badge := WOB.label(("MAP COMING" if no_map else "%s · %s" % [kind_s, len_s]), "type", 8, WOB.CREAM, 0.1)
		var bp := PanelContainer.new()
		bp.add_theme_stylebox_override("panel", WOB.box(Color(0, 0, 0, 0), WOB.GOLD, 1, 0, 2))
		bp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		bp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bp.add_child(badge)
		inner.add_child(bp)
		b.disabled = locked or no_map
		if locked or no_map:
			b.modulate.a = 0.4
		var def: Dictionary = m.duplicate(true)
		b.pressed.connect(func(): click.emit(); fly.emit(def))
		g.add_child(b)
	_back(v)


# ---------------------------------------------------------------- free flight
func _build_free() -> void:
	var v := _card_page("free", 760)
	v.add_child(WOB.h2("VOO LIVRE"))
	var seg := func(title: String, items: Array, key: String):
		v.add_child(WOB.lbl(title))
		var r := _row(v, 2)
		for it in items:
			var val = it[0]
			var b := WOB.btn(it[1], func(): click.emit(); free_def[key] = val; _build_free(), free_def[key] == val, 11)
			if key == "city" and not GameData.available(val):
				b.disabled = true
			r.add_child(b)
	seg.call("CITY", GameData.city_order.map(func(c): return [c, GameData.city(c).name]), "city")
	seg.call("MODE", [["normal", "Normal"], ["hill", "Hill Climb"], ["hiit", "HIIT"], ["chase", "Chase"]], "mode")
	seg.call("SKY", [["day", "Day"], ["dawn", "Dawn"], ["dusk", "Dusk"], ["night", "Night"], ["storm", "Storm"]], "sky")
	if free_def.mode == "hiit":
		seg.call("INTERVALS", GameData.hiit.keys().map(func(k): return [k, GameData.hiit[k].label]), "preset")
	else:
		seg.call("DURATION", [[5, "5 min"], [10, "10"], [15, "15"], [20, "20"], [30, "30"], [45, "45"]], "mins")
	var P: Dictionary = GameData.hiit[free_def.preset]
	var note := ""
	match free_def.mode:
		"chase":
			note = "O Corvo flies ahead leaving a smoke trail. Match his height to close the gap; drift off it and he pulls away. Lose sight of him and the chase is over."
		"normal":
			note = "Rings rise and fall in waves, ramps and steps. Match the cadence on each ring."
		"hill":
			note = "Long climbs over rising mountains. When the banner says CLIMB, turn your bike's resistance up and hold the cadence steady; ease it back on the ridges."
		_:
			var tot: int = 120 + P.n * (P.w + P.r) + 90
			note = "2 min warm-up, then %d × %ds sprints at ~%d rpm with %ds recovery at ~%d rpm, then a 90s cool-down. Total %d:%02d." % [P.n, P.w, Cadence.sprint, P.r, Cadence.recover, tot / 60, tot % 60]
	if GameData.city_order.any(func(c): return not GameData.available(c)):
		note += "\nGreyed-out cities arrive when their maps are rebuilt for Godot."
	v.add_child(WOB.note(note))
	var r2 := _row(v, 8)
	r2.add_child(WOB.btn("◂ Back", func(): go("menu")))
	r2.add_child(WOB.btn("Take Off ▸", func():
		click.emit()
		Cadence.minutes = free_def.mins
		Cadence.save_settings()
		fly.emit({"city": free_def.city, "mode": free_def.mode, "mins": free_def.mins, "preset": free_def.preset, "sky": free_def.sky}), true))


# ---------------------------------------------------------------- passport
func _build_passport() -> void:
	var v := _card_page("passport", 880)
	v.add_child(WOB.h2("PASSAPORTE"))
	var got := 0
	var tot := 0
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	for c in GameData.city_order:
		var C := GameData.city(c)
		var box := PanelContainer.new()
		box.add_theme_stylebox_override("panel", WOB.box(Color(1, 1, 1, 0.02), Color(WOB.GOLD, 0.53), 2, 0, 8))
		box.custom_minimum_size.x = 270
		var bv := VBoxContainer.new()
		bv.add_theme_constant_override("separation", 6)
		box.add_child(bv)
		var head := HBoxContainer.new()
		bv.add_child(head)
		var nv := VBoxContainer.new()
		nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nv.add_child(WOB.label(C.name, "deco", 15, WOB.GOLD2))
		nv.add_child(WOB.label(C.region, "type", 9, Color(WOB.CREAM, 0.7)))
		head.add_child(nv)
		head.add_child(VisaStamp.new(C.name, Save.stamps.get(c, 0.0)))
		var pcs := HBoxContainer.new()
		pcs.add_theme_constant_override("separation", 6)
		bv.add_child(pcs)
		for k in 3:
			tot += 1
			var has := Save.cards.has("%s:%d" % [c, k])
			if has:
				got += 1
			var nm: String = C.cards[k] if k < C.cards.size() else ""
			var fig := VBoxContainer.new()
			fig.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			fig.add_theme_constant_override("separation", 3)
			var pc := Postcard.new(GameData.stamp(c, k) if has else null, has)
			fig.add_child(pc)
			if has:
				pc.gui_input.connect(func(e: InputEvent):
					if e is InputEventMouseButton and e.pressed:
						open_stamp(c, k, nm))
			var cap := WOB.label(nm if has else " ", "type", 8, Color(WOB.CREAM, 0.85))
			cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cap.custom_minimum_size = Vector2(76, 22)
			fig.add_child(cap)
			pcs.add_child(fig)
		g.add_child(box)
	var s := WOB.sub("Postcards %d / %d · Cities stamped %d / %d" % [got, tot, Save.stamps.size(), GameData.city_order.size()])
	v.add_child(s)
	v.add_child(WOB.note("Fly through the teal ✉ rings to collect postcards. They're smaller than the gold ones!"))
	v.add_child(g)
	_back(v)


func open_stamp(c: String, k: int, nm: String) -> void:
	var t := GameData.stamp(c, k)
	if t == null:
		return
	click.emit()
	(lightbox.get_meta("img") as TextureRect).texture = t
	(lightbox.get_meta("cap") as Label).text = nm
	lightbox.visible = true


func _build_lightbox() -> void:
	lightbox = ColorRect.new()
	(lightbox as ColorRect).color = Color("#0c0805e8")
	lightbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lightbox.visible = false
	add_child(lightbox)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lightbox.add_child(v)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", WOB.box(Color("#efe6d0"), Color("#0c0805"), 6, 0, 8))
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(frame)
	var img := TextureRect.new()
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.custom_minimum_size = Vector2(480, 312)
	frame.add_child(img)
	var cap := WOB.label("", "deco", 16, WOB.GOLD2, 0.15)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cap)
	var t := WOB.label("tap anywhere to close", "type", 10, Color(WOB.CREAM, 0.7))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	lightbox.set_meta("img", img)
	lightbox.set_meta("cap", cap)
	lightbox.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			lightbox.visible = false)


# ---------------------------------------------------------------- logbook
func _paper_page(id: String, w := 720.0) -> VBoxContainer:
	var root := _clear(id)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cc)
	var paper := WOB.Paper.new()
	cc.add_child(paper)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(w, 0)
	paper.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	sc.add_child(v)
	v.resized.connect(func(): sc.custom_minimum_size.y = minf(v.size.y, get_viewport_rect().size.y * 0.94 - 30))
	return v


func _mast(v: VBoxContainer, title: String, dl: Array) -> void:
	var m := WOB.label(title, "deco", 36, WOB.INK, 0.08)
	m.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(m)
	v.add_child(Rule.new(3, true))
	var d := HBoxContainer.new()
	for s in dl:
		var l := WOB.label(s, "type", 10, WOB.INK, 0.1)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.horizontal_alignment = [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT][min(d.get_child_count(), 2)]
		d.add_child(l)
	v.add_child(d)
	v.add_child(Rule.new(1, false))


func _stats_table(rows: Array, recent := false) -> GridContainer:
	var g := GridContainer.new()
	g.columns = rows[0].size() if rows.size() > 0 else 2
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 3)
	for r in rows:
		for i in r.size():
			var last: bool = i == r.size() - 1
			var l := WOB.label(str(r[i]), "type", 11, WOB.INK)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if last and not recent:
				l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				l.add_theme_color_override("font_color", Color.BLACK)
				l.add_theme_constant_override("outline_size", 1)
				l.add_theme_color_override("font_outline_color", WOB.INK)
			g.add_child(l)
	return g


func _build_logbook() -> void:
	var v := _paper_page("logbook", 760)
	_mast(v, "DIÁRIO DE BORDO", ["PILOT'S LOGBOOK", "LIBÉLULA Nº 1", "A GAZETA AÉREA"])
	var L = Save.log
	var T: Dictionary = L.tot if L != null else {"flights": 0, "secs": 0, "km": 0.0, "revs": 0}
	var B: Dictionary = L.best if L != null else {}
	var st := Save.streaks()
	var tot := HBoxContainer.new()
	tot.add_theme_constant_override("separation", 8)
	for it in [["FLIGHTS", str(int(T.flights))], ["HOURS ALOFT", "%.1f" % (float(T.secs) / 3600.0)], ["DISTANCE", "%d km" % roundi(float(T.km))],
			["PEDAL STROKES", str(roundi(float(T.revs)))]]:
		var p := PanelContainer.new()
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.add_theme_stylebox_override("panel", WOB.box(Color(0, 0, 0, 0), WOB.INK, 1, 0, 6))
		var pv := VBoxContainer.new()
		pv.add_child(WOB.label(it[1], "deco", 24, WOB.INK))
		pv.add_child(WOB.label(it[0], "type", 10, WOB.INK, 0.1))
		p.add_child(pv)
		tot.add_child(p)
	v.add_child(tot)
	var sk := WOB.label("Current streak %d day%s · Longest %d · This week %d min aloft" % [st.cur, "" if st.cur == 1 else "s", st.longest, roundi(st.week / 60.0)], "type", 12, WOB.INK)
	sk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sk)
	v.add_child(WOB.label("PERSONAL BESTS", "type", 11, WOB.INK, 0.2))
	var f := func(s: float) -> String: return "%d:%02d" % [int(s) / 60, int(s) % 60]
	v.add_child(_stats_table([["Longest flight", f.call(B.longest) if B.get("longest", 0) else "—"],
		["Furthest flight", "%.1f km" % float(B.km) if B.get("km", 0) else "—"],
		["Highest average cadence", "%d rpm" % int(B.avg) if B.get("avg", 0) else "—"],
		["Highest cadence", "%d rpm" % int(B.max) if B.get("max", 0) else "—"],
		["Best combo", str(int(B.combo)) if B.get("combo", 0) else "—"],
		["Best score", str(int(B.score)) if B.get("score", 0) else "—"]]))
	v.add_child(WOB.label("RECENT FLIGHTS", "type", 11, WOB.INK, 0.2))
	var rides: Array = (L.rides as Array).slice(0, 12) if L != null else []
	if rides.is_empty():
		v.add_child(WOB.label("No flights logged yet. Go and fly!", "type", 11, WOB.INK))
	else:
		var rows := []
		for r in rides:
			var dt := Time.get_datetime_dict_from_unix_time(int(float(r.d) / 1000.0))
			var stars = r.get("stars")
			rows.append(["%d %s" % [dt.day, ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][dt.month - 1]],
				r.city, r.title, f.call(float(r.secs)), "%s km" % str(r.km), "%d rpm" % int(r.avg),
				"" if stars == null else "★".repeat(int(stars)) + "☆".repeat(3 - int(stars))])
		v.add_child(_stats_table(rows, true))
	var b := WOB.btn("◂ Back", func(): go("menu"))
	WOB.style_btn(b, false)
	b.add_theme_color_override("font_color", WOB.INK)
	b.add_theme_stylebox_override("normal", WOB.box(Color(0, 0, 0, 0), WOB.INK, 2, 0, 7))
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(b)


# ---------------------------------------------------------------- sensor
func _build_sensor() -> void:
	var v := _card_page("sensor", 520)
	v.add_child(WOB.h2("CADENCE SENSOR"))
	sensor_status = WOB.note("")
	v.add_child(sensor_status)
	live_rpm = WOB.label("0", "deco", 52, WOB.GOLD2)
	live_rpm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(live_rpm)
	v.add_child(WOB.sub("RPM"))
	var r := _row(v, 8)
	r.add_child(WOB.btn("Find Bluetooth Sensor", func():
		for c in device_list.get_children():
			c.queue_free()
		if not Cadence.has_ble():
			sensor_status.text = "Bluetooth sensors work in the Android build. Here, use ↑ / ↓ (or W / S) or the on-screen ▲ ▼ buttons."
			return
		Cadence.scan(), true))
	r.add_child(WOB.btn("Disconnect", func(): Cadence.disconnect_sensor(); _refresh_sensor()))
	device_list = VBoxContainer.new()
	device_list.add_theme_constant_override("separation", 4)
	v.add_child(device_list)
	v.add_child(WOB.note("Works with standard Bluetooth cadence sensors (Cycling Speed & Cadence service). Spin the cranks to wake the sensor first.\nNo sensor? Use ↑ / ↓ (or W / S) or the on-screen ▲ ▼ buttons to set a simulated cadence."))
	_back(v)
	_refresh_sensor()


func _on_device_found(n: String, address: String, is_csc: bool) -> void:
	if not device_list or not is_instance_valid(device_list):
		return
	var b := WOB.btn(n + ("  · cadence" if is_csc else ""), func(): Cadence.connect_sensor(address), is_csc, 12)
	device_list.add_child(b)
	if is_csc:
		device_list.move_child(b, 0)


func _refresh_sensor() -> void:
	var t: String
	if Cadence.connected:
		t = "Connected: %s" % Cadence.device_name
	elif not Cadence.has_ble():
		t = "Not connected — the simulator is active."
	elif Cadence.last_address != "":
		t = "Looking for %s… spin the cranks to wake it." % Cadence.last_name
	else:
		t = "Not connected — the simulator is active."
	if sensor_status and is_instance_valid(sensor_status):
		sensor_status.text = t
	sensor_pill.text = ("Sensor: " + Cadence.device_name) if Cadence.connected else "Sensor: —"
	sensor_pill.add_theme_color_override("font_color", Color("#bfe39a") if Cadence.connected else WOB.CREAM)


# ---------------------------------------------------------------- settings
func _build_about() -> void:
	var v := _card_page("about", 640)
	v.add_child(WOB.h2("SOBRE · ABOUT", 26))
	v.add_child(WOB.orn())
	var para := func(head: String, body: String):
		var h := WOB.label(head, "menu", 14, WOB.GOLD2, 0.06)
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(h)
		var b := WOB.label(body, "type", 12, WOB.CREAM)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size.x = 600
		v.add_child(b)
	para.call("How to play", "Your exercise bike is the engine. Pedal faster to climb, ease off to descend: the altimeter's gold band shows the height " +
		"the course wants, and the banner tells you to push harder or ease off. Fly through the rings for points, chain them for combos, " +
		"and catch the three postcards on each flight to fill your passport. Story chapters chase the stolen plans around the world; " +
		"the campaign tours Brasil; free flight is just you and the city.")
	para.call("Connecting your sensor", "Any Bluetooth cadence sensor (cycling speed & cadence, such as the CooSpo BK467 or Magene S3) works. " +
		"Fit it to the crank, give the pedals a few turns to wake it, then open Sensor and tap Connect. Allow Bluetooth and location " +
		"when Android asks. No sensor? Use the ▲ ▼ buttons in flight to fly with a simulated cadence.")
	para.call("Your health", "This is a game, not medical or training advice. Check with your doctor before starting a new exercise programme, " +
		"especially if you have a heart condition or other health concerns. Warm up, drink water, and stop at once if you feel pain, " +
		"dizziness, faintness or shortness of breath. Make sure your bike is stable and set up correctly before you ride.")
	v.add_child(WOB.orn())
	v.add_child(WOB.sub("Wings over Brasil v%s · © 2026 Pedal Power Games" % ProjectSettings.get_setting("application/config/version", ""), 11))
	v.add_child(WOB.sub("Map data © OpenStreetMap contributors (openstreetmap.org/copyright)", 10))
	_back(v)


func _build_settings() -> void:
	var v := _card_page("settings", 560)
	v.add_child(WOB.h2("SETTINGS"))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 5)
	g.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(g)
	var stepper := func(key: String, title: String, stp := 5):
		g.add_child(WOB.label(title, "type", 12, WOB.CREAM))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		var val := WOB.label(str(roundi(Cadence.get(key))), "deco", 16, WOB.GOLD2)
		val.custom_minimum_size.x = 44
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		for d in [-stp, stp]:
			var b := WOB.btn("−" if d < 0 else "+", func():
				Cadence.set(key, Cadence.get(key) + d)
				Cadence.clamp_settings()
				Cadence.save_settings()
				click.emit()
				_build_settings(), false, 14)
			b.custom_minimum_size = Vector2(38, 30)
			h.add_child(b)
			if d < 0:
				h.add_child(val)
		g.add_child(h)
	var option := func(key: String, title: String, opts: Array, after := Callable()):
		g.add_child(WOB.label(title, "type", 12, WOB.CREAM))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 2)
		for o in opts:
			var val = o[0]
			h.add_child(WOB.btn(o[1], func():
				Cadence.set(key, val)
				Cadence.save_settings()
				click.emit()
				if after.is_valid():
					after.call(val)
				_build_settings(), Cadence.get(key) == val, 11))
		g.add_child(h)
	stepper.call("low", "Low cadence · bottom of the sky")
	stepper.call("high", "High cadence · top of the sky")
	stepper.call("sprint", "HIIT sprint target")
	stepper.call("recover", "HIIT recovery target")
	option.call("mission_mins", "Story & campaign mission length", [[5, "5 min"], [10, "10 min"], [20, "20 min"]])
	option.call("film", "Film look", [["color", "Colour"], ["tinted", "Tinted"], ["silent", "Silent"]], func(_v): film_changed.emit())
	option.call("grain", "Film grain", [[true, "On"], [false, "Off"]], func(_v): film_changed.emit())
	option.call("gfx", "Graphics", [["hd", "HD"], ["fast", "Fast"]], func(val): quality_changed.emit(val == "hd"))
	option.call("music", "Music", [[true, "On"], [false, "Off"]], func(val): music_toggled.emit(val))
	option.call("sound", "Sound effects", [[true, "On"], [false, "Off"]])
	v.add_child(WOB.note("Low and high cadence set the bottom and top of the sky. Rings ask for cadences between them, so set these to a range you can comfortably hold."))
	var r := _row(v, 8)
	r.add_child(WOB.btn("◂ Back", func(): go("menu")))
	var reset := WOB.btn("Reset Progress", Callable())
	reset.pressed.connect(func():
		var cd := ConfirmationDialog.new()
		cd.dialog_text = "Reset all stars, best scores, postcards, stamps and the logbook?"
		cd.confirmed.connect(func(): Save.reset_progress())
		add_child(cd)
		cd.popup_centered())
	r.add_child(reset)


# ---------------------------------------------------------------- cutscene
func _build_cutscene() -> void:
	var root := _clear("cutscene")
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or (e is InputEventScreenTouch and e.pressed):
			cs_next())
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cc)
	var frame := WOB.Card.new(26, 18)
	(frame.get_theme_stylebox("panel") as StyleBoxFlat).bg_color = Color("#120c08")
	frame.custom_minimum_size.x = 820
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(frame)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(v)
	cs_chapter = WOB.label("", "menu", 12, WOB.GOLD, 0.3)
	cs_chapter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cs_chapter)
	cs_title = WOB.h2("", 26)
	v.add_child(cs_title)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 22)
	body.custom_minimum_size.y = 120
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(body)
	cs_portrait = TextureRect.new()
	cs_portrait.custom_minimum_size = Vector2(104, 104)
	cs_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cs_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var pm := ShaderMaterial.new()
	pm.shader = load("res://shaders/portrait.gdshader")
	cs_portrait.material = pm
	cs_portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	body.add_child(cs_portrait)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(tv)
	cs_name = WOB.label("", "menu", 16, WOB.GOLD2, 0.12)
	tv.add_child(cs_name)
	cs_text = WOB.label("", "type", 16, WOB.CREAM)
	cs_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cs_text.custom_minimum_size = Vector2(560, 72)
	tv.add_child(cs_text)
	# Skip sits small on the left, away from the thumb; Next (the old Skip's place) moves the story on a line
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 14)
	v.add_child(foot)
	foot.add_child(WOB.btn("Skip ▸▸", func():
		var f := cs_done
		cs_lines = []
		f.call(), false, 10))
	var hint := WOB.label("tap · space · enter", "type", 11, Color(WOB.CREAM, 0.6))
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(hint)
	foot.add_child(WOB.btn("Next ▸", func(): cs_next(), true, 12))


## Show lines of dialogue ([who, text, expression]) over a dark screen, then call done.
func cutscene(def: Dictionary, lines: Array, done: Callable) -> void:
	var C := GameData.city(def.city)
	var idx := GameData.missions.map(func(m): return m.id).find(def.get("id", ""))
	var head: String
	if def.has("ch"):
		head = "CAPÍTULO %d · " % def.ch
	elif idx >= 0:
		head = "CAPÍTULO %d · " % (idx + 1)
	else:
		head = "VOO LIVRE · "
	cs_chapter.text = head + "%s, %s" % [str(C.name).to_upper(), str(C.region).to_upper()]
	if def.has("title"):
		cs_title.text = "%s — %s" % [def.title, def.en]
	else:
		var m: String = Session.MODE_NAMES.get(def.get("mode", "normal"), "Normal")
		cs_title.text = "%s · %s" % [m, GameData.hiit[def.get("preset", "30/30")].label if def.get("mode", "") == "hiit" else "%d minutes" % int(def.get("mins", 10))]
	cs_lines = lines
	cs_i = -1
	cs_full = ""
	cs_typed = 0.0
	cs_done = done
	show_screen("cutscene")
	cs_next()


func cs_next() -> void:
	if cs_typed < cs_full.length():
		cs_typed = cs_full.length()
		cs_text.text = cs_full
		return
	cs_i += 1
	if cs_i >= cs_lines.size():
		cs_lines = []
		cs_done.call()
		return
	var L: Array = cs_lines[cs_i]
	var who: String = L[0]
	cs_portrait.texture = GameData.portrait(who, str(L[2]) if L.size() > 2 else "")
	cs_name.text = str(GameData.people.get(who, who)).to_upper()
	cs_full = L[1]
	cs_typed = 0.0
	cs_text.text = ""
	click.emit()


# ---------------------------------------------------------------- pause
func _build_pause() -> void:
	var v := _card_page("pause", 300)
	v.add_child(WOB.h2("INTERVALO"))
	v.add_child(WOB.sub("Paused"))
	v.add_child(WOB.btn("Resume", func(): resume_pressed.emit(), true))
	v.add_child(WOB.btn("Restart Flight", func(): restart_pressed.emit()))
	v.add_child(WOB.btn("Quit to Menu", func(): quit_pressed.emit()))


# ---------------------------------------------------------------- results: A Gazeta Aérea
## r: head, sub, stars, date, story, quote, rows, next_label, has_next
func show_results(r: Dictionary) -> void:
	var v := _paper_page("results", 700)
	_mast(v, "A GAZETA AÉREA", [r.date, "ANNO VII", "200 RÉIS"])
	var h := WOB.label(r.head, "deco", 28, WOB.INK, 0.03)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(h)
	var s := WOB.label(r.sub, "type", 12, WOB.INK)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(s)
	var st := WOB.label("★".repeat(r.stars) + "☆".repeat(3 - r.stars), "type", 32, Color("#8a5a10"), 0.15)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(st)
	v.add_child(Rule.new(1, false))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	v.add_child(cols)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for p in [r.story, r.quote]:
		var l := WOB.label(p, "type", 11, WOB.INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 300
		left.add_child(l)
	cols.add_child(left)
	var t := _stats_table(r.rows)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(t)
	var row := _row(v, 8)
	for b in [["Menu", func(): quit_pressed.emit(), false], ["Fly Again", func(): retry_pressed.emit(), false]]:
		var btn := WOB.btn(b[0], b[1], b[2])
		btn.add_theme_color_override("font_color", WOB.INK)
		btn.add_theme_stylebox_override("normal", WOB.box(Color(0, 0, 0, 0), WOB.INK, 2, 0, 7))
		row.add_child(btn)
	if r.has_next:
		var nb := WOB.btn(r.next_label, func(): next_pressed.emit(), true)
		nb.add_theme_stylebox_override("normal", WOB.box(WOB.INK, WOB.INK, 2, 0, 7))
		nb.add_theme_color_override("font_color", Color("#efe4c8"))
		row.add_child(nb)
	show_screen("results")


# ---------------------------------------------------------------- small drawn pieces
## A horizontal rule: single, or the masthead's double line.
class Rule extends Control:
	var w := 1
	var double := false

	func _init(width := 1, dbl := false) -> void:
		w = width
		double = dbl
		custom_minimum_size.y = width + 2
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if double:
			draw_rect(Rect2(0, 0, size.x, 1), WOB.INK)
			draw_rect(Rect2(0, w - 1, size.x, 1), WOB.INK)
		else:
			draw_rect(Rect2(0, 0, size.x, w), WOB.INK)


## The passport's round VISTO stamp, tilted, or a grey "not visited".
class VisaStamp extends Control:
	var city := ""
	var when := 0.0

	func _init(c: String, t) -> void:
		city = c
		when = float(t) if t != null else 0.0
		custom_minimum_size = Vector2(62, 62)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var on := when > 0
		var col := Color("#d0553a") if on else Color("#5a4a3a")
		var c := size * 0.5
		draw_set_transform(c, deg_to_rad(-14) if on else 0.0)
		draw_arc(Vector2.ZERO, 30, 0, TAU, 48, Color("#b8402a") if on else col, 1.0, true)
		draw_arc(Vector2.ZERO, 27.5, 0, TAU, 48, Color("#b8402a") if on else col, 1.0, true)
		var f := WOB.font("deco")
		var lines: Array
		if on:
			var d := Time.get_date_dict_from_unix_time(int(when / 1000.0))
			lines = ["VISTO", city.to_upper(), "%02d/%02d" % [d.day, d.month]]
		else:
			lines = ["not", "visited"]
		var fs := 8
		var y := -(lines.size() - 1) * 5.5
		for s in lines:
			var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			if w > 48:
				fs = 7
				w = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(f, Vector2(-w * 0.5, y + 3), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
			y += 11
			fs = 8
		draw_set_transform(Vector2.ZERO)


## A postcard: the stamp art in a dotted frame, or an empty dashed slot with a "?".
class Postcard extends Control:
	var tex: Texture2D
	var has := false

	func _init(t: Texture2D, h: bool) -> void:
		tex = t
		has = h
		custom_minimum_size = Vector2(78, 52)
		mouse_filter = Control.MOUSE_FILTER_STOP if h else Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if has:
			draw_rect(r, Color("#efe6d0"))
			if tex:
				draw_texture_rect(tex, r.grow(-3), false)
			var x := 0.0
			while x < size.x:
				draw_rect(Rect2(x, 0, 1.5, 1.5), Color("#120c08"))
				draw_rect(Rect2(x, size.y - 1.5, 1.5, 1.5), Color("#120c08"))
				x += 3
		else:
			var c := Color("#6a5a44")
			var x := 0.0
			while x < size.x:
				draw_line(Vector2(x, 0.5), Vector2(minf(x + 3, size.x), 0.5), c, 1.5)
				draw_line(Vector2(x, size.y - 0.5), Vector2(minf(x + 3, size.x), size.y - 0.5), c, 1.5)
				x += 6
			var y := 0.0
			while y < size.y:
				draw_line(Vector2(0.5, y), Vector2(0.5, minf(y + 3, size.y)), c, 1.5)
				draw_line(Vector2(size.x - 0.5, y), Vector2(size.x - 0.5, minf(y + 3, size.y)), c, 1.5)
				y += 6
			var f := WOB.font("type")
			var w := f.get_string_size("?", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			draw_string(f, Vector2((size.x - w) * 0.5, size.y * 0.5 + 5), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("#8a7a60"))
