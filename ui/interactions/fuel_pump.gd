class_name FuelPump
extends Node
## A fuel dispenser the player can use when the car is parked next to it.
## Filling raises the car's real fuel level (DashboardController.fuel_level,
## which drives the fuel gauge), with the pump running while it fills.

const PUMP_SOUND := preload("res://ui/audio/sfx_fuel_pump.wav")
const DONE_SOUND := preload("res://ui/audio/sfx_fuel_done.wav")

@export var car_range: float = 6.5          ## Car centre to dispenser, metres.
@export var fill_rate: float = 0.12         ## Tank fraction per second.

var dispenser: Node3D
var _area: Interactable
var _sound: AudioStreamPlayer3D
var _car: Node3D
var _dash: Node
var _filling := false


func setup(p_dispenser: Node3D, bounds: AABB, car: Node3D) -> void:
	dispenser = p_dispenser
	_car = car
	_dash = car.get_node_or_null("DashboardController") if car else null
	_area = Interactable.new()
	_area.name = "Interaction"
	_area.kind = Interactable.Kind.REFUEL
	_area.max_distance = 2.6
	_area.available_check = _can_refuel
	_area.add_box(bounds.size + Vector3(0.1, 0.0, 0.1), bounds.get_center())
	_area.interacted.connect(func(_by: Node) -> void: _start())
	dispenser.add_child(_area)

	var pump := PUMP_SOUND.duplicate() as AudioStreamWAV
	pump.loop_mode = AudioStreamWAV.LOOP_FORWARD
	pump.loop_begin = 0
	pump.loop_end = pump.data.size() >> 1   # 16-bit mono: 2 bytes per frame.
	_sound = AudioStreamPlayer3D.new()
	_sound.stream = pump
	_sound.bus = &"SFX"
	_sound.unit_size = 3.0
	_sound.max_distance = 25.0
	_sound.volume_db = -10.0
	_sound.position = bounds.get_center()
	dispenser.add_child(_sound)


func _can_refuel() -> bool:
	if _filling or _dash == null or not is_instance_valid(_car):
		return false
	if bool(_car.get("driving")):
		return false
	if float(_dash.get("fuel_level")) > 0.97:
		return false
	var flat := _car.global_position - dispenser.global_position
	flat.y = 0.0
	return flat.length() <= car_range


func _start() -> void:
	_filling = true
	_area.busy_text = "REFUELING"
	_sound.play()


func _process(delta: float) -> void:
	if not _filling:
		return
	var level := float(_dash.get("fuel_level"))
	var flat := _car.global_position - dispenser.global_position
	flat.y = 0.0
	# Stop when full, or if the car is driven off / the player walks away.
	var player_far := true
	var cam := dispenser.get_viewport().get_camera_3d()
	if cam:
		player_far = cam.global_position.distance_to(dispenser.global_position) > 5.0
	if level >= 1.0 or flat.length() > car_range or bool(_car.get("driving")) or player_far:
		_stop()
		return
	_dash.set("fuel_level", minf(level + fill_rate * delta, 1.0))


func _stop() -> void:
	_filling = false
	_area.busy_text = ""
	_sound.stop()
	var done := AudioStreamPlayer3D.new()
	done.stream = DONE_SOUND
	done.bus = &"SFX"
	done.volume_db = -8.0
	done.position = _sound.position
	dispenser.add_child(done)
	done.play()
	done.finished.connect(done.queue_free)
