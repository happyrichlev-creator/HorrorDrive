extends SceneTree
## Cuts the fuel door out of the Fairheaven's own bodywork: samples the body shell on the left
## rear wing, so the flap follows its curve and takes its paint.
## Writes vehicles/car/meshes/fuel_door.res, fuel_pocket.res and vehicles/car/FuelDoor.tscn.
## Run: godot --headless -s res://scripts/tools/build_fuel_door.gd

const CENTRE := Vector2(-1.92, 0.688)      # z, y
const HALF := Vector2(0.08, 0.072)
const CORNER := 0.3                         # Corner radius, fraction of the half size.
const N := 12
const PROUD := 0.0035
const HINGE := Vector3(0.0, 0.688, -1.84)

var _tm: TriangleMesh
var _v: PackedVector3Array
var _n: PackedVector3Array
var _uv: PackedVector2Array
var _i: PackedInt32Array


func _initialize() -> void:
	var body: ArrayMesh = load("res://vehicles/car/meshes/body_shell.res")
	_tm = body.generate_triangle_mesh()
	var a := body.surface_get_arrays(0)
	_v = a[Mesh.ARRAY_VERTEX]
	_n = a[Mesh.ARRAY_NORMAL]
	_uv = a[Mesh.ARRAY_TEX_UV]
	_i = a[Mesh.ARRAY_INDEX]
	var hinge := HINGE
	hinge.x = (_sample(0.0, 0.0).p as Vector3).x
	var flap := _patch(1.0, PROUD, -0.0015, hinge)
	flap.surface_set_material(0, body.surface_get_material(0))
	ResourceSaver.save(flap, "res://vehicles/car/meshes/fuel_door.res", ResourceSaver.FLAG_COMPRESS)
	flap.take_over_path("res://vehicles/car/meshes/fuel_door.res")
	var pocket := _patch(1.09, 0.0012, 0.0, Vector3.ZERO)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.018, 0.017, 0.016)
	dark.roughness = 0.85
	pocket.surface_set_material(0, dark)
	ResourceSaver.save(pocket, "res://vehicles/car/meshes/fuel_pocket.res", ResourceSaver.FLAG_COMPRESS)
	pocket.take_over_path("res://vehicles/car/meshes/fuel_pocket.res")

	var root_node := Node3D.new()
	root_node.name = "FuelDoor"
	root_node.set_script(load("res://vehicles/car/fuel_door.gd"))
	var h := MeshInstance3D.new()
	h.name = "Hinge"
	h.mesh = flap
	h.position = hinge
	var p := MeshInstance3D.new()
	p.name = "Pocket"
	p.mesh = pocket
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = 25.0
	var mid: Vector3 = _sample(0.0, 0.0).p
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.5, 0.49, 0.47)
	steel.metallic = 0.85
	steel.roughness = 0.4
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.03, 0.03, 0.03)
	black.roughness = 0.6
	var neck := _ring("Neck", 0.027, 0.033, steel, mid + Vector3(0.002, 0, 0))
	var cap := Node3D.new()
	cap.name = "Cap"
	for n in [h, p, neck, cap]:
		root_node.add_child(n)
	for d in [["Disc", 0.0245, 0.006, 0.0015], ["Grip", 0.009, 0.007, 0.0]]:
		var m := MeshInstance3D.new()
		m.name = d[0]
		if d[0] == "Disc":
			var c := CylinderMesh.new()
			c.top_radius = d[1]
			c.bottom_radius = d[1] + 0.0015
			c.height = d[2]
			c.radial_segments = 20
			c.rings = 0
			m.mesh = c
			m.basis = Basis(Vector3(0, 1, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)).inverse()
		else:
			var b := BoxMesh.new()
			b.size = Vector3(0.004, 0.036, 0.008)
			m.mesh = b
		(m.mesh as PrimitiveMesh).material = black
		m.position = mid + Vector3(0.0025 if d[0] == "Disc" else 0.0065, 0, 0)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cap.add_child(m)
	for n in root_node.find_children("*", "", true, false):
		n.owner = root_node
	var ps := PackedScene.new()
	ps.pack(root_node)
	print("saved ", ResourceSaver.save(ps, "res://vehicles/car/FuelDoor.tscn"), " hinge ", hinge, " flap ", flap.get_aabb(), " mid ", mid)
	root_node.free()
	quit()


func _ring(name: String, inner: float, outer: float, mat: Material, at: Vector3) -> MeshInstance3D:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 24
	t.ring_segments = 8
	t.material = mat
	var m := MeshInstance3D.new()
	m.name = name
	m.mesh = t
	m.basis = Basis(Vector3(0, 0, 1), PI * 0.5)
	m.position = at
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


## Point on the bodywork; u, v in -1..1 across the flap.
func _sample(u: float, v: float) -> Dictionary:
	var z := CENTRE.x + u * HALF.x
	var y := CENTRE.y + v * HALF.y
	var hit := _tm.intersect_ray(Vector3(2, y, z), Vector3(-1, 0, 0))
	var f: int = int(hit.face_index) * 3
	var a := _v[_i[f]]
	var b := _v[_i[f + 1]]
	var c := _v[_i[f + 2]]
	var w := Geometry3D.get_triangle_barycentric_coords(hit.position, a, b, c)
	var n := (_n[_i[f]] * w.x + _n[_i[f + 1]] * w.y + _n[_i[f + 2]] * w.z).normalized()
	return {"p": hit.position, "n": n, "uv": _uv[_i[f]] * w.x + _uv[_i[f + 1]] * w.y + _uv[_i[f + 2]] * w.z}


## Square to rounded square.
func _round(u: float, v: float) -> Vector2:
	var m := maxf(absf(u), absf(v))
	if m < 0.0001:
		return Vector2.ZERO
	var q := Vector2(absf(u), absf(v)) / m
	var c := 1.0 - CORNER
	if q.x > c and q.y > c:
		var d := Vector2(q.x - c, q.y - c)
		q = Vector2(c, c) + d.normalized() * CORNER * maxf(d.x, d.y) / CORNER
	return Vector2(q.x * signf(u), q.y * signf(v)) * m


func _patch(scale: float, front: float, back: float, origin: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid: Array = []
	for j in N + 1:
		for i in N + 1:
			var r := _round(2.0 * i / N - 1.0, 2.0 * j / N - 1.0) * scale
			grid.append(_sample(r.x, r.y))
	var layers := [front] if back == 0.0 else [front, back]
	for l in layers.size():
		for g in grid:
			st.set_normal(g.n if l == 0 else -g.n)
			st.set_uv(g.uv)
			st.add_vertex(g.p + g.n * layers[l] - origin)
	var W := N + 1
	for l in layers.size():
		for j in N:
			for i in N:
				var q := l * W * W + j * W + i
				# u runs along +z, v up, seen from +x: this order faces outwards (clockwise).
				var f := [q, q + 1, q + W, q + 1, q + W + 1, q + W]
				if l == 1:
					f.reverse()
				for k in f:
					st.add_index(k)
	if layers.size() == 2:
		var rim: Array[int] = []
		for i in N: rim.append(i)
		for j in N: rim.append(j * W + N)
		for i in N: rim.append(N * W + N - i)
		for j in N: rim.append((N - j) * W)
		var base := 2 * W * W
		for k in rim:
			var g = grid[k]
			var r := Vector3(0.0, (g.p as Vector3).y - CENTRE.y, (g.p as Vector3).z - CENTRE.x).normalized()
			for l in 2:
				st.set_normal(r)
				st.set_uv(g.uv)
				st.add_vertex(g.p + g.n * layers[l] - origin)
		for k in rim.size():
			var a := base + k * 2
			var b := base + ((k + 1) % rim.size()) * 2
			for x in [a, a + 1, b, b, a + 1, b + 1]:
				st.add_index(x)
	st.generate_tangents()
	return st.commit()
