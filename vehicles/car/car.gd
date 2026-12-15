@tool
extends StaticBody3D
## Reusable car: model parts, pivots, lights and collisions. No driving yet.
## Car faces +Z, origin is on the ground at the centre of the car.

@export var headlights_on: bool = true:
	set(value):
		headlights_on = value
		_update_lights()
@export var tail_lights_on: bool = true:
	set(value):
		tail_lights_on = value
		_update_lights()
@export var reverse_lights_on: bool = false:
	set(value):
		reverse_lights_on = value
		_update_lights()
## Steering wheel turn in degrees, for previewing the pivot.
@export_range(-450.0, 450.0, 1.0) var steering_wheel_angle: float = 0.0:
	set(value):
		steering_wheel_angle = value
		if is_node_ready():
			$Interior/SteeringWheel/SteeringWheelMesh.rotation.z = deg_to_rad(value)


func _ready() -> void:
	_update_lights()


func _update_lights() -> void:
	if not is_node_ready():
		return
	for side in ["L", "R"]:
		get_node("Lights/Headlight" + side).visible = headlights_on
		get_node("Lights/TailLight" + side).visible = tail_lights_on
		get_node("Lights/ReverseLight" + side).visible = reverse_lights_on
