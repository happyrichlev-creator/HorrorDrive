extends SceneTree
## Signs, barriers, marker posts, verge details and the invisible borders of the highway in ForestHighway.tscn.
## Everything visible is a ready-made model of the asset packs; signs only get another picture on the plate
## (scripts/tools/make_sign_faces.ps1). The result is one component (OUT), instanced as the node "Roadside";
## the older props it replaces are taken out of the Environment component. Safe to run again.
## Not with --headless: the dummy renderer does not keep MultiMesh transforms.
##   godot --path <project> -s res://scripts/tools/build_forest_highway_roadside.gd

const Route = preload("res://scripts/tools/forest_highway_route.gd")
const Roads = preload("res://scripts/tools/build_forest_highway_road.gd")
const SCENE := "res://scenes/ForestHighway.tscn"
const ENV := "res://terrain/forest_highway_environment.scn"
const OUT := "res://terrain/forest_highway_roadside.scn"
const GLB := "res://assets/norwood_env/glb/"
const MESH_DIR := "res://assets/norwood_env/mesh/"
const LOD_MESH_DIR := "res://assets/norwood_env/mesh_lod/"
const FACES := "res://assets/norwood_env/textures/sign_faces/"
const FACE_MATS := "res://assets/norwood_env/materials/sign_faces/"
const REPLACED := ["Guardrail_01_Section", "Sign_05_Delineator", "Sign_01_WarningCurve", "Sign_02_Regulatory", "Sign_03_Guide",
	"Fence_01_SplitRail", "Fence_02_EndPost", "GuardrailBody"]

const SECTION := 3.66            # guardrail section
const RAIL_LAT := 4.75
const FENCE := 3.0               # split-rail section
const SIGN_LAT := 6.4
const WALL_LAT := 13.85          # 10 m from the asphalt's edge
const WATER := 17.8
const KNEE := 0.5                # wading depth at the lake's border

const PLATE := {                 # face -> model of the pack
	"speed": "Sign_02_Regulatory", "do_not": "Sign_02_Regulatory", "reduced": "Sign_02_Regulatory", "chevron": "Sign_02_Regulatory",
	"turn": "Sign_01_WarningCurve", "side_road": "Sign_01_WarningCurve", "winding": "Sign_01_WarningCurve", "pavement": "Sign_01_WarningCurve",
	"stop": "Sign_01_WarningCurve", "marker": "Sign_04_ObjectMarker",
}
const PLATE_MAT := {"Sign_01_WarningCurve": "M_Sign_Warning_PBR", "Sign_02_Regulatory": "M_Sign_White_PBR", "Sign_03_Guide": "M_Sign_Guide_PBR"}

var _f := 0
var _s: Node
var _data
var _hw: Curve3D
var _gr: Curve3D
var _len := 0.0
var _junction := 0.0
var _rng := RandomNumberGenerator.new()
var _out: Node3D
var _signs: Node3D
var _barriers: StaticBody3D
var _inst := {}                  # kind -> Array[Transform3D]
var _rail_at := {}               # Vector2i(section, side) -> true
var _taken: Array = []           # [offset, side] of signs
var _trunks: PackedVector3Array
var _rocks: PackedVector3Array
var _rock_r: PackedFloat32Array
var _posts: Array[Transform3D] = []


func _initialize() -> void:
	_s = load(SCENE).instantiate()
	root.add_child(_s)


func _process(_d: float) -> bool:
	_f += 1
	if _f < 5:
		return false
	_rng.seed = 20261221
	_data = _s.get_node("Terrain3D").data
	_hw = Roads.highway_curve(_s.get_node("RoadManager/Highway"))
	_gr = Roads.highway_curve(_s.get_node("RoadManager/GravelRoad"))
	_len = _hw.get_baked_length()
	_junction = _hw.get_closest_offset(_gr.sample_baked(0.0))
	var col := _s.get_node("Environment/Collision")
	_trunks = col.trunks
	_rocks = col.rocks
	_rock_r = col.rock_radii
	_out = Node3D.new()
	_out.name = "Roadside"
	_signs = Node3D.new()
	_signs.name = "Signs"
	_own(_out, _signs)
	_barriers = StaticBody3D.new()
	_barriers.name = "Barriers"
	_barriers.add_to_group(&"road_barrier", true)
	_own(_out, _barriers)
	_guardrails()
	_place_signs()
	_fences()
	_delineators()
	_verge()
	_borders()
	for kind in _inst:
		_multimesh(kind)
	_save()
	quit()
	return true


# --------------------------------------------------------------------- helpers

func _own(parent: Node, n: Node) -> void:
	parent.add_child(n)
	n.owner = _out


func _h(p: Vector3) -> float:
	var y: float = _data.get_height(p)
	return -1000.0 if is_nan(y) else y


func _tan(c: Curve3D, o: float) -> Vector3:
	var l := c.get_baked_length()
	var t := c.sample_baked(minf(o + 1.0, l)) - c.sample_baked(maxf(o - 1.0, 0.0))
	t.y = 0.0
	return t.normalized()


func _side_point(c: Curve3D, o: float, lat: float) -> Vector3:      # lat + = left of the direction of travel
	var t := _tan(c, o)
	return c.sample_baked(o) + Vector3(t.z, 0.0, -t.x) * lat


func _on_ground(c: Curve3D, o: float, lat: float) -> Vector3:
	var p := _side_point(c, o, lat)
	p.y = _h(p)
	return p


## [radius, +1 turning right / -1 turning left]
func _radius(o: float) -> Array:
	var a := _hw.sample_baked(clampf(o - 18.0, 0.0, _len))
	var b := _hw.sample_baked(o)
	var d := _hw.sample_baked(clampf(o + 18.0, 0.0, _len))
	var ang := Vector2(b.x - a.x, b.z - a.z).angle_to(Vector2(d.x - b.x, d.z - b.z))
	return [18.0 / maxf(absf(ang), 1e-4), signf(ang)]


func _gap(o: float, junction_clear: float) -> bool:
	var p := _hw.sample_baked(o)
	return Route.in_pad(Vector2(p.x, p.z), 26.0) or absf(o - _junction) < junction_clear


## 0 on the open road, 1 at the intersection: barriers thin out along it.
func _calm(o: float) -> float:
	return clampf((o - 700.0) / (_junction - 250.0 - 700.0), 0.0, 1.0)


func _obstructed(p: Vector3, r: float) -> bool:
	for t in _trunks:
		if Vector2(t.x - p.x, t.z - p.z).length() < r + 0.3:
			return true
	for i in _rocks.size():
		if Vector2(_rocks[i].x - p.x, _rocks[i].z - p.z).length() < r + _rock_r[i]:
			return true
	return false


func _add(kind: String, t: Transform3D) -> void:
	if not _inst.has(kind):
		_inst[kind] = []
	_inst[kind].append(t)


func _box(size: Vector3, t: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.transform = t
	_own(_barriers, cs)


func _mesh(kind: String) -> Mesh:
	var out := MESH_DIR + kind + ".res"
	if not ResourceLoader.exists(out):
		var src := "res://assets/norwood_road_kit/glb/%s.glb" % kind
		for folder in ["Signs/", "Barriers/", "Rocks/", "Plants/"]:
			if ResourceLoader.exists(GLB + folder + kind + ".glb"):
				src = GLB + folder + kind + ".glb"
		var n: Node = load(src).instantiate()
		var m: Mesh = n.find_children("*", "MeshInstance3D", true, false)[0].mesh
		ResourceSaver.save(m.duplicate(), out)
		n.free()
	return load(out)


# ------------------------------------------------------------------- guardrails

func _guardrails() -> void:
	var count := 0
	var n := int((_junction - 180.0 - 30.0) / SECTION)
	for side: float in [1.0, -1.0]:
		var want: Array[bool] = []
		for k in n:
			var o := 30.0 + k * SECTION
			var c := _calm(o)
			var w := false
			if not _gap(o, 150.0):
				for da in [-14.0, 0.0, 14.0]:
					var r := _radius(o + da)
					if r[1] == side and r[0] < lerpf(330.0, 105.0, c):      # outside of the bend
						w = true
				var drop := _hw.sample_baked(o).y - _h(_side_point(_hw, o, side * 13.0))
				if drop > lerpf(0.75, 1.75, c):
					w = true
			want.append(w)
		# close short holes, drop short pieces
		_tidy(want, true, 9)
		_tidy(want, false, 8)
		var k := 0
		while k < n:
			if not want[k]:
				k += 1
				continue
			var a := k
			while k < n and want[k]:
				_rail(30.0 + k * SECTION, side)
				_rail_at[Vector2i(k, int(side))] = true
				count += 1
				k += 1
			_rail_end(30.0 + a * SECTION, side, true)
			_rail_end(30.0 + k * SECTION, side, false)
	print("guardrail sections: ", count)


func _tidy(want: Array[bool], value: bool, least: int) -> void:
	# runs of `not value` (value = true) or `value` ... shorter than `least` are flipped
	var k := 0
	while k < want.size():
		var a := k
		while k < want.size() and want[k] == want[a]:
			k += 1
		if want[a] != value and k - a < least and (not value or (a > 0 and k < want.size())):
			var blocked := false
			for i in range(a, k):
				blocked = blocked or (value and _gap(30.0 + i * SECTION, 150.0))
			if not blocked:
				for i in range(a, k):
					want[i] = value


func _has_rail(o: float, side: float, margin := 0.0) -> bool:
	for k in range(int((o - margin - 30.0) / SECTION), int((o + margin - 30.0) / SECTION) + 1):
		if _rail_at.has(Vector2i(k, int(side))):
			return true
	return false


## A piece along +X from a to b. Its face (+Z) looks at the road when it runs the right way round.
func _along(a: Vector3, b: Vector3, length: float) -> Transform3D:
	var v := (b - a) / length
	var z := Vector3(v.x, 0.0, v.z).normalized().cross(Vector3.UP)
	return Transform3D(Basis(v, Vector3.UP, z), a)


func _rail(o: float, side: float) -> void:
	var a := _side_point(_hw, o, side * RAIL_LAT) + Vector3.DOWN * 0.12
	var b := _side_point(_hw, o + SECTION, side * RAIL_LAT) + Vector3.DOWN * 0.12
	var t := _along(a, b, SECTION) if side > 0.0 else _along(b, a, SECTION)
	_add("Guardrail_01_Section", t)
	_box(Vector3(3.7, 0.95, 0.3), Transform3D(t.basis.orthonormalized(), t * Vector3(1.83, 0.3, 0.05)))


## The pack's flared end piece reaches from its origin towards -X; the other end of a run is its mirror image.
func _rail_end(o: float, side: float, first: bool) -> void:
	var p := _side_point(_hw, o, side * RAIL_LAT) + Vector3.DOWN * 0.12
	var d := _tan(_hw, o)
	var away := -d if first else d
	var z := Vector3(d.z, 0.0, -d.x) * -side        # towards the road
	var x := -away
	var mi := MeshInstance3D.new()
	mi.name = "RailEnd_%04d_%s" % [int(o), "L" if side > 0.0 else "R"]
	mi.mesh = _mesh("Guardrail_02_End")
	mi.transform = Transform3D(Basis(x, Vector3.UP, z), p)        # mirrored where x, y, z is left-handed
	mi.visibility_range_end = 500.0
	_own(_signs, mi)
	var b := Basis(x, Vector3.UP, x.cross(Vector3.UP))
	_box(Vector3(2.0, 0.9, 0.35), Transform3D(b, p + away * 1.0 + Vector3.UP * 0.3))
	# object marker in front of the end that faces the nearer lane's traffic
	if first == (side < 0.0):
		var q := o - 2.6 if first else o + 2.6
		_sign("marker", _hw, q, side * 5.2, -1.0 if side < 0.0 else 1.0)


# ------------------------------------------------------------------------ signs

func _face_material(face: String, model: String) -> Material:
	var path := FACE_MATS + face + ".tres"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FACE_MATS))
	var m: StandardMaterial3D = load("res://assets/norwood_env/materials/%s.tres" % PLATE_MAT[model]).duplicate()
	m.resource_name = face
	m.albedo_texture = load(FACES + face + ".png")
	m.normal_scale = 0.6
	ResourceSaver.save(m, path)
	m.take_over_path(path)
	return m


## facing -1: read by traffic driving along the curve, +1: by oncoming traffic
func _sign(face: String, c: Curve3D, o: float, lat: float, facing: float, size := 1.0) -> void:
	var model := "Sign_03_Guide"
	for k in PLATE:
		if face.begins_with(k):
			model = PLATE[k]
	var p := _on_ground(c, o, lat)
	var z := _tan(c, o) * facing
	# old posts: a few degrees out of true, turned slightly to the driver
	z = z.rotated(Vector3.UP, deg_to_rad(_rng.randf_range(-4.0, 4.0)))
	var b := Basis(Vector3.UP.cross(z), Vector3.UP, z)
	if size == 1.0:
		b = Basis(z, deg_to_rad(_rng.randf_range(-2.5, 2.5))) * b
	var body := StaticBody3D.new()
	body.name = "%s_%04d%s" % [face, int(o), "" if c == _hw else "_gravel"]
	body.transform = Transform3D(b, p)
	_own(_signs, body)
	var mi := MeshInstance3D.new()
	mi.name = "Model"
	mi.mesh = _mesh(model)
	mi.scale = Vector3.ONE * size
	mi.visibility_range_end = 500.0
	if face != "marker":
		for s in mi.mesh.get_surface_count():
			if "M_Sign" in mi.mesh.surface_get_material(s).resource_path:
				mi.set_surface_override_material(s, _face_material(face, model))
	_own(body, mi)
	var src: Node = load(GLB + "Signs/%s.glb" % model).instantiate()
	for n in src.find_children("*", "CollisionShape3D", true, false):
		var cs := CollisionShape3D.new()
		var hull: ConvexPolygonShape3D = n.shape
		var pts := hull.points
		for i in pts.size():
			pts[i] *= size
		var shape := ConvexPolygonShape3D.new()
		shape.points = pts
		cs.shape = shape
		_own(body, cs)
	src.free()


## A sign for one direction of the highway, on that direction's right-hand side; moved along if one is already there.
func _post(face: String, o: float, along: bool, size := 1.0) -> void:
	var side := -1.0 if along else 1.0
	var step := -8.0 if along else 8.0       # towards the driver
	for tries in 14:
		var free := true
		for e in _taken:
			if e[1] == side and absf(e[0] - o) < 26.0:
				free = false
		if free and not _obstructed(_side_point(_hw, o, side * SIGN_LAT), 0.6 * size):
			break
		o += step
	_taken.append([o, side])
	_sign(face, _hw, o, side * (SIGN_LAT + (size - 1.0) * 0.9), side, size)


func _place_signs() -> void:
	var j := _junction
	# settlement, distances, gas station: 1 mile = 1609 m before the intersection
	_post("lake_pine_ridge", 3130.0, true, 1.5)
	_post("distances", 170.0, true, 1.25)
	_post("gas_1_mile", j - 1609.0, true, 1.15)
	_post("gas_quarter", j - 402.0, true, 1.15)
	_post("side_road_left", j - 160.0, true)
	_post("gas_left", j - 82.0, true, 1.15)
	_post("lake_left", j - 46.0, true)
	_post("side_road_right", j + 175.0, false)
	_post("gas_right", j + 125.0, false)
	_post("pavement_ends", 3705.0, true)
	# speed limits: 60 mph on the open stretches, 50 through the bends, 40 and 35 into the settlement
	for z in [[70.0, 50], [790.0, 60], [1335.0, 50], [2040.0, 50], [2370.0, 60], [2540.0, 50], [3065.0, 40], [3330.0, 35]]:
		_post("speed_%d" % z[1], z[0], true)
	for z in [[3775.0, 35], [3345.0, 50], [2575.0, 60], [2385.0, 50], [1700.0, 50], [1350.0, 60], [800.0, 50]]:
		_post("speed_%d" % z[1], z[0], false)
	_post("reduced_speed", 2990.0, true)
	_post("do_not_pass", 330.0, true)
	_post("do_not_pass", 1500.0, false)
	_bends()
	# the gravel road: stop at the highway, 25 mph beyond the station
	_sign("stop", _gr, 13.0, 6.6, 1.0)
	_sign("speed_25", _gr, 135.0, -4.2, -1.0)
	print("signs: ", _signs.get_child_count())


## Warning signs before sharp bends (both directions), chevrons round the outside of the tightest ones.
func _bends() -> void:
	var bends: Array = []                # [start, end, smallest radius, +1 right / -1 left]
	var o := 40.0
	while o < _len - 40.0:
		var r := _radius(o)
		if r[0] < 140.0:
			var a := o
			var least: float = r[0]
			while o < _len - 40.0 and _radius(o)[0] < 165.0 and _radius(o)[1] == r[1]:
				least = minf(least, _radius(o)[0])
				o += 4.0
			if o - a > 14.0:
				bends.append([a, o, least, r[1]])
		o += 4.0
	for along: bool in [true, false]:
		var skip := false
		for i in bends.size():
			var b: Array = bends[i if along else bends.size() - 1 - i]
			var next: Array = []
			if i + 1 < bends.size():
				next = bends[i + 1 if along else bends.size() - 2 - i]
			if skip:
				skip = false
				continue
			var start: float = b[0] if along else b[1]
			var right: bool = (b[3] > 0.0) == along
			var face := "turn_right" if right else "turn_left"
			if not next.is_empty() and next[3] != b[3]:
				var gap: float = next[0] - b[1] if along else b[0] - next[1]
				if gap < 130.0:
					face = "winding_right" if right else "winding_left"
					skip = true
			var at := start - 80.0 if along else start + 80.0
			if at > 40.0 and at < _len - 60.0 and absf(at - _junction) > 60.0:
				_post(face, at, along)
	for b in bends:
		print("bend %d-%d R%d %s" % [b[0], b[1], b[2], "right" if b[3] > 0.0 else "left"])
		if b[2] > 118.0:
			continue
		var out: float = b[3]             # outside: left (+) of a right-hand bend
		var k := 0
		var q: float = b[0] + 6.0
		while q < b[1]:
			var p := _side_point(_hw, q, out * 6.2)
			var g := _gr.get_closest_point(p)
			if not _gap(q, 60.0) and g.distance_to(p) > 9.0 and not _in_station(p) and not _obstructed(p, 0.4):
				var along := k % 2 == 0
				var right: bool = (b[3] > 0.0) == along
				_sign("chevron_right" if right else "chevron_left", _hw, q, out * 6.2, -1.0 if along else 1.0)
				k += 1
			q += 13.0


func _in_station(p: Vector3) -> bool:
	return p.x > 388.0 and p.x < 440.0 and p.z > -1020.0 and p.z < -968.0


# ----------------------------------------------------------------------- fences

func _fences() -> void:
	var count := 0
	for side: float in [1.0, -1.0]:
		var o := 48.0 + (70.0 if side > 0.0 else 0.0)
		while o < _junction - 200.0:
			var c := _calm(o)
			var length := FENCE * _rng.randi_range(12, 32)
			count += _fence_run(_hw, o, minf(o + length, _junction - 180.0), side * (7.35 if side > 0.0 else 7.9), true)
			o += length + _rng.randf_range(35.0, 90.0) * lerpf(1.0, 6.5, c * c)
	for run in [[70.0, 190.0, 1.0], [300.0, 390.0, -1.0], [700.0, 820.0, 1.0]]:      # the gravel road's, as before
		count += _fence_run(_gr, run[0], run[1], run[2] * 5.0, false)
	print("fence sections: ", count)


func _fence_run(c: Curve3D, from: float, to: float, lat: float, highway: bool) -> int:
	var made := 0
	var open := false
	var o := from
	while o < to:
		var a := _on_ground(c, o, lat)
		var b := _on_ground(c, o + FENCE, lat)
		var mid := (a + b) * 0.5
		var ok := absf(_h(mid) - mid.y) < 0.18 and absf(a.y - b.y) < 0.8 and not _obstructed(mid, 1.7)
		if highway:
			ok = ok and not _gap(o, 175.0) and not _has_rail(o, signf(lat), 9.0)
			for e in _taken:
				if e[1] == signf(lat) and absf(e[0] - o - 1.5) < 4.0:
					ok = false
		if ok:
			var t := _along(a, b, FENCE)
			_add("Fence_01_SplitRail", t)
			_box(Vector3(3.0, 1.25, 0.16), Transform3D(t.basis.orthonormalized(), t * Vector3(1.5, 0.6, 0.0)))
			made += 1
		elif open:
			_end_post(c, o, lat)
		open = ok
		o += FENCE
	if open:
		_end_post(c, o, lat)
	return made


func _end_post(c: Curve3D, o: float, lat: float) -> void:
	var t := _along(_on_ground(c, o, lat), _side_point(c, o + 1.0, lat), 1.0)
	var x := _tan(c, o)
	t.basis = Basis(x, Vector3.UP, x.cross(Vector3.UP))
	_add("Fence_02_EndPost", t)


# ---------------------------------------------------------------- marker posts

func _delineators() -> void:
	var o := 20.0
	while o < _len - 30.0:
		var step := 50.0 if _radius(o)[0] > 260.0 else 25.0
		for side: float in [1.0, -1.0]:
			if _gap(o, 40.0) or _has_rail(o, side, 5.0):
				continue
			var p := _on_ground(_hw, o, side * 5.05)
			if _in_station(p) or _gr.get_closest_point(p).distance_to(p) < 7.0:
				continue
			var z := _tan(_hw, o) * side
			_posts.append(Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), p))
		o += step
	var n := Node3D.new()
	n.name = "MarkerPosts"
	n.set_script(load("res://scripts/marker_posts.gd"))
	n.mesh = _mesh("Sign_05_Delineator")
	var buf := PackedVector3Array()
	for t in _posts:
		buf.append(t.origin)
		buf.append(t.basis.z)
	n.posts = buf
	_own(_out, n)
	print("marker posts: ", _posts.size())


# --------------------------------------------------------------- verge details

func _verge() -> void:
	var o := 2.0
	while o < _len - 14.0:
		for side: float in [1.0, -1.0]:
			if Route.in_pad(Vector2(_hw.sample_baked(o).x, _hw.sample_baked(o).z), 8.0):
				continue
			# grass right up to the gravel strip, in uneven bunches
			var bunch := _rng.randi_range(0, 3)
			for i in bunch:
				var lat := 5.45 + absf(_rng.randfn(0.0, 0.75))
				var kind: String = ["Grass_03_Tuft", "Grass_03_Tuft", "Weed_01_Leafy", "Grass_02_SeedHeads"][_rng.randi_range(0, 3)]
				_scatter(kind, o + _rng.randf_range(-1.6, 1.6), side * lat, 0.45, 0.95, 0.03)
			if _rng.randf() < 0.16:
				_scatter("Prop_GrassTuft", o + _rng.randf_range(-1.0, 1.0), side * _rng.randf_range(5.3, 6.6), 0.7, 1.2, 0.02)
			if _rng.randf() < 0.055:
				_scatter("Rock_05_StoneScatter", o, side * _rng.randf_range(5.9, 8.2), 0.45, 0.95, 0.02)
			if _rng.randf() < 0.05:
				_scatter("Rock_04_Small", o, side * _rng.randf_range(6.2, 9.0), 0.3, 0.7, 0.08)
		o += 2.0


func _scatter(kind: String, o: float, lat: float, smin: float, smax: float, sink: float) -> void:
	o = clampf(o, 0.0, _len)
	var p := _on_ground(_hw, o, lat)
	if p.y < -900.0 or _in_station(p) or _gr.get_closest_point(p).distance_to(p) < 6.5:
		return
	var s := _rng.randf_range(smin, smax)
	var up: Vector3 = _data.get_normal(p)
	var b := Basis(Vector3.UP, _rng.randf() * TAU)
	if not is_nan(up.x):
		b = Basis(Quaternion(Vector3.UP, up.normalized())) * b
	_add(kind, Transform3D(b.scaled(Vector3.ONE * s), p - Vector3.UP * sink * s))


# --------------------------------------------------------- invisible borders

func _borders() -> void:
	var seg := PackedVector3Array()          # pairs of points
	var stop := _junction - 95.0
	for side: float in [1.0, -1.0]:
		var prev := _side_point(_hw, 0.0, side * WALL_LAT)
		var back := _hw.sample_baked(0.0) - _tan(_hw, 0.0) * 20.0
		seg.append_array([back + (prev - _hw.sample_baked(0.0)), prev])
		if side > 0.0:
			seg.append_array([back + (prev - _hw.sample_baked(0.0)), back - (prev - _hw.sample_baked(0.0))])
		var o := 7.0
		while o <= stop:
			var p := _side_point(_hw, o, side * WALL_LAT)
			seg.append_array([prev, p])
			prev = p
			o += 7.0
		# at the open intersection the border turns away from the road, so nobody slips in behind it
		seg.append_array([prev, _side_point(_hw, o - 7.0, side * 75.0)])
	var n := Node3D.new()
	n.name = "InvisibleBorders"
	n.set_script(load("res://scripts/invisible_borders.gd"))
	n.road = seg
	n.lake = _lake_line()
	_own(_out, n)
	print("border segments: road %d, lake %d" % [n.road.size() / 2, n.lake.size() / 2])


## The line where the water is KNEE deep (lake and river), as short straight pieces.
func _lake_line() -> PackedVector3Array:
	var level := WATER - KNEE
	var step := 2.0
	var x0 := -700.0
	var z0 := -2040.0
	var w := 860
	var h := 880
	var g := PackedFloat32Array()
	g.resize(w * h)
	for j in h:
		for i in w:
			var y := _h(Vector3(x0 + i * step, 0.0, z0 + j * step))
			g[j * w + i] = y - level if y > -900.0 else 5.0
	# marching squares: every cell edge is a key, so pieces can be chained
	var links := {}                    # edge key -> Array of neighbour keys
	var pos := {}
	for j in h - 1:
		for i in w - 1:
			var a := g[j * w + i]
			var b := g[j * w + i + 1]
			var c := g[(j + 1) * w + i + 1]
			var d := g[(j + 1) * w + i]
			var hits: Array[Vector3i] = []
			if (a < 0.0) != (b < 0.0):
				hits.append(_edge(pos, Vector3i(i, j, 0), Vector2(x0 + (i + a / (a - b)) * step, z0 + j * step)))
			if (b < 0.0) != (c < 0.0):
				hits.append(_edge(pos, Vector3i(i + 1, j, 1), Vector2(x0 + (i + 1) * step, z0 + (j + b / (b - c)) * step)))
			if (d < 0.0) != (c < 0.0):
				hits.append(_edge(pos, Vector3i(i, j + 1, 0), Vector2(x0 + (i + d / (d - c)) * step, z0 + (j + 1) * step)))
			if (a < 0.0) != (d < 0.0):
				hits.append(_edge(pos, Vector3i(i, j, 1), Vector2(x0 + i * step, z0 + (j + a / (a - d)) * step)))
			for q in range(0, hits.size() - 1, 2):
				for pair in [[hits[q], hits[q + 1]], [hits[q + 1], hits[q]]]:
					if not links.has(pair[0]):
						links[pair[0]] = []
					links[pair[0]].append(pair[1])
	var out := PackedVector3Array()
	var seen := {}
	for ends_only: bool in [true, false]:
		for key in links:
			if seen.has(key) or (ends_only and links[key].size() != 1):
				continue
			var line := PackedVector2Array()
			var k: Vector3i = key
			while true:
				seen[k] = true
				line.append(pos[k])
				var more := false
				for nb in links[k]:
					if not seen.has(nb):
						k = nb
						more = true
						break
				if not more:
					break
			if not ends_only and line.size() > 2:
				line.append(line[0])
			if line.size() < 8:
				continue               # puddles
			var s := _simplify(line, 0.35)
			for i in s.size() - 1:
				out.append(Vector3(s[i].x, WATER, s[i].y))
				out.append(Vector3(s[i + 1].x, WATER, s[i + 1].y))
	return out


func _edge(pos: Dictionary, key: Vector3i, p: Vector2) -> Vector3i:
	pos[key] = p
	return key


func _simplify(line: PackedVector2Array, tol: float) -> PackedVector2Array:
	var keep := {0: true, line.size() - 1: true}
	var stack: Array = [[0, line.size() - 1]]
	if line[0].distance_to(line[-1]) < 0.01:
		var m := line.size() / 2
		keep[m] = true
		stack = [[0, m], [m, line.size() - 1]]
	while not stack.is_empty():
		var r: Array = stack.pop_back()
		var worst := 0.0
		var at := -1
		for i in range(r[0] + 1, r[1]):
			var d := Geometry2D.get_closest_point_to_segment(line[i], line[r[0]], line[r[1]]).distance_to(line[i])
			if d > worst:
				worst = d
				at = i
		if at >= 0 and (worst > tol or r[1] - r[0] > 14):
			if worst <= tol:
				at = (int(r[0]) + int(r[1])) / 2
			keep[at] = true
			stack.append([r[0], at])
			stack.append([at, r[1]])
	var ids := keep.keys()
	ids.sort()
	var out := PackedVector2Array()
	for i in ids:
		out.append(line[i])
	return out


# ----------------------------------------------------------------------- write

## [mesh, visible to, shadows] per kind; grass has two LOD tiers with their own fade bands in the material
func _tiers(kind: String) -> Array:
	if kind.begins_with("Grass_") or kind.begins_with("Weed_"):
		return [[load(LOD_MESH_DIR + kind + "_grass1.res"), 30.0, false], [load(LOD_MESH_DIR + kind + "_grass2.res"), 80.0, false]]
	if kind == "Rock_04_Small":
		return [[load(LOD_MESH_DIR + kind + "_rock1.res"), 41.0, false], [load(LOD_MESH_DIR + kind + "_rock2.res"), 180.0, false]]
	var far: float = {"Guardrail_01_Section": 700.0, "Fence_01_SplitRail": 320.0, "Fence_02_EndPost": 200.0,
		"Prop_GrassTuft": 60.0, "Rock_05_StoneScatter": 60.0}[kind]
	return [[_mesh(kind), far, far > 100.0]]


func _multimesh(kind: String) -> void:
	var group := Node3D.new()
	group.name = kind
	_own(_out, group)
	var tiers := _tiers(kind)
	var size := 64.0 if float(tiers[0][1]) < 100.0 else 128.0
	var blocks := {}
	for t in _inst[kind]:
		var key := Vector2i(floori(t.origin.x / size), floori(t.origin.z / size))
		if not blocks.has(key):
			blocks[key] = []
		blocks[key].append(t)
	for key in blocks:
		var org := Vector3.ZERO
		for t in blocks[key]:
			org += t.origin / blocks[key].size()
		var reach := 0.0
		for t in blocks[key]:
			reach = maxf(reach, org.distance_to(t.origin))
		for i in tiers.size():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = tiers[i][0]
			mm.instance_count = blocks[key].size()
			for k in blocks[key].size():
				var t: Transform3D = blocks[key][k]
				mm.set_instance_transform(k, Transform3D(t.basis, t.origin - org))
			var mi := MultiMeshInstance3D.new()
			mi.name = "C_%d_%d_%d" % [key.x, key.y, i]
			mi.multimesh = mm
			mi.position = org
			mi.visibility_range_end = tiers[i][1] + reach
			if not tiers[i][2]:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_own(group, mi)
	print("%-24s %5d in %d blocks" % [kind, _inst[kind].size(), blocks.size()])


func _save() -> void:
	# the older props out of the Environment component
	var env: Node = load(ENV).instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	var gone := 0
	for name in REPLACED:
		var n := env.get_node_or_null(name)
		if n:
			env.remove_child(n)
			n.free()
			gone += 1
	if gone > 0:
		var pe := PackedScene.new()
		pe.pack(env)
		print("environment: %d groups replaced, err=%d" % [gone, ResourceSaver.save(pe, ENV, ResourceSaver.FLAG_COMPRESS)])
	env.free()
	var ps := PackedScene.new()
	ps.pack(_out)
	print("saved ", OUT, " err=", ResourceSaver.save(ps, OUT, ResourceSaver.FLAG_COMPRESS))
	_out.free()
