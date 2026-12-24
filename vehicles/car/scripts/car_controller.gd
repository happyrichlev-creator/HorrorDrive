extends RigidBody3D
## Drivable car: raycast suspension, traction and steering on a RigidBody3D,
## plus enter/exit with a fade to black. Wraps the untouched Car.tscn model.
## Car faces +Z. Controls: E enter/exit, W/S throttle/brake/reverse, A/D steer,
## G ignition on/off. The car won't drive until the ignition is on; it switches off when you get out.

@export_group("Engine")
@export var engine_force: float = 6500.0        ## Total drive force at low speed (N).
@export var max_speed: float = 36.0             ## Top speed forward (m/s).
@export var max_reverse_speed: float = 7.0      ## Top speed in reverse (m/s).
@export var reverse_power: float = 0.6          ## Fraction of engine force in reverse.
@export var brake_force: float = 13000.0        ## Total braking force (N).
@export var throttle_rise: float = 1.6          ## How fast the throttle opens (per s).
@export var throttle_fall: float = 3.0          ## How fast it closes (per s).
@export var rolling_resistance: float = 12.0    ## N per m/s, per wheel.
@export var air_drag: float = 0.42              ## Quadratic drag coefficient.
@export var coast_brake: float = 0.07           ## Engine braking with no pedal pressed (fraction of brake force).

@export_group("Steering")
@export var max_steer_deg: float = 32.0
@export var steer_speed: float = 2.2            ## rad/s the wheels turn when steering.
@export var steer_return_speed: float = 3.0     ## rad/s they centre when released.
@export var high_speed_steer: float = 0.35      ## Steer fraction left at max speed.
@export var steering_wheel_turn_deg: float = 420.0  ## Wheel rotation at full lock.

@export_group("Suspension")
@export var wheel_radius: float = 0.303
@export var spring_stiffness: float = 38000.0   ## N/m per wheel.
@export var spring_damping: float = 3200.0      ## N/(m/s) per wheel.
@export var travel_up: float = 0.14             ## How far a wheel can rise above its modelled spot.
@export var travel_down: float = 0.16           ## How far it can drop below it.

@export_group("Traction")
@export var front_grip: float = 1.15            ## Friction coefficient, front tyres.
@export var rear_grip: float = 1.05             ## Friction coefficient, rear tyres.
@export var lateral_stiffness: float = 0.55     ## How hard tyres resist sliding sideways (0-1).

@export_group("Engine sound model")
## Engine RPM is a read-out only (for the dashboard and later audio):
## it never feeds back into the driving forces above.
@export var idle_rpm: float = 850.0
@export var redline_rpm: float = 6500.0
@export var rev_limit_rpm: float = 6800.0
## Road speed (m/s) each forward gear reaches at the redline.
@export var gear_top_speeds: PackedFloat32Array = PackedFloat32Array([9.0, 16.0, 24.0, 31.0, 38.0])
@export var reverse_top_speed: float = 9.0
@export var ignition_key: Key = KEY_G

@export_group("Driver")
@export var camera_fov: float = 70.0
## Seat position of the driver's eyes, relative to the car model's DriverCamera marker
## (x = right, y = up, -z = forward). Moves the view closer to the wheel.
@export var camera_offset: Vector3 = Vector3(0.0, 0.0, -0.24)
@export var look_yaw_limit_deg: float = 125.0
@export var look_pitch_up_deg: float = 60.0
@export var look_pitch_down_deg: float = 65.0
@export var default_pitch_deg: float = -9.0     ## Slight downward glance so the wheel and dash frame the road.
@export var exit_speed_limit: float = 0.6       ## Must be slower than this (m/s) to get out.
@export var exit_offset: Vector3 = Vector3(1.3, 0.05, -0.2)  ## Where the player stands after exiting (car space).
@export var fade_time: float = 0.45
@export var fade_hold: float = 0.2              ## Seconds fully black while getting in/out.

@export_group("Driver camera feel")
@export var look_smoothing: float = 18.0        ## Higher = snappier mouse look (per s).
@export var lean_amount: float = 0.0035         ## Head roll (rad) per m/s² of sideways acceleration.
@export var lean_max_deg: float = 3.0
@export var surge_amount: float = 0.0025        ## Head pitch (rad) per m/s² of braking / acceleration.
@export var head_shift: float = 0.004           ## Head movement (m) per m/s² of acceleration.
@export var head_shift_max: float = 0.035
@export var head_response: float = 5.0          ## How quickly the head reacts to the car's motion (per s).
@export var road_rumble: float = 0.0012         ## Tiny head vibration at speed (m). 0 = off.
@export var look_back_lean: float = 0.09        ## Head moves forward this far (m) when looking fully sideways, to clear the headrest/pillars.
@export var steering_wheel_smoothing: float = 14.0

const WHEELS := ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]
const FORWARD := Vector3(0, 0, 1)
const LEFT := Vector3(1, 0, 0)

@onready var model: Node3D = $Car
@onready var door_area: Area3D = $DriverDoorArea
@onready var fade_rect: ColorRect = $FadeLayer/Fade

var driving := false
var crashed := false      ## Fatal crash: controls are dead (see crash/crash_sensor.gd).
var fuel_locked := false  ## At the pump: nobody gets in until the tank is full (see fuel_door.gd).
var _parking := false     ## The car is parking itself at a pump.
var _park_brake := 0.0
var _park_steer := 0.0
var _busy := false
var _player: CharacterBody3D
var _player_shapes: Array[CollisionShape3D] = []
var _camera: Camera3D
var _look_yaw := 0.0
var _look_pitch := 0.0
var _mouse_sens := 0.0022
var _yaw_target := 0.0
var _pitch_target := 0.0
var _accel_local := Vector3.ZERO   # Smoothed car acceleration in car space (for head motion).
var _prev_velocity := Vector3.ZERO
var _head_time := 0.0
var _wheel_visual := 0.0

var _throttle := 0.0   # -1..1 (negative = reverse)
var _brake := 1.0      # 0..1
var _steer := 0.0      # radians, + is left
var _wheels: Array[Dictionary] = []
var _rest_length := 0.0

var ignition_on := false
var engine_rpm := 0.0  ## Read-out only, see "Engine sound model".
var gear := 1          ## -1 reverse, 0 neutral, 1.. forward.
var brake_pedal := false  ## True while the driver is pressing the brake (for brake lights).
var _rear_contact := false


func _ready() -> void:
	can_sleep = false
	_take_over_model_collision()
	_rest_length = travel_up + (mass * _gravity() / 4.0) / spring_stiffness
	for wheel_name in WHEELS:
		var pivot: Node3D = model.get_node("Wheels/" + wheel_name)
		_wheels.append({
			"pivot": pivot,
			"mesh": pivot.get_node("WheelMesh"),
			"rest": pivot.position,
			"front": wheel_name.begins_with("WheelF"),
			"length": _rest_length,
			"spin": 0.0,
			"grounded": false,
		})
	_camera = Camera3D.new()
	_camera.name = "DriverCam"
	_camera.fov = camera_fov
	_camera.near = 0.03
	model.get_node("Interior/DriverCamera").add_child(_camera)
	fade_rect.color.a = 0.0


## Car.tscn's root is a StaticBody3D. Copy its body hull onto this RigidBody3D
## and switch the static body off, so the model file stays untouched.
## The wheel cylinders are left out: the raycast suspension holds the car up.
func _take_over_model_collision() -> void:
	var static_body := model as CollisionObject3D
	for child in model.get_children():
		if child is CollisionShape3D:
			if child.name == "BodyCollision":
				var copy := CollisionShape3D.new()
				copy.name = "BodyCollision"
				copy.shape = child.shape
				copy.transform = child.transform
				add_child(copy)
			child.disabled = true
	if static_body:
		static_body.collision_layer = 0
		static_body.collision_mask = 0


func _gravity() -> float:
	return ProjectSettings.get_setting("physics/3d/default_gravity") * gravity_scale


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if crashed:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.is_action(&"interact"):
		if _busy or _parking:
			return
		if driving:
			if absf(forward_speed()) < exit_speed_limit:
				_exit_car()
				get_viewport().set_input_as_handled()
		else:
			var p := _player_at_door()
			if p and not fuel_locked:
				_enter_car(p)
				get_viewport().set_input_as_handled()
		return
	if not driving:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == ignition_key:
		if not _busy and not _parking:
			ignition_on = not ignition_on
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw_target -= event.relative.x * _mouse_sens
		_pitch_target -= event.relative.y * _mouse_sens
		_yaw_target = clampf(_yaw_target, -deg_to_rad(look_yaw_limit_deg), deg_to_rad(look_yaw_limit_deg))
		_pitch_target = clampf(_pitch_target, -deg_to_rad(look_pitch_down_deg), deg_to_rad(look_pitch_up_deg))
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Fatal crash: engine off, no input, wheels locked. "driving" stays true so the HUD
## does not take this for getting out of the car (that would save a checkpoint).
func crash() -> void:
	crashed = true
	ignition_on = false
	$HUDLayer.visible = false
	$DebugChaseCamera.active = false
	var radio := get_node_or_null("Car/Interior/Radio")
	if radio:
		radio.set("radio_on", false)
	var audio := get_node_or_null("CarAudio")
	if audio:
		audio.set("horn_key", KEY_NONE)


func _player_at_door() -> CharacterBody3D:
	for body in door_area.get_overlapping_bodies():
		if body is CharacterBody3D and body.has_node("Head/Camera3D"):
			return body
	return null


# ---------------------------------------------------------------- enter / exit

func _fade(to_alpha: float) -> void:
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(fade_rect, "color:a", to_alpha, fade_time)
	await tw.finished


func _enter_car(player: CharacterBody3D) -> void:
	if fuel_locked:
		return
	_busy = true
	await _fade(1.0)
	_player = player
	if "mouse_sensitivity" in player:
		_mouse_sens = player.mouse_sensitivity
	_set_player_active(false)
	_look_yaw = 0.0
	_look_pitch = deg_to_rad(default_pitch_deg)
	_yaw_target = _look_yaw
	_pitch_target = _look_pitch
	_accel_local = Vector3.ZERO
	_prev_velocity = linear_velocity
	_camera.position = camera_offset
	_camera.rotation = Vector3(_look_pitch, 0.0, 0.0)
	_camera.make_current()
	driving = true
	await get_tree().create_timer(fade_hold).timeout
	await _fade(0.0)
	_busy = false


func _exit_car() -> void:
	var spot = _find_exit_spot()
	if spot == null:
		return
	_busy = true
	await _fade(1.0)
	driving = false
	ignition_on = false
	_throttle = 0.0
	var look := _camera.global_basis * Vector3.FORWARD
	var yaw := atan2(-look.x, -look.z)
	_player.global_transform = Transform3D(Basis(Vector3.UP, yaw), spot)
	_player.velocity = Vector3.ZERO
	var head := _player.get_node_or_null("Head") as Node3D
	if head:
		head.rotation.x = 0.0
	_set_player_active(true)
	_player.get_node("Head/Camera3D").make_current()
	_player = null
	await get_tree().create_timer(fade_hold).timeout
	await _fade(0.0)
	_busy = false


# ---------------------------------------------------------------- parking at a pump

## Takes the car over: brakes, steers it onto `marks` (car's origin on the ground,
## facing +Z), switches off and lets the driver out. The car stays locked
## (fuel_locked) until the fuel door releases it with a full tank.
func park_for_refuel(marks: Transform3D) -> void:
	if _parking or _busy or crashed or not driving:
		return
	_parking = true
	fuel_locked = true
	_park_steer = 0.0
	# Brake just hard enough to stop around the marks.
	var ahead := maxf((marks.origin - global_position).dot(global_basis * FORWARD), 1.0)
	var decel := linear_velocity.length_squared() / (2.0 * ahead)
	_park_brake = clampf(decel / (brake_force / mass), 0.3, 1.0)
	var t := 0.0
	while linear_velocity.length() > 0.2 and t < 5.0 and not crashed:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	if not crashed:
		await _glide_to(marks)
	if crashed:
		_parking = false
		fuel_locked = false
		return
	_park_brake = 1.0
	await get_tree().create_timer(0.35, false).timeout
	ignition_on = false
	await get_tree().create_timer(0.8, false).timeout
	await _exit_car()
	_parking = false
	if driving:
		fuel_locked = false   # No room to get out: give the car back.


## The last few metres at walking pace, in one smooth curve onto the marks.
func _glide_to(marks: Transform3D) -> void:
	var from := global_transform.orthonormalized()
	var to := marks
	var q := PhysicsRayQueryParameters3D.create(marks.origin + Vector3.UP * 1.0, marks.origin + Vector3.DOWN * 1.5)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		to.origin.y = hit.position.y      # The car's origin rests on the ground.
	var gap := to.origin - from.origin
	var turn := from.basis.get_rotation_quaternion().angle_to(to.basis.get_rotation_quaternion())
	var way := 1.0 if gap.dot(from.basis.z + to.basis.z) >= 0.0 else -1.0   # Forwards or backing up.
	var reach := gap.length() * 0.4 * way
	var c1 := from.origin + from.basis.z * reach
	var c2 := to.origin - to.basis.z * reach
	var seconds := clampf(maxf(gap.length() / 1.7, turn / 0.55), 0.8, 6.0)
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	var k := 0.0
	var last := from
	while k < 1.0 and not crashed:
		await get_tree().physics_frame
		var delta := get_physics_process_delta_time()
		k = minf(k + delta / seconds, 1.0)
		var e := smoothstep(0.0, 1.0, k)
		var now := Transform3D(from.basis.slerp(to.basis, e), from.origin.bezier_interpolate(c1, c2, to.origin, e))
		global_transform = now
		var step := (now.origin - last.origin).dot(now.basis.z)
		var yaw := last.basis.z.signed_angle_to(now.basis.z, Vector3.UP)
		var wheelbase := 2.65
		_park_steer = clampf(atan2(yaw * wheelbase, maxf(absf(step), 0.004)) * way, -0.5, 0.5) if absf(yaw) > 0.00005 else 0.0
		last = now
	_park_steer = 0.0
	freeze = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_velocity = Vector3.ZERO


## Driver's side first, then the passenger side. Null if both are blocked.
func _find_exit_spot():
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.exclude = [get_rid()]
	for side in [1.0, -1.0]:
		var local := Vector3(exit_offset.x * side, exit_offset.y, exit_offset.z)
		var spot := global_transform * local
		query.transform = Transform3D(Basis.IDENTITY, spot + Vector3.UP * 0.95)
		if get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return spot
	return null


func _set_player_active(active: bool) -> void:
	_player.visible = active
	_player.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	if not active:
		_player_shapes.clear()
		for child in _player.get_children():
			if child is CollisionShape3D and not child.disabled:
				_player_shapes.append(child)
				child.set_deferred("disabled", true)
	else:
		for s in _player_shapes:
			s.set_deferred("disabled", false)
		_player_shapes.clear()


# ---------------------------------------------------------------- driving

func forward_speed() -> float:
	return linear_velocity.dot(global_basis * FORWARD)


func _physics_process(delta: float) -> void:
	_read_controls(delta)
	_rear_contact = false
	var state := get_world_3d().direct_space_state
	var com := global_transform * center_of_mass
	var up := global_basis.y
	var steer_basis := Basis(Vector3.UP, _steer)
	var mass_per_wheel := mass / 4.0
	var driven := 2.0
	var gravity_vec := Vector3.DOWN * _gravity()

	for w in _wheels:
		var rest: Vector3 = w.rest
		var origin := global_transform * (rest + Vector3.UP * travel_up)
		var max_len := travel_up + travel_down
		var q := PhysicsRayQueryParameters3D.create(origin, origin - up * (max_len + wheel_radius))
		q.exclude = [get_rid()]
		var hit := state.intersect_ray(q)
		var length := max_len
		w.grounded = not hit.is_empty()
		if w.grounded:
			length = maxf(origin.distance_to(hit.position) - wheel_radius, 0.0)
			var compression := _rest_length - length
			var compress_vel: float = (w.length - length) / delta
			var n_load := maxf(spring_stiffness * compression + spring_damping * compress_vel, 0.0)

			var contact: Vector3 = hit.position
			var normal: Vector3 = hit.normal
			var wb := global_basis * (steer_basis if w.front else Basis.IDENTITY)
			var fwd := (wb * FORWARD).slide(normal).normalized()
			var side := (wb * LEFT).slide(normal).normalized()
			var point_vel := linear_velocity + angular_velocity.cross(contact - com)
			var v_long := point_vel.dot(fwd)
			var v_side := point_vel.dot(side)

			# Longitudinal: engine on the rear wheels, brakes and rolling resistance on all.
			var f_long := 0.0
			if not w.front:
				var top := max_speed if _throttle >= 0.0 else max_reverse_speed
				var power := 1.0 if _throttle >= 0.0 else reverse_power
				var ratio := clampf(absf(v_long) / top, 0.0, 1.0)
				var falloff := 1.0 - ratio * ratio
				f_long += _throttle * power * engine_force / driven * falloff
			# Gravity pulling along / across the tyre, so brakes and grip can hold
			# the car still on a slope instead of letting it creep.
			var g_long := gravity_vec.dot(fwd) * mass_per_wheel
			var g_side := gravity_vec.dot(side) * mass_per_wheel
			var stop := -v_long * mass_per_wheel / delta - g_long
			f_long += clampf(stop, -brake_force / 4.0 * _brake, brake_force / 4.0 * _brake)
			f_long -= v_long * rolling_resistance

			# Lateral: tyres push back against sideways sliding.
			var f_side := -v_side * mass_per_wheel / delta * lateral_stiffness - g_side

			# Friction circle: past the grip limit the tyre slides.
			var limit := n_load * (front_grip if w.front else rear_grip)
			var tyre := Vector2(f_long, f_side)
			if tyre.length() > limit:
				tyre = tyre.normalized() * limit

			var force := up * n_load + fwd * tyre.x + side * tyre.y
			apply_force(force, contact - global_position)
			w.spin += v_long / wheel_radius * delta
			if not w.front:
				_rear_contact = true
		else:
			# Free wheel: driven wheels keep spinning a little under throttle.
			w.spin += (_throttle * 8.0 if not w.front else 0.0) * delta
		w.length = length
		_update_wheel_visual(w, delta)

	var v := linear_velocity
	apply_central_force(-v * v.length() * air_drag)
	# Car acceleration in car space (x = left, z = forward), smoothed, for the head motion.
	var acc := global_basis.inverse() * ((v - _prev_velocity) / delta)
	_prev_velocity = v
	_accel_local = _accel_local.lerp(Vector3(acc.x, 0.0, acc.z), 1.0 - exp(-head_response * delta))
	_update_engine(delta)


func _read_controls(delta: float) -> void:
	var target_throttle := 0.0
	var target_brake := 0.0
	var target_steer := 0.0
	if _parking:
		target_brake = _park_brake
		target_steer = _park_steer
	elif driving and not crashed:
		var fwd_key := Input.is_action_pressed(&"car_accelerate")
		var back_key := Input.is_action_pressed(&"car_brake")
		var speed := forward_speed()
		if fwd_key and not back_key:
			if speed < -1.0:
				target_brake = 1.0
			else:
				target_throttle = 1.0
		elif back_key and not fwd_key:
			if speed > 1.0:
				target_brake = 1.0
			else:
				target_throttle = -1.0
		elif absf(speed) < 0.5:
			target_brake = 0.5  # Hold the car still when nothing is pressed.
		else:
			target_brake = coast_brake  # Engine braking while coasting.
		if not ignition_on:
			target_throttle = 0.0  # Engine off: no drive, the car can still roll and brake.
		var steer_in := 0.0
		if Input.is_action_pressed(&"car_steer_left"): steer_in += 1.0
		if Input.is_action_pressed(&"car_steer_right"): steer_in -= 1.0
		var speed_factor := lerpf(1.0, high_speed_steer, clampf(absf(speed) / max_speed, 0.0, 1.0))
		target_steer = steer_in * deg_to_rad(max_steer_deg) * speed_factor
	else:
		target_brake = 1.0  # Parked: handbrake on.

	brake_pedal = driving and target_brake >= 1.0
	var rate := throttle_rise if absf(target_throttle) > absf(_throttle) else throttle_fall
	_throttle = move_toward(_throttle, target_throttle, rate * delta)
	_brake = move_toward(_brake, target_brake, 4.0 * delta)
	var s_rate := steer_speed if absf(target_steer) > 0.01 else steer_return_speed
	_steer = move_toward(_steer, target_steer, s_rate * delta)


func _update_wheel_visual(w: Dictionary, delta: float) -> void:
	var pivot: Node3D = w.pivot
	var rest: Vector3 = w.rest
	var target_y: float = rest.y + travel_up - w.length
	pivot.position.y = lerpf(pivot.position.y, target_y, clampf(30.0 * delta, 0.0, 1.0))
	pivot.rotation.y = _steer if w.front else 0.0
	(w.mesh as Node3D).rotation.x = fmod(w.spin, TAU)


func _process(delta: float) -> void:
	# Steering wheel: eased towards the road wheels' angle every rendered frame.
	var target := _steer / deg_to_rad(max_steer_deg) * steering_wheel_turn_deg
	_wheel_visual = lerpf(_wheel_visual, target, 1.0 - exp(-steering_wheel_smoothing * delta))
	model.steering_wheel_angle = _wheel_visual
	if driving:
		_update_driver_camera(delta)


## Natural first-person head: smoothed mouse look, a little lean into corners,
## a nod under braking/acceleration, a faint rumble at speed, and the head
## moves forward when looking sideways so the camera clears the seat and pillars.
func _update_driver_camera(delta: float) -> void:
	var k := 1.0 - exp(-look_smoothing * delta)
	_look_yaw = lerpf(_look_yaw, _yaw_target, k)
	_look_pitch = lerpf(_look_pitch, _pitch_target, k)
	var a := _accel_local
	var lean := clampf(-a.x * lean_amount, -deg_to_rad(lean_max_deg), deg_to_rad(lean_max_deg))
	var nod := clampf(a.z * surge_amount, -deg_to_rad(3.0), deg_to_rad(3.0))
	_camera.rotation = Vector3(_look_pitch + nod, _look_yaw, lean)
	var shift := (Vector3(a.x, 0.0, a.z) * head_shift).limit_length(head_shift_max)
	var side := absf(sin(_look_yaw))
	var back := clampf(absf(_look_yaw) / PI, 0.0, 1.0)
	var lean_fwd := (side * 0.7 + back * 0.6) * look_back_lean
	_head_time += delta
	var speed_f := clampf(absf(forward_speed()) / max_speed, 0.0, 1.0)
	var rumble := Vector3(sin(_head_time * 37.0), sin(_head_time * 53.0 + 1.3), 0.0) * road_rumble * speed_f
	# Camera parent space: -Z is forward. Inertia pushes the head against the acceleration.
	_camera.position = camera_offset + Vector3(shift.x, 0.0, shift.z - lean_fwd) + rumble


# ---------------------------------------------------------------- engine read-out

## Simple automatic gearbox driven by road speed. Only sets engine_rpm and gear.
func _update_engine(delta: float) -> void:
	if not ignition_on:
		gear = 1
		engine_rpm = move_toward(engine_rpm, 0.0, 2500.0 * delta)
		return
	var speed := forward_speed()
	var throttle := absf(_throttle)
	if _throttle < -0.05 or (speed < -0.5 and _throttle <= 0.0):
		gear = -1
	elif gear < 1:
		gear = 1
	var top := reverse_top_speed if gear < 0 else gear_top_speeds[gear - 1]
	var target := maxf(idle_rpm, absf(speed) / top * redline_rpm)
	if gear == 1 or gear == -1:
		# Clutch slipping while pulling away: revs rise before the car does.
		target = maxf(target, idle_rpm + throttle * 1800.0)
	if not _rear_contact:
		target = idle_rpm + throttle * (rev_limit_rpm - idle_rpm)  # Wheels in the air: free revving.
	if target >= rev_limit_rpm:
		target = rev_limit_rpm - randf() * 250.0  # Bouncing off the limiter.
	var rate := 9000.0 if target > engine_rpm else 6000.0
	engine_rpm = move_toward(engine_rpm, target, rate * delta)
	if gear > 0:
		var shift_up := lerpf(2600.0, redline_rpm - 300.0, throttle)
		if engine_rpm > shift_up and throttle > 0.3 and gear < gear_top_speeds.size() and _rear_contact:
			gear += 1
			engine_rpm *= top / gear_top_speeds[gear - 1]
		elif gear > 1 and absf(speed) / gear_top_speeds[gear - 2] * redline_rpm < shift_up * 0.55:
			gear -= 1


func speed_kmh() -> float:
	return absf(forward_speed()) * 3.6
