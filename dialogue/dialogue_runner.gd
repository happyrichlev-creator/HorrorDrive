extends CanvasLayer
## Autoload "DialogueRunner": plays one DialogueData at a time.
## The player is held in place, the camera settles on the speaker, and the words come out letter by
## letter on black strips. Nothing moves on by itself: dialogue_next (Space) first brings out the rest
## of the line, then goes to the next one.

signal line_started(line: DialogueLine)
signal line_typed(line: DialogueLine)      ## All its letters are on screen.
signal finished(dialogue: DialogueData)

const ACTION := &"dialogue_next"
const LETTERS_PER_SECOND := 30.0
const PAUSES := {".": 0.22, "?": 0.22, "!": 0.22, ",": 0.1}   ## Extra time after a mark inside a line.
const LETTERS_PER_BLIP := 2
const SETTLE := 0.7                        ## The camera's way to the speaker, seconds.
const TALK_FOV := 42.0
## The sound of the letters: stream, volume, pitch spread.
const VOICES := {
	&"jeffrey": [preload("res://dialogue/audio/letter_jeffrey.wav"), -9.0, 0.07],
	&"hero": [preload("res://dialogue/audio/letter_hero.wav"), -10.0, 0.06],
}
const NEXT_SOUND := preload("res://dialogue/audio/next.wav")

var active := false
var dialogue: DialogueData
var index := -1
var typed := 0                             ## Letters of the line on screen.

var _text: Control
var _blip: AudioStreamPlayer
var _next: AudioStreamPlayer
var _player: CharacterBody3D
var _stand: Vector3
var _focus: Vector3
var _from: Transform3D
var _from_pitch := 0.0
var _settled := 0.0
var _leaving := false
var _wait := 0.0


func _ready() -> void:
	layer = 38
	_text = preload("res://dialogue/dialogue_text.gd").new()
	_text.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_text)
	_blip = _make_player()
	_next = _make_player()
	_next.stream = NEXT_SOUND
	_next.volume_db = -12.0


func _make_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = &"Dialogue"
	add_child(p)
	return p


func line() -> DialogueLine:
	return dialogue.lines[index] if active and index >= 0 and index < dialogue.lines.size() else null


func is_typed() -> bool:
	var l := line()
	return l != null and typed >= l.text.length()


## `stand` is where the player is led to, `focus` what the camera looks at (world space).
func start(data: DialogueData, player: CharacterBody3D, stand: Vector3, focus: Vector3) -> void:
	if active or data == null or data.lines.is_empty():
		return
	dialogue = data
	_player = player
	_stand = stand
	_focus = focus
	_from = player.global_transform
	_from_pitch = player.head.rotation.x
	_settled = 0.0
	_leaving = false
	player.held = true
	active = true
	index = -1
	_go_on()


func _unhandled_input(event: InputEvent) -> void:
	if not active or _leaving:
		return
	if event.is_action_pressed(ACTION) and not event.is_echo():
		get_viewport().set_input_as_handled()
		if is_typed():
			_next.play()
			_go_on()
		else:
			_show(line().text.length())


func _go_on() -> void:
	index += 1
	typed = 0
	_wait = 0.0
	if index >= dialogue.lines.size():
		_leaving = true
		_text.clear()
		finished.emit(dialogue)
		return
	_text.set_line(line().text)
	line_started.emit(line())


func _show(count: int) -> void:
	var before := is_typed()
	typed = count
	_text.shown = count
	if is_typed() and not before:
		line_typed.emit(line())


func _process(delta: float) -> void:
	if not active:
		return
	if not is_instance_valid(_player) or not _player.is_inside_tree():
		_end()                             # The level was left in the middle of it.
		return
	_move_camera(delta)
	if not _leaving and _settled > 0.5 and not is_typed():
		_type(delta)


func _type(delta: float) -> void:
	_wait -= delta
	var words: String = line().text
	while _wait <= 0.0 and not is_typed():
		var letter: String = words[typed]
		if letter != " " and typed % LETTERS_PER_BLIP == 0:
			_speak(line().speaker)
		_wait += 1.0 / LETTERS_PER_SECOND
		if PAUSES.has(letter) and typed + 1 < words.length() and words[typed + 1] == " ":
			_wait += float(PAUSES[letter])
		_show(typed + 1)


func _speak(speaker: StringName) -> void:
	if not VOICES.has(speaker):
		return
	var v: Array = VOICES[speaker]
	_blip.stream = v[0]
	_blip.volume_db = v[1]
	_blip.pitch_scale = randf_range(1.0 - float(v[2]), 1.0 + float(v[2]))
	_blip.play()


## In: to the place before the speaker, turned to him, closer. Out: only the field of view opens again.
func _move_camera(delta: float) -> void:
	_settled = move_toward(_settled, 0.0 if _leaving else 1.0, delta / SETTLE)
	var t := smoothstep(0.0, 1.0, _settled)
	_player.camera.fov = lerpf(_player.fov, TALK_FOV, t)
	if _leaving:
		if _settled <= 0.0:
			_end()
		return
	_player.global_position = _from.origin.lerp(Vector3(_stand.x, _from.origin.y, _stand.z), t)
	var way: Vector3 = _focus - _player.head.global_position
	var yaw := atan2(-way.x, -way.z)
	var pitch := atan2(way.y, Vector2(way.x, way.z).length())
	_player.global_rotation.y = lerp_angle(_from.basis.get_euler().y, yaw, t)
	_player.head.rotation.x = lerpf(_from_pitch, pitch, t)


func _end() -> void:
	active = false
	dialogue = null
	index = -1
	_text.clear()
	if is_instance_valid(_player):
		_player.held = false
	_player = null
