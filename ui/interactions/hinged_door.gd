class_name HingedDoor
extends Node
## Opens and closes a door leaf that turns around its own origin (a "hinge" mesh,
## as the Pine Ridge doors and chiller doors are modelled). Adds an Interactable
## to the leaf, swings it with a short tween, plays a sound at the door and keeps
## the leaf's collision box (if it has one) in step with the leaf.

const OPEN_SOUND := preload("res://ui/audio/sfx_door_open.wav")
const CLOSE_SOUND := preload("res://ui/audio/sfx_door_close.wav")

var hinge: Node3D
var leaf: AABB                       ## Leaf bounds in hinge space.
var collision: CollisionShape3D      ## Optional: the leaf's blocker in a static body.
var open_angle := 0.0                ## hinge.rotation.y when open.
var closed_angle := 0.0
var is_open := false
var swing_time := 0.55
var sound_db := -8.0
var sound_pitch := 1.0
var can_be_blocked := true          ## Refuse to close on the player or the car.

var _area: Interactable
var _tween: Tween
var _sound: AudioStreamPlayer3D
var _thickness := 0.06


## `start_open`: the state the model was built in. `other_angle`: hinge.rotation.y
## for the other state.
func setup(p_hinge: Node3D, p_leaf: AABB, start_open: bool, other_angle: float, p_collision: CollisionShape3D = null) -> void:
	hinge = p_hinge
	leaf = p_leaf
	collision = p_collision
	is_open = start_open
	if start_open:
		open_angle = hinge.rotation.y
		closed_angle = other_angle
	else:
		closed_angle = hinge.rotation.y
		open_angle = other_angle
	if collision and collision.shape is BoxShape3D:
		var s: Vector3 = (collision.shape as BoxShape3D).size
		_thickness = minf(s.x, s.z)
		# Own shape: the original is axis-aligned in the body's space.
		collision.shape = BoxShape3D.new()
		_sync_collision()

	_area = Interactable.new()
	_area.name = "Interaction"
	_area.max_distance = 2.4
	_area.kind_getter = func() -> int:
		return Interactable.Kind.CLOSE_DOOR if is_open else Interactable.Kind.OPEN_DOOR
	_area.available_check = _can_toggle
	_area.add_box(Vector3(leaf.size.x, leaf.size.y, maxf(leaf.size.z, 0.08) + 0.08), leaf.get_center())
	_area.interacted.connect(func(_by: Node) -> void: toggle())
	hinge.add_child(_area)

	_sound = AudioStreamPlayer3D.new()
	_sound.bus = &"SFX"
	_sound.unit_size = 4.0
	_sound.max_distance = 30.0
	_sound.volume_db = sound_db
	_sound.position = leaf.get_center()
	hinge.add_child(_sound)


## Whether the player can work this door directly.
func set_interactive(on: bool) -> void:
	_area.enabled = on


func is_moving() -> bool:
	return not _can_toggle()


func _can_toggle() -> bool:
	return _tween == null or not _tween.is_running()


func toggle() -> void:
	if not _can_toggle():
		return
	if can_be_blocked and is_open and _blocked_when_closed():
		return
	is_open = not is_open
	_sound.stream = OPEN_SOUND if is_open else CLOSE_SOUND
	_sound.pitch_scale = sound_pitch * randf_range(0.95, 1.05)
	_sound.play()
	if collision:
		collision.disabled = true
	_tween = hinge.create_tween().set_trans(Tween.TRANS_SINE)
	_tween.set_ease(Tween.EASE_OUT if is_open else Tween.EASE_IN_OUT)
	_tween.tween_property(hinge, "rotation:y", open_angle if is_open else closed_angle, swing_time)
	_tween.finished.connect(_on_swung)


func _on_swung() -> void:
	if collision:
		_sync_collision()
		collision.disabled = false


func _leaf_transform(angle: float) -> Transform3D:
	var local := hinge.transform
	local.basis = Basis(Vector3.UP, angle) * Basis.from_scale(hinge.scale)
	var parent := hinge.get_parent() as Node3D
	var t := parent.global_transform * local if parent else local
	return t.orthonormalized()


func _sync_collision() -> void:
	var box := collision.shape as BoxShape3D
	box.size = Vector3(leaf.size.x, leaf.size.y, _thickness)
	var t := hinge.global_transform.orthonormalized()
	collision.global_transform = Transform3D(t.basis, t * leaf.get_center())


## Don't slam the door through the player (or anything else standing in the way).
func _blocked_when_closed() -> bool:
	var space := hinge.get_world_3d().direct_space_state
	var t := _leaf_transform(closed_angle)
	var box := BoxShape3D.new()
	box.size = Vector3(leaf.size.x * 0.8, leaf.size.y * 0.8, 0.1)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(t.basis, t * leaf.get_center())
	q.collide_with_areas = false
	for hit in space.intersect_shape(q, 8):
		var body := hit.get("collider") as Node
		if body is CharacterBody3D or body is RigidBody3D:
			return true
	return false
