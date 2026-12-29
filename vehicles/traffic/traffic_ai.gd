class_name TrafficAI
extends VehicleBody3D
## AI driver of one traffic car. The body is a plain VehicleBody3D with four
## VehicleWheel3D on collision layer/mask 1, like the player's car, the player and
## the road. The AI only sets engine_force, brake and steering, the same three
## inputs the player's pedals and wheel drive (numbers converted from the player's
## car_controller.gd, see CarModel).
##
## Driving: pure-pursuit steering towards a point ahead on its TrafficLane (a Path3D),
## cruise speed from the lane limit, slowing for corners by reading the heading change
## of the lane ahead, keeping its distance from whatever is in front (the car ahead
## in its lane from TrafficManager, plus a ShapeCast3D for the player and anything
## else), and stopping at nodes in the "traffic_stop" group.
## Recovery: a flipped car (up vector pointing down) or a stuck / lost car is put back
## on its lane a little behind where it was.
## Far from the player TrafficManager switches it to GHOST: physics frozen (kinematic),
## the car glides along the lane, still colliding, at almost no cost.

enum Mode { IDLE, PHYSICS, GHOST }

@export_group("Driving")
## Random spread of each car's cruise speed (fraction).
@export var cruise_variation: float = 0.1
@export var comfortable_decel: float = 3.5  ## m/s² used to plan slowing down.
@export var max_decel: float = 8.0          ## m/s² when something is in the way.
@export var time_headway: float = 1.6       ## Seconds of gap to the car in front.
@export var min_gap: float = 5.0            ## Bumper gap when stopped behind something (m).
@export var lookahead_min: float = 5.0      ## Steering target distance at standstill (m).
@export var lookahead_per_mps: float = 0.45 ## Extra steering lookahead per m/s.
@export var corner_scan_distance: float = 150.0
@export var throttle_gain: float = 0.3      ## Throttle per m/s below the target speed.
@export var brake_gain: float = 0.18        ## Brake per m/s above the target speed.

@export_group("Sensor")
@export var sensor_min_length: float = 10.0
@export var sensor_time: float = 2.6        ## Sensor reach = this many seconds of driving.
@export var sensor_max_length: float = 70.0

@export_group("Recovery")
@export var stuck_time: float = 6.0
@export var stuck_speed: float = 0.6
## Flipped when the car's up vector · world up drops below this (0 = on its side, -1 = roof).
@export var flip_up_dot: float = 0.0
@export var flip_time: float = 1.5
@export var off_lane_distance: float = 9.0
@export var off_lane_time: float = 3.0
## How far behind its current lane position a reset car is put back (the "last waypoint").
@export var reset_back_distance: float = 10.0
## Lifted back onto the road when its origin stays this far below the surface (m)...
@export var sunk_depth: float = 0.12
## ...for this long (s).
@export var sunk_time: float = 0.5

@export_group("Stops")
@export var stop_sign_wait: float = 2.0
@export var stop_line_back: float = 2.5     ## Stop this far before the stop node.

var model: CarModel
var lane: TrafficLane
var lane_offset: float = 0.0
var mode: Mode = Mode.IDLE
## Physics ticks between AI updates (TrafficManager raises it for distant cars).
var think_interval: int = 1
var cruise_speed: float = 20.0
var target_speed: float = 0.0
var throttle: float = 0.0   ## 0..1, for audio.
var braking: float = 0.0    ## 0..1, for audio.
var engine_rpm: float = 800.0
var gear: int = 1
var reached_end: bool = false
var held_up: float = 0.0    ## Seconds it has stood near the end of the road (TrafficManager).
## Hit by the player in a fatal crash: the AI is off, the car stays where it stops.
var wrecked: bool = false
## Set by TrafficManager each tick: gap (m) to the car ahead in this lane and its speed.
var leader_gap: float = INF
var leader_speed: float = 0.0
var ghost_speed: float = 0.0
var wheels: Array[VehicleWheel3D] = []
var half_length: float = 2.2

var manager: Node  # TrafficManager (autoload), set when spawned.

var _think_count: int = 0
var _think_time: float = 0.0
var _stuck_timer: float = 0.0
var _flip_timer: float = 0.0
var _off_lane_timer: float = 0.0
var _sunk_timer: float = 0.0
var _ghost_sense_count: int = 0
var _ghost_obstacle_gap: float = INF
var _stop_wait: float = 0.0
var _passed_stop: Node = null
var _built: bool = false
var _wheel_mounts: Array[Vector3] = []
var _shadow_meshes: Array[GeometryInstance3D] = []
var _shadows_on: bool = true

@onready var _shape: CollisionShape3D = $Body
@onready var _visual: Node3D = $Visual
@onready var _wheel_visuals: TrafficWheelVisuals = $WheelVisuals
@onready var _audio: TrafficCarAudio = $Audio
@onready var _sensor: ShapeCast3D = $AheadSensor


func _ready() -> void:
	wheels = [$WheelFL, $WheelFR, $WheelRL, $WheelRR]
	contact_monitor = true
	max_contacts_reported = 4
	can_sleep = false
	_sensor.enabled = false  # Cast by hand at think time only.
	_sensor.add_exception(self)


func _notification(what: int) -> void:
	# A pooled car re-enters the tree. By then VehicleBody3D has overwritten each
	# wheel's transform with its last pose (lowered by the suspension, spun, steered),
	# and the wheel would read that as its mount point: put the real mounts back
	# first (the body gets ENTER_TREE before its children).
	if what == NOTIFICATION_ENTER_TREE and _built:
		for i in wheels.size():
			wheels[i].transform = Transform3D(Basis.IDENTITY, _wheel_mounts[i])


## Configures body, wheels, collision, visuals and audio from a CarModel.
## Must run while the car is in the tree (wheel meshes are measured in world space).
func apply_model(m: CarModel) -> void:
	if _built:
		return
	model = m
	mass = m.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = m.center_of_mass
	half_length = m.dimensions.z * 0.5
	var box := BoxShape3D.new()
	box.size = m.dimensions
	_shape.shape = box
	_shape.position = m.collision_center
	var g: float = ProjectSettings.get_setting("physics/3d/default_gravity")
	# Static sag of each spring: k * x * mass = mass * g / 4.
	var sag: float = g / (4.0 * maxf(m.suspension_stiffness, 1.0))
	for i in 4:
		var w: VehicleWheel3D = wheels[i]
		var front: bool = i < 2
		w.position = m.wheel_positions[i] + Vector3.UP * (m.suspension_rest_length - sag)
		w.use_as_steering = front
		w.use_as_traction = not front
		w.wheel_radius = m.wheel_radius
		w.wheel_rest_length = m.suspension_rest_length
		w.suspension_travel = m.suspension_travel
		w.suspension_stiffness = m.suspension_stiffness
		w.suspension_max_force = m.mass * g * 2.5
		w.damping_compression = m.damping_compression
		w.damping_relaxation = m.damping_relaxation
		w.wheel_friction_slip = m.friction_front if front else m.friction_rear
		w.wheel_roll_influence = m.roll_influence
		_wheel_mounts.append(w.position)
		# VehicleBody3D reads a wheel's mount point and axes when the wheel enters
		# the tree, so re-enter it after moving it.
		remove_child(w)
		add_child(w)
	var inst: Node3D = null
	if m.model_scene != null:
		inst = m.model_scene.instantiate()
		inst.transform = m.model_transform()
		_visual.add_child(inst)
		_prepare_meshes(inst, m)
	_wheel_visuals.build(wheels, inst, m)
	_audio.setup(self, m)
	var sbox := BoxShape3D.new()
	sbox.size = Vector3(m.dimensions.x * 0.8, 0.6, 0.6)
	_sensor.shape = sbox
	_sensor.position = Vector3(0.0, 0.9, half_length + 0.4)
	_built = true


## Interior and small parts are only drawn up close and never cast shadows;
## the rest is remembered so TrafficManager can switch shadows off far away.
func _prepare_meshes(root: Node3D, m: CarModel) -> void:
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		var n: String = String(gi.name).to_lower()
		var detail: bool = false
		for f in m.detail_mesh_filters:
			if n.contains(f.to_lower()):
				detail = true
				break
		if detail:
			gi.visibility_range_end = m.detail_draw_distance
			gi.visibility_range_end_margin = 5.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			_shadow_meshes.append(gi)


## Shadows only near the player (the look up close is unchanged).
func set_shadows(on: bool) -> void:
	if on == _shadows_on:
		return
	_shadows_on = on
	var s: GeometryInstance3D.ShadowCastingSetting = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for gi in _shadow_meshes:
		gi.cast_shadow = s


## Puts the car on a lane at an offset, moving at the given speed (< 0: its cruise speed).
func place(on_lane: TrafficLane, offset: float, speed: float, as_ghost: bool) -> void:
	if lane != null and lane != on_lane:
		lane.cars.erase(self)
	lane = on_lane
	if not lane.cars.has(self):
		lane.cars.append(self)
	lane_offset = clampf(offset, 0.0, lane.length)
	reached_end = false
	held_up = 0.0
	_stuck_timer = 0.0
	_flip_timer = 0.0
	_off_lane_timer = 0.0
	_stop_wait = 0.0
	_passed_stop = null
	var limit: float = lane.speed_limit_kmh / 3.6
	cruise_speed = minf(limit * model.cruise_factor * randf_range(1.0 - cruise_variation, 1.0 + cruise_variation), model.max_speed)
	if speed < 0.0:
		speed = minf(cruise_speed, lane.corner_speed(lane_offset, 60.0, model.corner_lateral_accel, comfortable_decel))
	ghost_speed = speed
	leader_gap = INF
	_ghost_sense_count = 0
	_ghost_obstacle_gap = INF
	steering = 0.0
	engine_force = 0.0
	brake = 0.0
	var xf: Transform3D = lane.transform_at(lane_offset)
	if as_ghost:
		_set_mode(Mode.GHOST)
		global_transform = xf
	else:
		_set_mode(Mode.PHYSICS)
		global_transform = Transform3D(xf.basis, xf.origin + xf.basis.y * 0.25)
		linear_velocity = xf.basis.z * speed
		angular_velocity = Vector3.ZERO


## The player crashed into this car: no driving, no recovery, brakes locked.
func wreck() -> void:
	set_physics_active(true)
	wrecked = true
	throttle = 0.0
	braking = 0.0
	engine_force = 0.0
	brake = model.brake_force * 0.25 / Engine.physics_ticks_per_second
	linear_damp = 1.5


func set_physics_active(on: bool) -> void:
	if mode == Mode.IDLE or wrecked:
		return
	if on and mode == Mode.GHOST:
		_set_mode(Mode.PHYSICS)
		linear_velocity = global_basis.z * ghost_speed
		angular_velocity = Vector3.ZERO
	elif not on and mode == Mode.PHYSICS:
		ghost_speed = maxf(forward_speed(), 0.0)
		lane_offset = lane.closest_offset(global_position)
		_set_mode(Mode.GHOST)
		global_transform = lane.transform_at(lane_offset)


func _set_mode(m: Mode) -> void:
	mode = m
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = m != Mode.PHYSICS
	if m != Mode.PHYSICS:
		engine_force = 0.0
		steering = 0.0
		throttle = 0.0
		braking = 0.0


## Called when returned to the pool.
func deactivate() -> void:
	if wrecked:
		wrecked = false
		linear_damp = 0.0
	_set_mode(Mode.IDLE)
	set_audible(false)
	if lane != null:
		lane.cars.erase(self)
	lane = null


func set_audible(on: bool) -> void:
	_audio.set_audible(on)


func set_detail(on: bool) -> void:
	_wheel_visuals.set_animated(on)


func forward_speed() -> float:
	if mode == Mode.GHOST:
		return ghost_speed
	return linear_velocity.dot(global_basis.z)


# ---------------------------------------------------------------- driving

func _physics_process(delta: float) -> void:
	if wrecked:
		engine_rpm = move_toward(engine_rpm, 0.0, 2500.0 * delta)
		return
	match mode:
		Mode.PHYSICS:
			# Drag every tick (VehicleBody3D has none), as in the player's car.
			var v: Vector3 = linear_velocity
			apply_central_force(-v * v.length() * model.air_drag)
			_think_count += 1
			_think_time += delta
			if _think_count >= think_interval:
				_think(_think_time)
				_think_count = 0
				_think_time = 0.0
		Mode.GHOST:
			_ghost_step(delta)


func _think(dt: float) -> void:
	var speed: float = forward_speed()
	lane_offset = lane.closest_offset(global_position)
	if lane_offset >= lane.length - half_length - 1.0:
		reached_end = true

	# --- steering: pure pursuit on a point ahead on the lane.
	var look: float = lookahead_min + absf(speed) * lookahead_per_mps
	var target_pos: Vector3 = lane.position_at(lane_offset + look)
	var local: Vector3 = to_local(target_pos)
	var alpha: float = atan2(local.x, local.z)
	var ld: float = maxf(Vector2(local.x, local.z).length(), 0.5)
	var max_steer: float = deg_to_rad(model.max_steer_deg)
	var want_steer: float = clampf(atan(2.0 * model.wheel_base() * sin(alpha) / ld), -max_steer, max_steer)
	steering = move_toward(steering, want_steer, model.steer_speed * dt)

	# --- target speed: cruise, corners, traffic ahead, stops, end of the lane.
	target_speed = cruise_speed
	target_speed = minf(target_speed, lane.corner_speed(lane_offset, corner_scan_distance, model.corner_lateral_accel, comfortable_decel))
	var gap: float = minf(leader_gap, _sense_ahead(speed, local))
	var lead_v: float = leader_speed if leader_gap <= gap + 0.5 else 0.0
	if gap < INF:
		var free: float = gap - min_gap
		var v_follow: float = maxf(free / time_headway, 0.0)
		var v_brake: float = sqrt(maxf(lead_v * lead_v + 2.0 * comfortable_decel * maxf(free, 0.0), 0.0))
		target_speed = minf(target_speed, minf(v_follow + lead_v * 0.5, v_brake))
	target_speed = minf(target_speed, _stop_limit(speed, dt))
	if reached_end:
		target_speed = 0.0

	# --- pedals: engine_force / brake like the player's controller.
	var err: float = target_speed - speed
	var want_throttle: float = 0.0
	var want_brake: float = 0.0
	if target_speed < 0.3 and absf(speed) < 0.6:
		want_brake = 0.6  # Hold still.
	elif err > 0.0:
		want_throttle = clampf(err * throttle_gain + 0.08, 0.0, 1.0)
	elif err < -0.7:
		want_brake = clampf(-err * brake_gain, 0.0, 1.0)
	throttle = move_toward(throttle, want_throttle, 1.6 * dt)
	braking = move_toward(braking, want_brake, 4.0 * dt)
	var ratio: float = clampf(absf(speed) / model.max_speed, 0.0, 1.0)
	var falloff: float = 1.0 - ratio * ratio
	if braking > 0.02:
		engine_force = 0.0  # A non-zero engine_force overrides brake on driven wheels.
		# VehicleBody3D.brake is an impulse limit per wheel per physics step.
		brake = braking * model.brake_force * 0.25 / Engine.physics_ticks_per_second
	else:
		engine_force = throttle * model.engine_force * 0.5 * falloff  # Per rear wheel.
		brake = model.brake_force * 0.004 / Engine.physics_ticks_per_second  # Rolling resistance.
	_update_engine_rpm(dt, speed)
	_check_recovery(dt, speed)


## Distance to an obstacle in front (bumper to obstacle), INF if none.
func _sense_ahead(speed: float, steer_target_local: Vector3) -> float:
	var reach: float = clampf(sensor_min_length + absf(speed) * sensor_time, sensor_min_length, sensor_max_length)
	# Aim the cast towards the steering target so it follows the lane in corners.
	var dir: Vector3 = Vector3(steer_target_local.x, 0.0, steer_target_local.z).normalized()
	if dir.z < 0.3:
		dir = Vector3.BACK
	_sensor.target_position = dir * reach  # The sensor is not rotated: car space.
	# A shape cast stops at the first thing it touches. Static things (road, terrain,
	# rails) would hide the car behind them on a crest, so they are added as exceptions
	# and the cast is repeated; only moving bodies (the player, the player's car,
	# other cars, characters) count as obstacles.
	var oncoming: Array[RID] = []  # Skipped for this cast only.
	var best: float = INF
	for attempt in 4:
		_sensor.force_shapecast_update()
		var retry: bool = false
		for i in _sensor.get_collision_count():
			var col: Object = _sensor.get_collider(i)
			var rid: RID = _sensor.get_collider_rid(i)
			if not (col is RigidBody3D or col is CharacterBody3D):
				_sensor.add_exception_rid(rid)
				retry = true
				continue
			if col is TrafficAI and (col as TrafficAI).lane != lane and not (col as TrafficAI).wrecked:
				# Oncoming traffic in the other lane.
				_sensor.add_exception_rid(rid)
				oncoming.append(rid)
				retry = true
				continue
			var d: float = _sensor.global_position.distance_to(_sensor.get_collision_point(i))
			best = minf(best, d)
		if best < INF or not retry:
			break
	for rid in oncoming:
		_sensor.remove_exception_rid(rid)
	return best


## Speed limit from stop signs / red lights ahead ("traffic_stop" nodes).
func _stop_limit(speed: float, dt: float) -> float:
	var s: Dictionary = lane.next_stop(lane_offset - 1.0)
	if s.is_empty():
		return INF
	var node: Node3D = s.node
	if node == _passed_stop or not is_instance_valid(node):
		return INF
	if node.has_method("is_stop_active") and not bool(node.call("is_stop_active")):
		return INF
	var so: float = s.offset
	var d: float = so - stop_line_back - lane_offset - half_length
	if d < 1.0 and absf(speed) < 0.4:
		_stop_wait += dt
		var is_sign: bool = not node.has_method("is_stop_active")
		if is_sign and _stop_wait >= stop_sign_wait:
			_passed_stop = node
			_stop_wait = 0.0
			return INF
		return 0.0
	if d < -2.0:
		return INF  # Already over the line.
	return sqrt(2.0 * comfortable_decel * maxf(d, 0.0))


## Simple automatic gearbox on the driven wheels' get_rpm(), for the engine sound.
func _update_engine_rpm(dt: float, speed: float) -> void:
	var wheel_rpm: float = (absf(wheels[2].get_rpm()) + absf(wheels[3].get_rpm())) * 0.5
	var wheel_speed: float = wheel_rpm / 60.0 * TAU * model.wheel_radius
	var tops: PackedFloat32Array = model.gear_top_speeds
	gear = clampi(gear, 1, tops.size())
	var top: float = tops[gear - 1]
	var target: float = maxf(model.idle_rpm, wheel_speed / top * model.redline_rpm)
	if gear == 1:
		target = maxf(target, model.idle_rpm + throttle * 1500.0)  # Clutch slip pulling away.
	engine_rpm = move_toward(engine_rpm, target, 7000.0 * dt)
	var shift_up: float = lerpf(2600.0, model.redline_rpm - 400.0, throttle)
	if engine_rpm > shift_up and gear < tops.size() and throttle > 0.2:
		gear += 1
		engine_rpm *= top / tops[gear - 1]
	elif gear > 1 and absf(speed) / tops[gear - 2] * model.redline_rpm < shift_up * 0.55:
		gear -= 1


func _check_recovery(dt: float, speed: float) -> void:
	# Flipped: the car's up vector points down (or it lies on its side).
	if global_basis.y.dot(Vector3.UP) < flip_up_dot:
		_flip_timer += dt
		if _flip_timer > flip_time:
			reset_to_lane()
			return
	else:
		_flip_timer = 0.0
	# Stuck: it wants to drive, nothing is in front, but it is not moving.
	var blocked: bool = leader_gap < min_gap + 4.0 or target_speed < 1.0
	if not blocked and absf(speed) < stuck_speed:
		_stuck_timer += dt
		if _stuck_timer > stuck_time:
			reset_to_lane()
			return
	else:
		_stuck_timer = 0.0
	# Lost: far off its lane (pushed into the forest, fell off a slope).
	if global_position.distance_to(lane.position_at(lane_offset)) > off_lane_distance:
		_off_lane_timer += dt
		if _off_lane_timer > off_lane_time:
			reset_to_lane()
	else:
		_off_lane_timer = 0.0
	# Sunk: pushed down until the body rests on the road (a hard crash from above,
	# a pile-up). The wheels can't lift it back, so put it on top of the road again.
	var depth: float = _depth_below_road()
	if depth > sunk_depth:
		_sunk_timer += dt
		if _sunk_timer > sunk_time:
			_sunk_timer = 0.0
			global_position += Vector3.UP * (depth + 0.2)
			linear_velocity.y = maxf(linear_velocity.y, 0.0)
			angular_velocity = Vector3.ZERO
	else:
		_sunk_timer = 0.0


## How far the car's origin (the bottom of its wheels at rest) is below the road
## surface under it. Other cars are skipped; 0 when nothing is found.
func _depth_below_road() -> float:
	var space := get_world_3d().direct_space_state
	var from: Vector3 = global_position + Vector3.UP * 2.0
	var q := PhysicsRayQueryParameters3D.create(from, global_position + Vector3.DOWN * 1.0, collision_mask)
	var exclude: Array[RID] = [get_rid()]
	for i in 3:
		q.exclude = exclude
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			return 0.0
		if hit.collider is RigidBody3D or hit.collider is CharacterBody3D:
			exclude.append(hit.rid as RID)
			continue
		return (hit.position as Vector3).y - global_position.y
	return 0.0


## Back on the road at the last waypoint behind it, upright and still.
## If that spot is taken, TrafficManager recycles the car instead.
func reset_to_lane() -> void:
	_stuck_timer = 0.0
	_flip_timer = 0.0
	_off_lane_timer = 0.0
	var off: float = maxf(lane_offset - reset_back_distance, 0.0)
	for attempt in 4:
		var xf: Transform3D = lane.transform_at(off)
		if _spot_free(xf):
			global_transform = Transform3D(xf.basis, xf.origin + xf.basis.y * 0.3)
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
			steering = 0.0
			lane_offset = off
			return
		off = maxf(off - 12.0, 0.0)
	if manager != null and manager.has_method("recycle"):
		manager.call("recycle", self)


func _spot_free(xf: Transform3D) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = model.dimensions * Vector3(1.0, 0.8, 1.05)
	q.shape = box
	q.transform = Transform3D(xf.basis, xf.origin + xf.basis.y * (model.collision_center.y + 0.3))
	q.exclude = [get_rid()]
	q.collision_mask = collision_mask
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 4):
		# Only moving things (cars, the player) block the spot; the road and terrain don't.
		var col: Object = hit.collider
		if col is RigidBody3D or col is CharacterBody3D:
			return false
	return true


# ---------------------------------------------------------------- ghost mode

## Far away: no physics, just slide along the lane (still a kinematic collider).
func _ghost_step(delta: float) -> void:
	var want: float = cruise_speed
	want = minf(want, lane.corner_speed(lane_offset, 80.0, model.corner_lateral_accel, comfortable_decel))
	# Look ahead with the sensor a few times a second too: a car the player left in
	# the lane, the player on foot. Between casts the gap shrinks by the distance driven.
	_ghost_sense_count -= 1
	if _ghost_sense_count <= 0:
		_ghost_sense_count = 12
		var look: float = lookahead_min + ghost_speed * lookahead_per_mps
		_ghost_obstacle_gap = _sense_ahead(ghost_speed, to_local(lane.position_at(lane_offset + look)))
	var gap_all: float = minf(leader_gap, _ghost_obstacle_gap)
	var lead_v: float = leader_speed if leader_gap <= _ghost_obstacle_gap else 0.0
	var advance_cap: float = INF
	if gap_all < INF:
		var free: float = maxf(gap_all - min_gap, 0.0)
		want = minf(want, minf(free / time_headway + lead_v * 0.5, sqrt(lead_v * lead_v + 2.0 * comfortable_decel * free)))
		# A ghost is a kinematic body: it must never drive into what is ahead.
		advance_cap = maxf(gap_all - min_gap * 0.5, 0.0)
	if lane_offset >= lane.length - half_length - 1.0:
		reached_end = true
		want = 0.0
	ghost_speed = move_toward(ghost_speed, want, (max_decel if want < ghost_speed else 2.0) * delta)
	var step: float = ghost_speed * delta
	if step > advance_cap:
		step = advance_cap
		ghost_speed = minf(ghost_speed, lead_v)
	if _ghost_obstacle_gap < INF:
		_ghost_obstacle_gap -= step
	lane_offset = minf(lane_offset + step, lane.length)
	global_transform = lane.transform_at(lane_offset)
	engine_rpm = model.idle_rpm + ghost_speed / model.max_speed * (model.redline_rpm - model.idle_rpm) * 0.5
