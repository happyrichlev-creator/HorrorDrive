class_name LockedDoor
extends Node
## A door that never opens. Trying the handle rattles the leaf in its frame a
## little and plays the locked-door sound. Its blocker in the level stays put.

const LOCKED_SOUND := preload("res://ui/audio/sfx_door_locked.wav")
const SWAY := 0.02          ## Radians the leaf gives in its frame.

var hinge: Node3D
var _rest := 0.0
var _area: Interactable
var _tween: Tween
var _sound: AudioStreamPlayer3D


func setup(p_hinge: Node3D, leaf: AABB) -> void:
	hinge = p_hinge
	_rest = hinge.rotation.y
	_area = Interactable.new()
	_area.name = "Interaction"
	_area.kind = Interactable.Kind.OPEN_DOOR
	_area.max_distance = 2.4
	_area.available_check = func() -> bool: return _tween == null or not _tween.is_running()
	_area.add_box(Vector3(leaf.size.x, leaf.size.y, maxf(leaf.size.z, 0.08) + 0.08), leaf.get_center())
	_area.interacted.connect(func(_by: Node) -> void: rattle())
	hinge.add_child(_area)

	_sound = AudioStreamPlayer3D.new()
	_sound.stream = LOCKED_SOUND
	_sound.bus = &"SFX"
	_sound.unit_size = 4.0
	_sound.max_distance = 30.0
	_sound.volume_db = -7.0
	_sound.position = leaf.get_center() + Vector3(leaf.size.x * 0.4, 0.0, 0.0)
	hinge.add_child(_sound)


## Two tugs on the handle, timed to the sound.
func rattle() -> void:
	if _tween and _tween.is_running():
		return
	_sound.pitch_scale = randf_range(0.96, 1.04)
	_sound.play()
	_tween = hinge.create_tween().set_trans(Tween.TRANS_SINE)
	_tween.tween_interval(0.06)
	for pull in [1.0, 0.75]:
		_tween.tween_property(hinge, "rotation:y", _rest + SWAY * pull, 0.05)
		_tween.tween_property(hinge, "rotation:y", _rest - SWAY * 0.45 * pull, 0.06)
		_tween.tween_property(hinge, "rotation:y", _rest + SWAY * 0.3 * pull, 0.05)
		_tween.tween_property(hinge, "rotation:y", _rest, 0.06)
	_tween.tween_interval(0.1)
