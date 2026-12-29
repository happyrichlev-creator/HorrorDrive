class_name FuelStop
extends Node
## Story beat, once per playthrough: the first time the player drives onto the
## station's forecourt the picture fades out and the car stands at the pump to the
## right of the shop's entrance, its fuel door facing the dispenser
## (car_controller.gd: stop_at_pump). SaveManager.story remembers that it happened;
## after that the player parks and fills up on their own.

const DONE := "fuel_stop_done"          ## Keys in SaveManager.story.
const PENDING := "fuel_stop_pending"    ## Stopped there but not filled up yet: the car stays locked.

const PUMP := "Dispenser_001"           ## Right of the entrance as seen from the forecourt.
const LANE := 2.25                      ## From the middle of the pump to the middle of the car, on the display side.
## The forecourt, site space (x, z). A car length's nose ahead of the apron, so it starts as the bumper crosses the edge.
const FORECOURT := Rect2(-17.0, -4.0, 34.0, 13.7)

var pump: FuelPump
var car: Node3D

@onready var _save: Node = get_node("/root/SaveManager")
var _site: Node3D
var _armed := false                     ## Set once the car has been seen off the forecourt.


func setup(site: Node3D, p_pump: FuelPump, p_car: Node3D) -> void:
	_site = site
	pump = p_pump
	car = p_car


func _ready() -> void:
	if _save.story.get(PENDING, false):
		car.set("fuel_locked", true)


func _physics_process(_delta: float) -> void:
	if _save.story.get(DONE, false):
		set_physics_process(false)
		return
	if not is_instance_valid(car):
		return
	var p := _site.global_transform.affine_inverse() * car.global_position
	if not FORECOURT.has_point(Vector2(p.x, p.z)) or absf(p.y) > 4.0:
		_armed = true
		return
	if not _armed or not bool(car.get("driving")) or bool(car.get("_busy")) or bool(car.get("crashed")):
		return
	if pump.tank_level() > FuelPump.FULL:
		return
	_save.story[DONE] = true
	_save.story[PENDING] = true
	await car.call("stop_at_pump", marks(), pump.dispenser.global_transform * Vector3(0.67, 0.8, 0.0))
	if not bool(car.get("fuel_locked")):
		_save.story.erase(PENDING)      # There was no room to get out.


## Parallel to the island, the fuel door (left rear wing) level with the middle of the pump.
func marks() -> Transform3D:
	var d := pump.dispenser.global_transform.orthonormalized()
	var b := Basis(-d.basis.z, d.basis.y, d.basis.x)       # The car's left looks at the pump, its nose along +x.
	return Transform3D(b, d * Vector3(-FuelDoor.FILLER.z, 0.0, LANE))