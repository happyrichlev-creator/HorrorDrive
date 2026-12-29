class_name TurningPart
extends Node
## A lid or a tap lever that turns around its own origin between two positions: bin lids, the toilet's lid, taps.
## Adds an Interactable where it is told to, with its own prompts and sounds.

signal toggled(open: bool)

var part: Node3D
var is_open := false
var swing_time := 0.6
var open_text := "OPEN"
var close_text := "CLOSE"
var area: Interactable

var _axis := Vector3.UP
var _angle := 0.0
var _turn := 0.0               ## 0 shut .. 1 open.
var _rest: Basis
var _tween: Tween
var _sound: AudioStreamPlayer3D
var _open_sound: AudioStream
var _close_sound: AudioStream


## `box` is where the player aims, in the space of `on`.
func setup(p_part: Node3D, axis: Vector3, angle_deg: float, on: Node3D, box: AABB, reach := 2.2) -> void:
	part = p_part
	_rest = part.basis
	_axis = axis
	_angle = deg_to_rad(angle_deg)
	area = Interactable.new()
	area.name = "%s_Interaction" % part.name
	area.max_distance = reach
	area.available_check = func() -> bool: return _tween == null or not _tween.is_running()
	area.add_box(box.size, box.get_center())
	area.interacted.connect(func(_by: Node) -> void: toggle())
	on.add_child(area)
	_label()


func set_sounds(open_sound: AudioStream, close_sound: AudioStream, db: float, pitch := 1.0) -> void:
	_open_sound = open_sound
	_close_sound = close_sound
	_sound = AudioStreamPlayer3D.new()
	_sound.bus = &"SFX"
	_sound.unit_size = 4.0
	_sound.max_distance = 30.0
	_sound.volume_db = db
	_sound.pitch_scale = pitch
	part.add_child(_sound)


func set_texts(open: String, close: String) -> void:
	open_text = open
	close_text = close
	_label()


func toggle() -> void:
	if _tween and _tween.is_running():
		return
	is_open = not is_open
	_label()
	if _sound and is_open:
		_play(_open_sound)
	_tween = part.create_tween().set_trans(Tween.TRANS_SINE)
	# A lid falls shut faster than it is lifted, and only knocks when it lands.
	_tween.set_ease(Tween.EASE_IN_OUT if is_open else Tween.EASE_IN)
	_tween.tween_method(_set_turn, _turn, 1.0 if is_open else 0.0, swing_time)
	if not is_open:
		_tween.tween_callback(_play.bind(_close_sound))
	toggled.emit(is_open)


func _play(s: AudioStream) -> void:
	if _sound and s:
		_sound.stream = s
		_sound.play()


func _set_turn(t: float) -> void:
	_turn = t
	part.basis = Basis(_axis, _angle * t) * _rest


func _label() -> void:
	area.custom_text = close_text if is_open else open_text
