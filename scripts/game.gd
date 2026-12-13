extends Node3D
## Wings over Brasil — Godot test level: one flight over Nova York.
## The flight model, ring schedule and scoring are ported from the HD edition's game.html.

# ---------------------------------------------------------------- tuning (same numbers as the HD game)
const SPEED := 34.0          # metres per second along the loop
const RING_DT := 2.6         # seconds between rings
const RING_R := 5.5
const HIT_TOL := 4.9         # metres of altitude error that still threads a ring
const PERFECT := 1.6
const ALT_LO := 12.0
const ALT_SPAN := 50.0
const ALT_MIN := 9.0
const ALT_MAX := 68.0
const G_ALT0 := 3.9          # sitting on the water at the start (a coast city: deck + 1.9)

var level: Level
var plane: Node3D
var prop_disc: MeshInstance3D
var camera: Camera3D
var hud: Hud
var ring_root: Node3D
var ring_mesh: TorusMesh
var ring_mat: StandardMaterial3D
var ring_hit_mat: StandardMaterial3D
var ring_miss_mat: StandardMaterial3D

var music: AudioStreamPlayer
var engine: AudioStreamPlayer
var sfx := {}
var playlist: Array = []
var track_i := 0

var state := "menu"          # menu, countdown, flying, paused, landing, results
var S: Dictionary = {}       # the current session (flight)
var rpm := 0.0               # smoothed cadence
var demo_t := 0.0
var countdown := 0.0


func _ready() -> void:
	level = Level.new()
	level.name = "Level"
	add_child(level)
	level.load_data("newyork")
	level.build(Cadence.gfx == "hd")
	level.set_quality(Cadence.gfx == "hd")

	camera = Camera3D.new()
	camera.far = 7000.0
	camera.near = 0.5
	camera.fov = 62.0
	add_child(camera)
	camera.make_current()

	plane = _make_plane()
	add_child(plane)

	ring_root = Node3D.new()
	add_child(ring_root)
	ring_mesh = TorusMesh.new()
	ring_mesh.inner_radius = RING_R - 0.5
	ring_mesh.outer_radius = RING_R + 0.5
	ring_mesh.rings = 28
	ring_mesh.ring_segments = 8
	ring_mat = StandardMaterial3D.new()
	ring_mat.albedo_color = Color("#e8b838")
	ring_mat.metallic = 0.7
	ring_mat.roughness = 0.3
	ring_mat.emission_enabled = true
	ring_mat.emission = Color("#ffc850")
	ring_mat.emission_energy_multiplier = 1.2
	ring_hit_mat = StandardMaterial3D.new()
	ring_hit_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_hit_mat.albedo_color = Color(1.0, 0.95, 0.75, 1.0)
	ring_hit_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_miss_mat = StandardMaterial3D.new()
	ring_miss_mat.albedo_color = Color(0.45, 0.45, 0.5, 0.45)
	ring_miss_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_make_audio()

	hud = Hud.new()
	add_child(hud)
	hud.start_pressed.connect(_on_start)
	hud.again_pressed.connect(_on_again)
	hud.pause_pressed.connect(_toggle_pause)
	hud.quit_pressed.connect(_to_menu)
	hud.quality_changed.connect(func(high: bool): level.set_quality(high))
	hud.music_toggled.connect(_on_music_toggled)

	_new_session(true)
	hud.show_menu()
	_debug_args()


## Testing aid: godot --path . -- --shot=user://a.png --fly --at=120 --wait=4
## (--fly starts a flight with simulated cadence, --at jumps that many seconds in)
func _debug_args() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else ""
	if a.has("fly"):
		Cadence.sim = 80
		_on_start()
		countdown = 0.01
	if a.has("at"):
		S.t = float(a.at)
		demo_t = float(a.at)
	if a.has("shot"):
		await get_tree().create_timer(float(a.get("wait", "3"))).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(a.shot)
		get_tree().quit()


# ---------------------------------------------------------------- the biplane
func _make_plane() -> Node3D:
	var root := Node3D.new()
	root.name = "Libelula"
	var model := (load("res://assets/models/libelula.glb") as PackedScene).instantiate() as Node3D
	# the HD edition's fit for the Libélula model (HD.PM)
	model.rotation.y = -PI / 2
	model.scale = Vector3.ONE * 5.37
	model.position = Vector3(0, -0.31, 1.59)
	root.add_child(model)
	var b := Level.scene_aabb(model)

	# the pilot's bust, behind the upper wing (HD.fitPilot)
	var bust := (load("res://assets/models/pilot.glb") as PackedScene).instantiate() as Node3D
	var bb := Level.scene_aabb(bust)
	var s := 0.95 / bb.size.y
	var c := bb.get_center()
	bust.scale = Vector3.ONE * s
	bust.rotation.y = PI
	bust.position = Vector3(c.x * s, -0.32 + 0.58 - bb.position.y * s, -0.9 + 0.62 + bb.position.z * s)
	root.add_child(bust)

	# the spinning propeller disc on the nose
	var cm := CylinderMesh.new()
	cm.top_radius = 1.3
	cm.bottom_radius = 1.3
	cm.height = 0.02
	cm.radial_segments = 24
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.85, 0.85, 0.85, 0.0)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.material = dm
	prop_disc = MeshInstance3D.new()
	prop_disc.mesh = cm
	prop_disc.rotation.x = PI / 2
	prop_disc.position = Vector3(0, b.position.y + b.size.y * 0.5, b.position.z - 0.08)
	prop_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(prop_disc)
	_shadows(root)
	return root


func _shadows(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D and c != prop_disc:
			(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_shadows(c)


# ---------------------------------------------------------------- audio
func _make_audio() -> void:
	music = AudioStreamPlayer.new()
	music.volume_db = -6.0
	add_child(music)
	music.finished.connect(_next_track)
	var m: Dictionary = level.info.music
	playlist = [m.tune] + m.extra
	engine = AudioStreamPlayer.new()
	var es := load("res://assets/sfx/engine.wav") as AudioStreamWAV
	es.loop_mode = AudioStreamWAV.LOOP_FORWARD
	es.loop_begin = 0
	es.loop_end = int(es.get_length() * es.mix_rate)
	engine.stream = es
	engine.volume_db = -60.0
	add_child(engine)
	engine.play()
	for k in ["ring", "perfect", "miss", "beep", "go", "whistle", "bell", "click", "card", "fanfare", "gust", "thunder"]:
		var p := AudioStreamPlayer.new()
		p.stream = load("res://assets/sfx/%s.wav" % k)
		p.volume_db = 0.0
		add_child(p)
		sfx[k] = p


func _start_music() -> void:
	if not Cadence.music:
		return
	track_i = 0
	var extra: Array = playlist.slice(1)
	extra.shuffle()
	playlist = [playlist[0]] + extra
	_play_track()


func _play_track() -> void:
	var key: String = playlist[track_i % playlist.size()]
	music.stream = load("res://assets/music/%s.mp3" % key)
	music.play()
	hud.toast("♪ " + str(level.info.music.titles.get(key, key)))


func _next_track() -> void:
	if not Cadence.music or state in ["menu", "results"]:
		return
	track_i += 1
	_play_track()


func _on_music_toggled(on: bool) -> void:
	Cadence.music = on
	Cadence.save_settings()
	if not on:
		music.stop()
	elif state in ["flying", "countdown", "landing"]:
		_start_music()


# ---------------------------------------------------------------- the cadence <-> altitude mapping
func alt_from_rpm(r: float) -> float:
	return clampf(ALT_LO + (r - Cadence.low) / (Cadence.high - Cadence.low) * ALT_SPAN, ALT_MIN, ALT_MAX)


func rpm_from_alt(a: float) -> float:
	return Cadence.low + (a - ALT_LO) / ALT_SPAN * (Cadence.high - Cadence.low)


# ---------------------------------------------------------------- sessions (buildNormal from the HD game)
func _new_session(demo: bool) -> void:
	for c in ring_root.get_children():
		c.queue_free()
	S = {
		"demo": demo, "t": 0.0, "dur": 1e9 if demo else Cadence.minutes * 60.0, "d0": float(level.info.start),
		"segs": [], "phases": [], "rings": [], "next": 0, "score": 0, "combo": 0, "best_combo": 0,
		"hits": 0, "perfects": 0, "misses": 0, "rpm_sum": 0.0, "rpm_n": 0, "rpm_max": 0.0, "revs": 0.0,
		"alt": alt_from_rpm(70.0) if demo else G_ALT0, "vs": 0.0, "bank": 0.0, "cam_y": null, "cam_h": 0.0,
		"land_d": 0.0, "land_t": 0.0, "alt_at_land": 0.0, "phase_i": -1, "shown": {}, "seed": randi(),
	}
	if demo:
		return
	S.dur = _water_landing_dur(S.dur)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = S.seed
	_build_normal(S.dur, rnd)
	var t := 9.0
	while t < S.dur - 0.5:
		var r = _rpm_at(t)
		if r != null:
			S.rings.append({"t": t, "d": S.d0 + t * SPEED, "rpm": roundf(clampf(r, Cadence.low + 3, Cadence.high - 3)),
				"mesh": null, "state": 0, "anim": 0.0})
		t += RING_DT
	_rings_over_bridges()


## A flight about as long as asked, ending where the loop runs low over water, so the landing is a splash-down.
func _water_landing_dur(want: float) -> float:
	var tg := want * SPEED
	var best := tg
	var best_err := 1e18
	var d := tg * 0.8
	while d <= tg * 1.25:
		var e: float = S.d0 + d
		var ok := true
		for o in [0.0, 60.0, 120.0, 180.0, 240.0]:
			if level.base_at(e + o) > 0.5:
				ok = false
				break
		if ok and absf(d - tg) < best_err:
			best_err = absf(d - tg)
			best = d
		d += 15.0
	return best / SPEED


func _seg(t0: float, t1: float, type: String, a: float, b := 0.0, p := 0.0) -> void:
	S.segs.append({"t0": t0, "t1": t1, "type": type, "a": a, "b": b, "p": p})


func _phase(t0: float, t1: float, label: String, kind: String) -> void:
	S.phases.append({"t0": t0, "t1": t1, "label": label, "kind": kind})


func _build_normal(dur: float, rnd: RandomNumberGenerator) -> void:
	var lo := Cadence.low + 6
	var hi := Cadence.high - 6
	var span := hi - lo
	var cur := lo + span * 0.22
	_seg(0, 38, "hold", cur)
	_phase(0, 40, "WARM-UP", "warm")
	var t := 40.5
	var cool := maxf(60.0, dur - 35.0)
	var types := ["hold", "ramp", "wave", "steps", "ramp", "wave", "hold"]
	while t < cool - 8:
		var ty: String = types[rnd.randi() % types.size()]
		var len := minf(cool - t, 9.0 + rnd.randf() * 9.0)
		if len < 7:
			break
		match ty:
			"hold":
				var a := clampf(cur + (rnd.randf() - 0.5) * span * 0.45, lo, hi)
				_seg(t, t + len, "hold", a)
				cur = a
			"ramp":
				var b := clampf(cur + (rnd.randf() - 0.5) * span * 0.9, lo, hi)
				_seg(t, t + len, "ramp", cur, b)
				cur = b
			"wave":
				var amp := span * (0.14 + rnd.randf() * 0.12)
				var c := clampf(cur, lo + amp, hi - amp)
				var per := 8.0 + rnd.randf() * 4.0
				len = minf(cool - t, per * 2.0)
				_seg(t, t + len, "wave", c, amp, per)
				cur = c
			_:
				var dir := -1.0 if cur > lo + span / 2 else 1.0
				var stp := span * 0.16
				len = minf(cool - t, 15.0)
				_seg(t, t + len, "steps", cur, dir * stp)
				cur += dir * stp * 2
		t += len + 2.6
	_phase(40, cool, "", "main")
	_seg(cool + 2, dur, "hold", lo + span * 0.18)
	_phase(cool, dur, "COOL-DOWN", "cool")


func _rpm_at(t: float):
	for g in S.segs:
		if t >= g.t0 and t < g.t1:
			var u: float = t - g.t0
			match g.type:
				"hold":
					return g.a
				"ramp":
					return lerpf(g.a, g.b, u / (g.t1 - g.t0))
				"wave":
					return g.a + g.b * sin(u / g.p * TAU)
				"steps":
					return g.a + g.b * minf(2.0, floorf(u / ((g.t1 - g.t0) / 3.0)))
	return null


## Rings near a bridge ask for enough height to clear it (HD ringsOverBridges).
func _rings_over_bridges() -> void:
	var L := level.length
	for r in S.rings:
		for b in level.bridges:
			var dd := fposmod(float(r.d) - float(b.s), L)
			if dd > L / 2:
				dd -= L
			var ad := absf(dd)
			if ad > 420:
				continue
			var want := rpm_from_alt(float(b.top) + 7.0 - level.base_at(r.d))
			var k := 1.0 if ad < 200 else 1.0 - (ad - 200) / 220.0
			r.rpm = roundf(clampf(lerpf(r.rpm, want, k), Cadence.low + 3, Cadence.high - 3))


# ---------------------------------------------------------------- flow
func _on_start() -> void:
	Cadence.save_settings()
	_new_session(false)
	state = "countdown"
	countdown = 4.0
	rpm = Cadence.input_rpm()
	hud.show_flight(not Cadence.connected)
	hud.flight.dash.set_flight(level.info.name, "Voo Livre · Normal")
	hud.flight.countdown("3", S.get("obj", ""))
	sfx.beep.play()
	music.stop()
	_start_music()


func _on_again() -> void:
	_on_start()


func _to_menu() -> void:
	get_tree().paused = false
	state = "menu"
	music.stop()
	_new_session(true)
	hud.show_menu()


func _toggle_pause() -> void:
	if state == "flying":
		state = "paused"
		hud.show_pause(true)
	elif state == "paused":
		state = "flying"
		hud.show_pause(false)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_UP, KEY_W:
				Cadence.adjust_sim(5)
			KEY_DOWN, KEY_S:
				Cadence.adjust_sim(-5)
			KEY_SPACE, KEY_ESCAPE, KEY_P:
				_toggle_pause()
			KEY_F:
				hud.fps_label.visible = not hud.fps_label.visible


func _finish() -> void:
	state = "landing"
	S.land_t = 0.0
	S.alt_at_land = S.alt
	pass


func _show_results() -> void:
	state = "results"
	print("Flight complete: score %d, rings %d/%d, %.0f s" % [S.score, S.hits, S.rings.size(), S.t])
	var avg := 0.0
	if S.rpm_n > 0:
		avg = S.rpm_sum / S.rpm_n
	var km: float = (S.t * SPEED + S.land_d) / 1000.0
	var total: int = S.rings.size()
	hud.show_results([
		["Score", str(S.score)],
		["Rings", "%d / %d" % [S.hits, total]],
		["Perfect", str(S.perfects)],
		["Best combo", "×%d" % S.best_combo],
		["Flight time", _fmt(S.t)],
		["Distance", "%.1f km" % km],
		["Avg cadence", "%d rpm" % roundi(avg)],
		["Max cadence", "%d rpm" % roundi(S.rpm_max)],
		["Pedal strokes", str(roundi(S.revs))],
	])


static func _fmt(t: float) -> String:
	var s := maxi(0, int(t))
	return "%d:%02d" % [s / 60, s % 60]


# ---------------------------------------------------------------- the frame
func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	var target: float
	if S.demo:
		demo_t += dt
		target = 72.0 + 22.0 * sin(demo_t * 0.22) + 8.0 * sin(demo_t * 0.61)
	else:
		target = Cadence.input_rpm()
	rpm += (target - rpm) * minf(1.0, dt * 2.5)

	if state == "countdown":
		var before := ceili(countdown)
		countdown -= dt
		var now_n := ceili(countdown)
		if now_n != before:
			if now_n >= 2:
				hud.flight.countdown(str(now_n - 1), S.get("obj", ""))
				sfx.beep.play()
			elif now_n == 1:
				hud.flight.countdown("CONTATO!", S.get("obj", ""))
				sfx.go.play()
		if countdown <= 0:
			state = "flying"
			hud.flight.countdown("")

	var advancing: bool = (state == "flying") or (S.demo and state != "paused")
	if advancing:
		S.t += dt
	if state == "landing":
		S.land_t += dt
		var spd := SPEED * clampf(1.0 - (S.land_t - 3.5) / 3.2, 0.0, 1.0)
		S.land_d += spd * dt
		if S.land_t > 7.6:
			_show_results()
	var dist: float = S.d0 + S.t * SPEED + S.land_d

	if state == "flying":
		S.rpm_sum += rpm
		S.rpm_n += 1
		S.rpm_max = maxf(S.rpm_max, rpm)
		S.revs += rpm / 60.0 * dt
		_phases()
		_sights(dist)
		if S.t >= S.dur:
			_finish()
	elif S.demo:
		_sights(dist, true)

	# altitude: the plane climbs or sinks toward the height the cadence asks for
	var base := level.base_at(dist)
	var prev_abs: float = level.base_at(dist - SPEED * dt) + S.alt
	var live := state in ["flying", "countdown"]
	var on_strip: bool = not S.demo and ((S.t == 0.0 and state != "landing") or (state == "flying" and S.t < 1.4))
	if state == "landing":
		var k := clampf(S.land_t / 3.5, 0.0, 1.0)
		S.alt = lerpf(S.alt_at_land, G_ALT0 - base, k * k * (3 - 2 * k))
		S.vs = 0.0
	elif on_strip:
		S.alt = G_ALT0
		S.vs = 0.0
	else:
		var floor_alt := ALT_MIN if S.demo else lerpf(G_ALT0, ALT_MIN, clampf((S.t - 1.4) / 6.0, 0.0, 1.0))
		S.vs = clampf((alt_from_rpm(rpm) - S.alt) * 1.5, -14.0, 14.0)
		if live or S.demo:
			S.alt = clampf(S.alt + S.vs * dt, minf(floor_alt, ALT_MIN), ALT_MAX)

	if state == "flying":
		_judge_rings(dist)
	if not S.demo:
		_update_rings(dist, dt)

	# the plane
	var now := Time.get_ticks_msec() / 1000.0
	var grounded: bool = on_strip or (state == "landing" and S.land_t > 3.5)
	var p := level.path_at(dist)
	var py: float = base + S.alt + (0.0 if grounded else sin(now / 0.7) * 0.15)
	var curv := (level.path_at(dist + 12).z - level.path_at(dist - 12).z)
	curv = wrapf(curv, -PI, PI) / 24.0
	S.bank += (clampf(-curv * 240.0, -0.6, 0.6) + sin(now / 1.3) * 0.03 - S.bank) * minf(1.0, dt * 2.0)
	var vy: float = (base + S.alt - prev_abs) / maxf(dt, 0.001)
	plane.position = Vector3(p.x, py, p.y)
	plane.rotation = Vector3(clampf(atan2(vy, SPEED) * 1.6, -0.45, 0.45), -p.z, S.bank)
	var spin_alpha := clampf((rpm - 40.0) / 120.0, 0.0, 0.35)
	(prop_disc.mesh.material as StandardMaterial3D).albedo_color.a = spin_alpha

	# camera: Star Fox style, lagging into the turns
	if S.cam_y == null:
		S.cam_y = py + 3.4
		S.cam_h = p.z
	S.cam_h = lerp_angle(S.cam_h, p.z, minf(1.0, dt * 1.6))
	S.cam_y += (py + 3.4 - S.cam_y) * minf(1.0, dt * 3.0)
	var f := Vector3(sin(S.cam_h), 0, -cos(S.cam_h))
	camera.position = Vector3(p.x - f.x * 13.5, S.cam_y, p.y - f.z * 13.5)
	camera.look_at(Vector3(p.x + f.x * 28.0, py + 1.2, p.y + f.z * 28.0), Vector3.UP)
	camera.fov += ((60.0 + rpm * 0.06) - camera.fov) * minf(1.0, dt * 2.0)

	level.water.position = Vector3(snappedf(p.x, 50.0), 0.0, snappedf(p.y, 50.0))
	level.sun.position = plane.position

	# engine note follows the cadence
	var eng_on: bool = live or state == "landing" or S.demo
	engine.pitch_scale = clampf((34.0 + rpm * 0.65) / 73.0, 0.3, 2.5)
	var vol: float = (0.03 + minf(rpm, 140.0) / 140.0 * 0.05) * 2.2 if (eng_on and not S.demo) else 0.0
	engine.volume_db = lerpf(engine.volume_db, linear_to_db(maxf(vol, 0.0001)), minf(1.0, dt * 4.0))

	if not S.demo:
		_update_hud(dist)
	hud.update_fps()


func _phases() -> void:
	var pi := -1
	for i in S.phases.size():
		var ph: Dictionary = S.phases[i]
		if S.t >= ph.t0 and S.t < ph.t1:
			pi = i
			break
	if pi != S.phase_i:
		S.phase_i = pi


func _sights(dist: float, quiet := false) -> void:
	var L := level.length
	for i in level.sights.size():
		var sg: Dictionary = level.sights[i]
		var ahead := fposmod(float(sg.s) - dist, L)
		if ahead < 520.0:
			var lap := floori((dist + 520.0 - float(sg.s)) / L)
			if S.shown.get(i, -999) != lap:
				S.shown[i] = lap
				if not quiet:
					S.cap = {"name": sg.name, "sub": sg.sub, "until": Time.get_ticks_msec() + 4500}


# ---------------------------------------------------------------- rings
func _ring_transform(r: Dictionary) -> Transform3D:
	var p := level.path_at(r.d)
	var basis := Basis(Vector3.UP, -p.z) * Basis(Vector3.RIGHT, PI / 2)
	return Transform3D(basis, Vector3(p.x, level.base_at(r.d) + alt_from_rpm(r.rpm), p.y))


func _update_rings(dist: float, dt: float) -> void:
	var far := dist + minf(1300.0, level.env.fog_depth_end - 150.0)
	for k in range(maxi(0, S.next - 4), S.rings.size()):
		var r: Dictionary = S.rings[k]
		if r.d > far:
			break
		if r.mesh == null and r.d > dist - 30 and r.state == 0:
			var m := MeshInstance3D.new()
			m.mesh = ring_mesh
			m.material_override = ring_mat
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.transform = _ring_transform(r)
			ring_root.add_child(m)
			r.mesh = m
		if r.mesh != null:
			var m: MeshInstance3D = r.mesh
			if r.state == 1:
				r.anim += dt
				var k2: float = r.anim / 0.5
				m.transform = _ring_transform(r).scaled_local(Vector3.ONE * (1.0 + k2 * 0.35))
				(m.material_override as StandardMaterial3D).albedo_color.a = 1.0 - k2
				if k2 >= 1.0:
					m.queue_free()
					r.mesh = null
			elif r.d < dist - 40:
				m.queue_free()
				r.mesh = null


func _judge_rings(dist: float) -> void:
	while S.next < S.rings.size() and S.rings[S.next].d <= dist:
		var r: Dictionary = S.rings[S.next]
		S.next += 1
		var diff := absf(S.alt - alt_from_rpm(r.rpm))
		if diff <= HIT_TOL:
			var perfect := diff <= PERFECT
			S.combo += 1
			S.best_combo = maxi(S.best_combo, S.combo)
			S.hits += 1
			if perfect:
				S.perfects += 1
			var mult := mini(5, 1 + S.combo / 5)
			S.score += (100 + (50 if perfect else 0)) * mult
			r.state = 1
			r.anim = 0.0
			if r.mesh:
				(r.mesh as MeshInstance3D).material_override = ring_hit_mat.duplicate()
			(sfx.perfect if perfect else sfx.ring).play()
			if perfect:
				hud.pop("PERFEITO!")
			if S.combo % 5 == 0:
				hud.pop("COMBO ×%d" % mult, "small")
		else:
			S.combo = 0
			S.misses += 1
			r.state = 2
			if r.mesh:
				(r.mesh as MeshInstance3D).material_override = ring_miss_mat
			sfx.miss.play()
			hud.pop("▲ faster" if S.alt < alt_from_rpm(r.rpm) else "▼ easier", "small bad")


func _next_ring() -> Variant:
	for k in range(S.next, S.rings.size()):
		if S.rings[k].state == 0:
			return S.rings[k]
	return null


## Altitude on the altimeter's 0-200 scale (HD ALT_M).
func _alt_m(a: float) -> float:
	return (a - ALT_MIN) / (ALT_MAX - ALT_MIN) * 200.0


## The HD updateHud(): dials every frame, the dashboard text a few times a second.
func _update_hud(dist: float) -> void:
	var fh := hud.flight
	var nr = _next_ring()
	var tr := -1.0
	if nr != null:
		tr = nr.rpm
	var tol_rpm := HIT_TOL * (Cadence.high - Cadence.low) / ALT_SPAN
	fh.dial.big_text = str(roundi(rpm))
	fh.dial.set_state(rpm, tr, tol_rpm)
	var status := ""
	var st_col := Dial.INKC
	var tgt_m := -1.0
	if tr > 0:
		var ra := alt_from_rpm(tr)
		tgt_m = _alt_m(ra)
		var d: float = ra - S.alt
		status = "ON LINE" if absf(d) <= HIT_TOL else ("▲ FASTER" if d > 0 else "▼ EASIER")
		st_col = Color("#2f6a2a") if absf(d) <= HIT_TOL else Color("#8c2f1f")
	fh.alti.status = status
	fh.alti.status_col = st_col
	fh.alti.foot = "%d m a.s.l." % roundi(level.base_at(dist) + S.alt)
	fh.alti.set_state(_alt_m(S.alt), tgt_m, HIT_TOL / (ALT_MAX - ALT_MIN) * 200.0)
	fh.set_sim(Cadence.sim, not Cadence.connected)

	var now := Time.get_ticks_msec()
	if now - int(S.get("hud_ms", 0)) < 120:
		return
	S.hud_ms = now
	var dash := fh.dash
	dash.set_progress(S.t, S.dur, "%s / %s" % [_fmt(S.t), _fmt(S.dur)])
	dash.set_score(S.score)
	dash.set_rings("◯ %d / %d" % [S.hits, S.next], S.get("cards_state", []))
	var mult := mini(5, 1 + S.combo / 5)
	dash.set_combo(("combo %d · ×%d" % [S.combo, mult]) if S.combo >= 3 else "")
	var key: String = playlist[track_i % playlist.size()] if playlist.size() > 0 else ""
	dash.set_tune(("♪ " + str(level.info.music.titles.get(key, key))) if (Cadence.music and music.playing) else "")
	# centre of the dashboard: status first, then landmarks
	var main := ""
	var tim := ""
	var sub := ""
	var cls := ""
	var ph = S.phases[S.phase_i] if S.phase_i >= 0 and S.phase_i < S.phases.size() else null
	var cap = S.get("cap")
	if cap != null and now > int(cap.until):
		cap = null
	if state == "landing":
		main = "POUSANDO"
		sub = "landing · ease off and enjoy the crowd"
	elif ph != null and ph.kind != "main" and ph.label != "":
		main = ph.label
		tim = _fmt(ph.t1 - S.t)
		match ph.kind:
			"sprint":
				cls = "sprint"
			"climb":
				cls = "climb"
				sub = "add resistance ▲ · hold steady"
			"ridge":
				sub = "ease resistance ▼"
			"rest":
				sub = "spin easy · breathe"
	if cap != null:
		if main != "":
			sub = "⟡ " + cap.name
		else:
			main = str(cap.name).to_upper()
			sub = cap.sub
			cls = "loc"
	dash.set_banner(main, sub, cls, tim)
