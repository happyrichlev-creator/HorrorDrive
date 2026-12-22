class_name TrafficLane
extends Path3D
## One direction of travel for traffic cars. The node stays at the world origin,
## so curve points are global positions. TrafficManager builds these from the
## road-generator roads at runtime; a hand-made Path3D in the "traffic_lane"
## group is wrapped the same way.

## Speed limit on this lane in km/h.
@export var speed_limit_kmh: float = 80.0

const CURVATURE_STEP: float = 4.0  ## Metres between heading samples.

var length: float = 0.0
## Heading change per metre, one sample every CURVATURE_STEP metres.
var curvature: PackedFloat32Array = PackedFloat32Array()
## Stops along the lane, sorted: [{"offset": float, "node": Node3D}].
var stops: Array[Dictionary] = []
## Cars on this lane, sorted by offset each physics tick by TrafficManager.
var cars: Array[TrafficAI] = []


## Builds the curve from a polyline (global positions, in driving order).
func setup_from_points(points: PackedVector3Array) -> void:
	var c := Curve3D.new()
	c.bake_interval = 1.0
	for p in points:
		c.add_point(p)
	curve = c
	_finish()


## Re-uses a curve drawn by hand (the Path3D's own transform is applied).
func setup_from_path(path: Path3D) -> void:
	var c := Curve3D.new()
	c.bake_interval = 1.0
	var baked: PackedVector3Array = path.curve.get_baked_points()
	for p in baked:
		c.add_point(path.global_transform * p)
	curve = c
	_finish()


func _finish() -> void:
	length = curve.get_baked_length()
	var n: int = int(length / CURVATURE_STEP) + 1
	curvature.resize(n)
	for i in n:
		var o: float = i * CURVATURE_STEP
		var a: Vector3 = tangent_at(o)
		var b: Vector3 = tangent_at(o + CURVATURE_STEP)
		var ang: float = Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z))
		curvature[i] = absf(ang) / CURVATURE_STEP


func position_at(offset: float) -> Vector3:
	return curve.sample_baked(clampf(offset, 0.0, length), false)


func tangent_at(offset: float) -> Vector3:
	var a: Vector3 = position_at(offset - 1.0)
	var b: Vector3 = position_at(offset + 1.0)
	var t: Vector3 = b - a
	if t.length_squared() < 0.0001:
		return Vector3.FORWARD
	return t.normalized()


## A transform on the lane facing along it (+Z forward), origin on the road.
func transform_at(offset: float) -> Transform3D:
	var fwd: Vector3 = tangent_at(offset)
	var left: Vector3 = Vector3.UP.cross(fwd).normalized()
	var up: Vector3 = fwd.cross(left).normalized()
	return Transform3D(Basis(left, up, fwd), position_at(offset))


func closest_offset(global_pos: Vector3) -> float:
	return curve.get_closest_offset(global_pos)


## Highest curvature (rad/m) and where it is, between two offsets ahead.
## Returns Vector2(curvature, distance_from_from_offset).
func sharpest_turn(from_offset: float, distance: float) -> Vector2:
	var best := Vector2.ZERO
	var i0: int = maxi(int(from_offset / CURVATURE_STEP), 0)
	var i1: int = mini(int((from_offset + distance) / CURVATURE_STEP), curvature.size() - 1)
	for i in range(i0, i1 + 1):
		var k: float = curvature[i]
		if k > best.x:
			best = Vector2(k, maxf(i * CURVATURE_STEP - from_offset, 0.0))
	return best


## Per-car speed limit for every point ahead, the car keeping its own lateral
## acceleration and braking within the limits given. Returns m/s.
func corner_speed(from_offset: float, scan: float, lateral_accel: float, decel: float) -> float:
	var v_allowed: float = INF
	var i0: int = maxi(int(from_offset / CURVATURE_STEP), 0)
	var i1: int = mini(int((from_offset + scan) / CURVATURE_STEP), curvature.size() - 1)
	for i in range(i0, i1 + 1):
		var k: float = curvature[i]
		if k < 0.0005:
			continue
		var v_corner: float = sqrt(lateral_accel / k)
		var d: float = maxf(i * CURVATURE_STEP - from_offset, 0.0)
		# Speed now from which the car can still brake down to v_corner in d metres.
		v_allowed = minf(v_allowed, sqrt(v_corner * v_corner + 2.0 * decel * d))
	return v_allowed


## First stop at or ahead of an offset, or an empty dictionary.
func next_stop(offset: float) -> Dictionary:
	for s in stops:
		var so: float = s.offset
		if so >= offset:
			return s
	return {}
