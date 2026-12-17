extends Node3D
## Wings over Brasil (Godot). The frame loop, flight model, rings, postcards, the chase and the
## camera, ported from the HD edition's game.html frame(); sessions are built by Session.

const SPEED := Session.SPEED
const HIT_TOL := Session.HIT_TOL
const PERFECT := Session.PERFECT
const CARD_TOL := Session.CARD_TOL
const ALT_MIN := Session.ALT_MIN
const ALT_MAX := Session.ALT_MAX
const ALT_SPAN := Session.ALT_SPAN
const WIND_RPM := Session.WIND_RPM
const RING_R := 5.5

var level: Level
var weather: Weather
var film: ColorRect
var plane: Node3D
var corvo: Node3D
var camera: Camera3D
var hud: Hud
var ring_root: Node3D
var story_props: StoryProps
var ring_mesh: TorusMesh
var ring_mat: StandardMaterial3D
var ring_miss_mat: StandardMaterial3D
var card_mesh: TorusMesh
var card_mat_new: StandardMaterial3D
var card_mat_old: StandardMaterial3D
var stamp_new: Texture2D
var stamp_old: Texture2D
var puffs: Array = []
var puff_i := 0

var music: AudioStreamPlayer
var engine: AudioStreamPlayer
var sfx := {}
var playlist: Array = []
var track_i := 0

var state := "menu"          # menu, countdown, flying, paused, finishing, results
var S: Session
var rpm := 0.0               # smoothed cadence
var demo_t := 0.0
var cd_t := 0.0
var cd_n := 0
var prop_spin := 0.0
var auto_pilot := false     # testing aid: pedal to the target cadence
var loading_layer: CanvasLayer
var loading_label: Label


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

	plane = _make_biplane(false)
	add_child(plane)
	corvo = _make_biplane(true)
	corvo.visible = false
	add_child(corvo)
	_make_puffs()

	ring_root = Node3D.new()
	add_child(ring_root)
	story_props = StoryProps.new()
	add_child(story_props)
	story_props.spotted.connect(_on_story_spotted)
	story_props.marker_hit.connect(_on_story_marker_hit)
	ring_mesh = TorusMesh.new()
	ring_mesh.inner_radius = RING_R - 0.5
	ring_mesh.outer_radius = RING_R + 0.5
	ring_mesh.rings = 28
	ring_mesh.ring_segments = 8
	ring_mat = StandardMaterial3D.new()
	ring_mat.albedo_color = Color("#f0c050")
	ring_mat.metallic = 1.0
	ring_mat.roughness = 0.22
	ring_mat.emission_enabled = true
	ring_mat.emission = Color("#6a4208")
	ring_mat.emission_energy_multiplier = 0.6
	ring_miss_mat = StandardMaterial3D.new()
	ring_miss_mat.albedo_color = Color(0.54, 0.5, 0.44, 0.5)
	ring_miss_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	card_mesh = TorusMesh.new()
	card_mesh.inner_radius = 3.6 - 0.42
	card_mesh.outer_radius = 3.6 + 0.42
	card_mesh.rings = 24
	card_mesh.ring_segments = 8
	card_mat_new = StandardMaterial3D.new()
	card_mat_new.albedo_color = Color("#3fb0a8")
	card_mat_new.emission_enabled = true
	card_mat_new.emission = Color("#0e4a44")
	card_mat_old = StandardMaterial3D.new()
	card_mat_old.albedo_color = Color("#b8b0a0")
	card_mat_old.emission_enabled = true
	card_mat_old.emission = Color("#2a2418")
	stamp_new = _stamp_texture(true, Color("#1f6a64"))
	stamp_old = _stamp_texture(false, Color("#6a604c"))

	_make_audio()

	weather = Weather.new(level)
	add_child(weather)
	weather.thunder.connect(func(): _sfx("thunder"))
	var fl := CanvasLayer.new()
	fl.layer = 5
	add_child(fl)
	film = ColorRect.new()
	film.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	film.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fm := ShaderMaterial.new()
	fm.shader = load("res://shaders/film.gdshader")
	film.material = fm
	fl.add_child(film)
	apply_film()

	hud = Hud.new()
	add_child(hud)
	var sc := hud.screens
	sc.fly.connect(prepare_flight)
	sc.resume_pressed.connect(_resume)
	sc.restart_pressed.connect(func(): prepare_flight(_with_lines(S.def, [["bento", "Again, from the top!"]])))
	sc.quit_pressed.connect(_to_menu)
	sc.retry_pressed.connect(func(): prepare_flight(_with_lines(S.def, [["bento", "Again, from the top!"]])))
	sc.next_pressed.connect(_next_flight)
	sc.quality_changed.connect(func(high: bool): level.set_quality(high))
	sc.music_toggled.connect(_on_music_toggled)
	sc.film_changed.connect(apply_film)
	sc.click.connect(func(): _sfx("click"))
	hud.flight.pause_pressed.connect(_toggle_pause)

	S = Session.new(level, {"city": level.info.city, "demo": true})
	state = "title"
	sc.show_screen("title")
	_menu_music()
	_debug_args()


## Testing aid: godot --path . -- --shot=user://a.png --fly --mode=chase --at=120 --wait=4
## (--fly starts a flight with simulated cadence, --at jumps that many seconds in)
func _debug_args() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else ""
	if a.has("screen"):
		hud.screens.go(a.screen)
	cruise_lift = float(a.get("lift", str(cruise_lift)))
	cam_raise = float(a.get("camup", str(cam_raise)))
	if a.has("fly"):
		Cadence.sim = float(a.get("sim", "80"))
		auto_pilot = a.has("auto")
		if a.has("gfx"):
			Cadence.gfx = a.gfx
			level.set_quality(Cadence.gfx == "hd")
		var def := {"city": a.get("city", "newyork"), "mode": a.get("mode", "normal"), "mins": int(a.get("mins", "10")),
			"preset": a.get("preset", "30/30"), "sky": a.get("sky", "day")}
		if a.has("chapter"):
			def = GameData.story[int(a.chapter) - 1].duplicate(true)
		await prepare_flight(def, not a.has("cutscene"))
		if not a.has("cutscene"):
			cd_n = -1
			state = "flying"
			hud.flight.countdown("")
	if a.has("at"):
		S.t = float(a.at)
		demo_t = float(a.at)
		if S.chase != null and a.has("gap"):
			S.chase.gap = float(a.gap)
	if a.has("results"):
		S.t = 300.0
		S.hits = 88
		S.next = S.rings.size()
		S.score = 61250
		S.best_combo = 41
		S.perfects = 52
		S.rpm_sum = 78.0 * 9000
		S.rpm_n = 9000
		S.rpm_max = 104
		S.revs = 390
		state = "finishing"
		_after_finish()
	if a.has("shot"):
		await get_tree().create_timer(float(a.get("wait", "3"))).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(a.shot)
		get_tree().quit()


# ---------------------------------------------------------------- the biplanes: the Libélula and O Corvo's black machine
func _make_biplane(is_corvo: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Corvo" if is_corvo else "Libelula"
	var model := (load("res://assets/models/libelula.glb") as PackedScene).instantiate() as Node3D
	# the HD edition's fit for the Libélula model (HD.PM)
	model.rotation.y = -PI / 2
	model.scale = Vector3.ONE * 5.37
	model.position = Vector3(0, -0.31, 1.59)
	root.add_child(model)
	if is_corvo:
		_tint(model, Color("#3a3434"))
	var b := Level.scene_aabb(model)

	# the pilot's bust behind the upper wing (HD.fitPilot); O Corvo wears his crow mask
	var bust := (load("res://assets/models/%s.glb" % ("corvo_bust" if is_corvo else "pilot")) as PackedScene).instantiate() as Node3D
	var bb := Level.scene_aabb(bust)
	var s := 0.95 / bb.size.y
	var c := bb.get_center()
	bust.scale = Vector3.ONE * s
	bust.rotation.y = PI
	bust.position = Vector3(c.x * s, -0.32 + 0.58 - bb.position.y * s, -0.9 + 0.62 + bb.position.z * s)
	root.add_child(bust)

	# the silk scarf streaming from the collar (white for our aviator, oxblood for the thief)
	var scarf := Node3D.new()
	scarf.name = "Scarf"
	scarf.position = Vector3(0.05, 1.05, -0.15)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color("#6a1812") if is_corvo else Color("#f0ece2")
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var parent := scarf
	for i in 6:
		var seg := Node3D.new()
		seg.position = Vector3(0, 0, 0.0 if i == 0 else 0.3)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.13 - i * 0.012, 0.015, 0.3)
		bm.material = sm
		mi.mesh = bm
		mi.position = Vector3(0, 0, 0.15)
		seg.add_child(mi)
		parent.add_child(seg)
		parent = seg
	root.add_child(scarf)
	root.set_meta("scarf", scarf)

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
	var disc := MeshInstance3D.new()
	disc.mesh = cm
	disc.rotation.x = PI / 2
	disc.position = Vector3(0, b.position.y + b.size.y * 0.5, b.position.z - 0.08)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)
	root.set_meta("disc", dm)
	_shadows(root)
	return root


func _tint(n: Node, col: Color) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i)
			if m is BaseMaterial3D:
				var d := m.duplicate() as BaseMaterial3D
				d.albedo_color = col
				mi.set_surface_override_material(i, d)
	for c in n.get_children():
		_tint(c, col)


func _shadows(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_shadows(c)


## The scarf ripples down its length (HD.wave).
func _wave(p: Node3D, now: float) -> void:
	var root: Node3D = p.get_meta("scarf")
	root.rotation = Vector3(sin(now / 0.09) * 0.15, sin(now / 0.13) * 0.25, 0)
	var seg := root.get_child(0) as Node3D
	var i := 0
	while seg:
		if i > 0:
			seg.rotation.y = sin(now / 0.11 - i * 0.9) * 0.28
			seg.rotation.x = sin(now / 0.14 - i * 1.1) * 0.2 + 0.05
		seg = seg.get_child(1) as Node3D if seg.get_child_count() > 1 else null
		i += 1


# ---------------------------------------------------------------- O Corvo's smoke trail
func _make_puffs() -> void:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 32, y - 32).length()
			var k := clampf((d - 2.0) / 28.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(60 / 255.0, 54 / 255.0, 50 / 255.0, 0.85 * (1.0 - k)))
	var tex := ImageTexture.create_from_image(img)
	for i in 64:
		var sp := Sprite3D.new()
		sp.texture = tex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.transparent = true
		sp.no_depth_test = false
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp.visible = false
		add_child(sp)
		puffs.append({"sp": sp, "life": 9.0})


func _spawn_puff(pos: Vector3) -> void:
	var P: Dictionary = puffs[puff_i % puffs.size()]
	puff_i += 1
	P.life = 0.0
	(P.sp as Sprite3D).position = pos
	(P.sp as Sprite3D).visible = true


func _update_puffs(dt: float) -> void:
	for P in puffs:
		var sp: Sprite3D = P.sp
		if not sp.visible:
			continue
		P.life += dt
		var k: float = P.life / 4.2
		if k >= 1.0:
			sp.visible = false
			continue
		sp.pixel_size = (2.2 + k * 7.0) / 64.0
		sp.modulate.a = 0.6 * (1.0 - k)


func _puffs_reset() -> void:
	for P in puffs:
		(P.sp as Sprite3D).visible = false


## A round stamp for the postcard rings: ✉ on teal for a new card, ✓ on brown for one you have.
func _stamp_texture(envelope: bool, bg: Color) -> Texture2D:
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var cream := Color("#f2e6c9")
	for y in n:
		for x in n:
			var d := Vector2(x - 48 + 0.5, y - 48 + 0.5).length()
			if d <= 30:
				img.set_pixel(x, y, bg)
			elif d >= 34.5 and d <= 37.5:
				var a := fposmod(atan2(y - 48, x - 48), TAU) * 36.0
				if fposmod(a, 9.0) < 5.0:
					img.set_pixel(x, y, cream)
	var line := func(a: Vector2, b: Vector2, w: float):
		var steps := int(a.distance_to(b) * 2) + 1
		for i in steps + 1:
			var p := a.lerp(b, float(i) / steps)
			for yy in range(int(p.y - w), int(p.y + w) + 1):
				for xx in range(int(p.x - w), int(p.x + w) + 1):
					if Vector2(xx, yy).distance_to(p) <= w:
						img.set_pixel(clampi(xx, 0, n - 1), clampi(yy, 0, n - 1), cream)
	if envelope:
		var tl := Vector2(34, 38)
		var br := Vector2(62, 58)
		line.call(tl, Vector2(br.x, tl.y), 1.4)
		line.call(Vector2(br.x, tl.y), br, 1.4)
		line.call(br, Vector2(tl.x, br.y), 1.4)
		line.call(Vector2(tl.x, br.y), tl, 1.4)
		line.call(tl, Vector2(48, 50), 1.4)
		line.call(Vector2(48, 50), Vector2(br.x, tl.y), 1.4)
	else:
		line.call(Vector2(35, 49), Vector2(44, 58), 2.4)
		line.call(Vector2(44, 58), Vector2(62, 38), 2.4)
	return ImageTexture.create_from_image(img)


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
		add_child(p)
		sfx[k] = p


func _sfx(k: String) -> void:
	if Cadence.sound and sfx.has(k):
		(sfx[k] as AudioStreamPlayer).play()


## Title, menus and results: the HD menu pool, shuffled, on a loop (it keeps playing between screens).
const MENU_TUNES := ["valsa", "charleston", "foxtrot", "musette"]
## A chase flight runs to the chase tunes instead of the city's.
const CHASE_TUNES := ["tango", "galope", "habanera", "tango2", "tango3", "galope2", "galope3", "habanera2", "habanera3"]
var menu_on := false
const TUNE_NAMES := {"tango": "Tango do Corvo", "galope": "Galope da Perseguição", "habanera": "Habanera Noturna",
	"charleston": "Charleston da Libélula", "foxtrot": "Fox-trot do Hangar",
	"tango2": "Tango del Contrabandista", "tango3": "Sombras en el Puerto", "galope2": "Galope do Corvo",
	"galope3": "Fuga pelos Telhados", "habanera2": "Habanera de la Noche", "habanera3": "El Último Tren"}


func _menu_music() -> void:
	if not Cadence.music or (menu_on and music.playing):
		return
	menu_on = true
	playlist = MENU_TUNES.duplicate()
	playlist.shuffle()
	track_i = 0
	_play_track()


func _start_music() -> void:
	menu_on = false
	if not Cadence.music:
		return
	var m: Dictionary = level.info.music
	playlist = CHASE_TUNES.duplicate() if (S != null and S.chase != null) else [m.tune] + m.extra
	track_i = 0
	var extra: Array = playlist.slice(1)
	extra.shuffle()
	var all := [playlist[0]] + extra
	# every city flight opens with one of the city's own tunes, picked at random
	var first := randi() % all.size()
	var f = all[first]
	all.remove_at(first)
	playlist = [f] + all
	_play_track()


func _play_track() -> void:
	var key: String = playlist[track_i % playlist.size()]
	music.stream = load("res://assets/music/%s.ogg" % key)
	music.play()


func _next_track() -> void:
	if not Cadence.music:
		return
	track_i += 1
	_play_track()


func _on_music_toggled(on: bool) -> void:
	Cadence.music = on
	Cadence.save_settings()
	if not on:
		music.stop()
		menu_on = false
	elif state in ["flying", "countdown", "finishing", "paused"]:
		_start_music()
	else:
		_menu_music()


## Film look over the 3D view: colour, tinted or silent, and grain (HD applyFilm).
func apply_film() -> void:
	var m := film.material as ShaderMaterial
	var mode := {"color": 0, "tinted": 1, "silent": 2}.get(Cadence.film, 1) as int
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("grain", (0.13 if mode == 2 else 0.07) if Cadence.grain else 0.0)
	film.visible = mode != 0 or Cadence.grain


func _set_look(key: String, demo: bool) -> void:
	var L := Looks.get_look(key)
	level.apply_look(key)
	weather.set_look(L, demo)
	var night: bool = L.get("night", false)
	ring_mat.emission = Color("#ffb030") if night else Color("#6a4208")
	ring_mat.emission_energy_multiplier = 1.6 if night else 0.6


# ---------------------------------------------------------------- flow (HD prepareFlight, cutscene, countdown, pause)
static func _with_lines(def: Dictionary, lines: Array) -> Dictionary:
	var d := def.duplicate(true)
	d.lines = lines
	return d


## Swap in another city (terrain, streets, landmarks, music). The menu keeps showing the last city flown.
func _switch_level(city: String) -> void:
	if level and level.info.get("city", "") == city:
		return
	if level:
		remove_child(level)
		level.free()
	level = Level.new()
	level.name = "Level"
	add_child(level)
	move_child(level, 0)
	level.load_data(city)
	level.build(Cadence.gfx == "hd")
	level.set_quality(Cadence.gfx == "hd")
	if weather:
		weather.set_level(level)
	var m: Dictionary = level.info.music
	playlist = [m.tune] + m.extra


## A plain card while a city is being built (it takes a moment on a phone).
func _show_loading(city: String) -> void:
	if not loading_layer:
		loading_layer = CanvasLayer.new()
		loading_layer.layer = 30
		add_child(loading_layer)
		var bg := ColorRect.new()
		bg.color = Color("#1a120a")
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		loading_layer.add_child(bg)
		loading_label = WOB.label("", "deco", 26, WOB.CREAM, 0.12)
		loading_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		loading_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		loading_layer.add_child(loading_label)
	var nm: String = GameData.cities.get(city, {}).get("name", city)
	loading_label.text = "A caminho de %s…" % nm
	loading_layer.visible = true


## A flight from a mission, a story chapter or the free-flight screen: its cutscene, then the countdown.
func prepare_flight(def: Dictionary, skip_cutscene := true) -> void:
	if S and not S.demo:
		S.log_flight(level.info.name)
	def = def.duplicate(true)
	if not GameData.available(def.get("city", "newyork")):
		def.city = "newyork"
	if def.city != level.info.get("city", ""):
		music.stop()
		hud.screens.hide_all()
		_show_loading(def.city)
		# let the card draw before the build takes over the frame
		await get_tree().process_frame
		await get_tree().process_frame
		_switch_level(def.city)
		loading_layer.visible = false
	if def.has("id") and def.get("mode", "normal") != "hiit":
		def.mins = Cadence.mission_mins
	def.look = Looks.get_look(def.get("sky", "day"))
	for c in ring_root.get_children():
		c.queue_free()
	_puffs_reset()
	_set_look(def.get("sky", "day"), false)
	S = Session.new(level, def)
	story_props.setup(level, S, _place)
	rpm = Cadence.input_rpm()
	hud.set_flight_visible(false)
	state = "cutscene"
	music.stop()
	if skip_cutscene and not def.has("lines"):
		_start_countdown()
	else:
		var lines: Array = def.get("lines", GameData.free_lines(def))
		hud.screens.cutscene(def, lines, _start_countdown)


func _start_countdown() -> void:
	hud.screens.hide_all()
	hud.set_flight_visible(true)
	hud.flight.dash.set_flight(level.info.name, S.title())
	hud.flight.dash.set_chase(S.chase != null)
	state = "countdown"
	cd_t = 0.0
	cd_n = 3
	hud.flight.countdown("3", str(S.def.get("obj", "")))
	_sfx("beep")
	if not music.playing:
		_start_music()


func _countdown_tick(dt: float) -> void:
	cd_t += dt
	if cd_t >= 1.0:
		cd_t -= 1.0
		cd_n -= 1
		if cd_n > 0:
			hud.flight.countdown(str(cd_n), str(S.def.get("obj", "")))
			_sfx("beep")
		elif cd_n == 0:
			hud.flight.countdown("CONTATO!", str(S.def.get("obj", "")))
			_sfx("go")
		else:
			hud.flight.countdown("")
			state = "flying"


func _to_menu() -> void:
	if S and not S.demo:
		S.log_flight(level.info.name)
	state = "menu"
	_menu_music()
	_puffs_reset()
	for c in ring_root.get_children():
		c.queue_free()
	story_props.clear()
	corvo.visible = false
	hud.set_flight_visible(false)
	S = Session.new(level, {"city": level.info.city, "demo": true})
	_set_look("day", true)
	hud.screens.go("menu")


func _toggle_pause() -> void:
	if state == "flying":
		state = "paused"
		hud.screens.show_screen("pause")
	elif state == "paused":
		_resume()


## Back from the pause screen: a fresh countdown, as in the HD game.
func _resume() -> void:
	hud.screens.hide_all()
	_start_countdown()


func _next_flight() -> void:
	var L: Array = GameData.story if GameData.is_story(S.def) else GameData.missions
	var ids := L.map(func(m): return m.id)
	var i := ids.find(S.def.get("id", ""))
	if i >= 0 and i + 1 < L.size():
		prepare_flight((L[i + 1] as Dictionary).duplicate(true), false)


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
	if S.finished:
		return
	S.finished = true
	state = "finishing"
	var ch = S.chase
	_sfx("miss" if (ch != null and ch.lost) else "fanfare")
	S.landing = not (ch != null and (ch.lost or ch.caught))
	if S.landing:
		var g := maxf(0.0, level.ground_at_d(S.d0 + S.dur * SPEED + 20))
		S.end_top = (2.0 if S.deck else 0.3) + g
		S.alt_at_land = null
	else:
		get_tree().create_timer(1.6).timeout.connect(_after_finish)


func _after_finish() -> void:
	if state != "finishing":
		return
	S.compute_results()
	if S.res.stars > 0 and S.def.has("after"):
		hud.set_flight_visible(false)
		state = "cutscene"
		hud.screens.cutscene(S.def, S.def.after, _show_results)
	else:
		_show_results()


func _show_results() -> void:
	S.log_flight(level.info.name)
	state = "results"
	_menu_music()
	hud.set_flight_visible(false)
	var res := S.res
	var ch = S.chase
	var def := S.def
	var total := S.rings.size()
	var stars: int = res.stars
	var story := GameData.is_story(def)
	var C := GameData.city(S.city)
	var up: String = str(C.name).to_upper()
	var km := S.t * SPEED / 1000.0
	var avg := roundi(S.rpm_sum / S.rpm_n) if S.rpm_n > 0 else 0
	var head: Array
	if ch != null and ch.lost:
		head = ["O CORVO GIVES OUR AVIATOR THE SLIP", "The thief vanishes into the clouds. \"We will find him,\" vows Capitão Bento"]
	elif def.has("news") and stars > 0:
		head = def.news
	elif ch != null:
		if ch.caught:
			head = ["THIEF CAUGHT OVER %s!" % up, "The masked flyer brought down by pedal power"]
		elif stars > 0:
			head = ["O CORVO CHASED ACROSS %s!" % up, "Our aviator clings to the thief's tail"]
		else:
			head = ["O CORVO ESCAPES OVER %s" % up, "A narrow chase, but the crow flies free"]
	else:
		head = [["GALLANT ATTEMPT OVER %s" % up, "Aviator vows to return \"with stronger legs\""],
			["%s CHEERS THE PEDAL AVIATOR!" % up, "Crowds wave hats as the Libélula passes overhead"],
			["%s ENCHANTED BY FLYING BICYCLE" % up, "Experts baffled: \"No petrol, only pedals!\""],
			["TRIUMPH OVER %s!" % up, "A flawless flight — the nation holds its breath"]][stars]
	var story_t: String
	if ch != null:
		story_t = "By Lulu Ferraz — The Libélula pursued the masked flyer known as O Corvo for %.1f km over %s, riding his smoke trail for %d%% of the chase. The aviator's legs averaged %d revolutions each minute." % [km, C.name, roundi(res.pct * 100), avg]
	else:
		story_t = "By Lulu Ferraz — The pedal-powered Libélula flew %.1f km over %s today, threading %d of %d golden rings. Witnesses report the aviator's legs turned \"like the wheels of a locomotive\", averaging %d revolutions each minute." % [km, C.name, S.hits, total, avg]
	var quote: String = ["\"Every aviator falls before they fly. Again, amanhã!\" — Capitão Bento",
		"\"She flew, didn't she? Now let's fly her better.\" — Capitão Bento",
		"\"Bonito! A little smoother through the changes, and the papers will call you a legend.\" — Capitão Bento",
		"\"Perfeito. I have nothing to teach you.\" — Capitão Bento"][stars]
	var rows := [["Score", str(S.score)]]
	if ch != null:
		rows.append_array([["On his tail", "%d%%" % roundi(res.pct * 100)], ["Closest", "%d m" % roundi(ch.min_seen)],
			["Result", "Lost him" if ch.lost else ("Caught!" if ch.caught else "He escaped")]])
	else:
		rows.append_array([["Rings", "%d / %d (%d%%)" % [S.hits, total, roundi(res.acc * 100)]], ["Perfeitos", str(S.perfects)],
			["Best combo", str(S.best_combo)]])
	if S.cards.size() > 0:
		rows.append(["Postcards", "%d / %d%s" % [S.cards_got, S.cards.size(), (" · %d new!" % S.new_cards) if S.new_cards > 0 else ""]])
	rows.append_array([["Flight time", _fmt(S.t)], ["Distance", "%.1f km" % km], ["Avg cadence", "%d rpm" % avg],
		["Max cadence", "%d rpm" % roundi(S.rpm_max)], ["Pedal strokes", str(roundi(S.revs))]])
	if def.has("id") and int(Save.best.get(def.id, -1)) == S.score and S.score > 0:
		rows.append(["", "★ new best ★"])
	var L: Array = GameData.story if story else GameData.missions
	var i := L.map(func(m): return m.id).find(def.get("id", ""))
	var has_next: bool = i >= 0 and i + 1 < L.size() and stars > 0 and GameData.available(L[i + 1].city)
	hud.screens.show_results({"head": head[0], "sub": head[1], "stars": stars, "date": "EDIÇÃO EXTRA · %s, %d" % [up, 1927 if story else 1926],
		"story": story_t, "quote": quote, "rows": rows, "next_label": "Next Chapter ▸" if story else "Next City ▸", "has_next": has_next})
	print("Flight complete: score %d, rings %d/%d, cards %d, %.0f s" % [S.score, S.hits, total, S.cards_got, S.t])


static func _fmt(t: float) -> String:
	var s := maxi(0, int(t))
	return "%d:%02d" % [s / 60, s % 60]


## Cruise height: the whole flight (plane, rings, postcards) rides this much higher once airborne,
## easing in after take-off and out before the landing.
var cruise_lift := 20.0
## Extra camera height behind the plane (m): looks down on the city more.
var cam_raise := 2.0


func base_at(d: float) -> float:
	var lift := 0.0
	if cruise_lift > 0.0:
		var f := (d - S.d0) / SPEED
		lift = cruise_lift * smoothstep(2.0, 14.0, f) * (1.0 - smoothstep(S.dur - 40.0, S.dur - 8.0, f))
	return level.base_at(d) + S.hill_lift(d) + lift


# ---------------------------------------------------------------- the frame (HD frame())
func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	var now := Time.get_ticks_msec() / 1000.0
	var flying := state == "flying" or state == "finishing"
	var live := flying or state == "countdown"
	var target: float
	if S.demo:
		demo_t += dt
		target = 72.0 + 22.0 * sin(demo_t * 0.22) + 8.0 * sin(demo_t * 0.61)
	else:
		if auto_pilot and state == "flying":
			var nt = _next_target()
			Cadence.sim = (float(nt.rpm) + WIND_RPM * S.wind) if nt != null else 70.0
		target = Cadence.input_rpm()
	rpm += (target - rpm) * minf(1.0, dt * 2.5)

	var advancing := (state != "paused") if S.demo else (state == "flying")
	if advancing:
		S.t += dt
	if state == "finishing" and not S.demo:
		var spd := SPEED
		if S.landing:
			S.land_t += dt
			spd = SPEED if S.land_t < 3.5 else SPEED * maxf(0.0, 1.0 - (S.land_t - 3.5) / 3.2)
			if S.land_t > 7.6 and not S.land_done:
				S.land_done = true
				_after_finish()
		S.land_d += spd * dt
	var dist := S.d0 + S.t * SPEED + S.land_d

	if state == "flying":
		S.rpm_sum += rpm
		S.rpm_n += 1
		S.rpm_max = maxf(S.rpm_max, rpm)
		S.revs += rpm / 60.0 * dt
		_phases()
		_sights(dist, false)
		var w := S.wind_at(S.t)
		if w > 0.1 and S.wind <= 0.1:
			_sfx("gust")
			hud.pop("⟿ HEADWIND!")
		S.wind = w
		_judge_cards(dist)
		if S.t >= S.dur and not S.finished:
			_finish()
	elif S.demo:
		_sights(dist, true)

	# altitude: the plane climbs or sinks toward the height the cadence asks for
	if state != "flying":
		S.wind = 0.0
	var tgt_alt := Session.alt_from_rpm(rpm - WIND_RPM * S.wind)
	var base := base_at(dist)
	var prev_abs := base_at(dist - SPEED * dt) + S.alt
	var on_strip: bool = not S.demo and ((S.t == 0.0 and state != "finishing") or (state == "flying" and S.t < 1.4))
	if not S.demo and S.landing:
		var g := S.end_top + 1.9 - base
		if S.alt_at_land == null:
			S.alt_at_land = S.alt
		var k := clampf(S.land_t / 3.5, 0.0, 1.0)
		S.alt = lerpf(S.alt_at_land, g, k * k * (3 - 2 * k))
		S.vs = 0.0
	elif on_strip:
		S.alt = S.g_alt0
		S.vs = 0.0
	else:
		var floor_alt := ALT_MIN if S.demo else lerpf(S.g_alt0, ALT_MIN, clampf((S.t - 1.4) / 6.0, 0.0, 1.0))
		S.vs = clampf((tgt_alt - S.alt) * 1.5, -14.0, 14.0)
		S.alt = clampf(S.alt + S.vs * dt * (1.0 if (live or S.demo) else 0.0), minf(floor_alt, ALT_MIN), ALT_MAX)

	if state == "flying":
		_judge_rings(dist)
	if not S.demo:
		_update_rings(dist, dt)
		_update_cards(dist, dt, now)
		story_props.update(dist, dt, now)

	# the plane
	var grounded: bool = on_strip or (S.landing and S.land_t > 3.5)
	var p := level.path_at(dist)
	var py: float = base + S.alt + (0.0 if grounded else sin(now / 0.7) * 0.15)
	var curv := wrapf(level.path_at(dist + 12).z - level.path_at(dist - 12).z, -PI, PI) / 24.0
	S.bank += (clampf(-curv * 240.0, -0.6, 0.6) + sin(now / 1.3) * 0.03 - S.bank) * minf(1.0, dt * 2.0)
	var vy: float = (base + S.alt - prev_abs) / maxf(dt, 0.001)
	plane.position = Vector3(p.x, py, p.y)
	plane.rotation = Vector3(clampf(atan2(vy, SPEED) * 1.6, -0.45, 0.45), -p.z, S.bank)
	(plane.get_meta("disc") as StandardMaterial3D).albedo_color.a = clampf((rpm - 40.0) / 120.0, 0.0, 0.35)
	_wave(plane, now)
	_update_npc(dt, now, dist)
	_update_puffs(dt)
	weather.update(dt, now, camera, S.cam_h if S.cam_h != null else 0.0, dist, S.wind,
		not S.demo and state in ["flying", "countdown", "finishing", "paused"])

	# camera: Star Fox style, lagging into the turns
	if S.cam_y == null:
		S.cam_y = py + 3.4 + cam_raise
		S.cam_h = p.z
	S.cam_h += wrapf(p.z - S.cam_h, -PI, PI) * minf(1.0, dt * 1.6)
	S.cam_y += (py + 3.4 + cam_raise - S.cam_y) * minf(1.0, dt * 3.0)
	var f := Vector3(sin(S.cam_h), 0, -cos(S.cam_h))
	camera.position = Vector3(p.x - f.x * 13.5, S.cam_y, p.y - f.z * 13.5)
	camera.look_at(Vector3(p.x + f.x * 28.0, py + 1.2 - cam_raise * 0.6, p.y + f.z * 28.0), Vector3.UP)
	camera.fov += ((60.0 + rpm * 0.06) - camera.fov) * minf(1.0, dt * 2.0)
	level.water.position = Vector3(snappedf(p.x, 50.0), 0.0, snappedf(p.y, 50.0))

	# engine note follows the cadence (HD engineSet)
	var eng_on := live or S.demo
	engine.pitch_scale = clampf((34.0 + rpm * 0.65) / 73.0, 0.3, 2.5)
	var vol: float = (0.03 + minf(rpm, 140.0) / 140.0 * 0.05) * 2.2 if (eng_on and Cadence.sound) else 0.0
	engine.volume_db = lerpf(engine.volume_db, linear_to_db(maxf(vol, 0.0001)), minf(1.0, dt * 4.0))

	if state == "countdown":
		_countdown_tick(dt)
	if not S.demo and (flying or state == "countdown" or state == "paused"):
		_update_hud(dist)
	hud.update_fps()


func _phases() -> void:
	var pi := -1
	for i in S.phases.size():
		var ph: Dictionary = S.phases[i]
		if S.t >= ph.t0 and S.t < ph.t1:
			pi = i
			break
	if pi == S.phase_i:
		return
	S.phase_i = pi
	if pi < 0:
		return
	match S.phases[pi].kind:
		"sprint":
			_sfx("whistle")
			hud.pop("SPRINT!")
		"rest":
			_sfx("bell")
			hud.pop("RECOVER", "small")
		"climb":
			_sfx("bell")
			hud.pop("▲ ADD RESISTANCE")
		"ridge":
			_sfx("bell")
			hud.pop("▼ EASE RESISTANCE", "small")
		"cool":
			_sfx("bell")


func _sights(dist: float, quiet: bool) -> void:
	var L := level.length
	for i in level.sights.size():
		var sg: Dictionary = level.sights[i]
		if fposmod(float(sg.s) - dist, L) < 520.0:
			var lap := floori((dist + 520.0 - float(sg.s)) / L)
			if S.shown.get(i, -999) != lap:
				S.shown[i] = lap
				if not quiet:
					S.cap = {"name": sg.name, "sub": sg.sub, "until": Time.get_ticks_msec() + 4500}


# ---------------------------------------------------------------- rings and postcards
func _place(d: float, alt: float) -> Transform3D:
	var p := level.path_at(d)
	var basis := Basis(Vector3.UP, -p.z) * Basis(Vector3.RIGHT, PI / 2)
	return Transform3D(basis, Vector3(p.x, base_at(d) + alt, p.y))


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
			m.transform = _place(r.d, Session.alt_from_rpm(r.rpm))
			ring_root.add_child(m)
			r.mesh = m
		if r.mesh != null:
			var m: MeshInstance3D = r.mesh
			if r.state == 1:
				r.anim += dt
				var k2: float = r.anim / 0.5
				m.transform = _place(r.d, Session.alt_from_rpm(r.rpm)).scaled_local(Vector3.ONE * (1.0 + k2 * 0.35))
				(m.material_override as StandardMaterial3D).albedo_color.a = 1.0 - k2
				if k2 >= 1.0:
					m.queue_free()
					r.mesh = null
			elif r.d < dist - 40:
				m.queue_free()
				r.mesh = null


func _hit_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.95, 0.75, 1.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.disable_fog = true
	return m


func _judge_rings(dist: float) -> void:
	while S.next < S.rings.size() and S.rings[S.next].d <= dist:
		var r: Dictionary = S.rings[S.next]
		S.next += 1
		var diff := absf(S.alt - Session.alt_from_rpm(r.rpm))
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
				(r.mesh as MeshInstance3D).material_override = _hit_mat()
			_sfx("perfect" if perfect else "ring")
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
			_sfx("miss")
			hud.pop("▲ faster" if S.alt < Session.alt_from_rpm(r.rpm) else "▼ easier", "small bad")


## A story chapter's clue comes into view (O Corvo's launch by Belém).
func _on_story_spotted(text: String) -> void:
	hud.pop(text)
	_sfx("bell")


## Lulu's camera clicks as you thread each Paris balloon ring.
func _on_story_marker_hit(kind: String) -> void:
	if kind == "balloon":
		_sfx("click")


func _update_cards(dist: float, dt: float, now: float) -> void:
	var far := dist + minf(1300.0, level.env.fog_depth_end - 150.0)
	for c in S.cards:
		if c.mesh == null and c.state == 0 and c.d > dist - 30 and c.d < far:
			var had := Save.cards.has(c.id)
			var m := MeshInstance3D.new()
			m.mesh = card_mesh
			m.material_override = card_mat_old if had else card_mat_new
			m.transform = _place(c.d, Session.alt_from_rpm(c.rpm))
			var sp := Sprite3D.new()
			sp.texture = stamp_old if had else stamp_new
			sp.pixel_size = 3.4 / 96.0
			sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			sp.shaded = false
			sp.transparent = true
			m.add_child(sp)
			ring_root.add_child(m)
			c.mesh = m
		if c.mesh != null:
			var m: MeshInstance3D = c.mesh
			var base_t := _place(c.d, Session.alt_from_rpm(c.rpm))
			if c.state == 0:
				m.transform = base_t.scaled_local(Vector3.ONE * (1.0 + sin(now / 0.18) * 0.07))
			if c.state == 1:
				c.anim += dt
				var k: float = c.anim / 0.6
				m.transform = base_t.scaled_local(Vector3.ONE * (1.0 + k * 0.6))
				(m.material_override as StandardMaterial3D).albedo_color.a = 1.0 - k
				if k >= 1.0:
					m.queue_free()
					c.mesh = null
			elif c.d < dist - 40:
				m.queue_free()
				c.mesh = null


func _dash_msg(main: String, sub: String, cls: String) -> void:
	S.card_msg = {"main": main, "sub": sub, "cls": cls, "until": Time.get_ticks_msec() + 4200}
	S.set_meta("hud_ms", 0)


func _judge_cards(dist: float) -> void:
	for c in S.cards:
		if c.state != 0 or c.d > dist:
			continue
		if absf(S.alt - Session.alt_from_rpm(c.rpm)) <= CARD_TOL:
			c.state = 1
			c.anim = 0.0
			var is_new := not Save.cards.has(c.id)
			if is_new:
				Save.cards[c.id] = Save.now_ms()
				Save.persist()
				S.new_cards += 1
			S.cards_got += 1
			S.score += 500 if is_new else 200
			_sfx("card")
			_dash_msg("POSTAL!" if is_new else "POSTAL ✓", c.name, "card")
			if c.mesh:
				var hm := _hit_mat()
				hm.albedo_color = Color("#e8fff8")
				(c.mesh as MeshInstance3D).material_override = hm
				(c.mesh as MeshInstance3D).get_child(0).visible = false
		else:
			c.state = 2
			_dash_msg("POSTAL PERDIDO", c.name, "cardmiss")
			_sfx("miss")
			if c.mesh:
				(c.mesh as MeshInstance3D).material_override = ring_miss_mat


# ---------------------------------------------------------------- O Corvo (HD updateNPC)
func _update_npc(dt: float, now: float, dist: float) -> void:
	var ch = S.chase
	var escort: bool = S.def.get("escort", false)
	corvo.visible = ch != null or escort
	if not corvo.visible:
		return
	var d2: float
	var alt: float
	if ch != null:
		if state == "flying" and not S.finished:
			var t_alt := Session.alt_from_rpm(S.rpm_hold(S.t))
			var err := absf(S.alt - t_alt)
			var band := HIT_TOL + 1
			var v := -5.0 * (1.0 - 0.4 * err / band) if err <= band else minf(9.0, 2.0 + (err - HIT_TOL) * 0.35)
			if ch.win == "catch" and S.t > S.dur * 0.75 and not ch.tired:
				ch.tired = true
				ch.min_gap = 0.0
				hud.pop("HE'S TIRING — CLOSE IN!")
				_sfx("bell")
			ch.gap = clampf(ch.gap + v * dt, ch.min_gap, 440.0 if S.t < 25 else 600.0)
			ch.min_seen = minf(ch.min_seen, ch.gap)
			if ch.gap < 120:
				ch.close_t += dt
				ch.acc += 40 * dt
				if ch.acc >= 10:
					S.score += 10
					ch.acc -= 10
			if ch.gap < 120 and not ch.on_tail:
				ch.on_tail = true
				hud.pop("ON HIS TAIL!", "small")
			if ch.gap > 150:
				ch.on_tail = false
			if ch.gap > 340 and not ch.warned:
				ch.warned = true
				hud.pop("HE'S GETTING AWAY!", "bad")
				_sfx("miss")
			if ch.gap < 300:
				ch.warned = false
			if ch.gap >= 450:
				ch.lost_t += dt
				if ch.lost_t > 5:
					ch.lost = true
					hud.pop("LOST HIM…", "bad")
					_finish()
			else:
				ch.lost_t = 0.0
			if ch.win == "catch" and ch.gap <= 25 and not ch.caught:
				ch.caught = true
				hud.pop("CAUGHT HIM!")
				_finish()
		if state == "finishing" and not ch.caught and not ch.lost:
			ch.gap += 28 * dt
		d2 = dist + ch.gap
		alt = Session.alt_from_rpm(S.rpm_hold(S.t + ch.gap / SPEED))
	else:
		var nr = _next_ring()
		d2 = dist + 20
		alt = (Session.alt_from_rpm(nr.rpm) if nr != null else S.alt) + 3
	S.npc_alt = alt if S.npc_alt == null else S.npc_alt + (alt - S.npc_alt) * minf(1.0, dt * 1.6)
	var q := level.path_at(d2)
	var lat := 0.0 if ch != null else -16.0
	var x := q.x + cos(q.z) * lat
	var z := q.y + sin(q.z) * lat
	var y: float = base_at(d2) + S.npc_alt + sin(now / 0.65) * 0.3
	var cv := wrapf(level.path_at(d2 + 12).z - level.path_at(d2 - 12).z, -PI, PI) / 24.0
	corvo.position = Vector3(x, y, z)
	corvo.rotation = Vector3(0, -q.z, clampf(-cv * 240, -0.6, 0.6) + sin(now / 0.9) * 0.05)
	(corvo.get_meta("disc") as StandardMaterial3D).albedo_color.a = 0.3
	_wave(corvo, now)
	if ch != null:
		ch.smoke_t += dt
		if ch.smoke_t > 0.09:
			ch.smoke_t = 0.0
			_spawn_puff(Vector3(x - sin(q.z) * 4.5, y + 0.3, z + cos(q.z) * 4.5))


# ---------------------------------------------------------------- HUD (HD updateHud)
func _next_ring() -> Variant:
	for k in range(S.next, S.rings.size()):
		if S.rings[k].state == 0:
			return S.rings[k]
	return null


## The next thing to aim for: a postcard if it comes first, else the next ring; in a chase, O Corvo's height.
func _next_target() -> Variant:
	var d := S.d0 + S.t * SPEED
	var c = null
	for x in S.cards:
		if x.state == 0 and x.d >= d - 1 and (c == null or x.d < c.d):
			c = x
	if S.chase != null:
		if c != null and c.d - d < 420:
			return {"rpm": c.rpm, "tol": CARD_TOL, "card": true}
		return {"rpm": roundf(S.rpm_hold(S.t)), "tol": HIT_TOL, "card": false}
	var r = _next_ring()
	if c != null and (r == null or c.d < r.d):
		return {"rpm": c.rpm, "tol": CARD_TOL, "card": true}
	return {"rpm": r.rpm, "tol": HIT_TOL, "card": false} if r != null else null


func _alt_m(a: float) -> float:
	return (a - ALT_MIN) / (ALT_MAX - ALT_MIN) * 200.0


func _update_hud(dist: float) -> void:
	var fh := hud.flight
	var nt = _next_target()
	var tr := -1.0
	var tol := HIT_TOL
	var card := false
	if nt != null:
		tr = nt.rpm
		tol = nt.tol
		card = nt.card
	var tol_rpm := tol * (Cadence.high - Cadence.low) / ALT_SPAN
	fh.dial.big_text = str(roundi(rpm))
	fh.dial.set_state(rpm, (tr + roundf(WIND_RPM * S.wind)) if tr > 0 else -1.0, tol_rpm, card)
	var status := ""
	var st_col := Dial.ON_LINE
	var tgt_m := -1.0
	if tr > 0:
		var ra := Session.alt_from_rpm(tr)
		tgt_m = _alt_m(ra)
		var dd: float = ra - S.alt
		status = (("✉ ON LINE" if card else "ON LINE") if absf(dd) <= tol else ("▲ FASTER" if dd > 0 else "▼ EASIER"))
		st_col = Dial.ON_LINE if absf(dd) <= tol else Dial.OFF_LINE
	fh.alti.status = status
	fh.alti.status_col = st_col
	fh.alti.foot = "%d m a.s.l." % roundi(base_at(dist) + S.alt)
	fh.alti.set_state(_alt_m(S.alt), tgt_m, tol / (ALT_MAX - ALT_MIN) * 200.0, card)
	fh.set_sim(Cadence.sim, not Cadence.connected)

	var now := Time.get_ticks_msec()
	if now - int(S.get_meta("hud_ms", 0)) < 120:
		return
	S.set_meta("hud_ms", now)
	var dash := fh.dash
	dash.set_progress(S.t, S.dur, "%s / %s" % [_fmt(S.t), _fmt(S.dur)])
	dash.set_score(S.score)
	var ch = S.chase
	if ch != null:
		dash.set_rings("O CORVO · %d m" % roundi(ch.gap), S.cards_state())
		var col := Color("#b0402a") if ch.gap > 340 else (Color("#8fbf5a") if ch.gap < 120 else Color(0, 0, 0, 0))
		dash.set_chase(true, clampf(1.0 - (ch.gap - 25.0) / 425.0, 0.0, 1.0), col)
		dash.set_combo("on his tail" if ch.gap < 120 else ("losing him!" if ch.gap > 340 else "follow the smoke"))
	else:
		dash.set_rings("◯ %d / %d" % [S.hits, S.next], S.cards_state())
		var mult := mini(5, 1 + S.combo / 5)
		dash.set_combo(("combo %d · ×%d" % [S.combo, mult]) if S.combo >= 3 else "")
	var key: String = playlist[track_i % playlist.size()] if playlist.size() > 0 else ""
	dash.set_tune(("♪ " + str(level.info.music.titles.get(key, TUNE_NAMES.get(key, key)))) if (Cadence.music and music.playing) else "")
	# centre of the dashboard: status first, then landmarks
	var main := ""
	var tim := ""
	var sub := ""
	var cls := ""
	var ph = S.phases[S.phase_i] if S.phase_i >= 0 and S.phase_i < S.phases.size() else null
	var cap = S.cap
	if cap != null and now > int(cap.until):
		cap = null
	var cm = S.card_msg
	if cm != null and now > int(cm.until):
		cm = null
	if S.wind > 0.1:
		main = "HEADWIND"
		sub = "pedal +%d rpm to hold your height" % roundi(WIND_RPM)
		cls = "sprint"
	elif state == "finishing" and S.landing:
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
	if cm != null:
		main = cm.main
		sub = cm.sub
		cls = cm.cls
		tim = ""
	elif cap != null:
		if main != "":
			sub = "⟡ " + cap.name
		else:
			main = str(cap.name).to_upper()
			sub = cap.sub
			cls = "loc"
	dash.set_banner(main, sub, cls, tim)
