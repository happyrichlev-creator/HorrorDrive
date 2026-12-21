extends SceneTree
## Populates res://scenes/ForestHighway.tscn with the norwood_env assets: forest, undergrowth, rocks, guardrails,
## signs, poles with wires and fences. Plants go to DATA_OUT and are drawn by forest_streamer.gd with per-plant LOD
## fades; distant trees are impostors (run bake_tree_impostors.gd first).
## The result is one binary component (OUT) instanced as the node "Environment"; safe to run again.
## Not with --headless: the dummy renderer does not keep MultiMesh transforms.
##   godot --path <project> -s res://scripts/tools/build_forest_highway_environment.gd

const Route = preload("res://scripts/tools/forest_highway_route.gd")
const Roads = preload("res://scripts/tools/build_forest_highway_road.gd")
const SCENE := "res://scenes/ForestHighway.tscn"
const OUT := "res://terrain/forest_highway_environment.scn"
const GLB := "res://assets/norwood_env/glb/"
const MESH_DIR := "res://assets/norwood_env/mesh/"
const CHUNK := 64.0
const FAR_CHUNK := 160.0           # background trees
const CELL := 4                    # coarse distance grid, metres
const X0 := -1024
const Z0 := -2048
const W := 512
const H := 1024
const WATER := 17.8

# kind -> [asset folder]
const KINDS := {
	"Pine_01_ScotsTall": ["Trees"],
	"Pine_02_SpruceDense": ["Trees"],
	"Pine_03_FirSparse": ["Trees"],
	"Pine_04_SpruceCompact": ["Trees"],
	"Pine_05_FirSpire": ["Trees"],
	"Tree_01_Birch": ["Trees"],
	"Tree_02_BroadGreen": ["Trees"],
	"Tree_03_AutumnSmall": ["Trees"],
	"Bush_01_Leafy": ["Plants"],
	"Bush_02_Bare": ["Plants"],
	"Bush_03_Round": ["Plants"],
	"Bush_04_Berry": ["Plants"],
	"Fern_01": ["Plants"],
	"Weed_01_Leafy": ["Plants"],
	"Grass_01_TallClump": ["Plants"],
	"Grass_02_SeedHeads": ["Plants"],
	"Grass_03_Tuft": ["Plants"],
	"Rock_01_BoulderLarge": ["Rocks"],
	"Rock_02_BoulderFlat": ["Rocks"],
	"Rock_03_Angular": ["Rocks"],
	"Rock_04_Small": ["Rocks"],
}
const PROPS := {
	"Guardrail_01_Section": ["Barriers", 700], "Guardrail_02_End": ["Barriers", 700],
	"Fence_01_SplitRail": ["Barriers", 450], "Fence_02_EndPost": ["Barriers", 450],
	"Sign_01_WarningCurve": ["Signs", 700], "Sign_02_Regulatory": ["Signs", 700], "Sign_03_Guide": ["Signs", 700],
	"Sign_05_Delineator": ["Signs", 400], "Pole_01_Transformer": ["Utility", 1300], "Pole_02_Standard": ["Utility", 1300],
	"PowerLine_Span_40m": ["Utility", 900],
}

var _f := 0
var _scene: Node
var _data
var _rng := RandomNumberGenerator.new()
var _noise := FastNoiseLite.new()
var _hw: Curve3D
var _gr: Curve3D
var _buckets := {}                 # Vector2i(32 m) -> Array of [Vector2, left normal, is_highway]
var _wires: Array = []             # pole positions (Vector2)
var _wd := PackedFloat32Array()    # distance to water, metres
var _rd := PackedFloat32Array()    # coarse distance to any road
var _inst := {}                    # kind -> chunk -> Array[Transform3D]
var _trunks := PackedVector3Array()
var _rocks := PackedVector3Array()
var _rock_r := PackedFloat32Array()
var _rails: Array = []             # [transform] for collision
var _far := false
var _keep_out: Array = []          # [Vector2, radius]


func _initialize() -> void:
	_scene = load(SCENE).instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	root.add_child(_scene)


func _process(_d: float) -> bool:
	_f += 1
	if _f < 4:
		return false
	_rng.seed = 20261219
	_noise.seed = 5
	_noise.frequency = 0.012
	_data = _scene.get_node("Terrain3D").data
	_hw = Roads.highway_curve(_scene.get_node("RoadManager/Highway"))
	_gr = Roads.highway_curve(_scene.get_node("RoadManager/GravelRoad"))
	var old := _scene.get_node_or_null("Environment")      # drop the previous version before writing the new one
	if old:
		_scene.remove_child(old)
		old.free()
	_grids()
	_props()
	_scatter()
	_write()
	quit()
	return true


func _h(p: Vector2) -> float:
	var y: float = _data.get_height(Vector3(p.x, 0, p.y))
	return -1000.0 if is_nan(y) else y


func _grids() -> void:
	_wd.resize(W * H)
	_rd.resize(W * H)
	_wd.fill(1e6)
	_rd.fill(1e6)
	for j in H:
		for i in W:
			var y := _h(Vector2(X0 + i * CELL, Z0 + j * CELL))
			if y > -900.0 and y < WATER:
				_wd[j * W + i] = 0.0
	for pair in [[_hw, true], [_gr, false]]:
		var c: Curve3D = pair[0]
		var o := 0.0
		while o < c.get_baked_length():
			var p := c.sample_baked(o)
			var t := _tan(c, o)
			var p2 := Vector2(p.x, p.z)
			var key := Vector2i(floori(p2.x / 32.0), floori(p2.y / 32.0))
			if not _buckets.has(key):
				_buckets[key] = []
			_buckets[key].append([p2, Vector2(t.z, -t.x), pair[1]])
			_rd[clampi(int((p.z - Z0) / CELL), 0, H - 1) * W + clampi(int((p.x - X0) / CELL), 0, W - 1)] = 0.0
			o += 2.0
	_chamfer(_wd)
	_chamfer(_rd)
	for c in [_hw, _gr]:
		var l: float = c.get_baked_length()
		var e: Vector3 = c.sample_baked(l)
		var t := _tan(c, l - 1.0)
		var ahead := 12.0 if c == _hw else 6.0
		_keep_out.append([Vector2(e.x + t.x * ahead, e.z + t.z * ahead), 21.0 if c == _hw else 15.0])
		if c == _gr:
			_keep_out.append([Vector2(e.x + t.x * 19.0, e.z + t.z * 19.0), 15.0])


func _tan(c: Curve3D, o: float) -> Vector3:
	var l := c.get_baked_length()
	var t := c.sample_baked(minf(o + 1.0, l)) - c.sample_baked(maxf(o - 1.0, 0.0))
	t.y = 0.0
	return t.normalized()


func _chamfer(g: PackedFloat32Array) -> void:
	var a := float(CELL)
	var b := CELL * 1.414
	for j in range(1, H):
		for i in range(1, W - 1):
			var k := j * W + i
			g[k] = minf(g[k], minf(minf(g[k - 1], g[k - W]) + a, minf(g[k - W - 1], g[k - W + 1]) + b))
	for j in range(H - 2, -1, -1):
		for i in range(W - 2, 0, -1):
			var k := j * W + i
			g[k] = minf(g[k], minf(minf(g[k + 1], g[k + W]) + a, minf(g[k + W + 1], g[k + W - 1]) + b))


## [distance to the highway, signed side (+ = left), distance to the gravel road]; 99 when further than ~32 m
func _road(p: Vector2) -> Array:
	var dh := 99.0
	var side := 0.0
	var dg := 99.0
	var k := Vector2i(floori(p.x / 32.0), floori(p.y / 32.0))
	for a in range(-1, 2):
		for b in range(-1, 2):
			for e in _buckets.get(k + Vector2i(a, b), []):
				var d: float = p.distance_to(e[0])
				if e[2]:
					if d < dh:
						dh = d
						side = (p - e[0]).dot(e[1])
				elif d < dg:
					dg = d
	return [dh, side, dg]


func _blocked(p: Vector2, extra: float) -> bool:
	if Route.in_pad(p, 3.0 + extra):
		return true
	for k in _keep_out:
		if p.distance_to(k[0]) < k[1] + extra:
			return true
	return false


func _add(kind: String, t: Transform3D) -> void:
	var size := FAR_CHUNK if _far else CHUNK
	var c := Vector3i(floori(t.origin.x / size), floori(t.origin.z / size), 1 if _far else 0)
	if not _inst.has(kind):
		_inst[kind] = {}
	if not _inst[kind].has(c):
		_inst[kind][c] = []
	_inst[kind][c].append(t)


func _pick(list: Array) -> String:
	var tot := 0.0
	for e in list:
		tot += e[1]
	var r := _rng.randf() * tot
	for e in list:
		r -= e[1]
		if r <= 0.0:
			return e[0]
	return list[0][0]


# --------------------------------------------------------------------- scatter

func _plant(kind: String, p: Vector2, smin: float, smax: float, sink: float, tilt := 0.0) -> Transform3D:
	var s := _rng.randf_range(smin, smax)
	var b := Basis(Vector3.UP, _rng.randf() * TAU)
	if tilt > 0.0:
		var n: Vector3 = _data.get_normal(Vector3(p.x, 0, p.y))
		if not is_nan(n.x):
			var up := Vector3.UP.lerp(n, tilt).normalized()
			b = Basis(Quaternion(Vector3.UP, up)) * b
	var t := Transform3D(b.scaled(Vector3.ONE * s), Vector3(p.x, _h(p) - sink * s, p.y))
	_add(kind, t)
	return t


func _scatter() -> void:
	for j in range(1, H - 1):
		for i in range(1, W - 1):
			var k := j * W + i
			var rd := _rd[k]
			var wd := _wd[k]
			var c := Vector2(X0 + i * CELL, Z0 + j * CELL)
			var y := _h(c)
			if y < -900.0:
				continue
			var n: Vector3 = _data.get_normal(Vector3(c.x, 0, c.y))
			var flat := n.y if not is_nan(n.y) else 0.0
			if rd > 80.0 and wd > 65.0:
				_far_tree(c, flat)
				continue
			_trees(c, rd, wd, flat)
			if rd < 34.0 or wd < 26.0:
				_under(c, rd, wd, flat)


func _jit(c: Vector2, r := 2.0) -> Vector2:
	return c + Vector2(_rng.randf_range(-r, r), _rng.randf_range(-r, r))


func _trees(c: Vector2, rd: float, wd: float, flat: float) -> void:
	var dens := 0.0
	if rd < 95.0:
		dens = 0.44 if rd < 30.0 else 0.18
	if wd < 65.0:
		dens = maxf(dens, 0.28)
	if wd < 9.0:
		dens *= 0.35
	if flat < 0.72 or _rng.randf() > dens:
		return
	var p := _jit(c, 1.7)
	if _h(p) < WATER + 0.7 or _blocked(p, 5.0):
		return
	var r := _road(p)
	var broad := _noise.get_noise_2d(p.x, p.y) > 0.22
	var kind := _pick([["Pine_02_SpruceDense", 5], ["Pine_05_FirSpire", 4], ["Pine_04_SpruceCompact", 3],
		["Pine_01_ScotsTall", 2], ["Pine_03_FirSparse", 2], ["Tree_01_Birch", 5.0 if broad else 0.5],
		["Tree_02_BroadGreen", 3.0 if broad else 0.2], ["Tree_03_AutumnSmall", 2.0 if broad else 0.2]])
	var clear := 10.0 if kind != "Tree_02_BroadGreen" else 12.5
	if r[0] < clear or r[2] < clear - 2.5:
		return
	if r[1] > 0.0 and r[0] < 13.0:      # left side: keep the power line free
		return
	var t := _plant(kind, p, 0.8, 1.25, 0.12)
	if r[0] < 24.0 or r[2] < 20.0:
		_trunks.append(t.origin)


## Cheap trees over the rest of the valley and the slopes, so no bare ground shows behind the forest.
func _far_tree(c: Vector2, flat: float) -> void:
	if flat < 0.45 or _rng.randf() > 0.14:
		return
	var p := _jit(c, 2.0)
	if _h(p) < WATER + 0.7 or _blocked(p, 5.0):
		return
	var broad := _noise.get_noise_2d(p.x, p.y) > 0.25
	var kind := _pick([["Pine_02_SpruceDense", 5], ["Pine_05_FirSpire", 4], ["Pine_04_SpruceCompact", 3],
		["Pine_01_ScotsTall", 1], ["Tree_01_Birch", 3.0 if broad else 0.2], ["Tree_02_BroadGreen", 2.0 if broad else 0.1]])
	_far = true
	_plant(kind, p, 0.85, 1.35, 0.25)
	_far = false


func _under(c: Vector2, rd: float, wd: float, flat: float) -> void:
	if flat < 0.6:
		return
	var near_road := rd < 34.0
	# grass: thick on the verges and by the water, thin under the trees
	var count := 5 if rd < 18.0 else (3 if wd < 16.0 else 1)
	for q in count:
		var p := _jit(c)
		if _h(p) < WATER + 0.15 or _blocked(p, -2.0):
			continue
		var r := _road(p)
		if r[0] < 7.0 or r[2] < 3.6:
			continue
		var kind := _pick([["Grass_03_Tuft", 5], ["Grass_01_TallClump", 3], ["Grass_02_SeedHeads", 2], ["Weed_01_Leafy", 2]])
		_plant(kind, p, 0.7, 1.2, 0.03, 0.6)
	# ferns and bushes at the forest edge
	if _rng.randf() < (0.6 if near_road else 0.35):
		var p := _jit(c)
		var r := _road(p)
		if r[0] > 9.0 and r[2] > 5.0 and _h(p) > WATER + 0.3 and not _blocked(p, 1.0):
			if _rng.randf() < 0.55:
				for q in _rng.randi_range(1, 3):
					var p3 := _jit(p, 1.2)
					var r3 := _road(p3)
					if r3[0] > 8.0 and r3[2] > 4.2 and _h(p3) > WATER + 0.3:
						_plant("Fern_01", p3, 0.8, 1.4, 0.03, 0.5)
			else:
				_plant(_pick([["Bush_01_Leafy", 3], ["Bush_03_Round", 3], ["Bush_04_Berry", 3], ["Bush_02_Bare", 1]]), p, 0.7, 1.2, 0.05, 0.3)
	# rocks: shore and river banks thick, some along the road
	var rock_p := 0.0
	if wd < 8.0:
		rock_p = 0.5
	elif rd < 26.0:
		rock_p = 0.09
	if _rng.randf() < rock_p:
		var p := _jit(c)
		var r := _road(p)
		if r[0] > 8.0 and r[2] > 4.5 and _h(p) > WATER - 0.7 and not _blocked(p, 0.0):
			var shore := wd < 8.0
			var kind := _pick([["Rock_01_BoulderLarge", 2.0 if shore else 0.6], ["Rock_02_BoulderFlat", 3.0 if shore else 1.0],
				["Rock_03_Angular", 3], ["Rock_04_Small", 3]])
			var big := kind.begins_with("Rock_01") or kind.begins_with("Rock_02")
			if big and (r[0] < 11.0 or r[2] < 7.0):
				kind = "Rock_04_Small"
				big = false
			var t := _plant(kind, p, 0.6, 1.5, 0.12, 0.7)
			if big and (r[0] < 30.0 or r[2] < 30.0):
				var rad := (0.85 if kind.begins_with("Rock_01") else 0.6) * t.basis.get_scale().x
				_rocks.append(t.origin + Vector3.UP * rad * 0.35)
				_rock_r.append(rad)


# ----------------------------------------------------------------- road props

func _radius(o: float) -> Array:
	var a := _hw.sample_baked(o - 18.0)
	var b := _hw.sample_baked(o)
	var d := _hw.sample_baked(o + 18.0)
	var u := Vector2(b.x - a.x, b.z - a.z)
	var v := Vector2(d.x - b.x, d.z - b.z)
	var ang := u.angle_to(v)
	return [18.0 / maxf(absf(ang), 1e-4), signf(ang)]


func _side_point(c: Curve3D, o: float, lat: float) -> Vector3:      # lat + = left
	var t := _tan(c, o)
	return c.sample_baked(o) + Vector3(t.z, 0, -t.x) * lat


func _gap(o: float, junction: float) -> bool:
	var p := _hw.sample_baked(o)
	return Route.in_pad(Vector2(p.x, p.z), 30.0) or absf(o - junction) < 55.0


func _props() -> void:
	var l := _hw.get_baked_length()
	var junction := _hw.get_closest_offset(_gr.sample_baked(0.0))
	# guardrails on the outside of bends (and beside drops), in runs of 3.66 m sections
	var sec := 3.66
	for side in [1.0, -1.0]:
		var run: Array = []
		var o := 30.0
		while o < l - 45.0:
			var want := false
			if not _gap(o, junction):
				for da in [-12.0, 0.0, 12.0]:
					var r := _radius(o + da)
					# angle_to > 0 (x, z plane) = turning right -> outside is the left
					if r[0] < 135.0 and r[1] == side:
						want = true
				var q := _side_point(_hw, o, side * 14.0)
				if _hw.sample_baked(o).y - _h(Vector2(q.x, q.z)) > 2.2:
					want = true
			if want:
				run.append(o)
			if not want or o + sec >= l - 45.0:
				if run.size() >= 4:
					for x in run:
						_rail(x, sec, side)
				run.clear()
			o += sec
	var railed := {}
	for r in _rails:
		railed[Vector2i(int(r[1] / 10.0), int(r[2]))] = true
	# delineators
	var d := 20.0
	while d < l - 40.0:
		for side in [1.0, -1.0]:
			if not _gap(d, junction) and not railed.has(Vector2i(int(d / 10.0), int(side))):
				_stand("Sign_05_Delineator", _hw, d, side * 5.0, -1.0 if side < 0.0 else 1.0)
		d += 50.0
	# curve warnings before sharp bends, both directions
	var last_n := -1000.0
	var last_s := -1000.0
	d = 60.0
	while d < l - 60.0:
		if _radius(d)[0] < 120.0:
			if d - last_n > 250.0 and d > 160.0 and not _gap(d - 90.0, junction):
				_stand("Sign_01_WarningCurve", _hw, d - 90.0, -6.3, -1.0)
			last_n = d
		d += 10.0
	d = l - 60.0
	last_s = l + 1000.0
	while d > 60.0:
		if _radius(d)[0] < 120.0:
			if last_s - d > 250.0 and d < l - 160.0 and not _gap(d + 90.0, junction):
				_stand("Sign_01_WarningCurve", _hw, d + 90.0, 6.3, 1.0)
			last_s = d
		d -= 10.0
	_stand("Sign_02_Regulatory", _hw, 90.0, -6.3, -1.0)
	_stand("Sign_02_Regulatory", _hw, 2000.0, -6.3, -1.0)
	_stand("Sign_02_Regulatory", _hw, l - 120.0, 6.3, 1.0)
	_stand("Sign_03_Guide", _hw, junction - 80.0, -6.5, -1.0)
	_stand("Sign_03_Guide", _hw, _hw.get_closest_offset(Vector3(Route.pad_point(-50.0, 70.0).x, 52, Route.pad_point(-50.0, 70.0).y)) - 100.0, -6.5, -1.0)
	# poles on the left side, wires between them
	var poles: Array = []
	var o := 12.0
	while o < l - 30.0:
		var best := Vector3.INF
		for s in [0.0, 5.0, -5.0, 9.0, -9.0]:
			var p := _side_point(_hw, o + s, 8.6)
			if _road(Vector2(p.x, p.z))[2] > 6.0:
				best = p
				break
		if best != Vector3.INF:
			best.y = _h(Vector2(best.x, best.z))
			poles.append(best)
		o += 40.0
	for i in poles.size():
		var a: Vector3 = poles[maxi(i - 1, 0)]
		var b: Vector3 = poles[mini(i + 1, poles.size() - 1)]
		var f := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		_add("Pole_01_Transformer" if i % 6 == 3 else "Pole_02_Standard",
			Transform3D(Basis(Vector3.UP.cross(f), Vector3.UP, f), poles[i]))
		_trunks.append(poles[i])
		if i < poles.size() - 1:
			var v: Vector3 = poles[i + 1] - poles[i]
			var x := Vector3.UP.cross(Vector3(v.x, 0, v.z).normalized())
			_add("PowerLine_Span_40m", Transform3D(Basis(-x, Vector3.UP, -v / 40.0), poles[i]))
	# split-rail fences beside the gravel road
	for run in [[70.0, 190.0, 1.0], [300.0, 390.0, -1.0], [700.0, 820.0, 1.0]]:
		var s: float = run[0]
		while s < run[1]:
			_segment("Fence_01_SplitRail", _gr, s, 3.0, run[2] * 5.0, 1.0, true)
			s += 3.0
		_segment("Fence_02_EndPost", _gr, s, 3.0, run[2] * 5.0, 1.0, true)
	# Rails, signs, marker posts and fences now come from build_forest_highway_roadside.gd (forest_highway_roadside.scn).
	for kind: String in PROPS:
		if not (kind.begins_with("Pole") or kind.begins_with("PowerLine")):
			_inst.erase(kind)
	_rails.clear()
	print("poles %d" % poles.size())


## A piece that runs along +X between two points beside the road.
func _segment(kind: String, c: Curve3D, o: float, len: float, lat: float, flip: float, on_ground: bool) -> Transform3D:
	var a := _side_point(c, o, lat)
	var b := _side_point(c, o + len, lat)
	if on_ground:
		a.y = _h(Vector2(a.x, a.z))
		b.y = _h(Vector2(b.x, b.z))
	else:
		a.y -= 0.12
		b.y -= 0.12
	if flip < 0.0:
		var q := a
		a = b
		b = q
	var v := (b - a) / len
	var z := Vector3(v.x, 0, v.z).normalized().cross(Vector3.UP)
	var t := Transform3D(Basis(v, Vector3.UP, z), a)
	_add(kind, t)
	return t


func _rail(o: float, sec: float, side: float) -> void:
	# the rail's face (+Z) looks at the road
	var t := _segment("Guardrail_01_Section", _hw, o, sec, side * 4.75, side, false)
	_rails.append([t, o, side])


func _stand(kind: String, c: Curve3D, o: float, lat: float, facing: float) -> void:
	# facing -1: read by traffic driving along the curve, +1: by oncoming traffic
	var p := _side_point(c, o, lat)
	p.y = _h(Vector2(p.x, p.z))
	var z := _tan(c, o) * facing
	_add(kind, Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), p))


# ----------------------------------------------------------------------- write

## Fade bands in metres: [fade-in start, end, fade-out start, end]
const NEVER := 1.0e6
const BANDS := {
	# 2026-12-21 (performance, wind): impostors from 100 m (was 130-170), LOD2 trees from 28 m (was 40), tree shadows
	# end at 40-52 m (was 62-78), grass and bushes end sooner
	"tree0": [-2.0, -1.0, 17.0, 24.0], "tree1": [17.0, 24.0, 28.0, 36.0], "tree2": [28.0, 36.0, 100.0, 125.0],
	"treeS": [-2.0, -1.0, 40.0, 52.0], "treeI": [100.0, 125.0, NEVER, NEVER + 1.0],
	"bush1": [-2.0, -1.0, 28.0, 38.0], "bush2": [28.0, 38.0, 110.0, 135.0],
	"grass1": [-2.0, -1.0, 18.0, 27.0], "grass2": [18.0, 27.0, 58.0, 75.0],
	"rockB0": [-2.0, -1.0, 18.0, 26.0], "rockB1": [18.0, 26.0, 60.0, 80.0], "rockB2": [60.0, 80.0, 380.0, 450.0],
	"rock1": [-2.0, -1.0, 28.0, 38.0], "rock2": [28.0, 38.0, 130.0, 170.0],
}
## kind class -> [[source LOD, band, block size, shadow (0 off, 1 on, 2 only)], ...]
const TIERS := {
	"tree": [[1, "tree1", 32, 0], [2, "tree2", 64, 0], [2, "treeS", 32, 2]],
	"bush": [[1, "bush1", 32, 0], [2, "bush2", 64, 0]],
	"grass": [[1, "grass1", 32, 0], [2, "grass2", 64, 0]],
	"rockB": [[0, "rockB0", 32, 1], [1, "rockB1", 32, 1], [2, "rockB2", 64, 0]],
	"rock": [[1, "rock1", 32, 0], [2, "rock2", 64, 0]],
}
const TREES := ["Pine_01_ScotsTall", "Pine_02_SpruceDense", "Pine_03_FirSparse", "Pine_04_SpruceCompact",
	"Pine_05_FirSpire", "Tree_01_Birch", "Tree_02_BroadGreen", "Tree_03_AutumnSmall"]      # = atlas columns
const DATA_OUT := "res://terrain/forest_highway_plants.res"
const LOD_MESH_DIR := "res://assets/norwood_env/mesh_lod/"
const LOD_MAT_DIR := "res://assets/norwood_env/materials/lod/"
const IMPOSTOR := "res://assets/norwood_env/impostors/"
const FAR_BLOCK := 256.0

var _mats := {}


func _class(kind: String) -> String:
	if kind in TREES:
		return "tree"
	if kind.begins_with("Bush"):
		return "bush"
	if kind.begins_with("Rock_01") or kind.begins_with("Rock_02"):
		return "rockB"
	return "rock" if kind.begins_with("Rock") else "grass"


## The asset's mesh without changes (imported LOD mesh, shared materials).
func _mesh(kind: String, folder: String, lod: int) -> Mesh:
	var fname := kind + ("" if lod == 0 else "_LOD%d" % lod)
	var out := MESH_DIR + fname + ".res"
	if not ResourceLoader.exists(out):
		var n: Node = load(GLB + folder + "/" + ("" if lod == 0 else "LOD/") + fname + ".glb").instantiate()
		var m: Mesh = n.find_children("*", "MeshInstance3D", true, false)[0].mesh
		ResourceSaver.save(m.duplicate(), out)
		n.free()
	return load(out)


## The same material with the per-plant fade band; one shared file per material and band.
func _lod_material(src: Material, band: String, far: bool) -> Material:
	var id := "%s_%s" % [src.resource_path.get_file().get_basename(), band]
	if _mats.has(id):
		return _mats[id]
	var path := LOD_MAT_DIR + id + ".tres"
	var m := ShaderMaterial.new()
	if src is ShaderMaterial:
		m.shader = load("res://shaders/veg_card_%s.gdshader" % ("far" if far else "near"))
		for p in ["albedo_texture", "roughness_texture", "normal_texture", "albedo_tint", "normal_strength",
				"specular", "translucency", "alpha_scissor"]:
			if far and p in ["roughness_texture", "normal_texture", "normal_strength"]:
				continue
			var v = src.get_shader_parameter(p)
			if v != null:
				m.set_shader_parameter(p, v)
	else:
		var b: BaseMaterial3D = src
		m.shader = load("res://shaders/veg_solid.gdshader")
		m.set_shader_parameter("albedo_texture", b.albedo_texture)
		m.set_shader_parameter("roughness_texture", b.roughness_texture)
		m.set_shader_parameter("normal_texture", b.normal_texture)
		m.set_shader_parameter("albedo_tint", b.albedo_color)
		m.set_shader_parameter("use_vertex_color", 1.0 if b.vertex_color_use_as_albedo else 0.0)
	var r: Array = BANDS[band]
	m.set_shader_parameter("lod_range", Vector4(r[0], r[1], r[2], r[3]))
	ResourceSaver.save(m, path)
	m.take_over_path(path)
	_mats[id] = m
	return m


func _lod_mesh(kind: String, lod: int, band: String) -> Mesh:
	var m: ArrayMesh = _mesh(kind, KINDS[kind][0], lod).duplicate()
	for s in m.get_surface_count():
		m.surface_set_material(s, _lod_material(m.surface_get_material(s), band, band in ["tree2", "treeS", "bush2", "grass2"]))
	var path := LOD_MESH_DIR + "%s_%s.res" % [kind, band]
	ResourceSaver.save(m, path)
	m.take_over_path(path)
	return m


func _floats(t: Transform3D) -> PackedFloat32Array:
	var b := t.basis
	var o := t.origin
	return PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])


func _write() -> void:
	for d in [MESH_DIR, LOD_MESH_DIR, LOD_MAT_DIR]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	var env := Node3D.new()
	env.name = "Environment"
	var data: Resource = load("res://scripts/forest_data.gd").new()
	data.hero_distance = BANDS.tree0[3]
	var far_blocks := {}
	var tiers: Array[Dictionary] = []
	for kind in _inst:
		var all: Array = []
		for c in _inst[kind]:
			all.append_array(_inst[kind][c])
		print("%-24s %6d" % [kind, all.size()])
		if not KINDS.has(kind):
			_write_props(env, kind, all)
			continue
		# sort into 32 m cells, the four cells of a 64 m block one after the other
		var cells := {}
		for t in all:
			var key := Vector2i(floori(t.origin.x / 32.0), floori(t.origin.z / 32.0))
			if not cells.has(key):
				cells[key] = []
			cells[key].append(t)
		var keys := cells.keys()
		keys.sort_custom(func(a, b):
			var ba := Vector2i(floori(a.x / 2.0), floori(a.y / 2.0))
			var bb := Vector2i(floori(b.x / 2.0), floori(b.y / 2.0))
			return a < b if ba == bb else ba < bb)
		var buf := PackedFloat32Array()
		var index := PackedInt32Array()
		var first := 0
		for key in keys:
			for t in cells[key]:
				buf.append_array(_floats(t))
			index.append_array([key.x, key.y, first, cells[key].size()])
			first += cells[key].size()
		data.kinds[kind] = {"buf": buf, "cells": index}
		var cls := _class(kind)
		for tier in TIERS[cls]:
			tiers.append({"kind": kind, "mesh": _lod_mesh(kind, tier[0], tier[1]), "block": float(tier[2]),
				"out": BANDS[tier[1]][3] * 1.06, "shadow": tier[3]})
		if cls == "tree":
			data.hero[kind] = _lod_mesh(kind, 0, "tree0")
			for t in all:
				var fk := Vector2i(floori(t.origin.x / FAR_BLOCK), floori(t.origin.z / FAR_BLOCK))
				if not far_blocks.has(fk):
					far_blocks[fk] = PackedFloat32Array()
				far_blocks[fk].append_array(_floats(t))
				far_blocks[fk].append_array([float(TREES.find(kind)), 0.0, 0.0, 0.0])
	data.tiers = tiers
	var err := ResourceSaver.save(data, DATA_OUT, ResourceSaver.FLAG_COMPRESS)
	data.take_over_path(DATA_OUT)
	var forest := Node3D.new()
	forest.name = "Forest"
	forest.set_script(load("res://scripts/forest_streamer.gd"))
	forest.data = data
	env.add_child(forest)
	forest.owner = env
	# far forest: one quad per tree, always there
	var quad: Mesh = load(IMPOSTOR + "tree_quad.res")
	var r: Array = BANDS.treeI
	quad.surface_get_material(0).set_shader_parameter("lod_range", Vector4(r[0], r[1], r[2], r[3]))
	ResourceSaver.save(quad.surface_get_material(0), IMPOSTOR + "tree_atlas_mat.tres")
	var far := Node3D.new()
	far.name = "FarForest"
	env.add_child(far)
	far.owner = env
	var count := 0
	for fk in far_blocks:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = far_blocks[fk].size() / 16
		mm.buffer = far_blocks[fk]
		count += mm.instance_count
		var mi := MultiMeshInstance3D.new()
		mi.name = "F_%d_%d" % [fk.x, fk.y]
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		far.add_child(mi)
		mi.owner = env
	print("trees %d in %d far blocks, %d tiers, data err=%d" % [count, far_blocks.size(), tiers.size(), err])
	_write_collision(env)
	var ps := PackedScene.new()
	ps.pack(env)
	err = ResourceSaver.save(ps, OUT, ResourceSaver.FLAG_COMPRESS)
	print("trunk shapes %d, rock shapes %d, env save err=%d" % [_trunks.size(), _rocks.size(), err])
	env.free()
	var packed: PackedScene = ResourceLoader.load(OUT, "", ResourceLoader.CACHE_MODE_REUSE)
	var inst := packed.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	_scene.add_child(inst)
	inst.owner = _scene
	_scene.get_node("Terrain3D").cast_shadows = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sp := PackedScene.new()
	err = sp.pack(_scene)
	if err == OK:
		err = ResourceSaver.save(sp, SCENE)
	print("saved ", SCENE, " err=", err)


## Guardrails, signs, poles, wires, fences: 128 m blocks with a visibility range each.
func _write_props(env: Node3D, kind: String, all: Array) -> void:
	var group := Node3D.new()
	group.name = kind
	env.add_child(group)
	group.owner = env
	var blocks := {}
	for t in all:
		var key := Vector2i(floori(t.origin.x / 128.0), floori(t.origin.z / 128.0))
		if not blocks.has(key):
			blocks[key] = []
		blocks[key].append(t)
	for key in blocks:
		var org := Vector3((key.x + 0.5) * 128.0, blocks[key][0].origin.y, (key.y + 0.5) * 128.0)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _mesh(kind, PROPS[kind][0], 0)
		mm.instance_count = blocks[key].size()
		for i in blocks[key].size():
			mm.set_instance_transform(i, Transform3D(blocks[key][i].basis, blocks[key][i].origin - org))
		var mi := MultiMeshInstance3D.new()
		mi.name = "C_%d_%d" % [key.x, key.y]
		mi.multimesh = mm
		mi.position = org
		mi.visibility_range_end = float(PROPS[kind][1])
		if kind in ["PowerLine_Span_40m", "Sign_05_Delineator"]:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(mi)
		mi.owner = env


func _write_collision(env: Node3D) -> void:
	var col := Node3D.new()
	col.name = "Collision"
	col.set_script(load("res://scripts/foliage_collision.gd"))
	col.trunks = _trunks
	col.rocks = _rocks
	col.rock_radii = _rock_r
	env.add_child(col)
	col.owner = env
	if _rails.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "GuardrailBody"
	env.add_child(body)
	body.owner = env
	var box := BoxShape3D.new()
	box.size = Vector3(3.7, 1.0, 0.2)
	for r in _rails:
		var cs := CollisionShape3D.new()
		cs.shape = box
		var t: Transform3D = r[0]
		cs.transform = Transform3D(t.basis.orthonormalized(), t * Vector3(1.83, 0.35, 0.0))
		body.add_child(cs)
		cs.owner = env