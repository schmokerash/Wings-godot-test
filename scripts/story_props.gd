class_name StoryProps
extends Node3D
## What a story chapter's briefing talks about, out in the world: gold marker buoys under the rings on
## the Tagus, the Gazeta's marker balloons over the Paris rooftops, beacon lamps in the London fog, and the
## clue at the end of a chapter (O Corvo's abandoned launch by the Torre de Belém).
## Chapters ask for these in data/game.json: "marker": "buoy" | "balloon" | "lamp", and
## "prop": {"kind": "launch", "x", "z", "ry", "label"}.

signal spotted(text: String)
signal marker_hit(kind: String)

const RING_R := 5.5
const SPOT_RANGE := 320.0     # how close the flight line comes before the clue is called out
const REVEAL_AHEAD := 900.0   # the clue appears this far (metres of flight) before you reach it

var level: Level
var S: Session
var place: Callable           # game._place(d, alt): the ring's transform
var kind := ""
var markers := {}             # ring index -> Node3D (null where none fits, e.g. a buoy over land)
var hit_seen := {}
var clue: Node3D
var clue_xz := Vector2.ZERO
var clue_from := 0.0
var clue_label := ""
var clue_seen := false
var _mats := {}
var _meshes := {}
var _glow_tex: Texture2D


func setup(lv: Level, s: Session, place_fn: Callable) -> void:
	clear()
	level = lv
	S = s
	place = place_fn
	if S.demo:
		return
	kind = str(S.def.get("marker", ""))
	var pr = S.def.get("prop", null)
	if pr is Dictionary and str(pr.get("kind", "")) == "launch":
		_build_launch(pr)


func clear() -> void:
	for c in get_children():
		c.queue_free()
	markers.clear()
	hit_seen.clear()
	clue = null
	clue_seen = false
	kind = ""
	S = null


func update(dist: float, dt: float, now: float) -> void:
	if S == null or S.demo:
		return
	if kind != "":
		_update_markers(dist, dt, now)
	if clue != null:
		_update_clue(dist, now)


# ---------------------------------------------------------------- markers, one per ring
func _update_markers(dist: float, dt: float, now: float) -> void:
	var far := dist + minf(1300.0, level.env.fog_depth_end - 150.0)
	for k in range(maxi(0, S.next - 6), S.rings.size()):
		var r: Dictionary = S.rings[k]
		if r.d > far:
			break
		if not markers.has(k):
			if r.d > dist - 30:
				markers[k] = _make_marker(r)
			continue
		var m = markers[k]
		if m == null:
			continue
		if r.d < dist - 90:
			(m as Node3D).queue_free()
			markers[k] = null
			continue
		if r.state == 1 and not hit_seen.has(k):
			hit_seen[k] = true
			marker_hit.emit(kind)
		_animate(m, k, dt, now)


func _make_marker(r: Dictionary) -> Node3D:
	var tr: Transform3D = place.call(r.d, Session.alt_from_rpm(r.rpm))
	var right := tr.basis.x.normalized()
	var basis := Basis(right, Vector3.UP, right.cross(Vector3.UP).normalized())
	var n: Node3D
	match kind:
		"buoy":
			n = _buoy(tr.origin)
		"balloon":
			n = _balloon(tr.origin, basis)
		"lamp":
			n = _lamp(tr.origin, basis)
	if n != null:
		n.set_meta("ph", fposmod(tr.origin.x * 0.13 + tr.origin.z * 0.07, TAU))
		n.set_meta("y0", n.position.y)
		add_child(n)
	return n


func _animate(n: Node3D, k: int, dt: float, now: float) -> void:
	var ph: float = n.get_meta("ph")
	match kind:
		"buoy":
			n.position.y = float(n.get_meta("y0")) + sin(now * 1.6 + ph) * 0.25
			n.rotation.x = sin(now * 1.1 + ph) * 0.07
			n.rotation.z = cos(now * 1.3 + ph) * 0.07
		"balloon":
			# photographed: the Gazeta lets the balloon go
			if hit_seen.has(k):
				n.position.y += dt * 7.0
			n.rotation.z = sin(now * 0.8 + ph) * 0.03
		"lamp":
			var g: Node3D = n.get_meta("glow")
			g.scale = Vector3.ONE * (1.0 + sin(now * 9.0 + ph) * 0.05 + sin(now * 23.0 + ph * 2.0) * 0.03)


## A red-and-gold channel buoy on the water under the ring, with a lit gold topmark. Only over water.
func _buoy(c: Vector3) -> Node3D:
	if level.ground(c.x, c.z) > -1.0:
		return null
	var n := Node3D.new()
	n.position = Vector3(c.x, -0.6, c.z)
	n.scale = Vector3.ONE * 3.0      # readable from 60 m up
	var red := _mat("red", Color("#b8322a"))
	var gold := _mat("gold", Color("#f0c050"), Color("#6a4208"), 0.6, 0.8, 0.3)
	_part(n, _cyl(0.85, 1.25, 2.6), red, Vector3(0, 0.7, 0))
	_part(n, _cyl(0.95, 0.95, 0.45), gold, Vector3(0, 1.55, 0))
	_part(n, _cyl(0.0, 0.85, 0.9), red, Vector3(0, 2.45, 0))
	_part(n, _cyl(0.09, 0.09, 3.2), _mat("iron", Color("#2a2622")), Vector3(0, 4.4, 0))
	_part(n, _sphere(0.5, 1.0), _mat("topmark", Color("#ffd870"), Color("#ffb030"), 1.4), Vector3(0, 6.1, 0))
	return n


## A gold marker balloon holding the ring up, with a tether down to the roof below.
func _balloon(c: Vector3, basis: Basis) -> Node3D:
	var n := Node3D.new()
	n.transform = Transform3D(basis, c)
	var gold := _mat("balloon", Color("#f0c050"), Color("#6a4208"), 0.35, 0.2, 0.55)
	var band := _mat("band", Color("#b8322a"))
	var cord := _mat("cord", Color("#3a3026"))
	var top := RING_R + 5.8
	_part(n, _sphere(3.4, 8.4), gold, Vector3(0, top, 0))
	_part(n, _sphere(3.48, 1.3), band, Vector3(0, top + 0.4, 0))
	_part(n, _cyl(1.3, 0.45, 1.3), gold, Vector3(0, top - 4.5, 0))
	var neck := Vector3(0, top - 5.15, 0)
	for s: float in [-1.0, 1.0]:
		var a := deg_to_rad(38.0)
		_line(n, neck, Vector3(s * RING_R * sin(a), RING_R * cos(a), 0), 0.05, cord)
	var gy := maxf(level.ground(c.x, c.z), 0.0)
	var drop := c.y - RING_R - gy
	if drop > 1.0:
		_line(n, Vector3(0, -RING_R, 0), Vector3(0, -RING_R - drop, 0), 0.06, cord)
	return n


## A beacon lamp hung over the ring, glowing through the fog.
func _lamp(c: Vector3, basis: Basis) -> Node3D:
	var n := Node3D.new()
	n.transform = Transform3D(basis, c)
	var iron := _mat("iron", Color("#2a2622"))
	var glass := _mat("lampglass", Color("#ffe2a0"), Color("#ffb030"), 3.0)
	var y := RING_R + 1.7
	_line(n, Vector3(0, RING_R, 0), Vector3(0, y - 0.9, 0), 0.07, iron)
	_part(n, _box(Vector3(1.3, 0.2, 1.3)), iron, Vector3(0, y - 0.9, 0))
	_part(n, _box(Vector3(1.0, 1.5, 1.0)), glass, Vector3(0, y, 0))
	_part(n, _cyl(0.0, 0.95, 0.7, 4), iron, Vector3(0, y + 1.1, 0))
	var g := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(9, 9)
	g.mesh = q
	g.material_override = _glow_mat()
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.position = Vector3(0, y, 0)
	n.add_child(g)
	n.set_meta("glow", g)
	return n


# ---------------------------------------------------------------- the clue
## O Corvo's launch, adrift and listing, a black pennant on its stern. Placed where the chapter says if
## the flight passes there late enough; otherwise on open water beside the line near the end of the flight.
func _build_launch(pr: Dictionary) -> void:
	clue_label = str(pr.get("label", "THERE!"))
	var lo := S.d0 + S.dur * Session.SPEED * 0.4
	var hi := S.d0 + S.dur * Session.SPEED - 150.0
	var want := Vector2(float(pr.get("x", 0.0)), float(pr.get("z", 0.0)))
	var ry := float(pr.get("ry", 0.0))
	var d_pass := _pass_d(want, lo, hi)
	if d_pass < 0.0:
		var f := _fallback(lo, hi)
		if f == Vector4.ZERO:
			return
		want = Vector2(f.x, f.y)
		ry = f.z
		d_pass = f.w
	clue_xz = want
	clue_from = maxf(0.0, (d_pass - REVEAL_AHEAD - S.d0) / Session.SPEED)
	clue = Node3D.new()
	clue.position = Vector3(want.x, -0.15, want.y)
	clue.rotation.y = ry
	clue.scale = Vector3.ONE * 1.8   # a little larger than life, so it reads from the air
	clue.visible = false
	add_child(clue)
	var hull := MeshInstance3D.new()
	hull.mesh = level._boat_mesh("motor", int(pr.get("ci", 0)))
	hull.material_override = _hull_mat()
	hull.rotation = Vector3(0.05, 0.0, 0.14)     # listing, nobody aboard
	clue.add_child(hull)
	var iron := _mat("iron", Color("#2a2622"))
	_line(hull, Vector3(0, 0.9, 3.7), Vector3(0, 3.6, 3.7), 0.05, iron)
	var flag := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(2.2, 1.2)
	flag.mesh = fq
	flag.material_override = _flag_mat()
	flag.rotation.y = PI / 2
	flag.position = Vector3(0, 3.0, 4.8)
	hull.add_child(flag)
	clue.set_meta("flag", flag)


## The distance along the flight at which the line passes `xz`, within [lo, hi], or -1.
func _pass_d(xz: Vector2, lo: float, hi: float) -> float:
	var best := -1.0
	var bd := 1e12
	var i := 0
	while i < level.ns:
		var q := Vector2(level.rx[i], level.rz[i])
		var dd := q.distance_squared_to(xz)
		if dd < bd:
			bd = dd
			best = i * level.step
		i += 2
	if best < 0.0 or bd > 400.0 * 400.0:
		return -1.0
	var d := best + ceilf((lo - best) / level.length) * level.length
	return d if d <= hi else -1.0


## Open water 70 m off the line, as late in the flight as possible: Vector4(x, z, ry, d), or zero.
func _fallback(lo: float, hi: float) -> Vector4:
	var d := hi - 150.0
	while d > lo:
		var p := level.path_at(d)
		var fwd := Vector2(sin(p.z), -cos(p.z))
		var side := Vector2(cos(p.z), sin(p.z))
		for s: float in [1.0, -1.0]:
			var q := Vector2(p.x, p.y) + side * s * 70.0
			if level.ground(q.x, q.y) < -2.5 and level.ground(q.x + fwd.x * 12, q.y + fwd.y * 12) < -2.5 \
					and level.ground(q.x - fwd.x * 12, q.y - fwd.y * 12) < -2.5:
				return Vector4(q.x, q.y, -p.z + 0.7, d)
		d -= 30.0
	return Vector4.ZERO


func _update_clue(dist: float, now: float) -> void:
	if not clue.visible:
		if S.t >= clue_from:
			clue.visible = true
		return
	clue.position.y = -0.15 + sin(now * 0.9) * 0.12
	var flag: Node3D = clue.get_meta("flag")
	flag.rotation.x = sin(now * 4.0) * 0.12
	if not clue_seen:
		var p := level.path_at(dist)
		if Vector2(p.x, p.y).distance_to(clue_xz) < SPOT_RANGE:
			clue_seen = true
			spotted.emit(clue_label)


# ---------------------------------------------------------------- pieces
func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m


## A thin rod from a to b (local to parent), from a shared unit cylinder.
func _line(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> void:
	var v := b - a
	var len := v.length()
	if len < 0.01:
		return
	var y := v / len
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := y.cross(ref).normalized()
	var z := x.cross(y).normalized()
	var m := MeshInstance3D.new()
	m.mesh = _cyl(r, r, 1.0, 6)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.transform = Transform3D(Basis(x, y * len, z), (a + b) * 0.5)
	parent.add_child(m)


func _cyl(top: float, bottom: float, h: float, seg := 12) -> CylinderMesh:
	var key := "c|%s|%s|%s|%d" % [top, bottom, h, seg]
	if not _meshes.has(key):
		var c := CylinderMesh.new()
		c.top_radius = top
		c.bottom_radius = bottom
		c.height = h
		c.radial_segments = seg
		c.rings = 1
		_meshes[key] = c
	return _meshes[key]


func _sphere(r: float, h: float) -> SphereMesh:
	var key := "s|%s|%s" % [r, h]
	if not _meshes.has(key):
		var s := SphereMesh.new()
		s.radius = r
		s.height = h
		s.radial_segments = 20
		s.rings = 10
		_meshes[key] = s
	return _meshes[key]


func _box(size: Vector3) -> BoxMesh:
	var key := "b|%s" % size
	if not _meshes.has(key):
		var b := BoxMesh.new()
		b.size = size
		_meshes[key] = b
	return _meshes[key]


func _mat(key: String, col: Color, emit := Color.BLACK, energy := 0.0, metal := 0.0, rough := 0.8) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.metallic = metal
		m.roughness = rough
		if energy > 0.0:
			m.emission_enabled = true
			m.emission = emit
			m.emission_energy_multiplier = energy
		_mats[key] = m
	return _mats[key]


func _hull_mat() -> StandardMaterial3D:
	if not _mats.has("hull"):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.albedo_color = Color(0.72, 0.68, 0.64)   # weathered
		m.roughness = 0.9
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats["hull"] = m
	return _mats["hull"]


func _flag_mat() -> StandardMaterial3D:
	if not _mats.has("flag"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("#141214")
		m.roughness = 1.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats["flag"] = m
	return _mats["flag"]


func _glow_mat() -> StandardMaterial3D:
	if not _mats.has("glow"):
		if _glow_tex == null:
			var g := Gradient.new()
			g.set_color(0, Color(1.0, 0.8, 0.45, 0.9))
			g.set_color(1, Color(1.0, 0.6, 0.2, 0.0))
			var t := GradientTexture2D.new()
			t.gradient = g
			t.fill = GradientTexture2D.FILL_RADIAL
			t.fill_from = Vector2(0.5, 0.5)
			t.fill_to = Vector2(1.0, 0.5)
			t.width = 64
			t.height = 64
			_glow_tex = t
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.disable_fog = true
		m.albedo_texture = _glow_tex
		_mats["glow"] = m
	return _mats["glow"]
