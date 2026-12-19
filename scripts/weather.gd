class_name Weather
extends Node3D
## Night and storm effects from the HD game: searchlights sweeping from the ground near the loop,
## rain streaking past the camera, lightning flashes with thunder.

signal thunder(dist: float)

const RAIN_N := 900

var level: Level
var look: Dictionary = {}
var rain: MeshInstance3D
var rain_mesh: ImmediateMesh
var rain_mat: StandardMaterial3D
var rain_off := PackedVector3Array()
var beams: Array = []
var flash: ColorRect
var flash_layer: CanvasLayer
var base_ambient := 0.6
var lt_t := 9.0
var flash_t := 0.0
var flash_k := 1.0
var _rng := RandomNumberGenerator.new()
# storm sound: thunder takes by distance (tools/make_storm.py), two voices so rolls can overlap,
# and a rain loop that fades in while a storm flight is running
const THUNDER := {"near": ["thunder_near1", "thunder_near2"], "mid": ["thunder_mid1", "thunder_mid2"],
	"far": ["thunder_far1", "thunder_far2"]}
const THUNDER_DB := {"near": -3.0, "mid": -7.0, "far": -11.0}
const RAIN_DB := -17.0
var _thunder_streams := {}
var _thunder_voices: Array = []
var _rain_player: AudioStreamPlayer
var _rain_keep := 0.0


func _init(lv: Level) -> void:
	level = lv


## A different city was loaded: follow it (its sky light is the new baseline for lightning flashes).
func set_level(lv: Level) -> void:
	level = lv
	base_ambient = level.env.ambient_light_energy


func _ready() -> void:
	# rain: short slanted streaks in a box around the camera
	rain_mesh = ImmediateMesh.new()
	rain = MeshInstance3D.new()
	rain.mesh = rain_mesh
	rain_mat = StandardMaterial3D.new()
	rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rain_mat.albedo_color = Color(0.78, 0.82, 0.86, 0.35)
	rain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rain_mat.disable_fog = true
	rain.material_override = rain_mat
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.extra_cull_margin = 500.0
	rain.visible = false
	add_child(rain)
	for k in THUNDER:
		_thunder_streams[k] = THUNDER[k].map(func(n): return load("res://assets/sfx/%s.wav" % n))
	for i in 2:
		var v := AudioStreamPlayer.new()
		add_child(v)
		_thunder_voices.append(v)
	var rs := load("res://assets/sfx/rain.wav") as AudioStreamWAV
	rs.loop_mode = AudioStreamWAV.LOOP_FORWARD
	rs.loop_begin = 0
	rs.loop_end = int(rs.get_length() * rs.mix_rate)
	_rain_player = AudioStreamPlayer.new()
	_rain_player.stream = rs
	_rain_player.volume_db = -60.0
	add_child(_rain_player)
	rain_off.resize(RAIN_N)
	for i in RAIN_N:
		rain_off[i] = Vector3((_rng.randf() - 0.5) * 140.0, -25.0 + _rng.randf() * 70.0, -130.0 + _rng.randf() * 145.0)
	# searchlights: open cones, additive, 700 m tall
	var cone := CylinderMesh.new()
	cone.top_radius = 14.0
	cone.bottom_radius = 0.0
	cone.height = 700.0
	cone.radial_segments = 20
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(1.0, 0.94, 0.78, 0.075)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.disable_fog = true
	bm.no_depth_test = false
	for k in 3:
		var pivot := Node3D.new()
		var m := MeshInstance3D.new()
		m.mesh = cone
		m.material_override = bm
		m.position = Vector3(0, 350, 0)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(m)
		pivot.visible = false
		add_child(pivot)
		beams.append({"n": pivot, "a": null, "chk": 0.0, "ph": k * 1.7})
	# the lightning flash over the whole screen (under the HUD)
	flash_layer = CanvasLayer.new()
	flash_layer.layer = 4
	add_child(flash_layer)
	flash = ColorRect.new()
	flash.color = Color(1, 1, 1, 0)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash_layer.add_child(flash)


func set_look(L: Dictionary, demo: bool) -> void:
	look = L
	rain.visible = L.get("rain", false)
	base_ambient = level.env.ambient_light_energy
	flash_t = 0.0
	flash.color.a = 0.0
	lt_t = 9.0
	for b in beams:
		b.a = null
		(b.n as Node3D).visible = false
	set_meta("demo", demo)


func update(dt: float, now: float, cam: Camera3D, cam_h: float, dist: float, wind: float, active: bool) -> void:
	_update_rain(dt, cam, cam_h, wind)
	_update_beams(now, dist, active)
	_update_storm(dt, active)


func _update_rain(dt: float, cam: Camera3D, cam_h: float, wind: float) -> void:
	if not rain.visible:
		return
	rain.global_position = cam.global_position
	rain.rotation = Vector3(0, -cam_h, 0)
	rain_mesh.clear_surfaces()
	rain_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in RAIN_N:
		var o := rain_off[i]
		o.y -= 55.0 * dt
		o.z += 34.0 * dt
		if o.y < -25.0:
			o.y += 70.0
		if o.z > 15.0:
			o.z -= 145.0
		rain_off[i] = o
		rain_mesh.surface_add_vertex(o)
		rain_mesh.surface_add_vertex(o + Vector3(0, 2.6, -1.7))
	rain_mesh.surface_end()
	rain_mat.albedo_color.a = 0.55 if wind > 0.1 else 0.33


func _update_beams(now: float, dist: float, active: bool) -> void:
	var on: bool = active and look.get("search", false)
	if not on:
		for b in beams:
			(b.n as Node3D).visible = false
		return
	var A := level.anchors()
	var q := level.path_at(dist + 600)
	for k in beams.size():
		var b: Dictionary = beams[k]
		if b.a == null or b.chk < now:
			b.chk = now + 1.5
			var sel := []
			for a in A:
				var dd := Vector2(a.x - q.x, a.z - q.y).length()
				if dd < 2400:
					sel.append([dd, a])
			sel.sort_custom(func(u, v): return u[0] < v[0])
			b.a = sel[k][1] if k < sel.size() else null
		var n: Node3D = b.n
		n.visible = b.a != null
		if b.a == null:
			continue
		n.position = Vector3(b.a.x, b.a.y, b.a.z)
		n.rotation = Vector3(cos(now / 2.3 + b.ph) * 0.42, 0, sin(now / 1.9 + b.ph) * 0.5)


func _update_storm(dt: float, active: bool) -> void:
	var on: bool = active and look.get("storm", false)
	if not on:
		if flash_t > 0:
			flash_t = 0.0
			flash.color.a = 0.0
			level.env.ambient_light_energy = base_ambient
		return
	_rain_keep = 0.4
	lt_t -= dt
	if lt_t <= 0:
		lt_t = 7.0 + _rng.randf() * 13.0
		flash_t = 0.4
		# 0 = overhead, 1 = far off: nearer strikes flash brighter and their thunder arrives sooner
		var d := _rng.randf()
		flash_k = lerpf(1.0, 0.45, d)
		get_tree().create_timer(0.15 + d * 3.0).timeout.connect(func(): _play_thunder(d))
	if flash_t > 0:
		flash_t -= dt
		var k := flash_k if (flash_t > 0.3 or (flash_t < 0.18 and flash_t > 0.1)) else 0.0
		level.env.ambient_light_energy = base_ambient + k * 1.6
		flash.color.a = k * 0.28
		if flash_t <= 0:
			level.env.ambient_light_energy = base_ambient
			flash.color.a = 0.0


func _play_thunder(d: float) -> void:
	thunder.emit(d)
	if not Cadence.sound:
		return
	var key := "near" if d < 0.3 else ("mid" if d < 0.7 else "far")
	var takes: Array = _thunder_streams[key]
	var v: AudioStreamPlayer = _thunder_voices[0]
	for p in _thunder_voices:
		if not p.playing:
			v = p
			break
	v.stream = takes[_rng.randi() % takes.size()]
	v.pitch_scale = _rng.randf_range(0.9, 1.08)
	v.volume_db = THUNDER_DB[key] + _rng.randf_range(-1.5, 1.0)
	v.play()


## The rain loop follows the storm: in while a storm flight runs, out when it ends or sound is off.
func _process(dt: float) -> void:
	if _rain_player == null:
		return
	_rain_keep -= dt
	var want := _rain_keep > 0.0 and Cadence.sound
	if want and not _rain_player.playing:
		_rain_player.volume_db = -60.0
		_rain_player.play()
	_rain_player.volume_db = move_toward(_rain_player.volume_db, RAIN_DB if want else -60.0, dt * 25.0)
	if not want and _rain_player.playing and _rain_player.volume_db <= -59.0:
		_rain_player.stop()
