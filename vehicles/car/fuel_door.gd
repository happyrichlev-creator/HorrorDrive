class_name FuelDoor
extends Node3D
## The fuel door on the car's left rear wing. With a nozzle in the hand the player
## opens it, puts the nozzle in, and takes it out again once the pump has stopped.
## The nozzle and its hose are FuelNozzle's, the filling is FuelPump's.
## Sits at the car's origin. LevelInteractions hands it the pumps of the level.

const OPEN_ANGLE := -1.85                              ## Swings out, hinged at its front edge.
const FILLER := Vector3(0.806, 0.688, -1.92)           ## Middle of the filler, car space.

var pumps: Array[FuelPump] = []
var nozzle: FuelNozzle                                 ## The nozzle that is off its hook, if any.

@onready var _hinge: MeshInstance3D = $Hinge
@onready var _cap: Node3D = $Cap
@onready var _neck: Node3D = $Neck
@onready var _car: Node3D = get_parent_node_3d()
@onready var _save: Node = get_node("/root/SaveManager")

var _door: HingedDoor
var _area: Interactable


func _ready() -> void:
	_cap.visible = false                               # Behind the flap.
	_neck.visible = false
	_door = HingedDoor.new()
	_door.name = "Flap"
	_door.swing_time = 0.35
	_door.sound_db = -18.0
	_door.sound_pitch = 1.9
	_door.can_be_blocked = false                       # It lies against the car's own hull.
	add_child(_door)
	_door.setup(_hinge, _hinge.get_aabb(), false, OPEN_ANGLE)
	_door.set_interactive(false)                       # Opened from here, not by hand.

	_area = Interactable.new()
	_area.name = "Interaction"
	_area.max_distance = 2.2
	_area.enabled = false
	# Stands proud of the car's hull, whose own prompt covers the rest of the body.
	_area.add_box(Vector3(0.3, 0.24, 0.26), FILLER + Vector3(0.09, 0.0, 0.0))
	_area.interacted.connect(_on_used)
	add_child(_area)


## What E does at the fuel door right now; empty = nothing.
func _action() -> String:
	if nozzle == null or nozzle.moving or not _door._can_toggle():
		return ""
	if nozzle.state == FuelNozzle.State.IN_CAR:
		return "TAKE OUT NOZZLE"
	if nozzle.state != FuelNozzle.State.HELD or nozzle.pump.tank_level() > FuelPump.FULL:
		return ""
	return "INSERT NOZZLE" if _door.is_open else "OPEN FUEL DOOR"


func _physics_process(_delta: float) -> void:
	var text := _action()
	_area.enabled = text != ""
	_area.custom_text = text
	_area.busy_text = ""
	if text == "TAKE OUT NOZZLE" and nozzle.pump.is_filling():
		_area.busy_text = "REFUELING"
	elif text == "INSERT NOZZLE" and not nozzle.reaches(inserted(0.0).origin):
		_area.busy_text = "HOSE TOO SHORT"


func _on_used(by: Node) -> void:
	match _action():
		"OPEN FUEL DOOR":
			_open_flap()
		"INSERT NOZZLE":
			if nozzle.reaches(inserted(0.0).origin):
				nozzle.insert(inserted)
		"TAKE OUT NOZZLE":
			if not nozzle.pump.is_filling():
				_take_out(by as CharacterBody3D)


func _take_out(by: CharacterBody3D) -> void:
	await nozzle.pull_out(by, inserted)
	if nozzle and nozzle.pump.tank_level() > FuelPump.FULL:
		_shut_flap()


## The cap comes off as the flap opens.
func _open_flap() -> void:
	_cap.visible = true
	_neck.visible = true
	_door.toggle()
	await get_tree().create_timer(0.42, false).timeout
	_cap.visible = false


func _shut_flap() -> void:
	if not _door.is_open:
		return
	_cap.visible = true
	_door.toggle()
	await get_tree().create_timer(0.3, false).timeout
	if not _door.is_open:
		_cap.visible = false
		_neck.visible = false


## Nobody drives off with the nozzle in the car.
func nozzle_taken(n: FuelNozzle) -> void:
	nozzle = n
	_car.set("fuel_locked", true)


func nozzle_hung() -> void:
	if nozzle.pump.tank_level() > FuelPump.FULL:
		_save.story.erase(FuelStop.PENDING)
	nozzle = null
	_shut_flap()
	_car.set("fuel_locked", bool(_save.story.get(FuelStop.PENDING, false)))


## The nozzle in the filler (world space), `out` metres short of all the way in.
func inserted(out: float) -> Transform3D:
	var b := nozzle.aim(Vector3(-cos(0.52), -sin(0.52), 0.0), Vector3.UP)
	var at := FILLER + Vector3(-0.045 + out, out * 0.15, 0.0) - b * nozzle.tip()
	return global_transform * Transform3D(b, at)