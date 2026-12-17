class_name Level
extends Node3D
## Builds a city level from the baked data (tools/bake_city.py) and answers
## "where is the flight line at distance d" for the game.

const DATA_DIR := "res://data/"
const MODELS := "res://assets/models/"
const TILE_X := 50
const TILE_Z := 60

var info: Dictionary
var step := 5.0
var length := 1.0
var ns := 0
var rx: PackedFloat32Array
var rz: PackedFloat32Array
var rh: PackedFloat32Array
var rb: PackedFloat32Array
var sights: Array = []
var bridges: Array = []
var top_alt := 0.0

var hd := true
var heights: PackedFloat32Array   # terrain grid, row-major nz x nx
var _tnx := 0
var _tnz := 0
var sun: DirectionalLight3D
var env: Environment
var water: MeshInstance3D
var _model_cache := {}
var sky_mat: ShaderMaterial
var water_mat: ShaderMaterial
var building_mats: Array[ShaderMaterial] = []
var terrain_mat: ShaderMaterial
var clouds: Array[Sprite3D] = []
var look: Dictionary = {}
var _anchors: Array = []
var boats: Array = []          # {node, mv, ph, amp, len, stop, puffs}
var _boat_lights: Array[MeshInstance3D] = []
var _boat_storm := 1.0
static var _boat_data: Dictionary = {}
static var _boat_meshes: Dictionary = {}


func load_data(city := "newyork") -> void:
	var f := FileAccess.open(DATA_DIR + city + "_level.json", FileAccess.READ)
	info = JSON.parse_string(f.get_as_text())
	step = info.step
	length = info.len
	rx = PackedFloat32Array(info.route_x)
	rz = PackedFloat32Array(info.route_z)
	rh = PackedFloat32Array(info.route_h)
	rb = PackedFloat32Array(info.route_b)
	ns = rx.size()
	for v in rb:
		top_alt = maxf(top_alt, v)
	sights = info.sights
	bridges = info.bridges


# ---------------------------------------------------------------- the flight line
func wrap_d(d: float) -> float:
	return fposmod(d, length)


## Position and heading on the loop: Vector3(x, z, heading).
func path_at(d: float) -> Vector3:
	var f := wrap_d(d) / step
	var i := int(f) % ns
	var j := (i + 1) % ns
	var k := f - floorf(f)
	var dh := rh[j] - rh[i]
	if dh > PI:
		dh -= TAU
	elif dh < -PI:
		dh += TAU
	return Vector3(lerpf(rx[i], rx[j], k), lerpf(rz[i], rz[j], k), rh[i] + dh * k)


## Height of the floor of the sky (the "ground" the cadence altitude sits on).
func base_at(d: float) -> float:
	var f := wrap_d(d) / step
	var i := int(f) % ns
	return lerpf(rb[i], rb[(i + 1) % ns], f - floorf(f))


## Terrain height at (x, z), bilinear over the baked grid (water bed is below 0).
func ground(x: float, z: float) -> float:
	var t: Dictionary = info.terrain
	var fx := clampf((x - float(t.x0)) / float(t.dx), 0.0, _tnx - 1.001)
	var fz := clampf((z - float(t.z0)) / float(t.dz), 0.0, _tnz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var u := fx - i
	var v := fz - j
	var a := heights[j * _tnx + i]
	var b := heights[j * _tnx + i + 1]
	var c := heights[(j + 1) * _tnx + i]
	var d := heights[(j + 1) * _tnx + i + 1]
	return lerpf(lerpf(a, b, u), lerpf(c, d, u), v)


func ground_at_d(d: float) -> float:
	var p := path_at(d)
	return ground(p.x, p.y)


## A flight about as long as asked, ending where the loop runs low over water so the landing is a
## gentle splash-down (HD REAL.mins, minus the field and strip checks the bigger maps need).
func flight_minutes(mins: float, d0: float) -> float:
	var speed := 34.0
	var tg := mins * 60.0 * speed
	var bd := tg
	var bs := 1e9
	var d := tg * 0.6
	while d <= tg * 1.5:
		var e := d0 + d
		var g := ground_at_d(e + 20)
		var g2 := ground_at_d(e - 120)
		var g3 := ground_at_d(e + 200)
		var sc := (base_at(e) - maxf(0, g)) + (base_at(e - 120) - maxf(0, g2)) * 0.5 + absf(maxf(0, g3) - maxf(0, g)) * 0.8 \
			+ (0.0 if g < -1 else 60.0) + absf(d - tg) * 0.1
		if sc < bs:
			var dv := 0.0
			var o := 0.0
			while o <= 340:
				var gg := ground_at_d(e + 20 + o)
				if maxf(0, g) > 0.6 or gg > 0.6:
					dv = maxf(dv, absf(maxf(0, gg) - maxf(0, g)))
				o += 40
			if dv > 1.6:
				sc += 5000
			if sc < bs:
				bs = sc
				bd = d
		d += 15
	return bd / speed / 60.0


# ---------------------------------------------------------------- building
func build(high_quality: bool) -> void:
	hd = high_quality
	_build_environment()
	_build_terrain()
	_build_water()
	_build_ponds()
	_build_meet()
	_build_rio()
	_build_prims()
	_build_boats()
	_build_landmarks()
	_build_clouds()
	apply_look("day")


## Day, dawn, dusk, night or storm (HD applyLook + worldReset): sky, sun or moon, light, haze,
## clouds, water, and lit windows at night.
func apply_look(key: String) -> void:
	look = Looks.get_look(key)
	var L := look
	var sky_c: Array = L.get("sky", info.sky)
	var fog_c := Color(L.get("fog", info.fog))
	var night: bool = L.get("night", false)
	for bl in _boat_lights:
		bl.visible = night
	_boat_storm = 2.2 if L.get("storm", false) else 1.0
	var storm: bool = L.get("storm", false)
	var top := Color(sky_c[0])
	var hor := Color(sky_c[1])
	if not night and not storm:
		# a deeper day sky: the creamy horizon leans towards the zenith blue, the haze stays a touch darker
		top = top.darkened(0.08)
		hor = hor.lerp(top, 0.42).darkened(0.05)
		fog_c = fog_c.lerp(top, 0.25).darkened(0.1)
	# the haze sits between the horizon sky and the city's own haze colour
	var haze := hor.lerp(fog_c, 0.6)
	sky_mat.set_shader_parameter("top_col", top)
	sky_mat.set_shader_parameter("hor_col", hor.lerp(haze, 0.35))
	sky_mat.set_shader_parameter("ground_col", haze)
	sky_mat.set_shader_parameter("curve", 0.5 if (night or storm) else 0.25)
	sky_mat.set_shader_parameter("stars", 1.0 if night else 0.0)
	sky_mat.set_shader_parameter("sun_col", Color(L.col))
	sky_mat.set_shader_parameter("sun_size", 0.03 if L.get("moon", false) else 0.025)
	sky_mat.set_shader_parameter("glow", 0.0 if storm else (0.15 if night else 0.35))
	# the light: the sun by day, the moon at night
	var el := deg_to_rad(float(L.el))
	var dir := Vector3(L.az[0] * cos(el), sin(el), L.az[1] * cos(el)).normalized()
	if L.get("moon", false):
		dir = Vector3(1500, 900, -3000).normalized()
	if dir.y < 0.12:
		dir.y = 0.12
		dir = dir.normalized()
	sun.transform = Transform3D(Basis.looking_at(-dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)
	sun.light_color = Color(L.col)
	sun.light_energy = float(L.sun) * float(L.exp) * 0.9
	if night:
		# the night sky is too dark to light the scene from: use the moonlit blue instead
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(L.cloud[0])
		env.ambient_light_energy = 0.85
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = float(L.hemi) * 1.15
	env.tonemap_exposure = 0.82 if key == "day" else (1.15 if night else 0.9)
	env.fog_light_color = fog_c.lerp(hor, 0.4)
	var far := float(info.fog_far)
	env.fog_depth_begin = far * 0.3
	env.fog_depth_end = far
	# the sky keeps its own colours; the haze only softens the horizon band (sky shader)
	env.fog_sky_affect = 0.15 if night else 0.0
	# clouds take the look's two cloud colours
	var c0 := Color(L.cloud[0])
	var c1 := Color(L.cloud[1])
	for c in clouds:
		var k: float = c.get_meta("shade")
		c.modulate = Color(c0.lerp(c1, k * 0.7), 0.9 if storm else 0.85)
		c.pixel_size = (3.0 if storm else 2.0) + k * 2.5
	# water
	var wc := Color(info.water)
	var wk := 0.3 if night else (0.6 if storm else 1.0)
	water_mat.set_shader_parameter("deep", Color(wc.darkened(0.45) * wk, 1.0))
	water_mat.set_shader_parameter("shallow", Color(wc.darkened(0.25) * wk, 1.0))
	water_mat.set_shader_parameter("sheen", Color(hor) * (0.35 if night else 0.0))
	for m in building_mats:
		m.set_shader_parameter("night", 1.0 if night else 0.0)


## Places for searchlights: solid, flat ground beside the loop (HD REAL.anchors, along-the-shore part).
func anchors() -> Array:
	if not _anchors.is_empty():
		return _anchors
	var d := 0.0
	while d < length:
		var p := path_at(d)
		for o: float in [200.0, -200.0, 320.0, -320.0, 450.0, -450.0]:
			var px := p.x + cos(p.z) * o
			var pz := p.y + sin(p.z) * o
			var g := ground(px, pz)
			if g > 1 and absf(g - ground(px + 12, pz + 12)) < 4:
				if not _anchors.any(func(q): return Vector2(q.x - px, q.z - pz).length() < 500):
					_anchors.append({"x": px, "z": pz, "y": g})
				break
		d += 700
	return _anchors


func set_quality(high_quality: bool) -> void:
	hd = high_quality
	sun.shadow_enabled = hd
	env.glow_enabled = hd
	get_viewport().scaling_3d_scale = 1.0 if hd else 0.75
	get_viewport().msaa_3d = Viewport.MSAA_2X if hd else Viewport.MSAA_DISABLED


func _build_environment() -> void:
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(info.fog)
	env.fog_depth_begin = 250.0
	env.fog_depth_end = float(info.fog_far)
	env.fog_depth_curve = 1.4
	env.fog_density = 1.0
	env.fog_sky_affect = 0.25
	env.glow_enabled = hd
	env.glow_intensity = 0.5
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.15
	sun.rotation = Vector3(deg_to_rad(-52), deg_to_rad(-140), 0)
	sun.shadow_enabled = hd
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 420.0
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.5
	add_child(sun)


func _build_terrain() -> void:
	var t: Dictionary = info.terrain
	var nx: int = t.nx
	var nz: int = t.nz
	var n := nx * nz
	# the bake stores heights (float32) and colours (RGBA8); positions follow the grid, normals come from the heights
	var bytes := FileAccess.get_file_as_bytes(DATA_DIR + info.city + "_terrain.bin")
	heights = bytes.slice(0, n * 4).to_float32_array()
	_tnx = nx
	_tnz = nz
	var x0: float = t.x0
	var z0: float = t.z0
	var dx: float = t.dx
	var dz: float = t.dz
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	pos.resize(n)
	nrm.resize(n)
	col.resize(n)
	for j in nz:
		var jm := maxi(j - 1, 0) * nx
		var jp := mini(j + 1, nz - 1) * nx
		var row := j * nx
		for i in nx:
			var k := row + i
			pos[k] = Vector3(x0 + i * dx, heights[k], z0 + j * dz)
			var gx := (heights[row + mini(i + 1, nx - 1)] - heights[row + maxi(i - 1, 0)]) / (2.0 * dx)
			var gz := (heights[jp + i] - heights[jm + i]) / (2.0 * dz)
			nrm[k] = Vector3(-gx, 1.0, -gz).normalized()
			var o := n * 4 + k * 4
			col[k] = Color(bytes[o] / 255.0, bytes[o + 1] / 255.0, bytes[o + 2] / 255.0, bytes[o + 3] / 255.0)

	var mat := ShaderMaterial.new()
	terrain_mat = mat
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("paving", load("res://assets/textures/%s.jpg" % info.get("tbase", "paving")))
	mat.set_shader_parameter("park", load("res://assets/textures/%s.jpg" % info.get("park_tex", "park")))
	mat.set_shader_parameter("street", load("res://assets/textures/%s.jpg" % info.get("tstreet", info.get("tbase", "paving"))))
	mat.set_shader_parameter("tile_m", Vector3(info.get("tbase_m", 22.0), info.get("tstreet_m", 22.0), 16.0))
	var sm_path := "res://assets/ground/%s_street.png" % info.city
	if ResourceLoader.exists(sm_path):
		mat.set_shader_parameter("street_mask", load(sm_path))
	if info.has("ground") and ResourceLoader.exists("res://assets/ground/%s.png" % info.city):
		var g: Dictionary = info.ground
		mat.set_shader_parameter("ground_map", load("res://assets/ground/%s.png" % info.city))
		mat.set_shader_parameter("ground_rect", Vector4(g.x0, g.z0, g.w, g.h))

	# one index pattern shared by every tile; tiles let the camera cull what it can't see
	var idx := PackedInt32Array()
	var w := TILE_X + 1
	for j in TILE_Z:
		for i in TILE_X:
			var a := j * w + i
			idx.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
	var tx := (nx - 1) / TILE_X
	var tz := (nz - 1) / TILE_Z
	for tj in tz:
		for ti in tx:
			var v := PackedVector3Array()
			var nn := PackedVector3Array()
			var cc := PackedColorArray()
			var uv := PackedVector2Array()
			for j in TILE_Z + 1:
				var row := (tj * TILE_Z + j) * nx + ti * TILE_X
				v.append_array(pos.slice(row, row + w))
				nn.append_array(nrm.slice(row, row + w))
				cc.append_array(col.slice(row, row + w))
			uv.resize(cc.size())
			for k in cc.size():
				uv[k] = Vector2(cc[k].a, 0.0)
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_NORMAL] = nn
			arr[Mesh.ARRAY_COLOR] = cc
			arr[Mesh.ARRAY_TEX_UV] = uv
			arr[Mesh.ARRAY_INDEX] = idx
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			m.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = m
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)


## Real buildings from OpenStreetMap (data/osm/<city>_<n>.res, ~500 m chunks) and the canals the coarse
## coastline misses. Chunks beyond the haze are not drawn.
func _build_osm(omat: ShaderMaterial) -> void:
	if not info.has("osm"):
		return
	for c in info.osm.chunks:
		var path := "res://data/osm/%s.res" % String(c.file).get_basename()
		if not ResourceLoader.exists(path):
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = load(path)
		mi.material_override = omat
		mi.visibility_range_end = 3200.0
		mi.visibility_range_end_margin = 300.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		add_child(mi)
	if info.osm.get("land"):
		var lpath := "res://data/osm/%s_land.res" % info.city
		if ResourceLoader.exists(lpath):
			var ld := MeshInstance3D.new()
			ld.mesh = load(lpath)
			ld.material_override = terrain_mat
			ld.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(ld)
	if info.osm.get("water"):
		var wpath := "res://data/osm/%s_water.res" % info.city
		if ResourceLoader.exists(wpath):
			var w := MeshInstance3D.new()
			w.mesh = load(wpath)
			w.material_override = water_mat
			w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(w)


## Manaus: the golden-brown Solimões runs beside the black Rio Negro, a soft wavering seam laid over the water.
## Rio: the Sugarloaf and Urca, granite domes lathed round their axes (HD.dome), and the cable car's spans.
func _build_rio() -> void:
	if info.has("domes"):
		var vn := FastNoiseLite.new()
		vn.noise_type = FastNoiseLite.TYPE_VALUE_CUBIC
		vn.frequency = 1.0
		var veg := Color(0x35532aff)
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = 0.9
		for D in info.domes:
			var R: float = D.R
			var H: float = D.H
			var y0b := -22.0
			var T := H - y0b
			var seed: float = D.seed
			var NA := 72
			var NP := 36
			var pos := []
			for i in NP + 1:
				var t := float(i) / NP
				var rr := maxf(0.01, pow(maxf(0.0, 1.0 - pow(t, 1.8)), 0.55))
				var row := []
				for k in NA + 1:
					var a := TAU * k / NA
					var st := vn.get_noise_2d(cos(a) * 3 + seed, t * 2.2) * .5 + (vn.get_noise_2d(a * 14 + seed, t * 9) * .5) * .12 \
						+ (vn.get_noise_2d(sin(a) * 6, t * 4 + seed) * .5) * .25
					var r2 := rr * (1.0 + st * .2)
					var y := t * T + y0b
					var x := cos(a) * r2 * R * float(D.sx) + float(D.lean) * R * pow(maxf(0.0, y) / H, 2)
					var z := sin(a) * r2 * R * float(D.sz)
					row.append(Vector3(x, y, z))
				pos.append(row)
			var st2 := SurfaceTool.new()
			st2.begin(Mesh.PRIMITIVE_TRIANGLES)
			for i in NP:
				for k in NA:
					var q := [pos[i][k], pos[i][k + 1], pos[i + 1][k + 1], pos[i + 1][k]]
					var uvs := [Vector2(k * 24.0 / NA, i * 10.0 / NP), Vector2((k + 1) * 24.0 / NA, i * 10.0 / NP),
						Vector2((k + 1) * 24.0 / NA, (i + 1) * 10.0 / NP), Vector2(k * 24.0 / NA, (i + 1) * 10.0 / NP)]
					for tri in [[0, 1, 2], [0, 2, 3]]:
						for j in tri:
							var p: Vector3 = q[j]
							st2.set_uv(uvs[j])
							st2.set_color(Color.WHITE)
							st2.add_vertex(p)
			st2.generate_normals()
			var arr := st2.commit_to_arrays()
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var cs := PackedColorArray()
			cs.resize(vs.size())
			for i in vs.size():
				var p := vs[i]
				var ny := ns[i].y
				var v := vn.get_noise_2d(p.x * .05, p.y * .12) * .5 + .5
				# pale grey granite, streaked darker down the steep faces, scrub only on the gentler shoulders
				var c := Color(.43 + v * .12, .41 + v * .1, .38 + v * .09)
				if ny < .35:
					c *= .62 + .7 * absf(vn.get_noise_2d(atan2(p.z, p.x) * 22, p.y * .03)) * 2
				var g := maxf(smoothstep(.72, .9, ny) * smoothstep(H * .3, H * .65, p.y), smoothstep(H * .1, 0.0, p.y) * .9)
				c = c.lerp(veg, clampf(g + vn.get_noise_2d(p.x * .06, p.z * .06) * .2, 0, 1))
				c.a = 1.0
				cs[i] = c
			arr[Mesh.ARRAY_COLOR] = cs
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var mi := MeshInstance3D.new()
			mi.mesh = m
			mi.material_override = mat
			mi.position = Vector3(D.x, 0, D.z)
			add_child(mi)
	if info.has("cables"):
		var cm := StandardMaterial3D.new()
		cm.albedo_color = Color(0x1d1a18ff)
		var car_m := StandardMaterial3D.new()
		car_m.albedo_color = Color(0x9a3a26ff)
		for C in info.cables:
			var a := Vector3(C[0][0], C[0][1], C[0][2])
			var b := Vector3(C[1][0], C[1][1], C[1][2])
			var pts := []
			for i in 25:
				var t := i / 24.0
				pts.append(a.lerp(b, t) - Vector3(0, 48.0 * t * (1 - t), 0))
			# the two steel ropes as one tube each (a continuous line, not separate rods)
			for side in [-1.2, 1.2]:
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				for i in 24:
					var p0: Vector3 = pts[i]
					var p1: Vector3 = pts[i + 1]
					var dirv := (p1 - p0).normalized()
					var sidev := dirv.cross(Vector3.UP).normalized()
					var upv := sidev.cross(dirv).normalized()
					var off: Vector3 = sidev * float(side)
					var r := 0.45
					var ring := [upv * r, sidev * r, -upv * r, -sidev * r]
					for k in 4:
						var a0: Vector3 = p0 + off + ring[k]
						var a1: Vector3 = p0 + off + ring[(k + 1) % 4]
						var b0: Vector3 = p1 + off + ring[k]
						var b1: Vector3 = p1 + off + ring[(k + 1) % 4]
						for q in [a0, b0, b1, a0, b1, a1]:
							st.add_vertex(q)
				st.generate_normals()
				var rope := MeshInstance3D.new()
				rope.mesh = st.commit()
				rope.material_override = cm
				cm.cull_mode = BaseMaterial3D.CULL_DISABLED
				add_child(rope)
			var car := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(4.5, 3.2, 3.2)
			car.mesh = bm
			car.material_override = car_m
			var cp: Vector3 = pts[9]
			car.position = cp - Vector3(0, 5.5, 0)
			car.rotation.y = atan2(-(b - a).z, (b - a).x)
			add_child(car)
			var hanger := MeshInstance3D.new()
			var hb := BoxMesh.new()
			hb.size = Vector3(0.3, 3.6, 0.3)
			hanger.mesh = hb
			hanger.material_override = cm
			hanger.position = cp - Vector3(0, 2.0, 0)
			add_child(hanger)


# ---------------------------------------------------------------- boats (HD boats: hulls, wakes, smoke, bob)
const BOAT_MODELS := {"gondola": ["gondola_m", 11.0, -PI / 2, 0.15], "vaporetto": ["vaporetto_m", 23.0, PI / 2, 0.6]}
const BOAT_LEN := {"fishing": 8.0, "sail": 9.0, "saveiro": 12.0, "felucca": 10.0, "gondola": 11.0, "motor": 9.0, "vaporetto": 23.0,
	"bateau": 30.0, "peniche": 38.0, "barge": 26.0, "tug": 28.0, "ferry": 90.0, "fragata": 20.0, "gaiola": 26.0, "liner": 110.0}


func _boat_mesh(t: String, ci: int, lights := false) -> ArrayMesh:
	var key := "%s|%d|%s" % [t, ci, lights]
	if _boat_meshes.has(key):
		return _boat_meshes[key]
	if _boat_data.is_empty():
		_boat_data = JSON.parse_string(FileAccess.get_file_as_string(DATA_DIR + "boats.json"))
	var vars: Array = _boat_data[t]
	var d: Dictionary = vars[ci % vars.size()]
	var p: Array = d.lp if lights else d.p
	if p.is_empty():
		_boat_meshes[key] = null
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c: Array = d.c
	for i in p.size() / 3:
		if lights:
			st.set_color(Color(1.0, 0.85, 0.56))
		else:
			st.set_color(Color(c[i * 3], c[i * 3 + 1], c[i * 3 + 2]))
		st.add_vertex(Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]))
	st.generate_normals()
	var m := st.commit()
	_boat_meshes[key] = m
	return m


## Two foam lines spreading back from the stern and a crescent at the bow (HD wakeGeo).
func _wake_mesh(len: float) -> ArrayMesh:
	var key := "wake|%d" % roundi(len)
	if _boat_meshes.has(key):
		return _boat_meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var add := func(v: Vector3, f: float):
		st.set_color(Color(1, 1, 1, f * 0.42))
		st.add_vertex(v)
	for sd in [-1.0, 1.0]:
		for i in 10:
			var a := i / 10.0
			var b := (i + 1) / 10.0
			var za := len * .45 + a * len * 2.4
			var zb := len * .45 + b * len * 2.4
			var xa: float = sd * (len * .12 + a * len * .6)
			var xb: float = sd * (len * .12 + b * len * .6)
			var w := .9 + a * 2
			var fa := 1.0 - a
			var fb := 1.0 - b
			add.call(Vector3(xa, 0, za), fa); add.call(Vector3(xb + sd * w, 0, zb), fb); add.call(Vector3(xb, 0, zb), fb)
			add.call(Vector3(xa, 0, za), fa); add.call(Vector3(xa + sd * w, 0, za), fa); add.call(Vector3(xb + sd * w, 0, zb), fb)
	for i in 8:
		var a := -1.0 + i / 4.0
		var b := -1.0 + (i + 1) / 4.0
		var r := len * .09
		add.call(Vector3(0, 0, -len * .48), 1.0)
		add.call(Vector3(sin(b) * r * 2.2, 0, -len * .48 + cos(b) * r), .6)
		add.call(Vector3(sin(a) * r * 2.2, 0, -len * .48 + cos(a) * r), .6)
	var m := st.commit()
	_boat_meshes[key] = m
	return m


func _build_boats() -> void:
	boats.clear()
	_boat_lights.clear()
	var list: Array = info.get("boats", [])
	if list.is_empty():
		return
	var bmat := StandardMaterial3D.new()
	bmat.vertex_color_use_as_albedo = true
	bmat.vertex_color_is_srgb = true
	bmat.roughness = 0.85
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.albedo_color = Color(1.0, 0.85, 0.56)
	var wmat := StandardMaterial3D.new()
	wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wmat.vertex_color_use_as_albedo = true
	wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	wmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	pmat.albedo_texture = _cloud_texture()
	pmat.albedo_color = Color(0.6, 0.6, 0.6, 0.45)
	pmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	# keep hulls apart: the bake scatters them without a spacing check
	var kept: Array = []
	for o in list:
		var Lo: float = BOAT_LEN.get(String(o.t), 10.0)
		var ok := true
		for q in kept:
			var Lq: float = BOAT_LEN.get(String(q.t), 10.0)
			if Vector2(float(o.x) - float(q.x), float(o.z) - float(q.z)).length() < (Lo + Lq) * 0.5 + 12.0:
				ok = false
				break
		if ok:
			kept.append(o)
	for o in kept:
		var t: String = o.t
		var node := Node3D.new()
		node.position = Vector3(o.x, 0, o.z)
		node.rotation = Vector3(0, o.ry, 0)
		node.rotation_order = EULER_ORDER_YXZ
		add_child(node)
		if BOAT_MODELS.has(t):
			var MB: Array = BOAT_MODELS[t]
			var inst := _model(MB[0]).instantiate() as Node3D
			var b := scene_aabb(inst)
			var sc: float = MB[1] / b.size.x
			var a: float = MB[2]
			var cx := -(b.position.x + b.size.x * .5) * sc
			var cz := -(b.position.z + b.size.z * .5) * sc
			inst.scale = Vector3.ONE * sc
			inst.rotation.y = a
			inst.position = Vector3(cos(a) * cx + sin(a) * cz, -b.position.y * sc - float(MB[3]), -sin(a) * cx + cos(a) * cz)
			node.add_child(inst)
			if t == "gondola":
				_add_gondolier(node, bmat)
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = _boat_mesh(t, int(o.ci))
			mi.material_override = bmat
			node.add_child(mi)
			var lm := _boat_mesh(t, int(o.ci), true)
			if lm:
				var li := MeshInstance3D.new()
				li.mesh = lm
				li.material_override = lmat
				li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				li.visible = false
				node.add_child(li)
				_boat_lights.append(li)
		var L: float = BOAT_LEN.get(t, 10.0)
		var mv = o.get("mv", null)
		var wake: MeshInstance3D = null
		if mv != null and t != "gondola":
			# the wake lies flat on the water, apart from the hull's bob and roll
			wake = MeshInstance3D.new()
			wake.mesh = _wake_mesh(L)
			wake.material_override = wmat
			wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wake.position = Vector3(o.x, 0.12, o.z)
			wake.rotation.y = o.ry
			add_child(wake)
		var puffs := []
		if _boat_data.has(t):
			for f in _boat_data[t][0].f:
				for k in 5:
					var sp := MeshInstance3D.new()
					sp.mesh = quad
					sp.material_override = pmat.duplicate()
					sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					sp.set_meta("f", Vector3(f[0], f[1], f[2]))
					sp.set_meta("k", k)
					node.add_child(sp)
					puffs.append(sp)
		var amp := 0.12 if t in ["liner", "ferry"] else (0.08 if t == "gondola" else 0.22)
		boats.append({"node": node, "mv": (mv.duplicate() if mv != null else null), "ph": absf(sin(float(o.x) * .37 + float(o.z) * .11)) * 6.3,
			"amp": amp, "len": L, "stop": false, "puffs": puffs, "wake": wake, "r": float(o.ry), "x": float(o.x), "z": float(o.z),
			"spd": 0.0, "stuck": 0.0})


func _add_gondolier(node: Node3D, mat: Material) -> void:
	var parts := [[Color(0xf2f2f2ff), Vector3(0, .75, 3.9), Vector3(.42, .75, .28)], [Color(0x1a2a5aff), Vector3(0, .4, 3.9), Vector3(.4, .45, .28)],
		[Color(0xe8c8a8ff), Vector3(0, 1.62, 3.9), Vector3(.22, .24, .22)]]
	for pt in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = pt[2]
		mi.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = pt[0]
		mi.material_override = m
		mi.position = pt[1] + Vector3(0, pt[2].y * .5 + .35, 0)
		node.add_child(mi)
	var hat := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = .2
	cy.bottom_radius = .2
	cy.height = .06
	hat.mesh = cy
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0xc8b070ff)
	hat.material_override = hm
	hat.position = Vector3(0, 1.83 + .35, 3.9)
	node.add_child(hat)


## Bob and roll everyone. Boats under way steer along the water itself: probes ahead and to each side
## turn them away from the banks, they keep to the right of boats coming the other way, and they come
## about when the channel ends. A stopped boat lowers its wake.
func _water(x: float, z: float) -> bool:
	return ground(x, z) < -1.5


func _process(dt: float) -> void:
	if boats.is_empty():
		return
	dt = minf(dt, 0.1)
	var t := Time.get_ticks_msec() / 1000.0
	var st := _boat_storm
	for u in boats:
		var n: Node3D = u.node
		var mv = u.mv
		if mv != null and not u.stop:
			var L: float = u.len
			var r: float = u.r
			var fwd := Vector2(-sin(r), -cos(r))
			var look := L * 0.9 + 8.0
			var side := maxf(L * 0.6, 8.0)
			var px: float = u.x
			var pz: float = u.z
			var aF := _water(px + fwd.x * look, pz + fwd.y * look)
			var lv := Vector2(-sin(r + 0.5), -cos(r + 0.5)) * side
			var rv := Vector2(-sin(r - 0.5), -cos(r - 0.5)) * side
			var aL := _water(px + fwd.x * L * 0.5 + lv.x, pz + fwd.y * L * 0.5 + lv.y)
			var aR := _water(px + fwd.x * L * 0.5 + rv.x, pz + fwd.y * L * 0.5 + rv.y)
			var turn := 0.0
			if not aL and aR:
				turn = -1.0
			elif aL and not aR:
				turn = 1.0
			if not aF:
				turn = (turn if turn != 0.0 else (1.0 if aL else -1.0)) * 2.5
			# keep clear of other hulls: slow down and pass to the right
			var want := float(mv.v)
			for w in boats:
				if is_same(w, u):
					continue
				var d := Vector2(float(w.x) - px, float(w.z) - pz)
				var gap := (L + float(w.len)) * 0.5 + 10.0
				if d.length() < gap * 1.6 and d.dot(fwd) > 0.0:
					want *= 0.3
					if turn == 0.0:
						turn = -1.0
			var blocked := not aF and not aL and not aR
			if blocked:
				u.stuck = float(u.stuck) + dt
				want = 0.0
				r += PI * dt * 0.5     # come about slowly
				if float(u.stuck) > 6.0:
					u.stop = true       # boxed in: tie up here
			else:
				u.stuck = 0.0
				r += turn * 0.35 * dt
			u.spd = move_toward(float(u.spd), want, dt * 0.8)
			u.r = r
			fwd = Vector2(-sin(r), -cos(r))
			var nx := px + fwd.x * float(u.spd) * dt
			var nz := pz + fwd.y * float(u.spd) * dt
			if _water(nx, nz):
				u.x = nx
				u.z = nz
			n.position.x = u.x
			n.position.z = u.z
			n.rotation.y = r
		var wk: MeshInstance3D = u.wake
		if wk:
			var moving: bool = not u.stop and float(u.spd) > 0.6
			wk.visible = moving
			if moving:
				wk.position = Vector3(n.position.x, 0.12, n.position.z)
				wk.rotation.y = n.rotation.y
		var ph: float = u.ph
		var amp: float = u.amp
		n.position.y = sin(t * 1.3 + ph) * amp * st
		n.rotation.z = sin(t * .9 + ph * 1.7) * .035 * st * (1.0 if amp > .1 else .4)
		n.rotation.x = sin(t * 1.1 + ph) * .02 * st
		var under_way: bool = mv != null and not u.stop and float(u.spd) > 0.6
		for spr in u.puffs:
			var f: Vector3 = spr.get_meta("f")
			var a := fposmod(t * .32 + float(spr.get_meta("k")) / 5.0 + ph, 1.0)
			spr.position = Vector3(f.x, f.y + a * 9.0, f.z + a * (12.0 if under_way else 3.0))
			var sc := 1.5 + a * 7.0
			spr.scale = Vector3(sc, sc, 1)
			(spr.material_override as StandardMaterial3D).albedo_color.a = (1.0 - a) * .45


func _build_meet() -> void:
	if not info.has("meet"):
		return
	var M: Dictionary = info.meet
	var nx: int = M.nx
	var nz: int = M.nz
	var al := Marshalls.base64_to_raw(M.alpha)
	var x0: float = M.x0
	var z0: float = M.z0
	var dx := (float(M.x1) - x0) / (nx - 1)
	var dz := (float(M.z1) - z0) / (nz - 1)
	var c := Color(M.color)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# only the cells that carry some brown, so the black water elsewhere stays untouched
	for j in nz - 1:
		for i in nx - 1:
			var k := j * nx + i
			if al[k] == 0 and al[k + 1] == 0 and al[k + nx] == 0 and al[k + nx + 1] == 0:
				continue
			for q in [[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]]:
				var kk: int = (j + int(q[1])) * nx + i + int(q[0])
				st.set_color(Color(c.r, c.g, c.b, al[kk] / 255.0))
				st.add_vertex(Vector3(x0 + (i + int(q[0])) * dx, 0.25, z0 + (j + int(q[1])) * dz))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.6
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Park lakes and the Reservoir: smooth flat ovals of the harbour water over the grass, on a stone or earth rim.
func _build_ponds() -> void:
	if not info.has("ponds"):
		return
	var rim_m := StandardMaterial3D.new()
	rim_m.albedo_color = Color("#6f6a5c")
	rim_m.roughness = 0.95
	var stone_m := StandardMaterial3D.new()
	stone_m.albedo_color = Color("#a39d8e")
	stone_m.roughness = 0.9
	for p in info.ponds:
		var rx: float = p.rx
		var rz: float = p.rz
		var basis := Basis(Vector3.UP, float(p.ry))
		var y: float = p.y
		var layers := [[rx + 7.0, rz + 7.0, y + 0.06, stone_m if p.rim else rim_m], [rx, rz, y + 0.14, water_mat]]
		for L in layers:
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 0.3
			c.radial_segments = 64
			c.rings = 1
			var mi := MeshInstance3D.new()
			mi.mesh = c
			mi.material_override = L[3]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.transform = Transform3D(basis.scaled(Vector3(L[0] * 2.0, 1.0, L[1] * 2.0)), Vector3(p.x, L[2] - 0.15, p.z))
			add_child(mi)


func _build_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(16000, 16000)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	for k in ["n1", "n2"]:
		var nt := NoiseTexture2D.new()
		nt.width = 256
		nt.height = 256
		nt.seamless = true
		nt.as_normal_map = true
		nt.bump_strength = 6.0 if k == "n1" else 3.0
		var fn := FastNoiseLite.new()
		fn.seed = 7 if k == "n1" else 13
		fn.frequency = 0.02 if k == "n1" else 0.035
		fn.fractal_octaves = 3
		nt.noise = fn
		mat.set_shader_parameter(k, nt)
	water_mat = mat
	pm.material = mat
	water = MeshInstance3D.new()
	water.mesh = pm
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)


# ---------------------------------------------------------------- city, trees, piers: MultiMeshes from baked buffers
func _build_prims() -> void:
	var bytes := FileAccess.get_file_as_bytes(DATA_DIR + info.city + "_prims.bin")
	var bmat := ShaderMaterial.new()
	bmat.shader = load("res://shaders/building.gdshader")
	bmat.set_shader_parameter("facades", load("res://assets/textures/arrays/facades.jpg"))
	bmat.set_shader_parameter("roofs", load("res://assets/textures/arrays/roofs.jpg"))
	var fcfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/facades.json"))
	var finfo := PackedVector4Array()
	for f in fcfg.facades:
		finfo.append(Vector4(f.tile, f.grid[0], f.grid[1], f.get("win", 0.32)))
	finfo.resize(40)
	var rtile := PackedFloat32Array()
	for r in fcfg.roofs:
		rtile.append(r.tile)
	rtile.resize(8)
	bmat.set_shader_parameter("fac_info", finfo)
	bmat.set_shader_parameter("roof_tile", rtile)
	var fmat := bmat.duplicate() as ShaderMaterial
	# real OSM buildings share the textures and uniforms, with a vertex stage that reads mesh attributes
	var omat := bmat.duplicate() as ShaderMaterial
	omat.shader = load("res://shaders/building_mesh.gdshader")
	fmat.set_shader_parameter("far_fade", 1.0)
	building_mats = [bmat, fmat, omat]
	_build_osm(omat)
	var pmat := ShaderMaterial.new()
	pmat.shader = load("res://shaders/prim.gdshader")

	for p in info.prims:
		var kind: String = p.kind
		var count: int = p.count
		var stride: int = p.stride
		var off: int = p.offset
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = stride == 20
		mm.mesh = Prims.unit(kind)
		mm.instance_count = count
		mm.buffer = bytes.slice(off, off + count * stride * 4).to_float32_array()
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.name = "City_" + kind
		match kind:
			"fbox", "pyr":
				mi.material_override = bmat
			"far":
				mi.material_override = fmat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_:
				mi.material_override = pmat
		if kind in ["trunk", "cone", "ico", "ptrunk"]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


# ---------------------------------------------------------------- landmarks (the HD edition's Meshy models)
func _model(name: String) -> PackedScene:
	if not _model_cache.has(name):
		_model_cache[name] = load(MODELS + name + ".glb")
	return _model_cache[name]


## Bounding box of a model in its own space, through every mesh under it.
static func scene_aabb(n: Node, xf := Transform3D.IDENTITY) -> AABB:
	var box := AABB()
	var first := true
	var stack := [[n, xf]]
	while stack:
		var it: Array = stack.pop_back()
		var node: Node = it[0]
		var t: Transform3D = it[1]
		if node is Node3D:
			t = t * (node as Node3D).transform
		if node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var b := t * (node as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b)
			first = false
		for c in node.get_children():
			stack.append([c, t])
	return box


## Place a model as the HD lmPut() does: centred on (x, z), sitting at y, scaled by height / length / explicit factors.
func put_model(name: String, x: float, z: float, ry: float, o: Dictionary) -> Node3D:
	var inst := _model(name).instantiate() as Node3D
	var b := scene_aabb(inst)
	var sz := b.size
	var s := 1.0
	if o.has("h"):
		s = o.h / sz.y
	elif o.has("len"):
		s = o.len / sz.x
	var sy: float = o.get("sy", s)
	var sxz: float = o.get("sxz", s)
	# exact footprints, as HD lmPut is called with 85/(box width) and the like
	if o.has("fx"):
		sxz = o.fx / sz.x
	if o.has("fxz"):
		sxz = o.fxz / maxf(sz.x, sz.z)
	if o.has("fy"):
		sy = o.fy / sz.y
	var szz: float = o.get("sz", sxz)
	var holder := Node3D.new()
	holder.name = "LM_" + str(o.get("label", name))
	holder.add_child(inst)
	var cx := (b.position.x + sz.x * 0.5) * sxz
	var cz := (b.position.z + sz.z * 0.5) * szz
	var c := cos(ry)
	var sn := sin(ry)
	var y0: float = o.get("y", 0.0)
	holder.transform = Transform3D(Basis(Vector3.UP, ry) * Basis.from_scale(Vector3(sxz, sy, szz)),
		Vector3(x - (cx * c + cz * sn), y0 - b.position.y * sy, z - (-cx * sn + cz * c)))
	add_child(holder)
	if o.has("tint"):
		_tint(inst, Color(o.tint))
	return holder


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


func _build_landmarks() -> void:
	for L in info.landmarks:
		var name: String = L.model
		var x: float = L.x
		var z: float = L.z
		match name:
			"gbr_meshy":
				# one generic bridge for the three East River crossings, main span at its real length (HD fullBR)
				var tmp := _model(name).instantiate()
				var b := scene_aabb(tmp)
				tmp.free()
				var lm := b.size.x
				var sx: float = L.span / (0.404 * lm)
				var span_len := lm * sx
				var ux := cos(float(L.h_dir))
				var uz := sin(float(L.h_dir))
				put_model(name, x - ux * 0.035 * span_len, z - uz * 0.035 * span_len, L.ry,
					{"sxz": sx, "sy": 105.0 / b.size.y, "sz": float(L.width) / b.size.z, "y": L.y, "tint": L.tint, "label": L.bridge})
			"queensboro":
				var tmp := _model(name).instantiate()
				var b := scene_aabb(tmp)
				tmp.free()
				var s: float = L.H / b.size.y
				put_model(name, x, z, L.ry, {"sxz": s, "sy": s, "sz": float(L.width) / b.size.z, "y": L.y, "label": "queensboro"})
			_:
				var o := {"y": L.y, "label": name}
				for k in ["h", "len", "fx", "fxz", "fy"]:
					if L.has(k):
						o[k] = L[k]
				put_model(name, x, z, L.ry, o)
	_shadows_for_models(self)


func _shadows_for_models(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_shadows_for_models(c)


# ---------------------------------------------------------------- clouds: soft billboards high above the loop
func _build_clouds() -> void:
	var tex := _cloud_texture()
	var cx: float = info.geo.X0 + info.geo.W * info.geo.RES * 0.5
	var cz: float = info.geo.Z0 + info.geo.H * info.geo.RES * 0.5
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 31
	for i in 34:
		var a := rnd.randf() * TAU
		var d := 600.0 + rnd.randf() * 5500.0
		var sp := Sprite3D.new()
		sp.texture = tex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false
		sp.transparent = true
		sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		sp.modulate = Color(1, 1, 1, 0.85)
		sp.pixel_size = 2.0 + rnd.randf() * 2.5
		sp.position = Vector3(cx + cos(a) * d, top_alt + 650.0 + rnd.randf() * 500.0, cz + sin(a) * d)
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp.set_meta("shade", rnd.randf())
		add_child(sp)
		clouds.append(sp)


func _cloud_texture() -> ImageTexture:
	var w := 256
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var fn := FastNoiseLite.new()
	fn.frequency = 0.035
	fn.fractal_octaves = 4
	for y in h:
		for x in w:
			var dx := (x - w * 0.5) / (w * 0.5)
			var dy := (y - h * 0.62) / (h * 0.45)
			var fall := clampf(1.0 - (dx * dx + dy * dy * (1.6 if dy > 0 else 1.0)), 0.0, 1.0)
			var nv := fn.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf(fall * 1.6 * (0.55 + nv * 0.7) - 0.25, 0.0, 1.0)
			var shade := 0.88 + 0.12 * clampf(1.0 - dy, 0.0, 1.0)
			img.set_pixel(x, y, Color(shade, shade, shade * 0.98, a))
	return ImageTexture.create_from_image(img)
