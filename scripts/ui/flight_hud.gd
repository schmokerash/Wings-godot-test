class_name FlightHud
extends Control
## Everything on screen during a flight: the dashboard, the R.P.M. dial (bottom left),
## the ALTÍMETRO (bottom right), the SIM cadence pill, pop-up words and the countdown.

signal pause_pressed

var dash: Dashboard
var dial: Dial
var alti: Dial
var sim_box: HBoxContainer
var sim_l: Label
var pops: Control
var cd_box: VBoxContainer
var cd_num: Label
var cd_obj: Label
var flap_tick: AudioStreamPlayer
var pods: Array = []
var _cd_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	flap_tick = AudioStreamPlayer.new()
	flap_tick.stream = load("res://assets/sfx/flap.wav")
	add_child(flap_tick)

	dash = Dashboard.new()
	add_child(dash)
	dash.flap.tick = flap_tick
	dash.pause_pressed.connect(func(): pause_pressed.emit())

	# wooden mounts behind the gauges and the SIM console
	pods = []
	for i in 3:
		var pod := ColorRect.new()
		pod.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pm := ShaderMaterial.new()
		pm.shader = load("res://shaders/pod.gdshader")
		pm.set_shader_parameter("wood", load("res://assets/ui/wood.jpg"))
		pm.set_shader_parameter("screw", load("res://assets/ui/screw.png"))
		pod.material = pm
		add_child(pod)
		pods.append(pod)
	dial = Dial.new(Dial.Kind.RPM)
	alti = Dial.new(Dial.Kind.ALT)
	for d in [dial, alti]:
		add_child(d)
		d.custom_minimum_size = Vector2(150, 150)
	dial.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	alti.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	resized.connect(_place_dials)
	_place_dials.call_deferred()

	# the SIM pill: ▼ SIM 80 RPM ▲
	sim_box = HBoxContainer.new()
	sim_box.add_theme_constant_override("separation", 8)
	add_child(sim_box)
	var dn := IconBtn.new(IconBtn.Icon.DOWN, Vector2(54, 46))
	dn.button_down.connect(func(): Cadence.adjust_sim(-5))
	sim_box.add_child(dn)
	var pill := PanelContainer.new()
	var ps := WOB.box(Color("#14100c"), Color("#a8823a"), 3, 2)
	ps.content_margin_left = 14
	ps.content_margin_right = 14
	ps.content_margin_top = 10
	ps.content_margin_bottom = 10
	pill.add_theme_stylebox_override("panel", ps)
	pill.custom_minimum_size.x = 120
	sim_box.add_child(pill)
	sim_l = WOB.label("SIM 0 RPM", "deco", 16, WOB.GOLD2)
	sim_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sim_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pill.add_child(sim_l)
	var up := IconBtn.new(IconBtn.Icon.UP, Vector2(54, 46))
	up.button_down.connect(func(): Cadence.adjust_sim(5))
	sim_box.add_child(up)
	sim_box.resized.connect(_place_dials)
	sim_box.visibility_changed.connect(_place_dials)
	sim_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	sim_box.offset_top -= 12
	sim_box.offset_bottom -= 12

	pops = Control.new()
	pops.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pops.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pops)

	# countdown: the big gold number, and the mission objective under it
	cd_box = VBoxContainer.new()
	cd_box.alignment = BoxContainer.ALIGNMENT_CENTER
	cd_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cd_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cd_box)
	cd_num = WOB.label("", "deco", 120, WOB.GOLD2)
	_shadow(cd_num, 4, 12)
	cd_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cd_num.pivot_offset = Vector2(480, 70)
	cd_box.add_child(cd_num)
	cd_obj = WOB.label("", "type", 15, WOB.CREAM)
	cd_obj.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cd_obj.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cd_obj.custom_minimum_size.x = 520
	cd_obj.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var ob := WOB.box(Color("#120c08d8"), WOB.GOLD, 1, 3, 12)
	cd_obj.add_theme_stylebox_override("normal", ob)
	cd_box.add_child(cd_obj)
	cd_box.visible = false


func _shadow(l: Label, dy: int, glow: int) -> void:
	l.add_theme_color_override("font_shadow_color", Color("#3b2a10"))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", dy)
	l.add_theme_constant_override("outline_size", glow)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.35))


func _place_dials() -> void:
	if cd_num == null or pods.size() < 3:
		return
	var s := minf(150.0, size.y - 82.0)
	dial.size = Vector2(s, s)
	alti.size = Vector2(s, s)
	dial.position = Vector2(14, size.y - 22 - s)
	alti.position = Vector2(size.x - 14 - s, size.y - 22 - s)
	# pods: a wooden mount round each gauge (and its nameplate), and one under the SIM controls
	var rects := [Rect2(0, dial.position.y - 12, s + 28, s + 34), Rect2(size.x - s - 28, alti.position.y - 12, s + 28, s + 34)]
	var sb := Rect2(sim_box.position - Vector2(16, 12), sim_box.size + Vector2(32, 24))
	rects.append(Rect2(sb.position.x, sb.position.y, sb.size.x, size.y - sb.position.y))
	for i in 3:
		var pod: ColorRect = pods[i]
		pod.position = rects[i].position
		pod.size = rects[i].size
		(pod.material as ShaderMaterial).set_shader_parameter("px", rects[i].size)
		(pod.material as ShaderMaterial).set_shader_parameter("radius", 30.0 if i < 2 else 18.0)
	(pods[2] as ColorRect).visible = sim_box.visible
	cd_num.pivot_offset = Vector2(cd_num.size.x * 0.5, cd_num.size.y * 0.5)


func set_sim(rpm: float, visible_now: bool) -> void:
	sim_box.visible = visible_now
	(pods[2] as ColorRect).visible = visible_now
	sim_l.text = "SIM %d RPM" % roundi(rpm)


## Pop-up word in the middle of the sky (HD pop): rises in, holds, drifts up and fades.
func pop(text: String, cls := "") -> void:
	var col := WOB.GOLD2
	var fs := 34
	if "small" in cls:
		fs = 22
		col = WOB.CREAM
	if "bad" in cls:
		col = Color("#d9a28f")
	var l := WOB.label(text, "deco", fs, col, 0.08)
	_shadow(l, 2, 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pops.add_child(l)
	l.size = Vector2(size.x, fs * 1.4)
	var y0 := size.y * 0.34
	l.position = Vector2(0, y0 + 14)
	l.pivot_offset = Vector2(size.x * 0.5, fs * 0.7)
	l.scale = Vector2(0.8, 0.8)
	l.modulate.a = 0
	var t := l.create_tween()
	t.tween_property(l, "modulate:a", 1.0, 0.165)
	t.parallel().tween_property(l, "position:y", y0, 0.165).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(l, "scale", Vector2.ONE, 0.165).set_ease(Tween.EASE_OUT)
	t.tween_interval(0.66)
	t.tween_property(l, "modulate:a", 0.0, 0.275)
	t.parallel().tween_property(l, "position:y", y0 - 36, 0.275).set_ease(Tween.EASE_OUT)
	t.tween_callback(l.queue_free)


## Countdown number ("3", "2", "1", "CONTATO!"): springs down from 1.6x as it appears.
func countdown(text: String, objective := "") -> void:
	cd_box.visible = text != ""
	if text == "":
		return
	cd_num.text = text
	cd_num.add_theme_font_size_override("font_size", 72 if text.length() > 2 else 120)
	cd_obj.visible = objective != ""
	cd_obj.text = objective
	await get_tree().process_frame
	cd_num.pivot_offset = cd_num.size * 0.5
	if _cd_tween:
		_cd_tween.kill()
	cd_num.scale = Vector2(1.6, 1.6)
	cd_num.modulate.a = 0
	_cd_tween = create_tween().set_parallel(true)
	_cd_tween.tween_property(cd_num, "scale", Vector2.ONE, 0.27).set_ease(Tween.EASE_OUT)
	_cd_tween.tween_property(cd_num, "modulate:a", 1.0, 0.27)
