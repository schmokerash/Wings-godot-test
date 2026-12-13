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
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = sqrt(0.5)
			c.height = 1.0
			c.radial_segments = 4
			c.rings = 0
			c.cap_bottom = false
			m = _lifted(c, 0.5, PI / 4, true)
		"cone":
			var c := CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 1.0
			c.height = 1.0
			c.radial_segments = 6
			c.rings = 0
			m = _lifted(c, 0.5, 0.0, true)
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
	for t in [[a, c, b], [a2, b2, c2], [a, a2, c2], [a, c2, c], [b, c, c2], [b, c2, b2]]:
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
