extends Node
## Car lighting: headlights on a key (L), automatic brake and reverse lights,
## glowing lamp meshes. Works on the lights already in Car.tscn (Lights/...),
## so the model file stays untouched. All intensities are in the Inspector.
## Tail lights glow with the headlights; brake lights flare whenever the
## driver presses the brake; reverse lights come on in reverse with the engine running.

@export var car: RigidBody3D
@export var headlight_key: Key = KEY_L
@export var headlights_start_on: bool = false

@export_group("Light intensity")
@export var headlight_energy: float = 3.0
@export var headlight_range: float = 40.0
@export var tail_energy: float = 0.6          ## Tail lights with the headlights on.
@export var brake_energy: float = 2.5         ## Tail lights while braking.
@export var reverse_energy: float = 1.5

@export_group("Lamp glow (emission)")
@export var headlamp_emission: float = 4.0
@export var tail_lamp_emission: float = 1.0
@export var brake_lamp_emission: float = 5.0
@export var reverse_lamp_emission: float = 4.0
@export var head_color := Color(1.0, 0.93, 0.8)
@export var brake_color := Color(1.0, 0.06, 0.03)
@export var reverse_color := Color(1.0, 1.0, 0.95)

@export_group("Sound")
@export var switch_sound: AudioStream         ## Optional click for the light switch.
@export var switch_volume_db: float = -6.0

var headlights := false
var _model: Node3D
var _head_mat: StandardMaterial3D
var _tail_mat: StandardMaterial3D
var _brake_mat: StandardMaterial3D
var _reverse_mat: StandardMaterial3D
var _click: AudioStreamPlayer


func _ready() -> void:
	if car == null:
		car = get_parent() as RigidBody3D
	if not ("ignition_on" in car):
		push_error("%s: '%s' has no car_controller.gd script (check the Car node's Script in the map scene)." % [name, car.name if car else "null"])
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	_model = car.get_node("Car")
	_head_mat = _glow_material("Lights/HeadlightLamps", head_color)
	_tail_mat = _glow_material("Lights/TaillightGlass", brake_color)
	_brake_mat = _glow_material("Lights/BrakeLamps", brake_color)
	_reverse_mat = _glow_material("Lights/ReverseLamps", reverse_color)
	_click = AudioStreamPlayer.new()
	_click.volume_db = switch_volume_db
	add_child(_click)
	headlights = headlights_start_on
	_apply()


## Gives a lamp mesh its own emissive material (a copy of its own if it has one).
func _glow_material(path: String, color: Color) -> StandardMaterial3D:
	var mi := _model.get_node_or_null(path) as MeshInstance3D
	if mi == null or mi.mesh == null:
		return null
	var src := mi.get_active_material(0)
	var mat: StandardMaterial3D
	if src is StandardMaterial3D:
		mat = src.duplicate() as StandardMaterial3D
	else:
		mat = StandardMaterial3D.new()
		mat.albedo_color = color.darkened(0.6)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.0
	for i in mi.mesh.get_surface_count():
		mi.set_surface_override_material(i, mat)
	return mat


func _unhandled_input(event: InputEvent) -> void:
	if not car.driving:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == headlight_key:
		headlights = not headlights
		if switch_sound:
			_click.stream = switch_sound
			_click.volume_db = switch_volume_db
			_click.play()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	_apply()


func _apply() -> void:
	var braking: bool = car.brake_pedal
	var reversing: bool = car.driving and car.ignition_on and car.gear < 0

	_model.headlights_on = headlights
	_model.tail_lights_on = headlights or braking
	_model.reverse_lights_on = reversing
	for side in ["L", "R"]:
		var head := _model.get_node("Lights/Headlight" + side) as SpotLight3D
		head.light_energy = headlight_energy
		head.spot_range = headlight_range
		var tail := _model.get_node("Lights/TailLight" + side) as OmniLight3D
		tail.light_energy = brake_energy if braking else tail_energy
		var rev := _model.get_node("Lights/ReverseLight" + side) as OmniLight3D
		rev.light_energy = reverse_energy

	_set_glow(_head_mat, headlamp_emission if headlights else 0.0)
	_set_glow(_tail_mat, tail_lamp_emission if headlights else 0.0)
	_set_glow(_brake_mat, brake_lamp_emission if braking else (tail_lamp_emission if headlights else 0.0))
	_set_glow(_reverse_mat, reverse_lamp_emission if reversing else 0.0)


func _set_glow(mat: StandardMaterial3D, energy: float) -> void:
	if mat and mat.emission_energy_multiplier != energy:
		mat.emission_energy_multiplier = energy
