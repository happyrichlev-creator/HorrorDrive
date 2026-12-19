extends SceneTree
## Updates the road network of res://scenes/ForestHighway.tscn in place (the landscape stays as it is):
##   * RoadManager/Highway: the existing Road Generator container. Its RoadPoints (RP_###) are moved onto the
##     route from forest_highway_route.gd (the part up to and across the gas-station pad stays where it is,
##     the part after the pad follows the river's west bank to the lake). Material, lane width, markings
##     and verges of the RoadPoints are kept; RoadPoints the shorter route no longer needs are removed.
##   * RoadManager/GravelRoad: a 4 m gravel road (one lane, no markings, gravel material) that branches off
##     the highway with a tapered junction, runs through the forest and ends at a beach on the lake shore.
##   * Terrain3D: local height blend along both roads (cut / fill under the verges, soft falloff), gravel
##     verges, turnarounds at both ends and a small sandy beach at the gravel road's end. The pad and the
##     water stay untouched. Car and Player are not moved.
## Run on the unmodified terrain (the blend is computed from the current heights):
##   godot --headless --path <project> -s res://scripts/tools/build_forest_highway_road.gd

const Route = preload("res://scripts/tools/forest_highway_route.gd")
const RoadManagerScript = preload("res://addons/road-generator/nodes/road_manager.gd")
const RoadContainerScript = preload("res://addons/road-generator/nodes/road_container.gd")
const RoadPointScript = preload("res://addons/road-generator/nodes/road_point.gd")

const SCENE := "res://scenes/ForestHighway.tscn"
const DATA_DIR := "res://terrain/forest_highway"
const ROAD_MATERIAL := "res://assets/norwood_road_kit/M_RoadTrim_RoadGenerator.tres"
const GRAVEL_MATERIAL := "res://assets/norwood_road_kit/materials/M_GravelRoad_RoadGenerator.tres"
const GRAVEL_SHADER := "res://assets/norwood_road_kit/materials/gravel_road.gdshader"
const BLEND_META := "road_network_blended"
const WEAR_LEN := 150.0           # the gravel road wears away over its last 150 m
const FLARE_LEN := 26.0           # the gravel road's mouth at the highway widens over this length
const FLARE_W := 5.0              # extra width of the mouth on each side at the highway
const DRY_GRASS := 7

const RP_EVERY := 20              # dense samples (2 m) between highway road points -> 40 m
const GR_EVERY := 15              # gravel road: 30 m
const LANE_W := 3.5
const SHOULDER := 0.35
const GUTTER := Vector2(1.5, -0.15)
const GUTTER_PAD := Vector2(1.5, -0.03)    # nearly flat verge: flush with the gas-station pad
const GRAVEL_W := 4.0
const GRAVEL_GUTTER := Vector2(0.8, -0.12)
const GRAVEL_GUTTER_END := Vector2(0.8, -0.03)   # flush with the turnaround at the beach
const FALLOFF_MAX := 40.0
const GRAVEL := 3
const SOIL := 2
const SAND := 5
const PEBBLES := 6

## Per-road blend settings.
class RoadSpec:
	var curve: Curve3D
	var half: float               # half width of the driven surface
	var gutter_w: float
	var gutter_y: PackedFloat32Array   # verge drop along the baked curve
	var under: float              # terrain sits this far under the surface
	var fall_min: float
	var fall_max: float
	var turn_radius: float        # gravel turnaround at the far end
	var turn_ahead: float         # its centre this far past the end
	var turn_blend: float
	var beach: bool               # sandy beach past the turnaround
	var shaped: bool              # widened, patchy mouth at the start and worn end (the gravel road)
	var priority: int             # higher wins where the roads overlap

var _f := 0
var _probe: Node3D
var _root: Node3D
var _terrain: Terrain3D
var _route: Route
var _branch: Route
var _highway: Node3D
var _gravel: Node3D


func _initialize() -> void:
	# a first copy of the scene only to read the terrain and plan the routes
	_probe = load(SCENE).instantiate()
	root.add_child(_probe)


func _process(_d: float) -> bool:
	_f += 1
	if _f == 3:
		var t: Terrain3D = _probe.get_node("Terrain3D")
		if t.has_meta(BLEND_META):
			push_error("Terrain already blended for the road network: restore the original terrain first.")
			quit(1)
			return true
		_route = Route.new()
		_route.build(t.data)
		print(_route.report())
		_branch = _route.build_branch(t.data)
		print("GRAVEL ROAD from highway s=%d\n%s" % [_route.junction_i * 2, _branch.report()])
		root.remove_child(_probe)
		_probe.free()
		# the scene to edit: change the road points before it enters the tree, so Road Generator builds the
		# segments from the new points in _ready
		_root = load(SCENE).instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
		if not _update_highway() or not _add_gravel_road():
			quit(1)
			return true
		root.add_child(_root)
		_terrain = _root.get_node("Terrain3D")
	elif _f == 10:
		var hc := highway_curve(_highway)
		var gc := highway_curve(_gravel)
		for pair in [[_highway, hc], [_gravel, gc]]:
			var c: Curve3D = pair[1]
			if c.point_count < 2 or pair[0].get_segments().size() != c.point_count - 1:
				push_error("%s was not built (%d points, %d segments): nothing saved." % [pair[0].name,
					c.point_count, pair[0].get_segments().size()])
				quit(1)
				return true
			print("%s: curve length %.1f m, %d road points, %d segments" % [pair[0].name, c.get_baked_length(),
				c.point_count, pair[0].get_segments().size()])
		if not _blend_terrain([_highway_spec(hc), _gravel_spec(gc)]):
			push_error("Terrain blend failed: nothing saved.")
			quit(1)
			return true
		_save()
		return true
	return false


# ------------------------------------------------------------------------ roads

func _rp_transform(pts: Array[Vector3], i: int, fwd_override := Vector3.ZERO) -> Transform3D:
	var fwd := fwd_override
	if fwd == Vector3.ZERO:
		fwd = (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
	var x := Vector3.UP.cross(fwd).normalized()     # +X is the left side of the road
	return Transform3D(Basis(x, fwd.cross(x), fwd), pts[i])


## Moves the existing highway RoadPoints onto the new route. Returns false if the scene has no highway.
func _update_highway() -> bool:
	_highway = _root.get_node_or_null("RoadManager/Highway")
	if _highway == null:
		push_error("RoadManager/Highway not found in the scene: nothing changed.")
		return false
	var rps: Array = []
	for ch in _highway.get_children():
		if ch.has_method("is_road_point"):
			rps.append(ch)
	rps.sort_custom(func(a, b): return String(a.name) < String(b.name))
	var idx := _rp_indices()
	var pts := _route.pts
	var straight := (pts[_route.pad_i1] - pts[_route.pad_i0]).normalized()
	var moved := 0
	var max_shift_before_pad := 0.0
	for k in idx.size():
		var i: int = idx[k]
		var rp: Node3D
		if k < rps.size():
			rp = rps[k]
		else:
			# the new route is longer than the old one: add a point like the last existing one
			rp = RoadPointScript.new()
			rp.name = "RP_%03d" % k
			rp.traffic_dir.assign([RoadPointScript.LaneDir.REVERSE, RoadPointScript.LaneDir.FORWARD])
			rp.auto_lanes = true
			rp.assign_lanes()
			rp.lane_width = LANE_W
			rp.shoulder_width_l = SHOULDER
			rp.shoulder_width_r = SHOULDER
			_highway.add_child(rp)
			rp.owner = _root
			rps.append(rp)
		var on_pad := i >= _route.pad_i0 and i <= _route.pad_i1
		var tr := _rp_transform(pts, i, straight if on_pad else Vector3.ZERO)
		if i <= _route.pad_i1:
			max_shift_before_pad = maxf(max_shift_before_pad, rp.transform.origin.distance_to(tr.origin))
		elif rp.transform.origin.distance_to(tr.origin) > 0.01:
			moved += 1
		rp.transform = tr
		# nearly flat verge on the pad and at the lake end, flush with the gravel turnaround
		rp.gutter_profile = GUTTER_PAD if (on_pad or k == idx.size() - 1) else GUTTER
		rp.prior_mag = (i - idx[k - 1]) * Route.STEP / 3.0 if k > 0 else 0.0
		rp.prior_pt_init = NodePath("../RP_%03d" % (k - 1)) if k > 0 else NodePath("")
		rp.next_mag = (idx[k + 1] - i) * Route.STEP / 3.0 if k < idx.size() - 1 else 0.0
		rp.next_pt_init = NodePath("../RP_%03d" % (k + 1)) if k < idx.size() - 1 else NodePath("")
	var removed := 0
	for k in range(idx.size(), rps.size()):
		_highway.remove_child(rps[k])
		rps[k].free()
		removed += 1
	print("highway: %d road points (%d moved after the pad, %d removed); points up to the pad end moved max %.3f m" % [
		idx.size(), moved, removed, max_shift_before_pad])
	return true


func _add_gravel_road() -> bool:
	var manager := _root.get_node("RoadManager")
	var old := manager.get_node_or_null("GravelRoad")
	if old:
		manager.remove_child(old)
		old.free()
	_gravel = RoadContainerScript.new()
	_gravel.name = "GravelRoad"
	_gravel.material_resource = _gravel_material()
	_gravel.density = 2.0
	_gravel.flatten_terrain = false
	manager.add_child(_gravel)
	_gravel.owner = _root
	var pts := _branch.pts
	var n := pts.size()
	var idx: Array[int] = []
	for i in range(0, n - GR_EVERY / 2, GR_EVERY):
		idx.append(i)
	idx.append(n - 1)
	for k in idx.size():
		var i: int = idx[k]
		var rp: Node3D = RoadPointScript.new()
		rp.name = "GR_%03d" % k
		rp.transform = _rp_transform(pts, i, (pts[1] - pts[0]).normalized() if i == 0 else Vector3.ZERO)
		rp.traffic_dir.assign([RoadPointScript.LaneDir.FORWARD])
		rp.auto_lanes = true
		rp.assign_lanes()                # one lane: NO_MARKING
		rp.lane_width = GRAVEL_W
		rp.shoulder_width_l = 0.0
		rp.shoulder_width_r = 0.0
		rp.gutter_profile = GRAVEL_GUTTER_END if k == idx.size() - 1 else GRAVEL_GUTTER
		if k > 0:
			rp.prior_mag = (i - idx[k - 1]) * Route.STEP / 3.0
			rp.prior_pt_init = NodePath("../GR_%03d" % (k - 1))
		if k < idx.size() - 1:
			rp.next_mag = (idx[k + 1] - i) * Route.STEP / 3.0
			rp.next_pt_init = NodePath("../GR_%03d" % (k + 1))
		_gravel.add_child(rp)
		rp.owner = _root
	print("gravel road: %d road points, %.0f m" % [idx.size(), _branch.length])
	return true


## Gravel surface material: terrain gravel texture in world space, patchy at the junction, worn at the end.
func _gravel_material() -> Material:
	var existing = load(GRAVEL_MATERIAL) if ResourceLoader.exists(GRAVEL_MATERIAL) else null
	var m: ShaderMaterial = existing if existing is ShaderMaterial else ShaderMaterial.new()
	m.shader = load(GRAVEL_SHADER)
	m.set_shader_parameter("albedo_tex", load("res://textures/terrain/Gravel_albedo_height.png"))
	m.set_shader_parameter("normal_rough_tex", load("res://textures/terrain/Gravel_normal_rough.png"))
	m.set_shader_parameter("start_pos", _branch.pts[0])
	m.set_shader_parameter("end_pos", _branch.pts[_branch.pts.size() - 1])
	m.set_shader_parameter("end_fade", WEAR_LEN)
	var err := ResourceSaver.save(m, GRAVEL_MATERIAL) if m.resource_path == GRAVEL_MATERIAL else \
		ResourceSaver.save(m, GRAVEL_MATERIAL, ResourceSaver.FLAG_CHANGE_PATH)
	if err != OK:
		push_error("could not save %s: %d" % [GRAVEL_MATERIAL, err])
	return m


## Dense sample indices that get a RoadPoint: every RP_EVERY samples, plus both ends of the pad straight.
func _rp_indices() -> Array[int]:
	var n := _route.pts.size()
	var forced: Array[int] = [0, _route.pad_i0, _route.pad_i1, n - 1]
	var out: Array[int] = []
	for i in range(0, n, RP_EVERY):
		var near := false
		for f in forced:
			if i != f and absi(i - f) < RP_EVERY / 2:
				near = true
		if not near:
			out.append(i)
	for f in forced:
		if not f in out:
			out.append(f)
	out.sort()
	# one road point in the middle of the pad straight
	var mid := (_route.pad_i0 + _route.pad_i1) / 2
	if not mid in out:
		var kept: Array[int] = []
		for i in out:
			if i <= _route.pad_i0 or i >= _route.pad_i1:
				kept.append(i)
		kept.append(mid)
		kept.sort()
		out = kept
	return out


## The road centreline exactly as Road Generator draws it: cubic Bezier through the RoadPoints with
## handles along each point's +Z (next) / -Z (prior) axis. Shared with the drive test.
static func highway_curve(container: Node) -> Curve3D:
	var c := Curve3D.new()
	c.bake_interval = 1.0
	var rps: Array = []
	for ch in container.get_children():
		if ch.has_method("is_road_point"):
			rps.append(ch)
	rps.sort_custom(func(a, b): return String(a.name) < String(b.name))
	for rp in rps:
		var t: Transform3D = rp.global_transform
		c.add_point(t.origin, -t.basis.z * rp.prior_mag, t.basis.z * rp.next_mag)
	return c


# --------------------------------------------------------------------- terrain

func _highway_spec(curve: Curve3D) -> RoadSpec:
	var s := RoadSpec.new()
	s.curve = curve
	s.half = LANE_W + SHOULDER
	s.gutter_w = GUTTER.x
	s.under = 0.25
	s.fall_min = 10.0
	s.fall_max = FALLOFF_MAX
	s.turn_radius = 14.0
	s.turn_ahead = 12.0
	s.turn_blend = 16.0
	s.beach = false
	s.priority = 2
	var n := curve.get_baked_points().size()
	var step := curve.get_baked_length() / (n - 1)
	s.gutter_y.resize(n)
	var o0 := curve.get_closest_offset(_route.pts[_route.pad_i0])
	var o1 := curve.get_closest_offset(_route.pts[_route.pad_i1])
	var rp_gap := RP_EVERY * Route.STEP
	for k in n:
		var o := k * step
		var w := 1.0
		if o < o0:
			w = clampf(1.0 - (o0 - o) / rp_gap, 0.0, 1.0)
		elif o > o1:
			w = clampf(1.0 - (o - o1) / rp_gap, 0.0, 1.0)
		s.gutter_y[k] = lerpf(GUTTER.y, GUTTER_PAD.y, w)
	_ramp_end(s, curve, GUTTER_PAD.y)
	return s


func _gravel_spec(curve: Curve3D) -> RoadSpec:
	var s := RoadSpec.new()
	s.curve = curve
	s.half = GRAVEL_W * 0.5
	s.gutter_w = GRAVEL_GUTTER.x
	s.under = 0.15
	s.fall_min = 6.0
	s.fall_max = 25.0
	s.turn_radius = 9.0
	s.turn_ahead = 6.0
	s.turn_blend = 8.0
	s.beach = true
	s.shaped = true
	s.priority = 1
	s.gutter_y.resize(curve.get_baked_points().size())
	s.gutter_y.fill(GRAVEL_GUTTER.y)
	_ramp_end(s, curve, GRAVEL_GUTTER_END.y)
	return s


## Road Generator blends the verge linearly between the last two RoadPoints: follow it.
static func _ramp_end(s: RoadSpec, curve: Curve3D, end_y: float) -> void:
	var n := s.gutter_y.size()
	var step := curve.get_baked_length() / (n - 1)
	var o_last := curve.get_point_position(curve.point_count - 2)
	var o0 := curve.get_closest_offset(o_last)
	var len := curve.get_baked_length()
	for k in n:
		var o := k * step
		if o > o0:
			s.gutter_y[k] = lerpf(s.gutter_y[k], end_y, clampf((o - o0) / maxf(len - o0, 1.0), 0.0, 1.0))


## Blends the terrain along all roads. Every road proposes [weight, target height, paint kind, paint amount]
## for the vertices near it, from the ORIGINAL heights; the strongest proposal wins (the higher priority
## road where both are full strength), then all heights are written at once.
func _blend_terrain(specs: Array) -> bool:
	var data: Terrain3DData = _terrain.data
	var props := {}      # Vector2i -> [weight, target, priority, paint_kind, paint_amount]
	for s in specs:
		_propose(data, s, props)
	var touched_regions := {}
	var changed := 0
	var max_change := 0.0
	for key in props:
		var pr: Array = props[key]
		var pos := Vector3(key.x, 0, key.y)
		var orig: float = data.get_height(pos)
		if pr[0] > 0.0 and absf(pr[1] - orig) > 0.001:
			data.set_height(pos, pr[1])
			changed += 1
			max_change = maxf(max_change, absf(pr[1] - orig))
			touched_regions[data.get_region_location(pos)] = true
		if pr[4] > 0.0:
			_paint(data, pos, pr[3], pr[4], pr[5])
			touched_regions[data.get_region_location(pos)] = true
	for loc in touched_regions:
		data.set_region_modified(loc, true)
	data.update_maps()
	data.calc_height_range(true)
	if _terrain.has_meta("highway_blended"):
		_terrain.remove_meta("highway_blended")
	_terrain.set_meta(BLEND_META, true)
	print("terrain: %d vertices changed (max %.2f m), %d regions touched" % [changed, max_change, touched_regions.size()])
	return changed > 0


func _propose(data: Terrain3DData, s: RoadSpec, props: Dictionary) -> void:
	var baked := s.curve.get_baked_points()
	var n := baked.size()
	var step := s.curve.get_baked_length() / (n - 1)
	var edge := s.half + s.gutter_w
	var reach := edge + s.fall_max
	# 1) rasterise the corridor: nearest centreline sample for every terrain vertex within reach
	var minx := INF
	var minz := INF
	var maxx := -INF
	var maxz := -INF
	for p in baked:
		minx = minf(minx, p.x)
		maxx = maxf(maxx, p.x)
		minz = minf(minz, p.z)
		maxz = maxf(maxz, p.z)
	var pad := reach + s.turn_ahead + s.turn_radius + s.turn_blend + 40.0
	var x0 := int(floor(minx - pad))
	var z0 := int(floor(minz - pad))
	var w_ := int(ceil(maxx + pad)) - x0
	var h_ := int(ceil(maxz + pad)) - z0
	var best := PackedFloat32Array()
	best.resize(w_ * h_)
	best.fill(INF)
	var near_k := PackedInt32Array()
	near_k.resize(w_ * h_)
	for k in n:
		var a := baked[maxi(k - 1, 0)]
		var b := baked[mini(k + 1, n - 1)]
		var t := Vector2(b.x - a.x, b.z - a.z).normalized()
		var nrm := Vector2(-t.y, t.x)
		var c := Vector2(baked[k].x, baked[k].z)
		var l := -reach
		while l <= reach:
			for along in [-0.75, -0.5, -0.25, 0.0, 0.25, 0.5, 0.75]:
				var p: Vector2 = c + nrm * l + t * along * step
				var id := (int(round(p.y)) - z0) * w_ + int(round(p.x)) - x0
				if absf(l) < best[id]:
					best[id] = absf(l)
					near_k[id] = k
			l += 0.5
	# 2) exact distance / height for every rasterised vertex -> proposal
	var end_p := baked[n - 1]
	var end_t := Vector2(baked[n - 1].x - baked[n - 6].x, baked[n - 1].z - baked[n - 6].z).normalized()
	var turn_c := Vector2(end_p.x, end_p.z) + end_t * s.turn_ahead
	var turn_h := end_p.y - 0.05
	var beach_c := Vector2(end_p.x, end_p.z) + end_t * (s.turn_ahead + s.turn_radius + 4.0)
	var beach_r := 16.0
	var len_ := s.curve.get_baked_length()
	var nz := FastNoiseLite.new()
	nz.seed = 7
	nz.frequency = 0.12
	for gz in h_:
		for gx in w_:
			var p2 := Vector2(gx + x0, gz + z0)
			var road_hit := best[gz * w_ + gx] < INF
			var dt := p2.distance_to(turn_c)
			var turn_hit := dt < s.turn_radius + s.turn_blend
			var db := p2.distance_to(beach_c) if s.beach else INF
			var beach_hit := db < beach_r + 8.0
			if not road_hit and not turn_hit and not beach_hit:
				continue
			if Route.in_pad(p2):
				continue
			var pos := Vector3(p2.x, 0, p2.y)
			var orig: float = data.get_height(pos)
			if is_nan(orig):
				continue
			var under_water := orig < Route.WATER_H + 0.3
			var target := orig
			var weight := 0.0
			var kind := GRAVEL
			var paint := -1.0
			var wear := 0.0
			var nv := nz.get_noise_2d(p2.x, p2.y) * 0.5 + 0.5      # 0..1, patches of a few metres
			if road_hit and not under_water:
				var k := near_k[gz * w_ + gx]
				var info := _project(baked, k, p2)
				var d: float = info[0]
				var hr: float = info[1]
				var kf: float = info[2]
				var past_end: bool = kf >= n - 1.001 and _past_end(baked, p2)
				var before_start: bool = kf <= 0.001 and _before_start(baked, p2)
				if s.shaped and before_start:
					# gravel spilled onto the ground around the mouth of the junction
					var ds := p2.distance_to(Vector2(baked[0].x, baked[0].z))
					if ds < 10.0 * (0.7 + 0.6 * nv):
						paint = 0.9 * (1.0 - ds / (10.0 * (0.7 + 0.6 * nv)))
				if not past_end and not before_start:
					var o := kf * step
					var gy := s.gutter_y[clampi(int(round(kf)), 0, n - 1)]
					var edge_h := hr + gy - 0.05
					var under := s.under if kf < n - 4 else 0.06
					var edge_eff := edge
					var fade_w := 3.0
					if s.shaped:
						# mouth: wider towards the highway, with an uneven edge
						edge_eff += FLARE_W * (1.0 - _smoothstep(o / FLARE_LEN)) * (0.7 + 0.6 * nv)
						# worn end: grass grows through, the gravel gets narrower and patchier
						var wear_o := _smoothstep((o - (len_ - WEAR_LEN)) / WEAR_LEN)
						wear = clampf(wear_o * (0.2 + 0.9 * nv), 0.0, 0.85)
						under = lerpf(under, 0.06, wear_o)
						edge_eff -= 0.9 * wear_o * nv
						fade_w += 1.5 * wear_o
					if d <= s.half:
						target = hr - under
						weight = 1.0
					elif d <= edge:
						target = lerpf(hr - under, edge_h, (d - s.half) / s.gutter_w)
						weight = 1.0
					elif d <= edge_eff:
						target = edge_h
						weight = 1.0
					else:
						var fall := clampf(s.fall_min + 3.0 * absf(orig - edge_h), s.fall_min, s.fall_max)
						var u := (d - maxf(edge, edge_eff)) / fall
						if u < 1.0:
							weight = 1.0 - _smoothstep(u)
							target = lerpf(orig, edge_h, weight)
					if d <= edge_eff + 1.0:
						paint = 1.0
					elif d <= edge_eff + 1.0 + fade_w:
						paint = 1.0 - (d - edge_eff - 1.0) / fade_w
			if turn_hit and not under_water:
				var tw := 1.0 if dt <= s.turn_radius else 1.0 - _smoothstep((dt - s.turn_radius) / s.turn_blend)
				if tw > weight:
					weight = tw
					target = lerpf(orig, turn_h, tw)
				if s.shaped:
					wear = maxf(wear, clampf(0.25 + 0.5 * nv, 0.0, 0.85))
				if dt <= s.turn_radius + 1.0:
					paint = maxf(paint, 1.0)
				elif dt <= s.turn_radius + 4.0:
					paint = maxf(paint, 1.0 - (dt - s.turn_radius - 1.0) / 3.0)
			if beach_hit and paint < 0.5:
				# sandy beach from the turnaround down to the water (texture only)
				kind = SAND
				paint = 1.0 if db <= beach_r else 1.0 - (db - beach_r) / 8.0
			if weight <= 0.0 and paint <= 0.0:
				continue
			var key := Vector2i(int(p2.x), int(p2.y))
			var prev = props.get(key)
			if prev != null:
				var pw: float = prev[0]
				# keep the other road's proposal if it is stronger, or equally strong with a higher priority
				if pw > weight or (pw >= 1.0 and weight >= 1.0 and prev[2] > s.priority):
					if paint > prev[4] and pw < 1.0:
						prev[3] = kind
						prev[4] = paint
						prev[5] = wear
					continue
				if prev[4] > paint:
					kind = prev[3]
					paint = prev[4]
					wear = prev[5]
			props[key] = [weight, target, s.priority, kind, paint, wear]


static func _smoothstep(u: float) -> float:
	u = clampf(u, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


## Lateral distance, road height and fractional sample index of the closest point of the centreline near sample k.
static func _project(baked: PackedVector3Array, k: int, p: Vector2) -> Array:
	var n := baked.size()
	var best_d := INF
	var best_h := 0.0
	var best_k := float(k)
	for j in range(maxi(k - 3, 0), mini(k + 3, n - 1)):
		var a := Vector2(baked[j].x, baked[j].z)
		var b := Vector2(baked[j + 1].x, baked[j + 1].z)
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best_d:
			best_d = d
			best_h = lerpf(baked[j].y, baked[j + 1].y, t)
			best_k = j + t
	return [best_d, best_h, best_k]


static func _past_end(baked: PackedVector3Array, p: Vector2) -> bool:
	var n := baked.size()
	var e := Vector2(baked[n - 1].x, baked[n - 1].z)
	var t := (e - Vector2(baked[n - 2].x, baked[n - 2].z)).normalized()
	return (p - e).dot(t) > 0.0


static func _before_start(baked: PackedVector3Array, p: Vector2) -> bool:
	var s := Vector2(baked[0].x, baked[0].z)
	var t := (Vector2(baked[1].x, baked[1].z) - s).normalized()
	return (p - s).dot(t) < 0.0


func _paint(data: Terrain3DData, pos: Vector3, kind: int, amount: float, wear := 0.0) -> void:
	if kind == SAND:
		if amount >= 0.999:
			data.set_control_base_id(pos, SAND)
			data.set_control_overlay_id(pos, PEBBLES)
			data.set_control_blend(pos, 0.2)
		elif data.get_control_base_id(pos) != SAND:
			data.set_control_overlay_id(pos, SAND)
			data.set_control_blend(pos, amount * 0.9)
		return
	if amount >= 0.999:
		data.set_control_base_id(pos, GRAVEL)
		if wear > 0.05:
			data.set_control_overlay_id(pos, DRY_GRASS)     # worn: grass through the gravel
			data.set_control_blend(pos, wear)
		else:
			data.set_control_overlay_id(pos, PEBBLES)
			data.set_control_blend(pos, 0.3)
	else:
		# fade the gravel out over the existing ground texture
		if data.get_control_base_id(pos) == GRAVEL:
			return
		var cur := data.get_control_blend(pos) if data.get_control_overlay_id(pos) == GRAVEL else 0.0
		data.set_control_overlay_id(pos, GRAVEL)
		data.set_control_blend(pos, maxf(amount * 0.9 * (1.0 - 0.6 * wear), cur))


func _save() -> void:
	_terrain.data.save_directory(DATA_DIR)
	var ps := PackedScene.new()
	var err := ps.pack(_root)
	if err == OK:
		err = ResourceSaver.save(ps, SCENE)
	print("saved ", SCENE, " err=", err)
