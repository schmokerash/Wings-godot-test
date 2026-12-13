class_name Level
extends Node3D
## Builds the New York level from the baked data (tools/bake_newyork.py) and answers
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
			+ (0.0 if g < -1 else 60.0) + absf(d - tg) * 0.03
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
	_build_prims()
	_build_landmarks()
	_build_clouds()


func set_quality(high_quality: bool) -> void:
	hd = high_quality
	sun.shadow_enabled = hd
	env.glow_enabled = hd
	get_viewport().scaling_3d_scale = 1.0 if hd else 0.75
	get_viewport().msaa_3d = Viewport.MSAA_2X if hd else Viewport.MSAA_DISABLED


func _build_environment() -> void:
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(info.sky[0])
	sm.sky_horizon_color = Color(info.sky[1])
	sm.ground_horizon_color = Color(info.fog)
	sm.ground_bottom_color = Color(info.water)
	sm.sun_angle_max = 25.0
	sm.sky_curve = 0.12
	var sky := Sky.new()
	sky.sky_material = sm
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
	var bytes := FileAccess.get_file_as_bytes(DATA_DIR + info.city + "_terrain.bin")
	var pos := bytes.slice(0, n * 12).to_vector3_array()
	heights.resize(n)
	for i in n:
		heights[i] = pos[i].y
	_tnx = nx
	_tnz = nz
	var nrm := bytes.slice(n * 12, n * 24).to_vector3_array()
	var col := bytes.slice(n * 24, n * 40).to_color_array()

	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("paving", load("res://assets/textures/paving.jpg"))
	mat.set_shader_parameter("park", load("res://assets/textures/park.jpg"))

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
	var wc := Color(info.water)
	mat.set_shader_parameter("deep", wc.darkened(0.45))
	mat.set_shader_parameter("shallow", wc.darkened(0.25))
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
	bmat.set_shader_parameter("fac_ny", load("res://assets/textures/fac_newyork.jpg"))
	bmat.set_shader_parameter("fac_lon", load("res://assets/textures/fac_london.jpg"))
	bmat.set_shader_parameter("roof_flat", load("res://assets/textures/roof_flat.jpg"))
	bmat.set_shader_parameter("roof_slate", load("res://assets/textures/roof_slate.jpg"))
	var fmat := bmat.duplicate() as ShaderMaterial
	fmat.set_shader_parameter("far_fade", 1.0)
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
			"fbox":
				mi.material_override = bmat
			"far":
				mi.material_override = fmat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_:
				mi.material_override = pmat
		if kind in ["trunk", "cone", "ico"]:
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
				if L.has("h"):
					o.h = L.h
				if L.has("len"):
					o.len = L.len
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
		add_child(sp)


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
