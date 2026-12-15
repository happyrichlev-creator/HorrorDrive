extends Camera3D
## TESTING ONLY: third-person chase camera for the drivable car.
## Press V while driving to switch between the seat view and this camera.
## Mouse look still works: it orbits the camera around the car.
## To remove: delete the DebugChaseCamera node from DrivableCar.tscn and this file.

@export var toggle_key: Key = KEY_V
@export var distance: float = 6.0
@export var height: float = 2.2
@export var look_height: float = 1.0
@export var follow_smoothing: float = 8.0

@onready var car: RigidBody3D = get_parent()

var active := false


func _ready() -> void:
	top_level = true
	fov = 70.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == toggle_key:
		if not car.driving:
			return
		active = not active
		if active:
			global_position = _target_position()
			make_current()
		else:
			car._camera.make_current()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active:
		return
	if not car.driving:
		active = false  # Car exited: the player's own camera is already current.
		return
	var t := clampf(follow_smoothing * delta, 0.0, 1.0)
	global_position = global_position.lerp(_target_position(), t)
	look_at(car.global_position + Vector3.UP * look_height)


func _target_position() -> Vector3:
	var yaw: float = car.global_rotation.y + car._look_yaw
	return car.global_position + Basis(Vector3.UP, yaw) * Vector3(0.0, height, -distance)
