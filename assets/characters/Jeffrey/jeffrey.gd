class_name Jeffrey
extends Node3D
## The clerk of the Pine Ridge station. Alone he leans on the counter, tired; he straightens up when the
## player comes near. TALK (E) on him starts his conversation, once per playthrough; its lines say which
## animation goes with them (dialogue/jeffrey_station.tres). Afterwards his eyes follow the player out.

const TIRED := &"Idle_Tired_Adjusted"
const IDLE := &"Standing_Idle"
const TALKING := &"Talking"
const CHECKOUT := &"Checkout"
const BLEND := 0.45
const NOTICE := 4.5              ## The player this close is a customer, metres.
const LEAVE := 6.5               ## And gone beyond this.
const SHORTEST_GESTURE := 2.0    ## A gesture goes on this long even under a very short line.
const SPOT := Vector3(0.0, 0.0, 1.98)     ## Where the player stands to talk, in Jeffrey's space (he faces +Z).
const FOCUS := Vector3(0.0, 1.38, 0.0)    ## What the camera looks at.

@export var dialogue: DialogueData

@onready var anim: AnimationPlayer = $Model.find_children("*", "AnimationPlayer", true, false)[0]

var talk: Interactable

var _face: SkeletonModifier3D
var _sound: AudioStreamPlayer3D
var _player: Node3D
var _talking := false
var _seeing_off := false
var _gesture := 0.0
var _sound_in := -1.0


func _ready() -> void:
	for clip: StringName in [TIRED, IDLE, TALKING, CHECKOUT]:
		anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	var skeleton: Skeleton3D = $Model.find_children("*", "Skeleton3D", true, false)[0]
	for m: GeometryInstance3D in $Model.find_children("*", "MeshInstance3D", true, false):
		m.visibility_range_end = 45.0
	_face = preload("res://assets/characters/Jeffrey/face_control.gd").new()
	skeleton.add_child(_face)
	_face.setup(anim.get_animation(TALKING), (skeleton.global_basis.inverse() * global_basis.z).normalized())

	_sound = AudioStreamPlayer3D.new()
	_sound.bus = &"SFX"
	_sound.volume_db = -8.0
	_sound.position = Vector3(0.6, 1.2, 0.7)      # The till.
	add_child(_sound)

	talk = Interactable.new()
	talk.name = "Talk"
	talk.kind = Interactable.Kind.TALK
	talk.max_distance = 3.0
	talk.prompt_offset = Vector3(0.0, 1.22, 0.2)
	talk.add_box(Vector3(0.75, 1.0, 0.6), Vector3(0.0, 1.4, 0.0))
	talk.available_check = _can_talk
	talk.interacted.connect(_start)
	add_child(talk)
	DialogueRunner.line_started.connect(_on_line)
	DialogueRunner.line_typed.connect(_on_line_typed)
	DialogueRunner.finished.connect(_on_finished)
	_play(TIRED, 0.0)
	anim.seek(randf() * anim.current_animation_length, true)


## The player, if on the customers' side of the counter.
func _customer() -> CharacterBody3D:
	if not is_instance_valid(_player):
		_player = get_tree().current_scene.get_node_or_null("Player") as Node3D if get_tree().current_scene else null
	var cam := get_viewport().get_camera_3d()
	if _player == null or cam == null or not _player.is_ancestor_of(cam):
		return null                  # In the car, or a cutscene.
	return _player as CharacterBody3D


func _can_talk() -> bool:
	var p := _customer()
	return dialogue != null and not DialogueRunner.active and not SaveManager.story.has(dialogue.id) \
			and p != null and to_local(p.global_position).z > 1.4


func _start(_by: Node) -> void:
	_talking = true
	DialogueRunner.start(dialogue, _customer(), to_global(SPOT), to_global(FOCUS))


func _play(clip: StringName, blend := BLEND, from := -1.0) -> void:
	if anim.current_animation == clip and from < 0.0:
		return
	anim.play(clip, blend)
	if from >= 0.0:
		anim.seek(from)


func _on_line(line: DialogueLine) -> void:
	if not _talking:
		return
	_face.look_wanted = line.look
	_face.speaking = line.speaker == &"jeffrey"
	_gesture = SHORTEST_GESTURE
	_sound_in = line.sound_delay if line.sound else -1.0
	if line.clip == &"":
		_play(IDLE)
	elif not (line.keep_clip and anim.current_animation == line.clip):
		_play(line.clip, BLEND, line.clip_start)


func _on_line_typed(_line: DialogueLine) -> void:
	if _talking:
		_face.speaking = false


func _on_finished(data: DialogueData) -> void:
	if not _talking:
		return
	_talking = false
	_seeing_off = true
	_face.speaking = false
	_face.look_wanted = 1.0
	_play(IDLE, 0.6)
	SaveManager.story[data.id] = true


func _process(delta: float) -> void:
	var p := _customer()
	if p:
		_face.look_at_point = p.global_position + Vector3.UP * 1.6
	if _talking:
		if not DialogueRunner.active:        # Broken off.
			_talking = false
			return
		var line := DialogueRunner.line()
		_gesture -= delta
		if line and not line.keep_clip and DialogueRunner.is_typed() and _gesture <= 0.0:
			_play(IDLE, 0.7)
		if _sound_in >= 0.0 and line:
			_sound_in -= delta
			if _sound_in < 0.0:
				_sound.stream = line.sound
				_sound.play()
		return
	var away := INF if p == null else global_position.distance_to(p.global_position)
	if _seeing_off:
		# Until the player is through the door, which is 5 m along the counter's front.
		if away < LEAVE + 2.0:
			return
		_seeing_off = false
	if away < NOTICE:
		_face.look_wanted = 0.8
		_play(IDLE, 0.9)
	elif away > LEAVE:
		_face.look_wanted = 0.0
		_play(TIRED, 1.2)
