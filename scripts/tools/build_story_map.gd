extends SceneTree
## Turns the forest at the lake into the playable story map: relief, creek, cabin hill, trails, clearings, bushes,
## borders (invisible walls, barbed wire between trees, split-rail fences), bridge, prepared places and zone markers.
## The plan (all places and lines) is in story_map_plan.gd.
## It changes: terrain/forest_highway (inside RECT), forest_highway_plants.res, forest_highway_environment.scn, and
## writes scenes/LevelDesign.tscn with terrain/story_map/*. ForestHighway.tscn itself is not touched.
## Safe to run again: the first run keeps the untouched ground in terrain/story_map/ground_before.res.
## Not with --headless (the dummy renderer loses MultiMesh transforms).
##   godot --path <project> -s res://scripts/tools/build_story_map.gd [-- --keep-ground]
## --keep-ground leaves the terrain files alone and only makes plants, things and borders again.

const Plan = preload("res://scripts/tools/story_map_plan.gd")
const Roads = preload("res://scripts/tools/build_forest_highway_road.gd")
const Borders = preload("res://scripts/invisible_borders.gd")
const Reserved = preload("res://scripts/reserved_space.gd")
const Gate = preload("res://scripts/story_gate.gd")
const SCENE := "res://scenes/ForestHighway.tscn"
const PLANTS := "res://terrain/forest_highway_plants.res"
const ENV := "res://terrain/forest_highway_environment.scn"
const OUT := "res://scenes/LevelDesign.tscn"
const DIR := "res://terrain/story_map/"
const BEFORE := DIR + "ground_before.res"
const MESH := "res://assets/norwood_env/mesh/"
const MAT := "res://assets/norwood_env/materials/"
const FAR_BLOCK := 256.0
const TREES := ["Pine_01_ScotsTall", "Pine_02_SpruceDense", "Pine_03_FirSparse", "Pine_04_SpruceCompact",
	"Pine_05_FirSpire", "Tree_01_Birch", "Tree_02_BroadGreen", "Tree_03_AutumnSmall"]      # = atlas columns
const GRASS := 0
const FOREST := 1
const SOIL := 2
const GRAVEL := 3
const PEBBLES := 6
const DRY := 7
const FAR := 99.0

var _f := 0
var _s: Node
var _data
var _hw: Curve3D
var _gr: Curve3D
var _rng := RandomNumberGenerator.new()
var _big := FastNoiseLite.new()
var _fine := FastNoiseLite.new()
var _w := Plan.RECT.size.x
var _hgt := Plan.RECT.size.y
var _base := PackedFloat32Array()
var _ctrl := PackedInt64Array()
var _dc := PackedFloat32Array()      # metres to the creek
var _dt := PackedFloat32Array()      # to a trail
var _dg := PackedFloat32Array()      # to the gravel road
var _core := PackedVector2Array()
var _veg: Array[PackedVector2Array] = []
var _lines := {}
var _new := {}                       # kind -> Array[Transform3D]
var _grid := {}                      # trees by 3 m cell, to keep them apart
var _trunks := PackedVector3Array()
var _rocks := PackedVector3Array()
var _rock_r := PackedFloat32Array()
var _posts: Array = []               # per wire line: per point [position, kind or "", tree transform]
var _wire_walls := PackedVector3Array()
var _wire_gaps := PackedVector3Array()      # plain walls where no wire can hang (creek, lake)
var _slices := {}


func _initialize() -> void:
	_s = load(SCENE).instantiate()
	root.add_child(_s)


func _process(_d: float) -> bool:
	_f += 1
	if _f < 4:
		return false
	_rng.seed = 20261231
	_big.seed = 41
	_big.frequency = 0.022
	_fine.seed = 7
	_fine.frequency = 0.16
	_data = _s.get_node("Terrain3D").data
	_hw = Roads.highway_curve(_s.get_node("RoadManager/Highway"))
	_gr = Roads.highway_curve(_s.get_node("RoadManager/GravelRoad"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	_core = Plan.core(_gr)
	_lines = Plan.borders(_hw, _gr)
	_veg = [Geometry2D.offset_polygon(_core, 26.0)[0], PackedVector2Array([Vector2(-600, -1540), Vector2(-600, -1652),
		Vector2(-178, -1640), Vector2(-172, -1575)])]
	_distances()
	_keep_ground()
	if not ("--keep-ground" in OS.get_cmdline_user_args()):
		_terrain()
	_scatter()
	_plants()
	_level()
	quit()
	return true


# ------------------------------------------------------------------------- ground

func _i(p: Vector2) -> int:
	return clampi(floori(p.y) - Plan.RECT.position.y, 0, _hgt - 1) * _w + clampi(floori(p.x) - Plan.RECT.position.x, 0, _w - 1)


func _stamp(g: PackedFloat32Array, line: PackedVector2Array, r: int) -> void:
	for p in line:
		var cx := floori(p.x)
		var cz := floori(p.y)
		for z in range(maxi(cz - r, Plan.RECT.position.y), mini(cz + r + 1, Plan.RECT.end.y)):
			for x in range(maxi(cx - r, Plan.RECT.position.x), mini(cx + r + 1, Plan.RECT.end.x)):
				var k := (z - Plan.RECT.position.y) * _w + x - Plan.RECT.position.x
				var d := Vector2(x - p.x, z - p.y).length()
				if d < g[k]:
					g[k] = d


func _distances() -> void:
	for g: PackedFloat32Array in [_dc, _dt, _dg]:
		g.resize(_w * _hgt)
		g.fill(FAR)
	_stamp(_dc, Plan.smooth(Plan.CREEK, 1.0), 18)
	for t: String in Plan.TRAILS:
		_stamp(_dt, Plan.smooth(Plan.TRAILS[t], 0.5), 7)
	var l := _gr.get_baked_length()
	var road := Plan.along_road(_gr, 0.0, l, 2.0, 0.0)
	var end := road[road.size() - 1]
	var ahead := (end - road[road.size() - 2]).normalized()
	for i in 10:
		road.append(end + ahead * 2.0 * (i + 1))            # the turning place
	_stamp(_dg, road, 24)


## The ground as it was before the first run.
func _keep_ground() -> void:
	if ResourceLoader.exists(BEFORE):
		var r := load(BEFORE)
		_base = r.get_meta("height")
		_ctrl = r.get_meta("control")
		return
	_base.resize(_w * _hgt)
	_ctrl.resize(_w * _hgt)
	for z in _hgt:
		for x in _w:
			var p := Vector3(x + Plan.RECT.position.x, 0, z + Plan.RECT.position.y)
			_base[z * _w + x] = _data.get_height(p)
			_ctrl[z * _w + x] = _data.get_control(p)
	var keep := Resource.new()
	keep.set_meta("height", _base)
	keep.set_meta("control", _ctrl)
	print("ground kept: ", error_string(ResourceSaver.save(keep, BEFORE, ResourceSaver.FLAG_COMPRESS)))


func _height(p: Vector2, k: int, inside: float) -> float:
	var was := _base[k]
	var free := smoothstep(12.0, 22.0, _dg[k])
	if free <= 0.0:
		return was
	var y := was
	if inside > 0.0 and was > 19.4:
		var up := _big.get_noise_2d(p.x, p.y) * 0.7 + _fine.get_noise_2d(p.x * 0.6, p.y * 0.6) * 0.12
		for h: Array in Plan.HILLS:
			var d := p.distance_to(h[0]) / float(h[1])
			if d < 1.0:
				up += float(h[2]) * (1.0 - smoothstep(0.0, 1.0, d))
		y += maxf(up, -0.6) * inside * smoothstep(19.4, 20.3, was)
	for t: Array in Plan.TOWERS:
		y = lerpf(y, t[1], 1.0 - smoothstep(4.5, 15.0, p.distance_to(t[0])))
	var hill := p.distance_to(Plan.CABIN) + _big.get_noise_2d(p.x * 2.0, p.y * 2.0) * 3.0 * smoothstep(15.0, 22.0, p.distance_to(Plan.CABIN))
	y = lerpf(y, Plan.HILL_TOP, 1.0 - smoothstep(Plan.HILL_FLAT, Plan.HILL_FOOT, hill))
	var c := _dc[k]
	if c < Plan.CREEK_WIDE:
		var wob := maxf(c + _fine.get_noise_2d(p.x, p.y) * 0.5 * smoothstep(1.5, 3.0, c), 0.0)
		var bank := Plan.CREEK_BED + (Plan.BANK_TOP - Plan.CREEK_BED) * clampf((wob - Plan.CREEK_FLAT) / (Plan.CREEK_BANK - Plan.CREEK_FLAT), 0.0, 1.0)
		if c > Plan.CREEK_BANK:
			bank = lerpf(Plan.BANK_TOP, maxf(y, Plan.BANK_TOP), smoothstep(Plan.CREEK_BANK, Plan.CREEK_WIDE, c))
		y = minf(y, bank)
	# flat ground at both ends of the bridge
	var b := p - Plan.BRIDGE
	var land := (1.0 - smoothstep(1.4, 3.0, absf(b.x))) * smoothstep(4.6, 5.6, absf(b.y)) * (1.0 - smoothstep(7.5, 12.0, absf(b.y)))
	y = lerpf(y, Plan.BRIDGE_Y - 0.05, land)
	return lerpf(was, y, free)


func _clear(p: Vector2) -> Array:      # [distance to the nearest clearing: 0 centre .. 1 edge, its name]
	var best := 9.0
	var id := ""
	for c: Array in Plan.CLEARINGS:
		var e := Plan.ellipse(p, c[0], c[1], c[2])
		if e < best:
			best = e
			id = c[3]
	return [best, id]


func _terrain() -> void:
	var regions := {}
	var changed := 0
	var core_in := Geometry2D.offset_polygon(_core, -8.0)[0]
	var core_out := Geometry2D.offset_polygon(_core, 20.0)[0]
	for z in _hgt:
		for x in _w:
			var k := z * _w + x
			var p := Vector2(x + Plan.RECT.position.x, z + Plan.RECT.position.y)
			var pos := Vector3(p.x, 0, p.y)
			var inside := 0.0
			var paint := false
			if Geometry2D.is_point_in_polygon(p, core_out):
				paint = true
				inside = 1.0 if Geometry2D.is_point_in_polygon(p, core_in) else 0.45
			elif Geometry2D.is_point_in_polygon(p, _veg[1]):
				paint = _base[k] < 25.0 or p.distance_to(Plan.CABIN) < Plan.HILL_FOOT
			var y := _height(p, k, inside)
			_data.set_height(pos, y)
			_data.set_control(pos, _ctrl[k])
			if paint or _dc[k] < 14.0 or _dt[k] < 3.0:
				_paint(p, pos, k, y)
			if absf(y - _base[k]) > 0.01 or paint:
				changed += 1
				regions[_data.get_region_location(pos)] = true
	for r in regions:
		_data.set_region_modified(r, true)
	_data.update_maps()
	_data.save_directory("res://terrain/forest_highway")
	print("ground: %d m2 worked on, %d regions" % [changed, regions.size()])


func _ground(pos: Vector3, base: int, over: int, blend: float) -> void:
	_data.set_control_base_id(pos, base)
	_data.set_control_overlay_id(pos, over)
	_data.set_control_blend(pos, clampf(blend, 0.0, 1.0))
	_data.set_control_auto(pos, false)


func _paint(p: Vector2, pos: Vector3, k: int, y: float) -> void:
	var big := _big.get_noise_2d(p.x, p.y)
	var fine := _fine.get_noise_2d(p.x, p.y)
	var trail := _dt[k] + fine * 0.45
	if trail < Plan.TRAIL_HALF and _dg[k] > 3.0:
		_ground(pos, SOIL, FOREST, 0.34 + fine * 0.5 + big * 0.25)
		return
	if _dc[k] < 2.4:
		_ground(pos, PEBBLES, SOIL, 0.25 + fine * 0.5)
		return
	if _dg[k] < 9.0 + fine * 4.0 or y < Plan.WATER + 1.4 and _dc[k] > 8.0:
		return                                    # the roadside and the beach stay as they were
	if trail < Plan.TRAIL_HALF + 1.1:
		_ground(pos, FOREST, SOIL, 0.62 - (trail - Plan.TRAIL_HALF) * 0.5)
		return
	if _dc[k] < 5.5:
		_ground(pos, SOIL, FOREST, 0.35 + fine * 0.5)
		return
	var c := _clear(p)
	var e: float = c[0] + fine * 0.12 + big * 0.2
	if e < 1.05 and c[1] != "parking":
		if c[1] in ["cabin", "camp"] and e < 0.55:
			_ground(pos, SOIL, DRY, 0.45 + fine * 0.6)       # trodden ground
		else:
			_ground(pos, GRASS, DRY, 0.45 + big * 0.7 + fine * 0.4)
	elif e < 1.35:
		_ground(pos, FOREST, GRASS, 0.6 + fine * 0.5)
	elif Plan.ellipse(p, Plan.DEEP[0], Plan.DEEP[1], 0.0) < 1.0 + big * 0.4:
		_ground(pos, FOREST, SOIL, 0.22 + fine * 0.45)
	else:
		_ground(pos, FOREST, GRASS, 0.3 + big * 0.8 + fine * 0.4)


# ------------------------------------------------------------------------- plants

func _h(p: Vector2) -> float:
	var y: float = _data.get_height(Vector3(p.x, 0, p.y))
	return -1000.0 if is_nan(y) else y


func _flat(p: Vector2) -> float:
	var n: Vector3 = _data.get_normal(Vector3(p.x, 0, p.y))
	return 0.0 if is_nan(n.y) else n.y


func _in_veg(p: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(p, _veg[0]) or Geometry2D.is_point_in_polygon(p, _veg[1])


func _in_rect(p: Vector2) -> bool:
	return Rect2(Plan.RECT).grow(-1.0).has_point(p)


## How high a trunk may stand so that no part of its foot shows above a slope.
func _seat(p: Vector2, s: float) -> float:
	var y := _h(p)
	var low := y
	for a in 8:
		var q := _h(p + Vector2.from_angle(a * TAU / 8.0) * 0.45 * s)
		if q > -900.0:
			low = minf(low, q)
	return maxf(low, y - 1.0) - 0.12


func _put(kind: String, p: Vector2, s: float, sink := 0.05, tilt := 0.0) -> Transform3D:
	var b := Basis(Vector3.UP, _rng.randf() * TAU)
	if tilt > 0.0:
		var n: Vector3 = _data.get_normal(Vector3(p.x, 0, p.y))
		if not is_nan(n.x):
			b = Basis(Quaternion(Vector3.UP, Vector3.UP.lerp(n, tilt).normalized())) * b
	var t := Transform3D(b.scaled(Vector3.ONE * s), Vector3(p.x, _seat(p, s) if kind in TREES else _h(p) - sink * s, p.y))
	if not _new.has(kind):
		_new[kind] = []
	_new[kind].append(t)
	return t


func _tree(kind: String, p: Vector2, smin := 0.8, smax := 1.25, solid := true) -> Transform3D:
	var t := _put(kind, p, _rng.randf_range(smin, smax), 0.12)
	var key := Vector2i(floori(p.x / 3.0), floori(p.y / 3.0))
	if not _grid.has(key):
		_grid[key] = []
	_grid[key].append(p)
	if solid:
		_trunks.append(t.origin)
	return t


func _room(p: Vector2, r: float) -> bool:
	var key := Vector2i(floori(p.x / 3.0), floori(p.y / 3.0))
	for a in range(-1, 2):
		for b in range(-1, 2):
			for q: Vector2 in _grid.get(key + Vector2i(a, b), []):
				if q.distance_to(p) < r:
					return false
	return true


func _rock(kind: String, p: Vector2, s: float) -> void:
	var t := _put(kind, p, s, 0.14, 0.6)
	if kind.begins_with("Rock_01") or kind.begins_with("Rock_02"):
		var rad := (0.85 if kind.begins_with("Rock_01") else 0.6) * s
		_rocks.append(t.origin + Vector3.UP * rad * 0.35)
		_rock_r.append(rad)


func _pick(list: Array) -> String:
	var tot := 0.0
	for e: Array in list:
		tot += float(e[1])
	var r := _rng.randf() * tot
	for e: Array in list:
		r -= float(e[1])
		if r <= 0.0:
			return e[0]
	return list[0][0]


func _jit(c: Vector2, r: float) -> Vector2:
	return c + Vector2(_rng.randf_range(-r, r), _rng.randf_range(-r, r))


## Distance to the outer border line (positive = inside the walkable part).
func _scatter() -> void:
	var wires: Array[PackedVector2Array] = _lines.wire
	# trees the wire is nailed to
	for line in wires:
		var out := _wire_line(line)
		var posts: Array = []
		for p in out:
			if _no_wire(p):
				posts.append([p, "", Transform3D.IDENTITY])
				continue
			var kind := _pick([["Pine_01_ScotsTall", 3], ["Tree_01_Birch", 2]])
			posts.append([p, kind, _tree(kind, p, 0.9, 1.15)])
		_posts.append(posts)
	# landmark: big rocks and the fallen tree in the deep forest
	for r: Array in [[-459.5, -1482.0, 2.3], [-455.8, -1484.2, 1.7], [-462.6, -1479.0, 1.4], [-453.0, -1481.6, 1.1], [-460.5, -1485.4, 1.3]]:
		_rock("Rock_01_BoulderLarge", Vector2(r[0], r[1]), r[2])
	# the way from the creek's mouth to the cliffs is closed by boulders and thicket
	for i in 14:
		var p := Vector2(-186.0, -1598.0).lerp(Vector2(-196.0, -1640.0), i / 13.0)
		_rock("Rock_01_BoulderLarge", _jit(p, 2.5), _rng.randf_range(1.2, 2.4))
	var cell := 4
	for z in range(Plan.RECT.position.y + 4, Plan.RECT.end.y - 4, cell):
		for x in range(Plan.RECT.position.x + 4, Plan.RECT.end.x - 4, cell):
			var c := Vector2(x, z)
			if _in_veg(c):
				_cell(c)


func _cell(c: Vector2) -> void:
	var k := _i(c)
	var y := _h(c)
	if y < Plan.WATER - 0.4 or _flat(c) < 0.62 or _dg[k] < 14.0:
		return
	var inside := Geometry2D.is_point_in_polygon(c, _core)
	var cl := _clear(c)
	var e: float = cl[0] + _fine.get_noise_2d(c.x * 0.4, c.y * 0.4) * 0.16
	var big := _big.get_noise_2d(c.x, c.y)
	var deep := 1.0 - smoothstep(0.75, 1.1, Plan.ellipse(c, Plan.DEEP[0], Plan.DEEP[1], 0.0))
	var edge := e > 0.95 and e < 1.5
	var near_cabin := c.distance_to(Plan.CABIN)
	# ---- trees
	var dens := 0.18 + big * 0.12
	if x_shore(c):
		dens = 0.16 + big * 0.08
	dens = lerpf(dens, 0.27 + big * 0.12, deep)
	if edge:
		dens = maxf(dens, 0.3)
	if not inside:
		dens = 0.33
	if y < Plan.WATER + 1.5:
		dens *= 0.25
	dens *= smoothstep(0.8, 1.1, e)
	if near_cabin < Plan.YARD_R + 2.5:
		dens = 0.0
	if _rng.randf() < dens:
		var p := _jit(c, 1.9)
		var pk := _i(p)
		if _h(p) > Plan.WATER + 0.7 and _dc[pk] > 5.8 and _dt[pk] > 2.9 and _dg[pk] > 13.0 and _room(p, 3.0) and _ok_yard(p):
			var broad := _big.get_noise_2d(p.x + 400.0, p.y) > 0.15
			var list := [["Pine_02_SpruceDense", 5], ["Pine_05_FirSpire", 4], ["Pine_04_SpruceCompact", 3], ["Pine_01_ScotsTall", 3],
				["Pine_03_FirSparse", 2], ["Tree_01_Birch", 5.0 if broad else 0.8], ["Tree_02_BroadGreen", 2.0 if broad else 0.2],
				["Tree_03_AutumnSmall", 2.0 if broad else 0.3]]
			if _dt[pk] < 4.4:          # no low branches over the trail
				list = [["Pine_01_ScotsTall", 4], ["Tree_01_Birch", 2], ["Pine_03_FirSparse", 2]]
			_tree(_pick(list), p, 0.75, 1.3, inside or near_cabin < 40.0 or _dc[pk] < 14.0)
	# ---- bushes: thick at the edge of clearings, in groups in the forest, very thick behind the border
	var bush := 0.09 + maxf(big + _fine.get_noise_2d(c.x * 0.3, c.y * 0.3) * 0.5, 0.0) * 0.55
	if edge:
		bush = 0.55
	if not inside:
		bush = 0.4
	if e < 0.95:
		bush = 0.07 if String(cl[1]).begins_with("meadow") or String(cl[1]) == "west_glade" else 0.0
	if _rng.randf() < bush:
		for q in _rng.randi_range(1, 3 if edge or not inside else 2):
			var p := _jit(c, 2.0)
			var pk := _i(p)
			if _h(p) > Plan.WATER + 0.5 and _dc[pk] > 3.0 and _dt[pk] > 1.9 and _ok_yard(p):
				_put(_pick([["Bush_01_Leafy", 3], ["Bush_03_Round", 3], ["Bush_04_Berry", 3], ["Bush_02_Bare", 1.5]]), p, _rng.randf_range(0.7, 1.25), 0.05, 0.3)
	# ---- ferns under the trees
	if e > 1.0 and _rng.randf() < 0.16 + deep * 0.12:
		for q in _rng.randi_range(1, 3):
			var p := _jit(c, 1.8)
			var pk := _i(p)
			if _h(p) > Plan.WATER + 0.4 and _dc[pk] > 2.6 and _dt[pk] > 1.5 and _ok_yard(p):
				_put("Fern_01", p, _rng.randf_range(0.8, 1.4), 0.03, 0.5)
	# ---- grass
	var count := 1
	if e < 1.05:
		count = 5 if String(cl[1]).begins_with("meadow") or String(cl[1]) in ["west_glade", "tower_meadow"] else 3
		if e < 0.55 and String(cl[1]) in ["camp", "cabin", "parking"]:
			count = 1
	elif _dt[k] < 5.0 or _dc[k] < 9.0:
		count = 3
	elif not inside or deep > 0.5:
		count = 1 if _rng.randf() < 0.6 else 0
	for q in count:
		var p := _jit(c, 2.0)
		var pk := _i(p)
		if _h(p) < Plan.WATER + 0.15 or _dc[pk] < 2.3 or _dt[pk] < 1.25:
			continue
		_put(_pick([["Grass_03_Tuft", 5], ["Grass_01_TallClump", 3], ["Grass_02_SeedHeads", 3 if e < 1.05 else 1], ["Weed_01_Leafy", 2]]),
			p, _rng.randf_range(0.7, 1.2), 0.03, 0.6)
	# ---- stones: along the creek, a few in the forest
	if _rng.randf() < (0.55 if _dc[k] < 6.0 else 0.03):
		var p := _jit(c, 2.0)
		if _dt[_i(p)] > 1.9 and _ok_yard(p) and absf(p.x - Plan.BRIDGE.x) > 3.0:
			_rock(_pick([["Rock_04_Small", 4], ["Rock_03_Angular", 3], ["Rock_02_BoulderFlat", 2], ["Rock_01_BoulderLarge", 0.7]]), p, _rng.randf_range(0.6, 1.4))


func x_shore(p: Vector2) -> bool:
	return p.x > -160.0 and p.y < -1260.0


func _ok_yard(p: Vector2) -> bool:
	var d := p.distance_to(Plan.CABIN)
	return d > 13.0 and absf(d - Plan.YARD_R) > 0.8


## The narrow strip between the lake and the sheer cliff: no trees there.
func _cliff_shore(p: Vector2) -> bool:
	if p.x < -190.0 or p.x > 420.0 or p.y > -1560.0 or p.y < -1790.0:
		return false
	var water := false
	var cliff := false
	for a in 16:
		var d := Vector2.from_angle(a * TAU / 16.0)
		for r: float in [5.0, 10.0, 16.0, 23.0, 30.0]:
			var q := p + d * r
			var y := _h(q)
			water = water or (y > -900.0 and y < Plan.WATER and r < 26.0)
			cliff = cliff or (y > Plan.WATER + 2.0 and _flat(q) < 0.72)
	return water and cliff


func _floats(t: Transform3D) -> PackedFloat32Array:
	var b := t.basis
	var o := t.origin
	return PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])


func _plants() -> void:
	var data: Resource = load(PLANTS)
	var far_blocks := {}
	var gone := {}                    # removed trees by metre, for their collision shapes
	var shore := 0
	var kinds := {}
	for kind: String in data.kinds:
		var tree := kind in TREES
		var tall := tree or kind.begins_with("Bush")
		var all: Array[PackedFloat32Array] = []
		var buf: PackedFloat32Array = data.kinds[kind].buf
		for i in range(0, buf.size(), 12):
			var p := Vector2(buf[i + 3], buf[i + 11])
			if _in_rect(p):
				var k := _i(p)
				if _in_veg(p) and _dg[k] >= 13.0 or _dt[k] < (2.0 if tall else 1.2) or _dc[k] < 2.5:
					gone[Vector2i(roundi(p.x), roundi(p.y))] = true
					continue
				if tree and _clear(p)[0] < 0.95:
					gone[Vector2i(roundi(p.x), roundi(p.y))] = true
					continue
			if tree and _cliff_shore(p):
				shore += 1
				gone[Vector2i(roundi(p.x), roundi(p.y))] = true
				continue
			var one := buf.slice(i, i + 12)
			if tree:
				one[7] = minf(one[7], _seat(p, Vector3(one[0], one[4], one[8]).length()))
			all.append(one)
		for t: Transform3D in _new.get(kind, []):
			if not (tree and _cliff_shore(Vector2(t.origin.x, t.origin.z))):
				all.append(_floats(t))
		kinds[kind] = _sorted(all)
		print("%-24s %6d -> %6d" % [kind, buf.size() / 12, all.size()])
		if tree:
			for a in all:
				var fk := Vector2i(floori(a[3] / FAR_BLOCK), floori(a[11] / FAR_BLOCK))
				if not far_blocks.has(fk):
					far_blocks[fk] = PackedFloat32Array()
				far_blocks[fk].append_array(a)
				far_blocks[fk].append_array([float(TREES.find(kind)), 0.0, 0.0, 0.0])
	data.kinds = kinds
	print("cliff shore: %d trees removed;  plants: %s" % [shore, error_string(ResourceSaver.save(data, PLANTS, ResourceSaver.FLAG_COMPRESS))])
	# distant trees and collision live in the environment scene
	var env: Node = load(ENV).instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	var far := env.get_node("FarForest")
	var quad: Mesh = (far.get_child(0) as MultiMeshInstance3D).multimesh.mesh
	for n in far.get_children():
		far.remove_child(n)
		n.free()
	for fk: Vector2i in far_blocks:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = far_blocks[fk].size() / 16
		mm.buffer = far_blocks[fk]
		var mi := MultiMeshInstance3D.new()
		mi.name = "F_%d_%d" % [fk.x, fk.y]
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		far.add_child(mi)
		mi.owner = env
	var col := env.get_node("Collision")
	var trunks := PackedVector3Array()
	for t: Vector3 in col.get("trunks"):
		if not gone.has(Vector2i(roundi(t.x), roundi(t.z))):
			trunks.append(t)
	for t in _trunks:
		if not _cliff_shore(Vector2(t.x, t.z)):
			trunks.append(t)
	var rocks := PackedVector3Array()
	var radii := PackedFloat32Array()
	var old_rocks: PackedVector3Array = col.get("rocks")
	var old_radii: PackedFloat32Array = col.get("rock_radii")
	for i in old_rocks.size():
		if not gone.has(Vector2i(roundi(old_rocks[i].x), roundi(old_rocks[i].z))):
			rocks.append(old_rocks[i])
			radii.append(old_radii[i])
	rocks.append_array(_rocks)
	radii.append_array(_rock_r)
	print("trunk shapes %d -> %d, rock shapes %d -> %d" % [col.get("trunks").size(), trunks.size(), old_rocks.size(), rocks.size()])
	col.set("trunks", trunks)
	col.set("rocks", rocks)
	col.set("rock_radii", radii)
	var ps := PackedScene.new()
	ps.pack(env)
	print("environment: ", error_string(ResourceSaver.save(ps, ENV, ResourceSaver.FLAG_COMPRESS)))
	env.free()


## 32 m cells, the four cells of a 64 m block one after the other (the order forest_streamer.gd reads).
func _sorted(all: Array[PackedFloat32Array]) -> Dictionary:
	var cells := {}
	for a in all:
		var key := Vector2i(floori(a[3] / 32.0), floori(a[11] / 32.0))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(a)
	var keys := cells.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var ba := Vector2i(floori(a.x / 2.0), floori(a.y / 2.0))
		var bb := Vector2i(floori(b.x / 2.0), floori(b.y / 2.0))
		return a < b if ba == bb else ba < bb)
	var buf := PackedFloat32Array()
	var index := PackedInt32Array()
	var first := 0
	for key: Vector2i in keys:
		for a: PackedFloat32Array in cells[key]:
			buf.append_array(a)
		index.append_array([key.x, key.y, first, cells[key].size()])
		first += cells[key].size()
	return {"buf": buf, "cells": index}


# ------------------------------------------------------------------------- things that are built

func _wire_line(line: PackedVector2Array) -> PackedVector2Array:
	# behind the invisible wall: outside is on the right hand of the west line and on the left hand of the east line
	var side := 1.0 if line[line.size() - 1].x < -200.0 else -1.0
	var l := Plan.beside(line, 0.75 * side)
	var out := PackedVector2Array()
	for i in l.size():
		out.append(l[i] + Vector2(sin(i * 2.3), cos(i * 1.7)) * 0.35 * float(i % 3 != 0))
	return out


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.add_vertex(v)


func _strand(st: SurfaceTool, a: Vector3, b: Vector3, r: float, barbs := true) -> void:
	var d := (b - a).normalized()
	var s := d.cross(Vector3.UP).normalized()
	var u := s.cross(d)
	for i in 3:
		var n0 := s.rotated(d, i * TAU / 3.0)
		var n1 := s.rotated(d, (i + 1) * TAU / 3.0)
		for v: Array in [[a, n0], [b, n0], [b, n1], [a, n0], [b, n1], [a, n1]]:
			st.set_normal(v[1])
			st.add_vertex(v[0] + v[1] * r)
	if not barbs:
		return
	# a barb every now and then
	var l := a.distance_to(b)
	var o := _rng.randf() * 0.2
	while o < l:
		var p := a + d * o
		var w := (s * _rng.randf_range(-1, 1) + u * _rng.randf_range(-1, 1) + d * _rng.randf_range(-0.5, 0.5)).normalized() * 0.04
		_tri(st, p - w, p + w, p + d * 0.007, u)
		var w2 := w.rotated(d, 1.4)
		_tri(st, p - w2, p + w2, p + d * 0.007, s)
		o += 0.2


func _no_wire(p: Vector2) -> bool:
	return _dg[_i(p)] < 8.0 or _h(p) < Plan.WATER + 0.6 or _dc[_i(p)] < 4.5


## The trunk of a tree at a height (mesh space): [centre x, centre z, radius].
func _slice(kind: String, y: float) -> Vector3:
	var key := "%s %.1f" % [kind, y]
	if _slices.has(key):
		return _slices[key]
	var mesh: Mesh = (load(PLANTS) as Resource).get("hero")[kind]
	var pts: Array[Vector2] = []
	for s in mesh.get_surface_count():
		if not mesh.surface_get_material(s).resource_path.contains("Bark"):
			continue
		var a := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for i in range(0, ix.size(), 3):
			for e in 3:
				var p := v[ix[i + e]]
				var q := v[ix[i + (e + 1) % 3]]
				if (p.y - y) * (q.y - y) < 0.0:
					var c := p.lerp(q, (y - p.y) / (q.y - p.y))
					if Vector2(c.x, c.z).length() < 0.6:
						pts.append(Vector2(c.x, c.z))
	var mid := Vector2.ZERO
	for p in pts:
		mid += p / maxf(pts.size(), 1.0)
	var far: Array[float] = []
	for p in pts:
		far.append(p.distance_to(mid))
	far.sort()
	var out := Vector3(mid.x, mid.y, far[int(far.size() * 0.9)] if not far.is_empty() else 0.2)
	_slices[key] = out
	return out


## Four rusty strands from tree to tree, wound round every trunk, sagging in between. The border stands exactly in the
## wire: that is where the player is stopped.
func _wire(parent: Node3D, own: Node) -> void:
	var rust := StandardMaterial3D.new()
	rust.albedo_color = Color(0.62, 0.42, 0.3)
	rust.metallic = 0.35
	rust.roughness = 0.85
	rust.cull_mode = BaseMaterial3D.CULL_DISABLED
	var heights: Array[float] = [0.38, 0.72, 1.06, 1.38]
	var count := 0
	for li in _posts.size():
		var posts: Array = _posts[li]
		var line: PackedVector2Array = _lines.wire[li]
		var side := 1.0 if line[line.size() - 1].x < -200.0 else -1.0
		var pins: Array = []              # per post: four points where the strands touch the bark
		var feet: Array[Vector3] = []     # per post: the border's corner on the ground
		var loops: Array = []             # per post: [centre, radius] of each strand's loop
		for i in posts.size():
			var p: Vector2 = posts[i][0]
			var t := ((posts[mini(i + 1, posts.size() - 1)][0] as Vector2) - (posts[maxi(i - 1, 0)][0] as Vector2)).normalized()
			var into := Vector3(t.y, 0, -t.x) * -side
			var four: Array[Vector3] = []
			var round_: Array = []
			var foot := _at(p)
			if posts[i][1] != "":
				var tree: Transform3D = posts[i][2]
				var s := tree.basis.get_scale().x
				var sum := Vector3.ZERO
				for h in heights:
					var y := _h(p) + h + _rng.randf_range(-0.05, 0.05)
					var my := (y - tree.origin.y) / s
					var cut := _slice(posts[i][1], snappedf(my, 0.1))
					var c := tree * Vector3(cut.x, my, cut.y)
					var pin := c + into * (cut.z * s + 0.012)
					four.append(pin)
					round_.append([c, cut.z * s + 0.012])
					sum += pin / heights.size()
				foot = Vector3(sum.x, _h(Vector2(sum.x, sum.z)), sum.z)
			pins.append(four)
			loops.append(round_)
			feet.append(foot)
		_wire_gaps.append_array(PackedVector3Array([_at(line[0]), feet[0]]))
		var i := 0
		while i < posts.size() - 1:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var last := mini(i + 8, posts.size() - 1)
			var org := (feet[i] + feet[last]) * 0.5
			var any := false
			while i < last:
				var mid: Vector2 = ((posts[i][0] as Vector2) + (posts[i + 1][0] as Vector2)) * 0.5
				var pair := PackedVector3Array([feet[i], feet[i + 1]])
				i += 1
				if pins[i - 1].is_empty() or pins[i].is_empty() or _no_wire(mid):
					_wire_gaps.append_array(pair)
					continue
				_wire_walls.append_array(pair)
				any = true
				for k in heights.size():
					var p0: Vector3 = pins[i - 1][k] - org
					var p1: Vector3 = pins[i][k] - org
					var sag := _rng.randf_range(0.04, 0.14)
					var from := p0
					for q in range(1, 7):
						var f := q / 6.0
						var to := p0.lerp(p1, f) + Vector3.DOWN * sag * 4.0 * f * (1.0 - f)
						_strand(st, from, to, 0.0075)
						from = to
					for post: int in ([i - 1, i] if i - 1 == 0 or pins[maxi(i - 2, 0)].is_empty() else [i]):
						var c: Vector3 = loops[post][k][0] - org
						var r: float = loops[post][k][1]
						for a in 14:
							_strand(st, c + Vector3(cos(a * TAU / 14.0) * r, 0.012 * sin(a * TAU / 14.0), sin(a * TAU / 14.0) * r),
								c + Vector3(cos((a + 1) * TAU / 14.0) * r, 0.012 * sin((a + 1) * TAU / 14.0), sin((a + 1) * TAU / 14.0) * r), 0.0075, false)
			if not any:
				continue
			st.set_material(rust)
			var mi := MeshInstance3D.new()
			mi.name = "Wire%02d" % count
			mi.mesh = st.commit()
			mi.position = org
			mi.visibility_range_end = 75.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mi)
			mi.owner = own
			count += 1
	print("wire pieces %d, wire border %d parts, plain wall beside it %d parts" % [count, _wire_walls.size() / 2, _wire_gaps.size() / 2])


## A squared beam from a to b with the grain along it.
func _beam(st: SurfaceTool, a: Vector3, b: Vector3, w: float, h: float) -> void:
	var z := (b - a).normalized()
	var x := Vector3.UP.cross(z)
	x = Vector3.RIGHT if x.length() < 0.01 else x.normalized()
	var y := z.cross(x)
	var u0 := _rng.randf()
	var v0 := _rng.randf()
	var l := a.distance_to(b) / 1.4
	var hx := x * w * 0.5
	var hy := y * h * 0.5
	for f: Array in [[y, hx, hy, w], [-y, -hx, -hy, w], [x, -hy, hx, h], [-x, hy, -hx, h]]:
		var n: Vector3 = f[0]
		var s: Vector3 = f[1]
		var o: Vector3 = f[2]
		var du := float(f[3]) / 1.4
		var c := [a + o - s, a + o + s, b + o + s, b + o - s]
		var uv := [Vector2(u0, v0), Vector2(u0 + du, v0), Vector2(u0 + du, v0 + l), Vector2(u0, v0 + l)]
		for k: int in [0, 2, 1, 0, 3, 2]:
			st.set_normal(n)
			st.set_uv(uv[k])
			st.add_vertex(c[k])
	for e: Array in [[a, -z], [b, z]]:
		var c := [e[0] - hx - hy, e[0] + hx - hy, e[0] + hx + hy, e[0] - hx + hy]
		for k: int in ([0, 1, 2, 0, 2, 3] if e[1] == z else [0, 2, 1, 0, 3, 2]):
			st.set_normal(e[1])
			st.set_uv(Vector2(u0 + (0.12 if k in [1, 2] else 0.0), v0 + (0.06 if k > 1 else 0.0)))
			st.add_vertex(c[k])


## A trunk lying from a to b.
func _log(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float, bend := 0.0) -> void:
	var z := (b - a).normalized()
	var x := Vector3.UP.cross(z).normalized() if absf(z.y) < 0.95 else Vector3.RIGHT
	var y := z.cross(x)
	var rings := maxi(ceili(a.distance_to(b) / 0.8), 1)
	var l := a.distance_to(b)
	var pt := func(i: int, k: int) -> Array:
		var f := float(i) / rings
		var n: Vector3 = (x * cos(k * TAU / 10.0) + y * sin(k * TAU / 10.0))
		var r := lerpf(r0, r1, f) * (1.0 + 0.07 * sin(k * 2.0 + i * 1.3))
		return [a.lerp(b, f) + x * bend * sin(f * PI) + n * r, n, Vector2(k / 5.0, f * l / 1.3)]
	for i in rings:
		for k in 10:
			for q: Array in [pt.call(i, k), pt.call(i + 1, k + 1), pt.call(i + 1, k), pt.call(i, k), pt.call(i, k + 1), pt.call(i + 1, k + 1)]:
				st.set_color(Color.WHITE)
				st.set_normal(q[1])
				st.set_uv(q[2])
				st.add_vertex(q[0])


func _cut(st: SurfaceTool, c: Vector3, n: Vector3, r: float) -> void:
	var x := Vector3.UP.cross(n).normalized() if absf(n.y) < 0.95 else Vector3.RIGHT
	var y := n.cross(x)
	for k in 10:
		var a := k * TAU / 10.0
		var b := (k + 1) * TAU / 10.0
		for q: Array in [[Vector3.ZERO, Vector2.ZERO], [x * cos(b) + y * sin(b), Vector2(cos(b), sin(b))], [x * cos(a) + y * sin(a), Vector2(cos(a), sin(a))]]:
			st.set_normal(n)
			st.set_uv(Vector2(0.45, 0.8) + (q[1] as Vector2) * 0.06)
			st.add_vertex(c + (q[0] as Vector3) * r * 0.97)


func _mesh_node(st: SurfaceTool, mat: Material, node_name: String, parent: Node3D, own: Node, reach: float) -> MeshInstance3D:
	st.generate_tangents()
	st.set_material(mat)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.visibility_range_end = reach
	parent.add_child(mi)
	mi.owner = own
	return mi


func _body(parent: Node3D, own: Node, body_name: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = body_name
	parent.add_child(b)
	b.owner = own
	return b


func _solid(body: StaticBody3D, own: Node, a: Vector3, b: Vector3, w: float, h: float) -> void:
	var z := (b - a).normalized()
	var x := Vector3.UP.cross(z).normalized()
	var box := BoxShape3D.new()
	box.size = Vector3(w, h, a.distance_to(b))
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.transform = Transform3D(Basis(x, z.cross(x), z), (a + b) * 0.5)
	body.add_child(cs)
	cs.owner = own


func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _bridge(parent: Node3D, own: Node) -> void:
	var n := Node3D.new()
	n.name = "Bridge"
	n.position = Vector3(Plan.BRIDGE.x, Plan.BRIDGE_Y, Plan.BRIDGE.y)
	parent.add_child(n)
	n.owner = own
	var wood: Material = load(MAT + "M_Wood_Fence_PBR.tres")
	var bark: Material = load(MAT + "M_Bark_ScotsPine_PBR.tres")
	var hl := Plan.BRIDGE_HALF
	var logs := _new_st()
	for x: float in [-0.72, 0.72]:
		_log(logs, Vector3(x, -0.27, -hl - 0.1), Vector3(x, -0.25, hl + 0.1), 0.2, 0.17)
	for z: float in [-3.4, 3.4]:                       # posts down into the bank
		for x: float in [-0.95, 0.95]:
			_log(logs, Vector3(x, -2.6, z), Vector3(x, -0.15, z), 0.12, 0.11)
		_log(logs, Vector3(-1.2, -0.5, z), Vector3(1.2, -0.5, z), 0.11, 0.1)
	_mesh_node(logs, bark, "Logs", n, own, 160.0)
	var st := _new_st()
	var z := -hl
	while z < hl:
		var w := _rng.randf_range(0.17, 0.23)
		var tilt := _rng.randf_range(-0.012, 0.012)
		var off := _rng.randf_range(-0.05, 0.05)
		_beam(st, Vector3(-1.1 + off, -0.035 + tilt, z + w * 0.5), Vector3(1.1 + off, -0.035 - tilt, z + w * 0.5), w, 0.06)
		z += w + 0.014
	for x: float in [-1.02, 1.02]:
		for i in 6:
			var pz := lerpf(-hl + 0.3, hl - 0.3, i / 5.0)
			_beam(st, Vector3(x, -0.3, pz), Vector3(x + _rng.randf_range(-0.02, 0.02), 1.02, pz), 0.1, 0.1)
		_beam(st, Vector3(x, 0.98, -hl + 0.1), Vector3(x, 0.96, hl - 0.1), 0.09, 0.07)
		_beam(st, Vector3(x * 0.95, 0.52, -hl + 0.1), Vector3(x * 0.95, 0.5, hl - 0.1), 0.035, 0.12)
	_mesh_node(st, wood, "Planks", n, own, 160.0)
	var b := _body(n, own, "BridgeBody")
	_solid(b, own, Vector3(0, -0.08, -hl), Vector3(0, -0.08, hl), 2.3, 0.16)
	for x: float in [-1.06, 1.06]:
		_solid(b, own, Vector3(x, 0.5, -hl), Vector3(x, 0.5, hl), 0.1, 1.05)


func _at(p: Vector2, up := 0.0) -> Vector3:
	return Vector3(p.x, _h(p) + up, p.y)


func _deadfall(parent: Node3D, own: Node) -> void:
	var bark: Material = load(MAT + "M_Bark_Spruce_PBR.tres")
	var wood: Material = load(MAT + "M_Wood_Fence_PBR.tres")
	var logs := Node3D.new()
	logs.name = "FallenTrees"
	parent.add_child(logs)
	logs.owner = own
	var body := _body(logs, own, "LogBody")
	# [root end, direction in degrees, length, radius]
	var list := [[Vector2(-452.5, -1474.5), 118.0, 12.0, 0.33], [Vector2(-541, -1452), 60.0, 9.0, 0.24], [Vector2(-405, -1522), 200.0, 8.5, 0.25],
		[Vector2(-281, -1571), 5.0, 6.5, 0.22], [Vector2(-100, -1436), 330.0, 8.0, 0.24], [Vector2(-232, -1395), 80.0, 9.5, 0.26],
		[Vector2(-360, -1442), 25.0, 9.0, 0.25], [Vector2(-506, -1431), 140.0, 7.5, 0.22], [Vector2(-392, -1340), 160.0, 10.0, 0.27],
		[Vector2(-200, -1600), 95.0, 10.0, 0.28], [Vector2(-214, -1612), 70.0, 9.0, 0.26]]
	for i in list.size():
		var e: Array = list[i]
		var dir := Vector2.from_angle(deg_to_rad(e[1]))
		var r: float = e[3]
		var a := _at(e[0], r * 0.65)
		var b := _at(e[0] + dir * float(e[2]), r * 0.35)
		var st := _new_st()
		var org := a
		_log(st, Vector3.ZERO, b - org, r, r * 0.45, 0.12)
		for k in 7:                                 # broken branches
			var f := _rng.randf_range(0.3, 0.95)
			var from := (b - org) * f
			var up := Vector3(_rng.randf_range(-0.8, 0.8), _rng.randf_range(0.3, 1.0), _rng.randf_range(-0.8, 0.8)).normalized()
			_log(st, from, from + up * _rng.randf_range(0.35, 0.9), 0.045, 0.02)
		var mi := _mesh_node(st, bark, "Log%d" % i, logs, own, 120.0)
		mi.position = org
		var cut := _new_st()
		_cut(cut, Vector3.ZERO, -(b - org).normalized(), r)
		var c := _mesh_node(cut, wood, "Cut%d" % i, logs, own, 60.0)
		c.position = org
		_solid(body, own, a, b, r * 1.5, r * 1.5)


## Fence sections along a line. The sections are 3 m long; the last one is stretched or squeezed to fit.
func _fence(line: PackedVector2Array, out: Array, posts: Array, body: StaticBody3D, own: Node) -> void:
	var c := Curve2D.new()
	for p in line:
		c.add_point(p)
	var l := c.get_baked_length()
	var n := maxi(roundi(l / 3.0), 1)
	var prev := _at(c.sample_baked(0.0))
	for i in range(1, n + 1):
		var next := _at(c.sample_baked(l * i / n))
		var v := (next - prev) / 3.0
		var z := Vector3(v.x, 0, v.z).normalized().cross(Vector3.UP)
		out.append(Transform3D(Basis(v, Vector3.UP, z), prev))
		_solid(body, own, prev + Vector3.UP * 0.6, next + Vector3.UP * 0.6, 0.14, 1.2)
		prev = next
	var end: Transform3D = out[out.size() - 1]
	posts.append(Transform3D(Basis(end.basis.x.normalized(), Vector3.UP, end.basis.z), prev))


func _multi(kind: String, list: Array, parent: Node3D, own: Node) -> void:
	var blocks := {}
	for t: Transform3D in list:
		var key := Vector2i(floori(t.origin.x / 64.0), floori(t.origin.z / 64.0))
		if not blocks.has(key):
			blocks[key] = []
		blocks[key].append(t)
	for key: Vector2i in blocks:
		var org: Vector3 = blocks[key][0].origin
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = load(MESH + kind + ".res")
		mm.instance_count = blocks[key].size()
		for i in blocks[key].size():
			var t: Transform3D = blocks[key][i]
			mm.set_instance_transform(i, Transform3D(t.basis, t.origin - org))
		var mi := MultiMeshInstance3D.new()
		mi.name = "%s_%d_%d" % [kind, key.x, key.y]
		mi.multimesh = mm
		mi.position = org
		mi.visibility_range_end = 220.0
		parent.add_child(mi)
		mi.owner = own


func _fences(parent: Node3D, own: Node) -> void:
	var group := Node3D.new()
	group.name = "Fences"
	parent.add_child(group)
	group.owner = own
	var body := _body(group, own, "FenceBody")
	var parts: Array = []
	var posts: Array = []
	# around the cabin's yard and along the trail up the hill
	var path := PackedVector2Array()
	for p in Plan.smooth(Plan.TRAILS.cabin, 1.0):
		if p.distance_to(Plan.CABIN) > Plan.YARD_R and p.y < Plan.BRIDGE.y - 9.5:
			path.append(p)
	var ends: Array[Vector2] = []
	for side: float in [1.0, -1.0]:
		var l := Plan.beside(path, 2.6 * side)
		ends.append(Plan.CABIN + (l[l.size() - 1] - Plan.CABIN).normalized() * Plan.YARD_R)
		l.append(ends[ends.size() - 1])
		_fence(l, parts, posts, body, own)
	_fence(Plan.arc(Plan.CABIN, Plan.YARD_R, ends[0], ends[1], 1.0), parts, posts, body, own)
	# short pieces where the trails leave the parking place and the road, and by the resting place at the creek
	for run: Array in [["main", 3.0, 21.0, 1.9], ["main", 3.0, 15.0, -1.9], ["meadow_road", 3.0, 18.0, 1.9], ["meadow_road", 3.0, 12.0, -1.9],
			["shore", 24.0, 42.0, -1.9], ["river", 28.0, 52.0, 2.0], ["main", 318.0, 336.0, 1.9]]:
		var line := PackedVector2Array()
		for p in Plan.beside(Plan.smooth(Plan.TRAILS[run[0]], 1.0), run[3]):
			line.append(p)
		var first := int(run[1])
		while first < line.size() - 1 and (_gravel(line[first]) or _gravel(line[first + 1])):
			first += 1
		_fence(line.slice(first, first + int(run[2]) - int(run[1])), parts, posts, body, own)
	_multi("Fence_01_SplitRail", parts, group, own)
	_multi("Fence_02_EndPost", posts, group, own)
	print("fence sections ", parts.size())


func _gravel(p: Vector2) -> bool:
	var at := Vector3(p.x, 0, p.y)
	var blend: float = _data.get_control_blend(at)
	var id: int = _data.get_control_overlay_id(at) if blend > 0.5 else _data.get_control_base_id(at)
	return id == GRAVEL and _dg[_i(p)] < 24.0


func _camp(parent: Node3D, own: Node) -> void:
	# a ring of stones and two logs to sit on: the place for the fire and the tent is ready, the story lights it
	var ring := MultiMesh.new()
	ring.transform_format = MultiMesh.TRANSFORM_3D
	ring.mesh = load(MESH + "Rock_04_Small_LOD1.res")
	ring.instance_count = 11
	var fire := _at(Vector2(-163, -1507))
	for i in 11:
		var a := i * TAU / 11.0
		var p := Vector2(fire.x, fire.z) + Vector2.from_angle(a) * 0.62
		ring.set_instance_transform(i, Transform3D(Basis(Vector3.UP, a * 3.1).scaled(Vector3.ONE * _rng.randf_range(0.6, 0.8)), _at(p, -0.03) - fire))
	var mi := MultiMeshInstance3D.new()
	mi.name = "FireRing"
	mi.multimesh = ring
	mi.position = fire
	mi.visibility_range_end = 90.0
	parent.add_child(mi)
	mi.owner = own
	var body := _body(parent, own, "SeatBody")
	for s: Array in [[Vector2(-165.3, -1508.6), Vector2(-164.0, -1510.2)], [Vector2(-160.6, -1507.9), Vector2(-160.8, -1505.8)]]:
		var a := _at(s[0], 0.16)
		var b := _at(s[1], 0.16)
		var st := _new_st()
		_log(st, Vector3.ZERO, b - a, 0.2, 0.19)
		_mesh_node(st, load(MAT + "M_Bark_ScotsPine_PBR.tres"), "Seat", parent, own, 90.0).position = a
		var cut := _new_st()
		_cut(cut, Vector3.ZERO, (a - b).normalized(), 0.2)
		_cut(cut, b - a, (b - a).normalized(), 0.19)
		_mesh_node(cut, load(MAT + "M_Wood_Fence_PBR.tres"), "SeatCut", parent, own, 60.0).position = a
		_solid(body, own, a, b, 0.32, 0.36)


func _gate(parent: Node3D, own: Node) -> void:
	# across the fenced trail: two posts with short rails to the fences, and a leaf hung on the left post
	var trail := Plan.smooth(Plan.TRAILS.cabin, 0.5)
	var i := 0
	while i < trail.size() - 2 and trail[i].y > Plan.BRIDGE.y - 10.6:
		i += 1
	var dir := (trail[i + 1] - trail[i]).normalized()
	var g := Node3D.new()
	g.name = "CabinGate"
	g.set_script(Gate)
	g.position = _at(trail[i])
	g.rotation.y = atan2(-dir.x, -dir.y)
	parent.add_child(g)
	g.owner = own
	var wood: Material = load(MAT + "M_Wood_Fence_PBR.tres")
	var frame := _new_st()
	for x: float in [-1.0, 1.0]:
		var low := {}
		for lat: float in [1.28, 2.6]:
			var at := Vector3(lat * x, 0, 0).rotated(Vector3.UP, g.rotation.y) + g.position
			low[lat] = _h(Vector2(at.x, at.z)) - g.position.y
		_beam(frame, Vector3(1.28 * x, low[1.28] - 0.4, 0), Vector3(1.28 * x, low[1.28] + 1.35, 0), 0.16, 0.16)
		_beam(frame, Vector3(2.6 * x, low[2.6] - 0.4, 0.06), Vector3(2.6 * x, low[2.6] + 1.2, 0.06), 0.14, 0.14)
		for y: float in [0.45, 0.92]:
			_beam(frame, Vector3(1.3 * x, low[1.28] + y, 0), Vector3(2.62 * x, low[2.6] + y, 0), 0.05, 0.12)
	_mesh_node(frame, wood, "Frame", g, own, 220.0)
	var fb := _body(g, own, "FrameBody")
	for x: float in [-1.0, 1.0]:
		_solid(fb, own, Vector3(1.2 * x, 0.6, 0), Vector3(2.65 * x, 0.6, 0), 0.16, 1.3)
	var st := _new_st()
	_beam(st, Vector3(0.05, 0.14, 0), Vector3(0.05, 1.16, 0), 0.1, 0.07)
	_beam(st, Vector3(2.29, 0.14, 0), Vector3(2.29, 1.16, 0), 0.1, 0.07)
	for y: float in [0.26, 0.66, 1.06]:
		_beam(st, Vector3(0.1, y, 0), Vector3(2.24, y, 0), 0.045, 0.11)
	_beam(st, Vector3(0.12, 0.24, 0.045), Vector3(2.22, 1.08, 0.045), 0.03, 0.1)
	var leaf := _mesh_node(st, wood, "Leaf", g, own, 220.0)
	leaf.position = Vector3(-1.17, 0, 0)
	leaf.rotation.y = deg_to_rad(100.0)
	_solid(_body(leaf, own, "LeafBody"), own, Vector3(0.0, 0.65, 0), Vector3(2.34, 0.65, 0), 0.1, 1.1)
	var body := _body(g, own, "Body")
	body.collision_layer = 1 | Borders.LAYER
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var box := BoxShape3D.new()
	box.size = Vector3(5.6, 6.0, 0.3)
	cs.shape = box
	cs.position.y = 2.5
	cs.disabled = true
	body.add_child(cs)
	cs.owner = own


# ------------------------------------------------------------------------- the LevelDesign scene

func _group(own: Node, group_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = group_name
	own.add_child(n)
	n.owner = own
	return n


func _place(parent: Node3D, own: Node, id: String, at: Vector3, size: Vector3, turn := 0.0, colour := Color(1.0, 0.65, 0.2)) -> void:
	var n := Node3D.new()
	n.name = id.replace(".", "_")
	n.set_script(Reserved)
	n.position = at
	n.rotation.y = turn
	n.set("id", StringName(id))
	n.set("size", size)
	n.set("colour", colour)
	parent.add_child(n)
	n.owner = own


func _mark(parent: Node3D, own: Node, id: String, at: Vector3) -> void:
	var m := Marker3D.new()
	m.name = id.replace(".", "_")
	m.position = at
	m.gizmo_extents = 1.5
	m.set_meta(&"id", StringName(id))
	parent.add_child(m)
	m.owner = own


func _zone(parent: Node3D, own: Node, id: String, at: Vector3, r: float) -> void:
	var a := Area3D.new()
	a.name = id.replace(".", "_")
	a.position = at
	a.collision_layer = 0
	a.monitorable = false
	a.set_meta(&"id", StringName(id))
	parent.add_child(a)
	a.owner = own
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = r
	cyl.height = 24.0
	cs.shape = cyl
	cs.name = "Shape"
	a.add_child(cs)
	cs.owner = own


func _pairs(lines: Array[PackedVector2Array], level: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for l in lines:
		for i in l.size() - 1:
			for p: Vector2 in [l[i], l[i + 1]]:
				out.append(Vector3(p.x, maxf(_h(p), Plan.WATER) if is_nan(level) else level, p.y))
	return out


func _level() -> void:
	# things
	var props := Node3D.new()
	props.name = "Props"
	_wire(_group(props, "BarbedWire"), props)
	_bridge(props, props)
	_fences(props, props)
	_deadfall(props, props)
	_camp(_group(props, "Camp"), props)
	var pp := PackedScene.new()
	pp.pack(props)
	print("props: ", error_string(ResourceSaver.save(pp, DIR + "props.scn", ResourceSaver.FLAG_COMPRESS)))
	props.free()
	# places
	var lv := Node3D.new()
	lv.name = "LevelDesign"
	var inst: Node = (ResourceLoader.load(DIR + "props.scn", "", ResourceLoader.CACHE_MODE_REUSE) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	lv.add_child(inst)
	inst.owner = lv
	var walls := Node3D.new()
	walls.name = "Borders"
	walls.set_script(Borders)
	var road := _pairs(_lines.road, NAN)
	road.append_array(_wire_gaps)
	walls.set("road", road)
	walls.set("wire", _wire_walls)
	walls.set("lake", _pairs(_lines.water, Plan.WATER))
	lv.add_child(walls)
	walls.owner = lv
	_gate(lv, lv)
	var zones := _group(lv, "Zones")
	for z: Array in Plan.ZONES:
		_zone(zones, lv, z[0], _at(z[1]), z[2])
	var st: Vector3 = _s.get_node("PineRidge").position
	_zone(zones, lv, "zone.station_entry", st, 30.0)
	var hunt := _group(lv, "HuntZones")
	for z: Array in Plan.HUNT:
		_zone(hunt, lv, z[0], _at(z[1]), z[2])
	var poi := _group(lv, "POI")
	for z: Array in Plan.POIS:
		_mark(poi, lv, z[0], _at(z[1]))
	var ev := _group(lv, "StoryTriggers")
	for z: Array in Plan.TRIGGERS:
		_mark(ev, lv, z[0], _at(z[1]))
	var cp := _group(lv, "Checkpoints")
	_mark(cp, lv, "spawn.road_start", _s.get_node("Player").position)
	for z: Array in Plan.CHECKPOINTS:
		_mark(cp, lv, z[0], _at(z[1]))
	var nav := _group(lv, "Navigation")
	for t: String in Plan.TRAILS:
		var path := Path3D.new()
		path.name = "trail_" + t
		path.curve = Curve3D.new()
		for p in Plan.smooth(Plan.TRAILS[t], 8.0):
			path.curve.add_point(_at(p, 0.1))
		nav.add_child(path)
		path.owner = lv
	var place := _group(lv, "PlacementAreas")
	var c := Vector3(Plan.CABIN.x, Plan.HILL_TOP, Plan.CABIN.y)
	_place(place, lv, "place.cabin", c, Vector3(8.0, 6.0, 10.0), PI * 0.5)
	_place(place, lv, "place.basement", Vector3(c.x, Plan.BASEMENT_Y[0], c.z), Vector3(16.0, Plan.BASEMENT_Y[1] - Plan.BASEMENT_Y[0], 14.0), 0.0, Color(0.4, 0.6, 1.0))
	for t: Array in Plan.TOWERS:
		_place(place, lv, "place.tower_" + String(t[2]), Vector3(t[0].x, t[1], t[0].y), Vector3(4.0, 6.0, 4.0), 0.0, Color(0.5, 0.9, 0.4))
	_place(place, lv, "place.camp_tent", _at(Vector2(-171, -1501)), Vector3(3.0, 1.8, 3.0), 0.5)
	_place(place, lv, "place.camp_fire", _at(Vector2(-163, -1507)), Vector3(1.0, 0.8, 1.0), 0.0, Color(1.0, 0.3, 0.1))
	var ps := PackedScene.new()
	ps.pack(lv)
	print("level: ", error_string(ResourceSaver.save(ps, OUT)))
	lv.free()
