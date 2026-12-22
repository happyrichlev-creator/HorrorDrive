extends Camera3D
## Third-person chase camera for the drivable car.
## Press V while driving to switch between the seat view and this camera.
## Mouse look still works: it orbits the camera around the car.
##
## Smoothness: the camera moves in _physics_process, in step with the car's
## physics, so the car never jitters against it (that jitter read as shake
## and blur). Position, yaw and aim are each eased with frame-rate independent
## smoothing, and a ray from the car keeps it from clipping into walls/terrain.

@export var toggle_key: Key = KEY_V
@export var distance: float = 6.0
@export var height: float = 2.2
@export var look_height: float = 1.0
@export var camera_fov: float = 70.0
@export var follow_smoothing: float = 6.0       ## Position easing (per s).
@export var yaw_smoothing: float = 3.5          ## How quickly it swings behind the car (per s).
@export var aim_smoothing: float = 12.0         ## Look-at point easing (per s).
@export var clip_margin: float = 0.35           ## Distance kept from walls/ground.
@export var min_ground_clearance: float = 0.4

@onready var car: RigidBody3D = get_parent()

var active := false
var _yaw := 0.0
var _aim := Vector3.ZERO


func _ready() -> void:
	top_level = true
	fov = camera_fov
	near = 0.05


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == toggle_key:
		if not car.driving:
			return
		active = not active
		if active:
			_snap()
			make_current()
		else:
			car._camera.make_current()
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if not active:
		return
	if not car.driving:
		active = false  # Car exited: the player's own camera is already current.
		return
	var target_yaw: float = car.global_rotation.y + car._look_yaw
	_yaw = lerp_angle(_yaw, target_yaw, 1.0 - exp(-yaw_smoothing * delta))
	var desired := _resolve_clipping(_desired_position(_yaw))
	global_position = global_position.lerp(desired, 1.0 - exp(-follow_smoothing * delta))
	_aim = _aim.lerp(_pivot(), 1.0 - exp(-aim_smoothing * delta))
	if global_position.distance_squared_to(_aim) > 0.01:
		look_at(_aim, Vector3.UP)


func _snap() -> void:
	_yaw = car.global_rotation.y + car._look_yaw
	global_position = _resolve_clipping(_desired_position(_yaw))
	_aim = _pivot()
	look_at(_aim, Vector3.UP)


func _pivot() -> Vector3:
	return car.global_position + Vector3.UP * look_height


func _desired_position(yaw: float) -> Vector3:
	return car.global_position + Basis(Vector3.UP, yaw) * Vector3(0.0, height, -distance)


## Pulls the camera in front of anything between the car and the camera.
func _resolve_clipping(desired: Vector3) -> Vector3:
	var from := _pivot()
	var q := PhysicsRayQueryParameters3D.create(from, desired)
	q.exclude = [car.get_rid()]
	var hit := car.get_world_3d().direct_space_state.intersect_ray(q)
	var pos := desired
	if not hit.is_empty():
		var dir := (desired - from).normalized()
		pos = hit.position - dir * clip_margin
	# Keep above the ground right under the camera.
	var down := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 2.0, pos - Vector3.UP * 5.0)
	down.exclude = [car.get_rid()]
	var g := car.get_world_3d().direct_space_state.intersect_ray(down)
	if not g.is_empty():
		pos.y = maxf(pos.y, g.position.y + min_ground_clearance)
	return pos
