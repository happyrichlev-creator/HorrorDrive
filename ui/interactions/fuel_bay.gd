class_name FuelBay
extends Area3D
## A lane next to a fuel dispenser. Driving into it with room in the tank hands
## the car over: it brakes, lines itself up with the pump and lets the driver out
## (car_controller.gd: park_for_refuel). Works for either direction of travel.

const SIZE := Vector3(6.4, 2.4, 3.3)      ## The car is 1.8 x 5 m.
const MAX_SPEED := 45.0 / 3.6             ## Faster than this is just passing through.
const FULL := 0.97

var pump: FuelPump
var car: Node3D
var slot := Vector3.ZERO                  ## Where the car's centre goes, before the offset below.
var nose_offset := 1.2                    ## The car stops this far past the pump: the fuel door is at its tail.
var limit := Vector2(-INF, INF)           ## Range for the car's centre along the lane (site space).

var _site: Node3D
var _armed := false                       ## Set once the car has been seen outside the lane.
var _frames := 0


## `lane`: centre of the lane beside the pump, in the site's space. Lanes run along x.
func setup(site: Node3D, p_pump: FuelPump, p_car: Node3D, lane: Vector3, p_limit: Vector2) -> void:
	_site = site
	pump = p_pump
	car = p_car
	slot = lane
	limit = p_limit
	monitorable = false
	collision_layer = 0
	collision_mask = (car as CollisionObject3D).collision_layer
	var box := BoxShape3D.new()
	box.size = SIZE
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.position.y = SIZE.y * 0.5
	add_child(cs)
	position = lane


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(car):
		return
	_frames += 1
	if _frames < 5:
		return                            # Overlaps are not known yet.
	if not overlaps_body(car):
		_armed = true
		return
	if not _armed or not bool(car.get("driving")) or bool(car.get("_busy")) or bool(car.get("crashed")) or bool(car.get("fuel_locked")):
		return
	if pump.tank_level() > FULL or (car as RigidBody3D).linear_velocity.length() > MAX_SPEED:
		return
	_armed = false
	car.call("park_for_refuel", parked_transform())


## The marks: parallel to the island, facing the way the car already points.
func parked_transform() -> Transform3D:
	var along := _site.global_basis.x.normalized()
	var s := 1.0 if car.global_basis.z.dot(along) >= 0.0 else -1.0
	var p := slot
	p.x = clampf(p.x + nose_offset * s, limit.x, limit.y)
	return Transform3D(Basis.looking_at(-along * s, Vector3.UP), _site.global_transform * p)   # The car faces +Z.
