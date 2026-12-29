class_name FuelPump
extends Node
## A fuel dispenser: two nozzles on hooks (FuelNozzle), the grade buttons under the
## display and the filling itself. With the nozzle in the car a button starts the
## pump; it raises the car's real fuel level (DashboardController.fuel_level, which
## drives the fuel gauge) until the tank is full. The player is free to walk around
## meanwhile.

const PUMP_SOUND := preload("res://ui/audio/sfx_fuel_pump.wav")
const DONE_SOUND := preload("res://ui/audio/sfx_fuel_done.wav")
const REGISTER_SOUND := preload("res://ui/audio/sfx_cash_register.wav")
const PumpDisplay := preload("res://ui/interactions/pump_display.gd")
const TANK_GALLONS := 20.0                  ## 76 litres, about right for a full-size V8 sedan.
const PRICE := 1.249                        ## Dollars a gallon, as on the price pylon.
const FULL := 0.97                          ## Nothing to fill above this level.
## The three grade buttons as modelled: middles, dispenser space, and the size of a key.
const BUTTONS := [Vector3(-0.2475, 0.546, 0.268), Vector3(0.0, 0.546, 0.268), Vector3(0.2475, 0.546, 0.268)]
const BUTTON_SIZE := Vector3(0.082, 0.026, 0.02)

signal filled                               ## The pump stopped: the tank is full.

@export var car_range: float = 6.5          ## Car centre to dispenser, metres.
@export var fill_time: float = 30.0         ## Seconds to fill up, whatever was left in the tank.

var dispenser: Node3D
var fuel_door: FuelDoor
var nozzles: Array[FuelNozzle] = []
var _sound: AudioStreamPlayer3D
var _car: Node3D
var _dash: Node
var _filling := false
var _rate := 0.0
var _start_level := 0.0
var _display: PumpDisplay
var _lamp: MeshInstance3D                   # Lights up the button that was pressed.


func setup(p_dispenser: Node3D, bounds: AABB, car: Node3D) -> void:
	dispenser = p_dispenser
	_car = car
	_dash = car.get_node_or_null("DashboardController") if car else null
	fuel_door = car.get_node_or_null("FuelDoor") as FuelDoor if car else null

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

	if fuel_door == null:
		return
	for c in dispenser.get_children():
		if c is MeshInstance3D and String(c.name).begins_with("Nozzle"):
			var n := FuelNozzle.new()
			n.name = "Working" + String(c.name)
			dispenser.add_child(n)
			n.setup(self, c, dispenser.get_node_or_null(String(c.name).replace("Nozzle", "FuelHose")) as MeshInstance3D)
			nozzles.append(n)
	_setup_buttons()


func _setup_buttons() -> void:
	for i in BUTTONS.size():
		var area := Interactable.new()
		area.name = "Button%d" % i
		area.custom_text = "START PUMP"
		area.max_distance = 2.2
		area.available_check = ready_to_start
		area.add_box(Vector3(0.22, 0.15, 0.06), BUTTONS[i] + Vector3(0.0, 0.01, 0.01))
		area.interacted.connect(func(_by: Node) -> void: _press(i))
		dispenser.add_child(area)
	var box := BoxMesh.new()
	box.size = BUTTON_SIZE
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.72, 0.35)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.62, 0.2)
	m.emission_energy_multiplier = 1.4
	_lamp = MeshInstance3D.new()
	_lamp.name = "ButtonLamp"
	_lamp.mesh = box
	_lamp.material_override = m
	_lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lamp.visible = false
	dispenser.add_child(_lamp)


func tank_level() -> float:
	return float(_dash.get("fuel_level")) if _dash else 1.0


func is_filling() -> bool:
	return _filling


## Can a nozzle be taken for the car, where it stands now? One at a time.
func can_serve() -> bool:
	if _filling or _dash == null or fuel_door == null or fuel_door.nozzle != null or not is_instance_valid(_car):
		return false
	if bool(_car.get("driving")) or bool(_car.get("_busy")):
		return false
	return tank_level() <= FULL and distance_to_car() <= car_range


func distance_to_car() -> float:
	var flat := _car.global_position - dispenser.global_position
	flat.y = 0.0
	return flat.length()


## One of this pump's nozzles is in the car, which still has room in the tank.
func ready_to_start() -> bool:
	if _filling or tank_level() > FULL:
		return false
	return nozzles.any(func(n: FuelNozzle) -> bool: return n.state == FuelNozzle.State.IN_CAR and not n.moving)


func _press(button: int) -> void:
	if not ready_to_start():
		return
	_play(DONE_SOUND, -12.0, 4.0)
	_lamp.position = BUTTONS[button] + Vector3(0.0, 0.0, 0.004)
	_lamp.visible = true
	create_tween().tween_property(_lamp, "position:z", _lamp.position.z - 0.003, 0.08)
	start()


func start() -> void:
	_filling = true
	_start_level = tank_level()
	_display.show_figures(0.0, 0.0)
	_display.glow(true, 0.6)
	_rate = (1.0 - tank_level()) / maxf(fill_time, 0.1)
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
	_lamp.visible = false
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
