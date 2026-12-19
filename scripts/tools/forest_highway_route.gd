extends RefCounted
## Route of the ForestHighway road: plan view (control points), longitudinal profile
## (smoothed terrain, max grade, pinned at the gas-station pad) and road point placement.
## Used by build_forest_highway_road.gd and by tests/forest_highway_drive_test.gd.

const STEP := 2.0                 # metres between samples of the dense centreline
const MAX_GRADE := 0.065          # 6.5 %
const PAD_C := Vector2(122.0, 600.0)
const PAD_H := 51.85463013044063
const PAD_ANG := 9.873890905782172  # degrees (long axis is ~north-south)
const PAD_HALF := Vector2(45.0, 70.0)
const PAD_ROAD_U := -50.4         # road centreline offset from the pad centre (west edge)
const ROAD_ON_PAD := PAD_H + 0.03 # asphalt at the pad: the flat verge ends flush with the pad
const WATER_H := 17.8
const HALF_ASPHALT := 3.85        # 2 lanes x 3.5 m / 2 + 0.35 m shoulder
const GUTTER := Vector2(1.5, -0.15)
const END_SHORE := 50.0           # the road ends this far from the lake shore
const GRAVEL_HALF := 2.0         # 4 m gravel road
const GRAVEL_MAX_GRADE := 0.09
const BRANCH_OFFSET := 4.4       # gravel road start: centre this far left of the highway centre (overlaps the asphalt edge)
const BRANCH_ANGLE := 8.0         # degrees off the highway direction at the junction: a tapered, smooth branch
const BEACH_STOP := 24.0          # the gravel road ends this far from the water; turnaround + beach beyond
const RAMP_SAMPLES := 200         # 400 m vertical transition on each side of the level pad section

# Plan view, south (start, in the mountain pass) to north (forest valley by the lake). Godot x, z.
const CTRL_SOUTH := [
	Vector2(-259, 1988), Vector2(-260, 1900), Vector2(-232, 1760), Vector2(-160, 1610),
	Vector2(-190, 1470), Vector2(-292, 1330), Vector2(-278, 1170), Vector2(-185, 1030),
	Vector2(-70, 940), Vector2(20, 870), Vector2(75, 815),
]
# After the pad the highway turns east across the valley to the river where it comes out of the gorge,
# then follows the river upstream along its west bank (60-90 m from the river centre) to the lake.
const CTRL_NORTH := [
	Vector2(40, 345), Vector2(105, 235), Vector2(230, 165), Vector2(320, 60), Vector2(460, 5),
	Vector2(575, -55), Vector2(640, -150), Vector2(650, -265), Vector2(605, -360), Vector2(560, -450),
	Vector2(545, -560), Vector2(575, -665), Vector2(540, -755), Vector2(455, -845), Vector2(425, -965),
	Vector2(495, -1085), Vector2(525, -1180), Vector2(515, -1260),
]
# Gravel road: leaves the highway on the left (west) near BRANCH_NEAR, runs west through the forest south
# of the lake and comes down to a beach on the lake's west shore.
const BRANCH_NEAR := Vector2(428, -935)
const CTRL_GRAVEL := [
	Vector2(395, -990), Vector2(330, -1043), Vector2(250, -1075), Vector2(130, -1125), Vector2(15, -1185), Vector2(-80, -1265),
	Vector2(-165, -1370), Vector2(-210, -1470), Vector2(-190, -1545), Vector2(-120, -1585),
]## River centreline (Godot x, z), from the lake outlet to the eastern gorge (gen_forest_highway.py RIVER).
const RIVER := [
	Vector2(440, -1400), Vector2(515, -1270), Vector2(600, -1175), Vector2(575, -1060), Vector2(490, -965),
	Vector2(520, -850), Vector2(635, -770), Vector2(660, -650), Vector2(595, -540), Vector2(650, -430),
	Vector2(775, -360), Vector2(860, -255), Vector2(960, -170), Vector2(1070, -115),
]
const LAKE_C := Vector2(230, -1470)

var ctrl: Array[Vector2] = []
var pts: Array[Vector3] = []      # dense centreline, STEP apart, y = road height
var terr: PackedFloat32Array      # original terrain height under each sample
var pad_i0 := 0                   # sample range of the straight along the pad (pinned height)
var pad_i1 := 0
var length := 0.0
var max_grade := MAX_GRADE
var junction_i := -1             # highway sample where the gravel road branches off


## Inside the lake basin (not the river): scaled distance to the lake centre.
static func in_lake(p: Vector2) -> bool:
	return Vector2((p.x - LAKE_C.x) / 1.45, p.y - LAKE_C.y).length() < 330.0


static func pad_point(u: float, v: float) -> Vector2:
	var a := deg_to_rad(PAD_ANG)
	return PAD_C + Vector2(u * cos(a) + v * sin(a), -u * sin(a) + v * cos(a))


static func pad_uv(p: Vector2) -> Vector2:
	var a := deg_to_rad(PAD_ANG)
	var d := p - PAD_C
	return Vector2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a))


static func in_pad(p: Vector2, margin := 0.0) -> bool:
	var uv := pad_uv(p)
	return absf(uv.x) <= PAD_HALF.x + margin and absf(uv.y) <= PAD_HALF.y + margin


func build(data) -> void:
	ctrl.clear()
	for c in CTRL_SOUTH:
		ctrl.append(c)
	for v in [150.0, 75.0, 25.0, -25.0, -75.0, -150.0]:   # straight along the pad's west edge
		ctrl.append(pad_point(PAD_ROAD_U, v))
	for c in CTRL_NORTH:
		ctrl.append(c)
	var plan := _resample(_catmull(ctrl))
	# the last control point aims into the lake: stop END_SHORE m before the water
	for i in range(int(plan.size() * 0.9), plan.size(), 2):
		if shore_distance(data, plan[i], END_SHORE, true) <= END_SHORE:
			plan.resize(i + 1)
			break
	length = (plan.size() - 1) * STEP
	terr = PackedFloat32Array()
	terr.resize(plan.size())
	for i in plan.size():
		terr[i] = _ground(data, plan, i)
	# pad straight: v in [-80, 80]
	pad_i0 = -1
	for i in plan.size():
		var v := pad_uv(plan[i]).y
		if absf(pad_uv(plan[i]).x - PAD_ROAD_U) < 0.5 and absf(v) <= 80.0:
			if pad_i0 < 0:
				pad_i0 = i
			pad_i1 = i
	var prof := _profile()
	pts.clear()
	for i in plan.size():
		pts.append(Vector3(plan[i].x, prof[i], plan[i].y))


## Ground height at a sample: mean of the centre and both verges (smoother than the centre alone).
func _ground(data, plan: PackedVector2Array, i: int) -> float:
	var t := _tan2(plan, i)
	var n := Vector2(-t.y, t.x)
	var hs := 0.0
	for k in [-4.0, 0.0, 4.0]:
		var p: Vector2 = plan[i] + n * k
		hs += data.get_height(Vector3(p.x, 0, p.y))
	return hs / 3.0


static func _tan2(plan: PackedVector2Array, i: int) -> Vector2:
	var a := plan[maxi(i - 1, 0)]
	var b := plan[mini(i + 1, plan.size() - 1)]
	return (b - a).normalized()


func _profile() -> PackedFloat32Array:
	var n := terr.size()
	var h := terr.duplicate()
	var pinned := PackedByteArray()
	pinned.resize(n)
	for i in range(pad_i0, pad_i1 + 1):
		pinned[i] = 1
	# start sits on the existing ground at the pass
	for it in 40:
		h = _smooth(h, 15)                # ~60 m window per pass
		for i in n:
			if pinned[i]:
				h[i] = ROAD_ON_PAD
		h[0] = terr[0]
		_limit_grade(h, pinned)
	# never below the valley floor near the lake (keeps the end dry)
	for i in n:
		h[i] = maxf(h[i], WATER_H + 2.2)
	_limit_grade(h, pinned)
	# long cubic ramps into and out of the level pad section (no sharp grade break at the pad)
	_ramp(h, pad_i0, -RAMP_SAMPLES)
	_ramp(h, pad_i1, RAMP_SAMPLES)
	# round off the grade breaks (vertical curves) without leaving the pad level
	for it in 30:
		h = _smooth(h, 10)
		for i in n:
			if pinned[i]:
				h[i] = ROAD_ON_PAD
		h[0] = terr[0]
		_limit_grade(h, pinned)
	return h


## Cubic Hermite from h[pin + span] (keeping its grade) to the pinned level at h[pin] with zero grade.
static func _ramp(h: PackedFloat32Array, pin: int, span: int) -> void:
	var far := clampi(pin + span, 0, h.size() - 1)
	var L := absi(far - pin)
	var dir := signi(span)
	var g0 := (h[far] - h[far - dir]) * dir     # grade at the far end, per sample, walking away from the pad
	var p := h[pin]
	var a := h[far]
	for k in range(1, L):
		var t := float(k) / L                   # 0 at the pad, 1 at the far end
		var h00 := 2 * t * t * t - 3 * t * t + 1
		var h10 := t * t * t - 2 * t * t + t
		var h01 := -2 * t * t * t + 3 * t * t
		var h11 := t * t * t - t * t
		h[pin + dir * k] = h00 * p + h10 * 0.0 + h01 * a + h11 * g0 * L


static func _smooth(h: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var n := h.size()
	var o := PackedFloat32Array()
	o.resize(n)
	for i in n:
		var s := 0.0
		var c := 0
		for k in range(maxi(i - r, 0), mini(i + r, n - 1) + 1):
			s += h[k]
			c += 1
		o[i] = s / c
	return o


func _limit_grade(h: PackedFloat32Array, pinned: PackedByteArray) -> void:
	var d := max_grade * STEP
	var n := h.size()
	for rep in 3:
		for i in range(1, n):
			if not pinned[i]:
				h[i] = clampf(h[i], h[i - 1] - d, h[i - 1] + d)
		for i in range(n - 2, -1, -1):
			if not pinned[i]:
				h[i] = clampf(h[i], h[i + 1] - d, h[i + 1] + d)


# ------------------------------------------------------------------ plan curve

static func _catmull(c: Array[Vector2]) -> PackedVector2Array:
	var p: Array[Vector2] = []
	p.append(c[0] * 2.0 - c[1])
	p.append_array(c)
	p.append(c[c.size() - 1] * 2.0 - c[c.size() - 2])
	var out := PackedVector2Array()
	for i in range(1, p.size() - 2):
		var p0 := p[i - 1]
		var p1 := p[i]
		var p2 := p[i + 1]
		var p3 := p[i + 2]
		# centripetal parametrisation (no cusps or loops)
		var t0 := 0.0
		var t1 := t0 + pow(p0.distance_to(p1), 0.5)
		var t2 := t1 + pow(p1.distance_to(p2), 0.5)
		var t3 := t2 + pow(p2.distance_to(p3), 0.5)
		var steps := int(ceil(p1.distance_to(p2) / 0.25))
		for k in steps:
			var t := lerpf(t1, t2, float(k) / steps)
			var a1 := p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
			var a2 := p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
			var a3 := p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
			var b1 := a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
			var b2 := a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
			out.append(b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1)))
	out.append(c[c.size() - 1])
	return out


static func _resample(line: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array([line[0]])
	var carry := 0.0
	for i in range(1, line.size()):
		var a := line[i - 1]
		var b := line[i]
		var seg := a.distance_to(b)
		var pos := STEP - carry
		while pos <= seg:
			out.append(a.lerp(b, pos / seg))
			pos += STEP
		carry = seg - (pos - STEP)
	return out


## Horizontal radius at sample i (from points 15 samples = 30 m apart on either side).
func radius_at(i: int, w := 15) -> float:
	var a := pts[maxi(i - w, 0)]
	var b := pts[i]
	var c := pts[mini(i + w, pts.size() - 1)]
	var A := Vector2(a.x, a.z)
	var B := Vector2(b.x, b.z)
	var C := Vector2(c.x, c.z)
	var cross := (B - A).cross(C - B)
	if absf(cross) < 1e-6:
		return INF
	return A.distance_to(B) * B.distance_to(C) * C.distance_to(A) / (2.0 * absf(cross))


## Distance in plan from p to the nearest lake water (ground below the water surface), 1 m search grid.
static func shore_distance(data, p: Vector2, max_r := 200.0, lake_only := false) -> float:
	var best := INF
	var r := 1.0
	while r <= max_r and best == INF:
		var n := int(ceil(TAU * r / 1.0))
		for k in n:
			var a := TAU * k / n
			var q := p + Vector2(cos(a), sin(a)) * r
			if data.get_height(Vector3(q.x, 0, q.y)) < WATER_H and (not lake_only or in_lake(q)):
				best = r
				break
		r += 1.0
	return best


func report() -> String:
	var min_r := INF
	var min_r_at := 0
	var max_g := 0.0
	var max_cut := 0.0
	var max_fill := 0.0
	for i in pts.size():
		if i > 0:
			max_g = maxf(max_g, absf(pts[i].y - pts[i - 1].y) / STEP)
		var r := radius_at(i)
		if r < min_r:
			min_r = r
			min_r_at = i
		var dh := pts[i].y - terr[i]
		max_fill = maxf(max_fill, dh)
		max_cut = minf(max_cut, dh)
	# largest change of grade over 20 m (vertical curvature), and closest approach of two road parts
	var max_dg := 0.0
	var max_dg_at := 0
	for i in range(10, pts.size() - 10):
		var g1 := (pts[i].y - pts[i - 10].y) / 20.0
		var g2 := (pts[i + 10].y - pts[i].y) / 20.0
		if absf(g2 - g1) > max_dg:
			max_dg = absf(g2 - g1)
			max_dg_at = i
	var min_sep := INF
	for i in range(0, pts.size(), 5):
		for j in range(i + 150, pts.size(), 5):
			min_sep = minf(min_sep, Vector2(pts[i].x, pts[i].z).distance_to(Vector2(pts[j].x, pts[j].z)))
	var s := "grade change per 20 m max %.2f%%, (at s=%.0f), closest approach of separate road parts %.0f m\n" % [max_dg * 100.0, max_dg_at * STEP, min_sep]
	s += "length %.0f m, samples %d, min radius %.0f m at s=%.0f (%s), max grade %.1f%%, cut %.1f m, fill %.1f m\n" % [
		length, pts.size(), min_r, min_r_at * STEP, str(pts[min_r_at]), max_g * 100.0, max_cut, max_fill]
	s += "pad straight samples %d..%d (s=%.0f..%.0f)  start %s  end %s\n" % [pad_i0, pad_i1, pad_i0 * STEP,
		pad_i1 * STEP, str(pts[0]), str(pts[pts.size() - 1])]
	for i in range(0, pts.size(), 50):
		s += "  s=%5.0f  %s  terrain %.1f  road %.1f  R=%.0f\n" % [i * STEP, str(Vector2(pts[i].x, pts[i].z).round()),
			terr[i], pts[i].y, radius_at(i)]
	return s

## The gravel road, as its own Route (pts / terr / length). Call after build().
func build_branch(data) -> RefCounted:
	var best := 1
	for i in range(1, pts.size() - 1):
		if Vector2(pts[i].x, pts[i].z).distance_to(BRANCH_NEAR) < Vector2(pts[best].x, pts[best].z).distance_to(BRANCH_NEAR):
			best = i
	junction_i = best
	var hp := pts[best]
	var t := pts[best + 1] - pts[best - 1]
	t.y = 0.0
	t = t.normalized()
	var left := Vector3.UP.cross(t).normalized()
	var start := hp + left * BRANCH_OFFSET
	var dir := t.rotated(Vector3.UP, deg_to_rad(BRANCH_ANGLE))      # turning left
	var br = get_script().new()
	br.max_grade = GRAVEL_MAX_GRADE
	br.pad_i0 = -1
	br.ctrl.append(Vector2(start.x, start.z))
	br.ctrl.append(Vector2(start.x, start.z) + Vector2(dir.x, dir.z) * 30.0)
	for c in CTRL_GRAVEL:
		br.ctrl.append(c)
	var plan: PackedVector2Array = _resample(_catmull(br.ctrl))
	for i in range(int(plan.size() * 0.7), plan.size()):
		if shore_distance(data, plan[i], BEACH_STOP, true) <= BEACH_STOP:
			plan.resize(i + 1)
			break
	br.length = (plan.size() - 1) * STEP
	br.terr.resize(plan.size())
	for i in plan.size():
		br.terr[i] = data.get_height(Vector3(plan[i].x, 0, plan[i].y))
	var n := plan.size()
	var h: PackedFloat32Array = br.terr.duplicate()
	var pinned := PackedByteArray()
	pinned.resize(n)
	pinned[0] = 1
	pinned[1] = 1
	var h0 := hp.y - 0.03           # level with the highway's verge
	for it in 25:
		h = _smooth(h, 6)
		h[0] = h0
		h[1] = h0
		br._limit_grade(h, pinned)
	for i in n:
		h[i] = maxf(h[i], WATER_H + 0.45)
	br._limit_grade(h, pinned)
	for i in n:
		br.pts.append(Vector3(plan[i].x, h[i], plan[i].y))
	return br
