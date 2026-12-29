extends Node
## TrafficManager (autoload, res://vehicles/traffic/TrafficManager.tscn).
## Owns the traffic lanes, the car pool and the list of active cars.
##
## When the current scene contains a road-generator RoadContainer named in
## road_container_names (ForestHighway: "Highway"), it builds one TrafficLane per
## direction (right-hand traffic) and keeps active_traffic_count cars on them around
## the camera. Hand-made Path3D nodes in the lane_group group are used as extra lanes.
## The scene file itself is not modified.
##
## Distance LOD from the camera (hearing / looks / physics):
## - < detail_radius: wheels animated, < shadow_radius: casts shadows,
## - < hearing_radius: AudioStreamPlayer3D playback on,
## - < physics_radius: full VehicleBody3D physics; AI every tick inside full_rate_radius,
## - beyond: GHOST (frozen kinematic body gliding along its lane, still colliding),
## - > despawn_radius: back to the pool.

@export var enabled: bool = true
@export var car_scene: PackedScene = preload("res://vehicles/traffic/TrafficCar.tscn")
## Models to spawn, picked by their spawn_weight.
@export var car_models: Array[CarModel] = []
## How many traffic cars are on the road at once.
@export_range(0, 64) var active_traffic_count: int = 20

@export_group("Roads")
## RoadContainer nodes (searched by name in the current scene) that get traffic.
@export var road_container_names: PackedStringArray = PackedStringArray(["Highway"])
## Distance from the road centre line to a lane's centre. 0 = half the road's lane_width.
@export var lane_offset: float = 0.0
@export var right_hand_traffic: bool = true
@export var speed_limit_kmh: float = 80.0
## Path3D nodes in this group are used as extra one-way lanes.
@export var lane_group: StringName = &"traffic_lane"
## Node3D in this group = stop line. With a method is_stop_active() -> bool it is a
## traffic light (stop while true), without it a stop sign (stop, wait, go).
@export var stop_group: StringName = &"traffic_stop"
@export var stop_snap_distance: float = 7.0

@export_group("Distances (m)")
@export var detail_radius: float = 70.0
@export var shadow_radius: float = 90.0
@export var hearing_radius: float = 95.0
@export var full_rate_radius: float = 110.0
@export var physics_radius: float = 220.0
@export var despawn_radius: float = 480.0
## New cars appear at least this far from the camera...
@export var spawn_min_distance: float = 170.0
## ...and when in view, at least this far.
@export var spawn_min_distance_in_view: float = 260.0
## Minimum gap between cars in one lane when spawning.
@export var spawn_min_gap: float = 35.0
## Physics ticks between AI updates outside full_rate_radius.
@export_range(1, 10) var far_think_interval: int = 3
@export_range(1, 20) var max_spawns_per_frame: int = 2
## Lanes that end inside the map: a car held up on their last stretch is taken away after a while.
@export var dead_end_lanes: PackedStringArray = PackedStringArray(["Highway_fwd"])
@export var dead_end_stretch: float = 190.0
@export var dead_end_time: float = 5.0
## Idle pooled cars kept for reuse.
@export var pool_keep: int = 6

@export_group("Audio")
@export var bus_name: StringName = &"Traffic"
@export var parent_bus: StringName = &"SFX"
## Low-pass cutoff on the traffic bus while the player sits in a car (closed windows).
@export var muffle_in_car_hz: float = 1800.0
@export var muffle_in_car_db: float = -5.0
## Turns on Doppler (DOPPLER_TRACKING_PHYSICS_STEP) on the active Camera3D, the listener.
@export var enable_camera_doppler: bool = true

var lanes: Array[TrafficLane] = []
var active_cars: Array[TrafficAI] = []

var _scene: Node = null
var _root: Node3D = null
var _idle: Array[TrafficAI] = []
var _rng := RandomNumberGenerator.new()
var _camera: Camera3D = null
var _scan_timer: float = 0.0
var _filled: bool = false
var _bus: int = -1
var _lowpass: AudioEffectLowPassFilter = null
var _muffle: float = 0.0


func _ready() -> void:
	_rng.randomize()


func _process(delta: float) -> void:
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 0.5
		_check_scene()
	if _root == null or not is_instance_valid(_root):
		return
	_camera = get_viewport().get_camera_3d()
	if _camera == null:
		return
	if enable_camera_doppler and _camera.doppler_tracking == Camera3D.DOPPLER_TRACKING_DISABLED:
		_camera.doppler_tracking = Camera3D.DOPPLER_TRACKING_PHYSICS_STEP
	_update_cars(delta)
	_spawn_cars()
	_update_bus(delta)


## Keeps each lane's cars sorted and tells every car about the one ahead of it.
func _physics_process(_delta: float) -> void:
	if _root == null or not is_instance_valid(_root):
		return   # The scene was just reloaded: the old lanes are gone.
	for lane in lanes:
		var cars: Array[TrafficAI] = lane.cars
		if cars.size() > 1:
			cars.sort_custom(func(a: TrafficAI, b: TrafficAI) -> bool: return a.lane_offset < b.lane_offset)
		for i in cars.size():
			var c: TrafficAI = cars[i]
			if i + 1 < cars.size():
				var lead: TrafficAI = cars[i + 1]
				c.leader_gap = lead.lane_offset - c.lane_offset - lead.half_length - c.half_length
				c.leader_speed = lead.forward_speed()
			else:
				c.leader_gap = INF
				c.leader_speed = 0.0


# ---------------------------------------------------------------- scene / lanes

func _check_scene() -> void:
	var s: Node = get_tree().current_scene
	if s == _scene and (s == null or is_instance_valid(s)):
		return
	_teardown()
	_scene = s
	if s == null or not enabled or car_models.is_empty():
		return
	_root = Node3D.new()
	_root.name = "Traffic"
	s.add_child(_root)
	_build_lanes(s)
	if lanes.is_empty():
		_root.queue_free()
		_root = null
		return
	_setup_bus()
	_filled = false
	print("TrafficManager: %d lanes, up to %d cars" % [lanes.size(), active_traffic_count])


func _teardown() -> void:
	for c in _idle:
		if is_instance_valid(c):
			c.free()
	_idle.clear()
	active_cars.clear()
	lanes.clear()
	if _root != null and is_instance_valid(_root):
		_root.queue_free()
	_root = null


func _build_lanes(s: Node) -> void:
	for cname in road_container_names:
		var rc: Node = s.find_child(cname, true, false)
		if rc == null:
			continue
		var centre: Dictionary = _road_centreline(rc)
		var pts: PackedVector3Array = centre.points
		if pts.size() < 2:
			continue
		var half: float = lane_offset if lane_offset > 0.0 else float(centre.lane_width) * 0.5
		var side: float = 1.0 if right_hand_traffic else -1.0
		_add_lane("%s_fwd" % cname, _offset_line(pts, half * side))
		var rev: PackedVector3Array = pts.duplicate()
		rev.reverse()
		_add_lane("%s_rev" % cname, _offset_line(rev, half * side))
	for n in get_tree().get_nodes_in_group(lane_group):
		if n is Path3D and not (n is TrafficLane) and (n as Path3D).curve != null:
			var lane := TrafficLane.new()
			lane.name = "Lane_" + String(n.name)
			lane.speed_limit_kmh = speed_limit_kmh
			_root.add_child(lane)
			lane.setup_from_path(n as Path3D)
			lanes.append(lane)
	_collect_stops()


## The road's centre line from its RoadPoints, using the same Bezier handles the
## road mesh is built from (position, ±basis.z * prior/next_mag).
func _road_centreline(rc: Node) -> Dictionary:
	var result: Dictionary = {"points": PackedVector3Array(), "lane_width": 3.5}
	var edges: Array = rc.get("edge_rp_locals") if "edge_rp_locals" in rc else []
	var start: Node3D = null
	if not edges.is_empty():
		start = rc.get_node_or_null(edges[0] as NodePath) as Node3D
	if start == null:
		for c in rc.get_children():
			if "next_pt_init" in c:
				start = c as Node3D
				break
	if start == null:
		return result
	result.lane_width = float(start.get("lane_width"))
	var curve := Curve3D.new()
	curve.bake_interval = 2.0
	var rp: Node3D = start
	var seen: Dictionary = {}
	while rp != null and not seen.has(rp):
		seen[rp] = true
		var z: Vector3 = rp.global_basis.z.normalized()
		var prior_mag: float = float(rp.get("prior_mag"))
		var next_mag: float = float(rp.get("next_mag"))
		curve.add_point(rp.global_position, -z * prior_mag, z * next_mag)
		var np: NodePath = rp.get("next_pt_init")
		rp = rp.get_node_or_null(np) as Node3D if not np.is_empty() else null
	result.points = curve.get_baked_points()
	return result


## Shifts a polyline sideways: positive = to the right of the driving direction.
func _offset_line(pts: PackedVector3Array, dist: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(pts.size())
	for i in pts.size():
		var a: Vector3 = pts[maxi(i - 1, 0)]
		var b: Vector3 = pts[mini(i + 1, pts.size() - 1)]
		var fwd: Vector3 = (b - a)
		fwd.y = 0.0
		fwd = fwd.normalized()
		var right: Vector3 = fwd.cross(Vector3.UP)  # +Z forward, +X left: this is the right side.
		out[i] = pts[i] + right * dist
	return out


func _add_lane(lane_name: String, pts: PackedVector3Array) -> void:
	var lane := TrafficLane.new()
	lane.name = lane_name
	lane.speed_limit_kmh = speed_limit_kmh
	_root.add_child(lane)
	lane.setup_from_points(pts)
	lanes.append(lane)


func _collect_stops() -> void:
	for n in get_tree().get_nodes_in_group(stop_group):
		var node := n as Node3D
		if node == null:
			continue
		for lane in lanes:
			var off: float = lane.closest_offset(node.global_position)
			if lane.position_at(off).distance_to(node.global_position) <= stop_snap_distance:
				lane.stops.append({"offset": off, "node": node})
	for lane in lanes:
		lane.stops.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.offset) < float(b.offset))


# ---------------------------------------------------------------- LOD / despawn

func _update_cars(delta: float) -> void:
	var cam: Vector3 = _camera.global_position
	for car in active_cars.duplicate():
		if not is_instance_valid(car):
			active_cars.erase(car)
			continue
		var d: float = car.global_position.distance_to(cam)
		if d > despawn_radius:
			recycle(car)
			continue
		if car.reached_end and not car.wrecked:   # The road ends here: gone, seen or not.
			recycle(car)
			continue
		if _held_up_at_end(car, delta):
			recycle(car)
			continue
		var hys: float = 1.1 if car.mode == TrafficAI.Mode.PHYSICS else 1.0
		car.set_physics_active(d < physics_radius * hys)
		car.think_interval = 1 if d < full_rate_radius else far_think_interval
		car.set_audible(d < hearing_radius)
		car.set_detail(d < detail_radius)
		car.set_shadows(d < shadow_radius)


## Standing or crawling for dead_end_time seconds near the end of a road that leads nowhere.
func _held_up_at_end(car: TrafficAI, delta: float) -> bool:
	if car.wrecked or car.lane == null or not dead_end_lanes.has(String(car.lane.name)) \
			or car.lane_offset < car.lane.length - dead_end_stretch or car.forward_speed() > 1.5:
		car.held_up = 0.0
		return false
	car.held_up += delta
	return car.held_up >= dead_end_time


## Returns a car to the pool (also used by TrafficAI when it can't be reset).
func recycle(car: TrafficAI) -> void:
	active_cars.erase(car)
	car.deactivate()
	if car.get_parent() != null:
		car.get_parent().remove_child(car)
	_idle.append(car)
	while _idle.size() > pool_keep:
		var old: TrafficAI = _idle.pop_front()
		old.free()


# ---------------------------------------------------------------- spawning

func _spawn_cars() -> void:
	var budget: int = max_spawns_per_frame if _filled else 6
	var attempts: int = budget * 4
	while active_cars.size() < active_traffic_count and budget > 0 and attempts > 0:
		attempts -= 1
		if _try_spawn():
			budget -= 1
	if active_cars.size() >= active_traffic_count:
		_filled = true


func _try_spawn() -> bool:
	var lane: TrafficLane = lanes[_rng.randi() % lanes.size()]
	var cam: Vector3 = _camera.global_position
	var cam_off: float = lane.closest_offset(cam)
	var dist: float = _rng.randf_range(spawn_min_distance, despawn_radius * 0.92)
	var off: float = cam_off + dist * (1.0 if _rng.randf() < 0.5 else -1.0)
	if off < 10.0 or off > lane.length - 40.0:
		return false
	var pos: Vector3 = lane.position_at(off)
	var d: float = pos.distance_to(cam)
	if d < spawn_min_distance or d > despawn_radius * 0.95:
		return false
	if d < spawn_min_distance_in_view and _camera.is_position_in_frustum(pos + Vector3.UP):
		return false
	for other in active_cars:
		if other.lane == lane and absf(other.lane_offset - off) < spawn_min_gap:
			return false
		if other.global_position.distance_to(pos) < 12.0:
			return false
	var model: CarModel = CarModel.pick_weighted(car_models, _rng)
	if model == null:
		return false
	var car: TrafficAI = _obtain(model)
	car.manager = self
	car.place(lane, off, -1.0, d >= physics_radius)
	active_cars.append(car)
	return true


## A pooled car of this model, or a new one.
func _obtain(model: CarModel) -> TrafficAI:
	for i in _idle.size():
		if _idle[i].model == model:
			var c: TrafficAI = _idle[i]
			_idle.remove_at(i)
			_root.add_child(c)
			return c
	var car: TrafficAI = car_scene.instantiate()
	car.name = "Traffic_%s_%d" % [model.display_name.replace(" ", ""), _rng.randi() % 100000]
	_root.add_child(car)
	car.apply_model(model)
	return car


# ---------------------------------------------------------------- audio bus

func _setup_bus() -> void:
	_bus = AudioServer.get_bus_index(bus_name)
	if _bus == -1:
		AudioServer.add_bus()
		_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_bus, bus_name)
		var parent: StringName = parent_bus if AudioServer.get_bus_index(parent_bus) != -1 else &"Master"
		AudioServer.set_bus_send(_bus, parent)
	_lowpass = null
	for i in AudioServer.get_bus_effect_count(_bus):
		if AudioServer.get_bus_effect(_bus, i) is AudioEffectLowPassFilter:
			_lowpass = AudioServer.get_bus_effect(_bus, i)
	if _lowpass == null:
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.cutoff_hz = 20000.0
		AudioServer.add_bus_effect(_bus, _lowpass)


## Traffic sounds muffled while the player sits in a car (the camera is inside one).
func _update_bus(delta: float) -> void:
	if _bus < 0 or _lowpass == null:
		return
	var inside: bool = false
	var n: Node = _camera.get_parent()
	while n != null:
		if "driving" in n:
			inside = bool(n.get("driving"))
			break
		n = n.get_parent()
	_muffle = move_toward(_muffle, 1.0 if inside else 0.0, delta * 4.0)
	_lowpass.cutoff_hz = lerpf(20000.0, muffle_in_car_hz, _muffle)
	AudioServer.set_bus_volume_db(_bus, lerpf(0.0, muffle_in_car_db, _muffle))
