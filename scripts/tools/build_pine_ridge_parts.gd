extends SceneTree
## Cuts the moving parts out of the Pine Ridge props (toilet lid and lever, tap levers, bin lids), clears the
## checkout's displays and receipts, and builds the yard behind the shop with the station's invisible borders.
## The source meshes in pine_ridge/patina/meshes stay as they are; everything goes to pine_ridge/open_apron.
##   godot --headless --path <project> -s res://scripts/tools/build_pine_ridge_parts.gd
## Model.tscn uses the results; run it again only after changing something here.

const SRC := "res://pine_ridge/patina/meshes/"
const SURF := "res://pine_ridge/patina/surfaces/"
const OUT := "res://pine_ridge/open_apron/parts/"
const YARD := "res://pine_ridge/open_apron/Yard.tscn"
const ORIGIN := Vector3(413.0, 20.66, -999.2)

# --- the yard, site space
const SIDE := 15.0
const OLD_BACK := -12.8
const NEW_BACK := -16.3         ## 4 m of asphalt behind the back door instead of half a metre.
const VERGE := 1.5
const TOP := 0.035

var _roots := PackedInt32Array()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	_toilet()
	_basin()
	_checkout()
	_dumpster()
	_refuse()
	change_scene_to_file("res://scenes/ForestHighway.tscn")
	for i in 20:
		await process_frame
	_yard(current_scene)
	quit()


# ---------------------------------------------------------------- props

func _toilet() -> void:
	var p := _split("097_Toilet", ["Lid", "Lever", "Water"], {
		"Lid": Vector3(-0.09, 0.452, 0.0), "Lever": Vector3(-0.135, 0.707, 0.149), "Water": Vector3(0.075, 0.27, 0.0),
	}, func(m: String, b: AABB) -> String:
		if m == "screen":
			return "Water"
		if m == "crazed_ivory_glaze" and b.position.y > 0.446 and b.end.y < 0.48:
			return "Lid"
		if m == "dull_galvanized_steel" and b.position.x < -0.1 and b.end.x > -0.06 and b.position.y > 0.43:
			return "Lid"
		if m == "brushed_nickel" and b.position.y > 0.6 and b.end.z > 0.2:
			return "Lever"
		return "")
	_save(p, "Toilet")


func _basin() -> void:
	var p := _split("098_Basin", ["HotLever", "ColdLever"], {
		"HotLever": Vector3(-0.156, 0.445, -0.086), "ColdLever": Vector3(0.156, 0.445, -0.086),
	}, func(_m: String, b: AABB) -> String:
		if b.position.y > 0.4405 and b.end.y < 0.4725:
			return "HotLever" if b.get_center().x < 0.0 else "ColdLever"
		return "")
	_save(p, "Basin")


## Blank displays (the figures become dark glass), no receipts, no roll of paper.
func _checkout() -> void:
	var p := _split("088_Checkout", ["Blank", "Bin"], {}, func(m: String, b: AABB) -> String:
		var paper := b.end.y < 1.0455 and b.position.y > 1.0395 and b.end.x < 0.06 and b.end.z < -0.13 and b.position.z > -0.32
		if m == "prints":
			if paper:
				return "Bin"
			if b.position.y > 1.44 and b.size.length() > 0.08:
				return "Blank"        # Both displays of the register.
			if b.position.y > 1.12 and b.end.y < 1.14 and b.size.z > 0.1:
				return "Blank"        # The card terminal.
		if m == "crazed_ivory_glaze" and (paper or b.position.y > 1.43):
			return "Bin"
		return "")
	var glass := StandardMaterial3D.new()
	glass.resource_name = "blank_display"
	glass.albedo_color = Color(0.028, 0.034, 0.036)
	glass.roughness = 0.22
	var im: ImporterMesh = p[""]
	for s in (p["Blank"] as ImporterMesh).get_surface_count():
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, p["Blank"].get_surface_arrays(s), [], {}, glass, "blank", p["Blank"].get_surface_format(s))
	p.erase("Blank")
	p.erase("Bin")
	_save(p, "Checkout")


func _dumpster() -> void:
	var p := _split("069_Dumpster", ["LidA", "LidB"], {
		"LidA": Vector3(0.55, 1.33, -0.51), "LidB": Vector3(0.55, 1.33, 0.51),
	}, func(_m: String, b: AABB) -> String:
		if b.position.y > 1.3:
			return "LidA" if b.get_center().z < 0.0 else "LidB"
		return "", 1.27)
	var st := _inside(AABB(Vector3(-0.565, 0.3, -1.018), Vector3(1.13, 1.026, 2.036)), 0.055)
	var im: ImporterMesh = p[""]
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, _paint(Color(0.085, 0.115, 0.095), 0.8), "inside")
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, _bags([
		[Vector3(-0.2, 0.55, -0.62), 0.33], [Vector3(0.2, 0.52, -0.3), 0.3], [Vector3(-0.17, 0.6, 0.12), 0.34],
		[Vector3(0.2, 0.5, 0.42), 0.29], [Vector3(-0.12, 0.53, 0.68), 0.29], [Vector3(0.24, 0.45, -0.76), 0.25],
		[Vector3(0.05, 0.76, -0.12), 0.25],
	]).commit_to_arrays(), [], {}, _paint(Color(0.022, 0.023, 0.026), 0.33), "bags")
	_save(p, "Dumpster")


func _refuse() -> void:
	var p := _split("067_Refuse", ["Hood"], {"Hood": Vector3(0.0, 0.79, -0.224)}, func(_m: String, b: AABB) -> String:
		return "Hood" if b.position.y > 0.777 else "", 0.74)
	var st := _inside(AABB(Vector3(-0.237, 0.12, -0.242), Vector3(0.474, 0.668, 0.484)), 0.03)
	var im: ImporterMesh = p[""]
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, _paint(Color(0.085, 0.115, 0.095), 0.8), "inside")
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, _bags([
		[Vector3(0.0, 0.36, 0.0), 0.22], [Vector3(0.05, 0.53, 0.05), 0.15], [Vector3(-0.08, 0.5, -0.08), 0.13],
	]).commit_to_arrays(), [], {}, _paint(Color(0.022, 0.023, 0.026), 0.33), "bags")
	_save(p, "Refuse")


func _paint(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


# ---------------------------------------------------------------- cutting meshes

func _root(a: int) -> int:
	while _roots[a] != a:
		_roots[a] = _roots[_roots[a]]
		a = _roots[a]
	return a


## Sorts the loose pieces of a mesh into parts: `pick(material name, piece bounds)` names the part, "" is the rest.
## With open_above, upward faces of the rest above that height are dropped (a bin's top under its lid).
func _split(file: String, parts: Array, pivots: Dictionary, pick: Callable, open_above := INF) -> Dictionary:
	var mesh: ArrayMesh = load(SRC + file + ".res")
	var out := {"": ImporterMesh.new()}
	for n: String in parts:
		out[n] = ImporterMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var mat := mesh.surface_get_material(s)
		var mat_name := mat.resource_path.get_file().get_basename()
		var seen := {}
		_roots.resize(v.size())
		for i in v.size():
			var k := Vector3i((v[i] * 20000.0).round())
			_roots[i] = seen.get_or_add(k, i)
		for t in range(0, ix.size(), 3):
			var a := _root(ix[t])
			_roots[_root(ix[t + 1])] = a
			_roots[_root(ix[t + 2])] = a
		var bounds := {}
		for t in ix:
			var r := _root(t)
			bounds[r] = (bounds[r] as AABB).expand(v[t]) if bounds.has(r) else AABB(v[t], Vector3.ZERO)
		var label := {}
		for r: int in bounds:
			label[r] = pick.call(mat_name, bounds[r])
		var tris := {}
		for t in range(0, ix.size(), 3):
			var part: String = label[_root(ix[t])]
			if part == "" and v[ix[t]].y > open_above:
				var n := (v[ix[t + 2]] - v[ix[t]]).cross(v[ix[t + 1]] - v[ix[t]]).normalized()
				if n.y > 0.95:
					continue
			if not tris.has(part):
				tris[part] = PackedInt32Array()
			tris[part].append_array(ix.slice(t, t + 3))
		for part: String in tris:
			var sub := _subset(arr, tris[part], pivots.get(part, Vector3.ZERO))
			out[part].add_surface(Mesh.PRIMITIVE_TRIANGLES, sub, [], {}, mat, mat_name, mesh.surface_get_format(s))
	return out


func _subset(arr: Array, tris: PackedInt32Array, pivot: Vector3) -> Array:
	var count: int = arr[Mesh.ARRAY_VERTEX].size()
	var remap := {}
	var used := PackedInt32Array()
	var idx := PackedInt32Array()
	for i in tris:
		if not remap.has(i):
			remap[i] = used.size()
			used.append(i)
		idx.append(remap[i])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for a in Mesh.ARRAY_MAX:
		if arr[a] == null or a == Mesh.ARRAY_INDEX:
			continue
		var stride: int = arr[a].size() / count
		var to = arr[a].slice(0, 0)
		for i in used:
			to.append_array(arr[a].slice(i * stride, (i + 1) * stride))
		out[a] = to
	var v: PackedVector3Array = out[Mesh.ARRAY_VERTEX]
	for i in v.size():
		v[i] -= pivot
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_INDEX] = idx
	return out


func _save(parts: Dictionary, prop: String) -> void:
	for n: String in parts:
		var im: ImporterMesh = parts[n]
		im.generate_lods(60.0, 25.0, [])
		var m := im.get_mesh()
		m.resource_name = prop + n
		var path := OUT + prop + ("" if n == "" else "_" + n) + ".res"
		print(path, "  surfaces ", m.get_surface_count(), "  ", m.get_aabb(), "  ", error_string(ResourceSaver.save(m, path, ResourceSaver.FLAG_COMPRESS)))


# ---------------------------------------------------------------- insides of the bins

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, want: Vector3) -> void:
	var n := (c - a).cross(b - a).normalized()
	var q := [a, b, c, a, c, d] if n.dot(want) > 0.0 else [a, c, b, a, d, c]
	for p: Vector3 in q:
		st.set_normal(want)
		st.set_uv(Vector2(p.x + p.y, p.z + p.y))
		st.add_vertex(p)


## The rim, four walls looking in and a floor.
func _inside(b: AABB, rim: float) -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lo := b.position
	var hi := b.end
	var a := Vector2(lo.x + rim, lo.z + rim)
	var e := Vector2(hi.x - rim, hi.z - rim)
	var up := Vector3.UP
	_quad(st, Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(e.x, hi.y, a.y), Vector3(a.x, hi.y, a.y), up)
	_quad(st, Vector3(lo.x, hi.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(e.x, hi.y, e.y), Vector3(a.x, hi.y, e.y), up)
	_quad(st, Vector3(lo.x, hi.y, lo.z), Vector3(lo.x, hi.y, hi.z), Vector3(a.x, hi.y, e.y), Vector3(a.x, hi.y, a.y), up)
	_quad(st, Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(e.x, hi.y, e.y), Vector3(e.x, hi.y, a.y), up)
	_quad(st, Vector3(a.x, lo.y, a.y), Vector3(e.x, lo.y, a.y), Vector3(e.x, hi.y, a.y), Vector3(a.x, hi.y, a.y), Vector3.BACK)
	_quad(st, Vector3(a.x, lo.y, e.y), Vector3(e.x, lo.y, e.y), Vector3(e.x, hi.y, e.y), Vector3(a.x, hi.y, e.y), Vector3.FORWARD)
	_quad(st, Vector3(a.x, lo.y, a.y), Vector3(a.x, lo.y, e.y), Vector3(a.x, hi.y, e.y), Vector3(a.x, hi.y, a.y), Vector3.RIGHT)
	_quad(st, Vector3(e.x, lo.y, a.y), Vector3(e.x, lo.y, e.y), Vector3(e.x, hi.y, e.y), Vector3(e.x, hi.y, a.y), Vector3.LEFT)
	_quad(st, Vector3(a.x, lo.y, a.y), Vector3(e.x, lo.y, a.y), Vector3(e.x, lo.y, e.y), Vector3(a.x, lo.y, e.y), up)
	st.index()
	return st


## Full rubbish bags: squashed, creased balls with a tied neck.
func _bags(list: Array) -> SurfaceTool:
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 2.6
	noise.fractal_octaves = 3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	const RINGS := 14
	const SEGS := 22
	for bag: Array in list:
		var at: Vector3 = bag[0]
		var r: float = bag[1]
		var point := func(i: int, j: int) -> Vector3:
			var th := PI * i / RINGS
			var ph := TAU * (j % SEGS) / SEGS
			var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
			var crease := 1.0 - 0.34 * absf(noise.get_noise_3dv(d * 1.3 + at * 9.0)) - 0.07 * absf(sin(ph * 7.0 + at.x * 20.0)) * sin(th)
			var p := d * r * crease * Vector3(1.0, 0.78, 1.0)
			if i <= 1:
				p.y += r * 0.2          # The knot.
				p *= Vector3(0.35, 1.0, 0.35) if i == 1 else Vector3.ONE
			return at + p
		for i in RINGS:
			for j in SEGS:
				var q: Array[Vector3] = [point.call(i, j), point.call(i, j + 1), point.call(i + 1, j + 1), point.call(i + 1, j)]
				for k: int in [0, 1, 2, 0, 2, 3]:
					st.set_uv(Vector2(q[k].x, q[k].z))
					st.add_vertex(q[k])
	st.index()
	st.generate_normals()
	return st


# ---------------------------------------------------------------- the yard and the borders

var _ter: Node

func _ground(x: float, z: float) -> float:
	return float(_ter.data.get_height(ORIGIN + Vector3(x, 0.0, z))) - ORIGIN.y


func _slab(x: float, z: float) -> float:
	return lerpf(TOP, maxf(TOP, _ground(x, z) + 0.045), smoothstep(0.0, 1.0, OLD_BACK - z))


func _strip(st: SurfaceTool, p: Vector3, fade: float) -> void:
	st.set_uv(Vector2(p.x, p.z) * 0.22)
	st.set_uv2(Vector2(fade, 0.0))
	st.add_vertex(p)


## A patch of ground between four edges; f(u, v) returns [point, fade].
func _patch(st: SurfaceTool, nu: int, nv: int, f: Callable) -> void:
	for i in nu:
		for j in nv:
			var q := [f.call(float(i) / nu, float(j) / nv), f.call(float(i + 1) / nu, float(j) / nv),
				f.call(float(i + 1) / nu, float(j + 1) / nv), f.call(float(i) / nu, float(j + 1) / nv)]
			var up: float = ((q[2][0] - q[0][0]) as Vector3).cross(q[1][0] - q[0][0]).y
			for k: int in ([0, 1, 2, 0, 2, 3] if up > 0.0 else [0, 2, 1, 0, 3, 2]):
				_strip(st, q[k][0], q[k][1])


func _yard(scene: Node) -> void:
	_ter = scene.get_node("Terrain3D")
	var apron: ShaderMaterial = load("res://pine_ridge/open_apron/apron.tres")
	var verge := apron.duplicate() as ShaderMaterial
	verge.resource_name = "apron_verge"
	verge.set_shader_parameter("is_verge", true)

	var slab := SurfaceTool.new()
	slab.begin(Mesh.PRIMITIVE_TRIANGLES)
	_patch(slab, 60, 10, func(u: float, v: float) -> Array:
		var x := lerpf(-SIDE, SIDE, u)
		var z := lerpf(OLD_BACK, NEW_BACK, v)
		return [Vector3(x, _slab(x, z), z), 0.0])

	var soft := SurfaceTool.new()
	soft.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge := func(x: float, z: float, fade: float) -> Array:
		var inner := _slab(clampf(x, -SIDE, SIDE), maxf(z, NEW_BACK))
		return [Vector3(x, lerpf(inner, _ground(x, z) - 0.02, fade), z), fade]
	_patch(soft, 60, 3, func(u: float, v: float) -> Array:
		return edge.call(lerpf(-SIDE, SIDE, u), NEW_BACK - VERGE * v, v))
	for s: float in [-1.0, 1.0]:
		_patch(soft, 3, 10, func(u: float, v: float) -> Array:
			return edge.call(s * (SIDE + VERGE * u), lerpf(OLD_BACK, NEW_BACK, v), u))
		_patch(soft, 3, 3, func(u: float, v: float) -> Array:
			return edge.call(s * (SIDE + VERGE * u), NEW_BACK - VERGE * v, minf(Vector2(u, v).length(), 1.0)))

	var yard := StaticBody3D.new()
	yard.name = "Yard"
	for e: Array in [["RearYard", slab, apron], ["RearVerge", soft, verge]]:
		var st: SurfaceTool = e[1]
		st.index()
		st.generate_normals()
		st.generate_tangents()
		var mi := MeshInstance3D.new()
		mi.name = e[0]
		mi.mesh = st.commit()
		mi.material_override = e[2]
		mi.visibility_range_end = 500.0
		mi.visibility_range_end_margin = 24.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		yard.add_child(mi)
		mi.owner = yard
		var cs := CollisionShape3D.new()
		cs.name = e[0] + "Body"
		cs.shape = mi.mesh.create_trimesh_shape()
		yard.add_child(cs)
		cs.owner = yard

	# From the lake through the forest to the lake road, along it, round the back of the station, then across the
	# highway 10 m past the asphalt and down to the river. Traffic does not collide with these borders.
	var line := PackedVector3Array()
	var corners: Array[Vector2] = [
		Vector2(-45.0, -214.0), Vector2(-45.0, -25.5), Vector2(-17.2, 1.9), Vector2(-17.2, NEW_BACK - 2.2),
		Vector2(17.2, NEW_BACK - 2.2), Vector2(17.2, -12.3), Vector2(28.35, -5.6), Vector2(79.8, 25.2)]
	for i in corners.size() - 1:
		var n := ceili(corners[i].distance_to(corners[i + 1]) / 12.0)
		for k in n:
			for t: float in [float(k) / n, float(k + 1) / n]:
				var p := corners[i].lerp(corners[i + 1], t)
				line.append(ORIGIN + Vector3(p.x, _ground(p.x, p.y), p.y))
	var walls := Node3D.new()
	walls.name = "StationBorders"
	walls.set_script(load("res://scripts/invisible_borders.gd"))
	walls.set("road", line)
	yard.add_child(walls)
	walls.owner = yard

	var ps := PackedScene.new()
	ps.pack(yard)
	print(YARD, "  ", error_string(ResourceSaver.save(ps, YARD)), "  border pieces ", line.size() / 2)
	yard.free()
