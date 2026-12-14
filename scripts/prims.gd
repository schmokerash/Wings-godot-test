class_name Prims
extends RefCounted
## Unit meshes for the city pieces, matching the HD edition's unit() shapes:
## boxes, roofs, cones and cylinders sit on y = 0 and are 1 across; spheres are centred, radius 1.

static var _cache := {}


static func unit(kind: String) -> Mesh:
	if _cache.has(kind):
		return _cache[kind]
	var m: Mesh
	match kind:
		"box", "fbox", "far", "beam":
			var b := BoxMesh.new()
			b.size = Vector3.ONE
			m = _lifted(b, 0.5)
		"pyr":
			m = _spike(4, sqrt(0.5), PI / 4)
		"cone":
			m = _spike(6, 1.0, 0.0)
		"cyl":
			var c := CylinderMesh.new()
			c.top_radius = 1.0
			c.bottom_radius = 1.0
			c.height = 1.0
			c.radial_segments = 8
			c.rings = 0
			m = _lifted(c, 0.5, 0.0, true)
		"ico":
			var s := SphereMesh.new()
			s.radius = 1.0
			s.height = 2.0
			s.radial_segments = 10
			s.rings = 5
			m = _lifted(s, 0.0, 0.0, true)
		"gable":
			m = _gable()
		"trunk":
			var c := CylinderMesh.new()
			c.top_radius = 0.25
			c.bottom_radius = 0.32
			c.height = 2.6
			c.radial_segments = 5
			c.rings = 0
			c.cap_bottom = false
			m = _lifted(c, 1.3)
		"crown":
			m = _crown()
		"ptrunk":
			# a palm trunk, 7 m at scale 1, slightly curved
			var c := CylinderMesh.new()
			c.top_radius = 0.2
			c.bottom_radius = 0.3
			c.height = 7.0
			c.radial_segments = 5
			c.rings = 3
			c.cap_bottom = false
			var arr := c.get_mesh_arrays()
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for i in v.size():
				var y := v[i].y + 3.5
				v[i] = Vector3(v[i].x + 0.012 * y * y, y, v[i].z)
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_TANGENT] = null
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			m = am
		"fronds":
			m = _fronds()
		_:
			m = BoxMesh.new()
	_cache[kind] = m
	return m


## A primitive's arrays moved up by dy (and turned by ry), optionally re-shaded flat.
static func _lifted(p: PrimitiveMesh, dy: float, ry := 0.0, flat := false) -> ArrayMesh:
	var arr := p.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var b := Basis(Vector3.UP, ry)
	for i in v.size():
		v[i] = b * v[i] + Vector3(0, dy, 0)
		n[i] = b * n[i]
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TANGENT] = null
	var m := ArrayMesh.new()
	if flat:
		var st := SurfaceTool.new()
		var tmp := ArrayMesh.new()
		tmp.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		st.create_from(tmp, 0)
		st.deindex()
		st.generate_normals(true)
		return st.commit()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Pyramid / cone, base on y = 0 (radius r, corners from angle rot), apex at y = 1, one flat normal per side.
## Built by hand: a cylinder mesh with a zero top radius leaves zero-area triangles at the apex whose normals
## come out NaN, and some phone GPUs smear that into a black patch round the peak of every roof.
static func _spike(sides: int, r: float, rot: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var apex := Vector3(0, 1, 0)
	for k in sides:
		var a0 := rot + TAU * k / sides
		var a1 := rot + TAU * (k + 1) / sides
		var p0 := Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0, sin(a1) * r)
		var mid := (p0 + p1) * 0.5
		var nrm := (p1 - p0).cross(apex - p0).normalized()
		if nrm.dot(Vector3(mid.x, 0.0, mid.z)) < 0.0:
			nrm = -nrm
		st.set_normal(nrm)
		# clockwise as seen from outside (Godot's front faces)
		for p in [p0, p1, apex]:
			st.add_vertex(p)
	return st.commit()


## Gable roof: triangle (-.5,0) (.5,0) (0,1) in x/y, 1 deep in z.
static func _gable() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := Vector3(-0.5, 0, -0.5)
	var b := Vector3(0.5, 0, -0.5)
	var c := Vector3(0, 1, -0.5)
	var a2 := Vector3(-0.5, 0, 0.5)
	var b2 := Vector3(0.5, 0, 0.5)
	var c2 := Vector3(0, 1, 0.5)
	# clockwise as seen from outside (Godot's front faces), so generate_normals() points them outwards
	for t in [[a, b, c], [a2, c2, b2], [a, c2, a2], [a, c, c2], [b, c2, c], [b, b2, c2]]:
		for p in t:
			st.add_vertex(p)
	st.generate_normals()
	return st.commit()


## The HD pTree crown: three lumpy blobs, sized for scale 1.
static func _crown() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := SphereMesh.new()
	s.radial_segments = 7
	s.rings = 4
	var arr := s.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var blobs := [[Vector3(0, 3.0, 0), Vector3(1.7, 1.4, 1.7)], [Vector3(0.7, 3.9, -0.4), Vector3(1.1, 1.0, 1.1)],
		[Vector3(-0.8, 3.4, 0.5), Vector3(1.0, 0.9, 1.0)]]
	for bl in blobs:
		var o: Vector3 = bl[0]
		var sc: Vector3 = bl[1]
		for i in idx:
			st.add_vertex(o + v[i] * 2.0 * sc)
	st.generate_normals()
	return st.commit()


## Palm fronds: seven drooping blades from the top of the curved trunk (scale 1: 7 m tall).
static func _fronds() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.012 * 49.0, 7.0, 0)
	for k in 7:
		var a := k / 7.0 * TAU + 0.4
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x) * 0.55
		var mid := top + d * 1.8 + Vector3(0, 0.35, 0)
		var tip := top + d * 3.6 + Vector3(0, -1.3, 0)
		for t in [[top, mid + side, mid - side], [mid + side, tip, mid - side]]:
			for p in t:
				st.add_vertex(p)
	st.generate_normals()
	var m := st.commit()
	return m
