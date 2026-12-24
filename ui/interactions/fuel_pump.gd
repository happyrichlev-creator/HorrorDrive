class_name FuelPump
extends Node
## A fuel dispenser. The car's fuel door (vehicles/car/fuel_door.gd) takes the
## nozzle from it and starts the pump. Filling raises the car's real fuel level
## (DashboardController.fuel_level, which drives the fuel gauge) with the pump
## running; the player is free to walk around meanwhile.

const PUMP_SOUND := preload("res://ui/audio/sfx_fuel_pump.wav")
const DONE_SOUND := preload("res://ui/audio/sfx_fuel_done.wav")
const REGISTER_SOUND := preload("res://ui/audio/sfx_cash_register.wav")
const PumpDisplay := preload("res://ui/interactions/pump_display.gd")
const TANK_GALLONS := 20.0                  ## 76 litres, about right for a full-size V8 sedan.
const PRICE := 1.249                        ## Dollars a gallon, as on the price pylon.

signal filled                               ## The pump stopped: the tank is full.

@export var car_range: float = 6.5          ## Car centre to dispenser, metres.
@export var fill_time: float = 60.0         ## Seconds to fill up, whatever was left in the tank.

var dispenser: Node3D
var _area: Interactable
var _sound: AudioStreamPlayer3D
var _car: Node3D
var _dash: Node
var _filling := false
var _rate := 0.0
var _start_level := 0.0
var _display: PumpDisplay
var _taken: Array[Node3D] = []


func setup(p_dispenser: Node3D, bounds: AABB, car: Node3D) -> void:
	dispenser = p_dispenser
	_car = car
	_dash = car.get_node_or_null("DashboardController") if car else null
	# Nothing to press on the pump itself; it only shows REFUELING while it runs.
	_area = Interactable.new()
	_area.name = "Interaction"
	_area.kind = Interactable.Kind.REFUEL
	_area.max_distance = 2.6
	_area.available_check = func() -> bool: return false
	_area.add_box(bounds.size + Vector3(0.1, 0.0, 0.1), bounds.get_center())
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

	_display = PumpDisplay.new()
	_display.name = "Display"
	dispenser.add_child(_display)


func tank_level() -> float:
	return float(_dash.get("fuel_level")) if _dash else 1.0


## Can the car, where it stands now, be filled from this pump?
func can_serve() -> bool:
	if _filling or _dash == null or not is_instance_valid(_car) or bool(_car.get("driving")):
		return false
	return tank_level() <= 0.97 and distance_to_car() <= car_range


func distance_to_car() -> float:
	var flat := _car.global_position - dispenser.global_position
	flat.y = 0.0
	return flat.length()


## Lifts the nozzle nearest to `to` off the pump. Returns its mesh, its place on
## the pump and where the hose leaves the cabinet (world space).
func take_nozzle(to: Vector3) -> Dictionary:
	var best: MeshInstance3D
	for c in dispenser.get_children():
		if c is MeshInstance3D and String(c.name).begins_with("Nozzle"):
			if best == null or c.global_position.distance_to(to) < best.global_position.distance_to(to):
				best = c
	if best == null:
		return {}
	_taken = [best]
	var hose := dispenser.get_node_or_null(String(best.name).replace("Nozzle", "FuelHose")) as Node3D
	if hose:
		_taken.append(hose)
	for n in _taken:
		n.visible = false
	var side := signf(best.position.x)
	return {"mesh": best.mesh, "home": best.global_transform, "side": side,
		"socket": dispenser.global_transform * Vector3(side * 0.5, 0.69, 0.08)}


func return_nozzle() -> void:
	for n in _taken:
		if is_instance_valid(n):
			n.visible = true
	_taken.clear()


func start() -> void:
	_filling = true
	_start_level = tank_level()
	_display.show_figures(0.0, 0.0)
	_display.glow(true, 0.6)
	_rate = (1.0 - tank_level()) / maxf(fill_time, 0.1)
	_area.busy_text = "REFUELING"
	_sound.play()


func _process(delta: float) -> void:
	if not _filling:
		return
	var level := minf(tank_level() + _rate * delta, 1.0)
	_dash.set("fuel_level", level)
	var gallons := (level - _start_level) * TANK_GALLONS
	_display.show_figures(gallons * PRICE, gallons)
	if level >= 0.9999:
		_dash.set("fuel_level", 1.0)
		_stop()


func _stop() -> void:
	_filling = false
	_area.busy_text = ""
	_sound.stop()
	_play(DONE_SOUND, -8.0, 10.0)
	filled.emit()
	# What there is to pay stays on the display, lit for a while longer.
	await get_tree().create_timer(0.35, false).timeout
	_play(REGISTER_SOUND, -4.0, 14.0)
	await get_tree().create_timer(25.0, false).timeout
	if not _filling:
		_display.glow(false, 3.0)


func _play(stream: AudioStream, db: float, carry: float) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.bus = &"SFX"
	p.volume_db = db
	p.unit_size = carry
	p.position = _sound.position
	dispenser.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
