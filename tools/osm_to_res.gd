## Turn a city's raw OSM building chunks (data/osm_raw/<city>_<n>.bin, written by tools/osm_city.py via
## bake_city.py) into compressed Godot meshes: data/osm/<city>_<n>.res, and the canal water as <city>_water.res.
## Run headless after the bake:  godot --headless --path . --script tools/osm_to_res.gd -- venice [paris ...]
extends SceneTree

const RAW := "res://data/osm_raw/"
const OUT := "res://data/osm/"
const STRIDE := 14   # x y z  nx ny nz  u v  facade roof  r g b  is_roof


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for city in OS.get_cmdline_user_args():
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/%s_level.json" % city))
		if not info.has("osm"):
			print("%s: no OSM layout in the level file" % city)
			continue
		var total := 0
		for c in info.osm.chunks:
			var f: PackedFloat32Array = FileAccess.get_file_as_bytes(RAW + c.file).to_float32_array()
			var n := f.size() / STRIDE
			var pos := PackedVector3Array()
			var nrm := PackedVector3Array()
			var uv := PackedVector2Array()
			var uv2 := PackedVector2Array()
			var col := PackedColorArray()
			pos.resize(n)
			nrm.resize(n)
			uv.resize(n)
			uv2.resize(n)
			col.resize(n)
			for i in n:
				var o := i * STRIDE
				pos[i] = Vector3(f[o], f[o + 1], f[o + 2])
				nrm[i] = Vector3(f[o + 3], f[o + 4], f[o + 5])
				uv[i] = Vector2(f[o + 6], f[o + 7])
				uv2[i] = Vector2(f[o + 8], f[o + 9])
				col[i] = Color(f[o + 10], f[o + 11], f[o + 12], f[o + 13])
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = pos
			arr[Mesh.ARRAY_NORMAL] = nrm
			arr[Mesh.ARRAY_TEX_UV] = uv
			arr[Mesh.ARRAY_TEX_UV2] = uv2
			arr[Mesh.ARRAY_COLOR] = col
			var st := SurfaceTool.new()
			st.create_from_arrays(arr)
			st.index()
			var m := st.commit(null, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
			var out: String = OUT + String(c.file).get_basename() + ".res"
			ResourceSaver.save(m, out, ResourceSaver.FLAG_COMPRESS)
			total += n
		if info.osm.get("water"):
			var w: PackedFloat32Array = FileAccess.get_file_as_bytes(RAW + String(info.osm.water)).to_float32_array()
			var wp := PackedVector3Array()
			var wn := PackedVector3Array()
			for i in w.size() / 3:
				wp.append(Vector3(w[i * 3], w[i * 3 + 1], w[i * 3 + 2]))
				wn.append(Vector3.UP)
			var wa := []
			wa.resize(Mesh.ARRAY_MAX)
			wa[Mesh.ARRAY_VERTEX] = wp
			wa[Mesh.ARRAY_NORMAL] = wn
			var wm := ArrayMesh.new()
			wm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, wa)
			ResourceSaver.save(wm, OUT + city + "_water.res", ResourceSaver.FLAG_COMPRESS)
		if info.osm.get("land"):
			# flat land over the old sea, coloured like the city's streets (the ground map paints the detail)
			var l: PackedFloat32Array = FileAccess.get_file_as_bytes(RAW + String(info.osm.land)).to_float32_array()
			var lp := PackedVector3Array()
			var ln := PackedVector3Array()
			var lc := PackedColorArray()
			var lu := PackedVector2Array()
			var sc := Color(info.osm.street)
			for i in l.size() / 3:
				lp.append(Vector3(l[i * 3], l[i * 3 + 1], l[i * 3 + 2]))
				ln.append(Vector3.UP)
				lc.append(sc)
				lu.append(Vector2.ZERO)
			var la := []
			la.resize(Mesh.ARRAY_MAX)
			la[Mesh.ARRAY_VERTEX] = lp
			la[Mesh.ARRAY_NORMAL] = ln
			la[Mesh.ARRAY_COLOR] = lc
			la[Mesh.ARRAY_TEX_UV] = lu
			var lm := ArrayMesh.new()
			lm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, la)
			ResourceSaver.save(lm, OUT + city + "_land.res", ResourceSaver.FLAG_COMPRESS)
		print("%s: %d chunks, %d vertices" % [city, info.osm.chunks.size(), total])
	quit()
