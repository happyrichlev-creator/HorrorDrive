extends CharacterBody3D
## Simple first-person controller: WASD, mouse look, Shift to run, head bob.

signal stepped(running: bool)      ## A foot comes down (lowest point of the head bob); footsteps.gd listens.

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
var stunned := false      ## Knocked down by a car: no walking, no looking around.
var held := false         ## Kept in place by a conversation (dialogue_runner.gd turns the camera meanwhile).
var _fall_tween: Tween

## Holding something on a hose or a cord (fuel_nozzle.gd): the hand gets no further than
## leash_length from leash_from. 0 = nothing in the hand.
const LEASH_PULL := 3.0            ## How fast a turn that overstretches it pulls the player back, m/s.
var leash_length := 0.0
var leash_from := Vector3.ZERO     ## World space.
var leash_hand := Vector3.ZERO     ## The hand, camera space.


func _ready() -> void:
	camera.fov = fov
	camera.current = true
	_head_base_y = head.position.y
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if stunned or held:
		return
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
	if stunned:
		# Sliding to a stop after the push.
		var flat := Vector2(velocity.x, velocity.z).move_toward(Vector2.ZERO, 6.0 * delta)
		velocity.x = flat.x
		velocity.z = flat.y
		move_and_slide()
		return

	if held:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		_update_head_bob(delta, false)
		return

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

	var target := _held_back(direction * speed)
	velocity.x = lerpf(velocity.x, target.x, acceleration * delta)
	velocity.z = lerpf(velocity.z, target.z, acceleration * delta)

	move_and_slide()
	_pull_back(delta)
	_update_head_bob(delta, running)


## From the leash's origin to the hand, on the flat, and how far that may be.
func _leash_reach() -> Vector3:
	return camera.global_transform * leash_hand - leash_from


func _leash_limit(reach: Vector3) -> float:
	return sqrt(maxf(leash_length * leash_length - reach.y * reach.y, 0.01))


## Steps away from the pump get shorter as the hose runs out, until there are none.
func _held_back(wish: Vector3) -> Vector3:
	if leash_length <= 0.0:
		return wish
	var reach := _leash_reach()
	var flat := Vector3(reach.x, 0.0, reach.z)
	var away := flat.normalized()
	var out := wish.dot(away)
	if out <= 0.0:
		return wish
	return wish - away * out * smoothstep(0.75, 0.98, flat.length() / _leash_limit(reach))


func _pull_back(delta: float) -> void:
	if leash_length <= 0.0:
		return
	var reach := _leash_reach()
	var flat := Vector3(reach.x, 0.0, reach.z)
	var over := flat.length() - _leash_limit(reach)
	if over > 0.0:
		move_and_collide(-flat.normalized() * minf(over, LEASH_PULL * delta))


## A slow car hit the player: pushed aside, falls on the side, lies, gets up. Returns the tween.
func knock_down(push: Vector3) -> Tween:
	stunned = true
	velocity = push + Vector3.UP * 0.8
	var side := signf((global_basis.inverse() * push).x)
	if side == 0.0:
		side = 1.0
	if _fall_tween:
		_fall_tween.kill()
	_fall_tween = create_tween().set_trans(Tween.TRANS_SINE)
	var tw := _fall_tween
	# Fall.
	tw.tween_property(head, "position:y", 0.24, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(head, "rotation:z", deg_to_rad(-72.0) * side, 0.5).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(head, "rotation:x", deg_to_rad(6.0), 0.5)
	# Small bounce, then lie still.
	tw.tween_property(head, "position:y", 0.33, 0.1).set_ease(Tween.EASE_OUT)
	tw.tween_property(head, "position:y", 0.22, 0.12).set_ease(Tween.EASE_IN)
	tw.tween_interval(1.5)
	# Up on the knees, a pause, then stand.
	tw.tween_property(head, "position:y", 0.85, 0.9).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(head, "rotation:z", deg_to_rad(-14.0) * side, 0.9).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(head, "rotation:x", deg_to_rad(-28.0), 0.9).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(0.25)
	tw.tween_property(head, "position:y", _head_base_y, 0.9).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(head, "rotation:z", 0.0, 0.9).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(head, "rotation:x", 0.0, 0.9).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func() -> void: stunned = false)
	return tw


## Killed on foot: the cutscene camera takes over, the body no longer blocks cars.
func die() -> void:
	stunned = true
	if _fall_tween:
		_fall_tween.kill()
	set_physics_process(false)
	$CollisionShape3D.set_deferred("disabled", true)
	$HitSensor.set_physics_process(false)


func _update_head_bob(delta: float, running: bool) -> void:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var target_y := _head_base_y
	var target_x := 0.0
	if is_on_floor() and horizontal_speed > 0.3:
		var rate := bob_frequency * (1.6 if running else 1.0)
		var before := floorf(_bob_time / TAU + 0.25)
		_bob_time += delta * rate * TAU
		if floorf(_bob_time / TAU + 0.25) > before:
			stepped.emit(running)
		target_y += sin(_bob_time) * bob_amplitude
		target_x = cos(_bob_time * 0.5) * bob_side_amplitude
	else:
		_bob_time = 0.0
	head.position.y = lerpf(head.position.y, target_y, 12.0 * delta)
	head.position.x = lerpf(head.position.x, target_x, 12.0 * delta)
