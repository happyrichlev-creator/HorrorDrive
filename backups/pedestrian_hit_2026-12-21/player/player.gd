extends CharacterBody3D
## Simple first-person controller: WASD, mouse look, Shift to run, head bob.

@export var walk_speed: float = 2.5
@export var run_speed: float = 4.5
@export var acceleration: float = 10.0
@export var mouse_sensitivity: float = 0.0022
@export var fov: float = 90.0

@export_group("Head bob")
@export var bob_frequency: float = 1.8
@export var bob_amplitude: float = 0.035
@export var bob_side_amplitude: float = 0.02

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _bob_time: float = 0.0
var _head_base_y: float = 0.0


func _ready() -> void:
	camera.fov = fov
	camera.current = true
	_head_base_y = head.position.y
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85.0), deg_to_rad(85.0))
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

	var input := Vector2.ZERO
	# Keys come from the InputMap (remappable in Settings > Controls).
	if Input.is_action_pressed(&"move_forward"): input.y -= 1.0
	if Input.is_action_pressed(&"move_back"): input.y += 1.0
	if Input.is_action_pressed(&"move_left"): input.x -= 1.0
	if Input.is_action_pressed(&"move_right"): input.x += 1.0
	input = input.normalized()

	var running := Input.is_action_pressed(&"sprint")
	var speed := run_speed if running else walk_speed
	var direction := (transform.basis * Vector3(input.x, 0.0, input.y)).normalized()

	var target := direction * speed
	velocity.x = lerpf(velocity.x, target.x, acceleration * delta)
	velocity.z = lerpf(velocity.z, target.z, acceleration * delta)

	move_and_slide()
	_update_head_bob(delta, running)


func _update_head_bob(delta: float, running: bool) -> void:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var target_y := _head_base_y
	var target_x := 0.0
	if is_on_floor() and horizontal_speed > 0.3:
		var rate := bob_frequency * (1.6 if running else 1.0)
		_bob_time += delta * rate * TAU
		target_y += sin(_bob_time) * bob_amplitude
		target_x = cos(_bob_time * 0.5) * bob_side_amplitude
	else:
		_bob_time = 0.0
	head.position.y = lerpf(head.position.y, target_y, 12.0 * delta)
	head.position.x = lerpf(head.position.x, target_x, 12.0 * delta)
