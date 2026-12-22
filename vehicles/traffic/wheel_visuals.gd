class_name TrafficWheelVisuals
extends Node3D
## Moves the visible wheel meshes from the VehicleWheel3D state:
## - spin from VehicleWheel3D.get_rpm(),
## - steering angle from VehicleWheel3D.steering (front wheels),
## - suspension height from where VehicleBody3D placed the wheel this tick
##   (it compresses over bumps and under load, and droops when is_in_contact() is false).
## The meshes sit under their own pivots (not under the VehicleWheel3D), so
## TrafficManager can stop this animation for distant cars without touching physics.

## How quickly the visible wheel follows the suspension (per second).
@export var suspension_smoothing: float = 30.0
## Faster follow when the wheel is in the air, so it drops instead of floating.
@export var airborne_smoothing: float = 12.0

var _wheels: Array[VehicleWheel3D] = []
var _pivots: Array[Node3D] = []     # position + steering
var _spinners: Array[Node3D] = []   # rotation about the axle
var _spin: PackedFloat32Array = PackedFloat32Array()


## wheels: FL, FR, RL, RR. model_root: the instanced model (already in the tree).
func build(wheels: Array[VehicleWheel3D], model_root: Node3D, model: CarModel) -> void:
	_wheels = wheels
	_spin.resize(wheels.size())
	_spin.fill(0.0)
	for i in wheels.size():
		var pivot := Node3D.new()
		pivot.name = "Pivot_" + String(wheels[i].name)
		add_child(pivot)
		pivot.position = model.wheel_positions[i]
		var spinner := Node3D.new()
		spinner.name = "Spin"
		pivot.add_child(spinner)
		_pivots.append(pivot)
		_spinners.append(spinner)
	if model.wheel_scene != null:
		for i in wheels.size():
			var w: Node3D = model.wheel_scene.instantiate()
			_spinners[i].add_child(w)
			if i % 2 == 1:
				w.rotation.y = PI  # Right-hand wheels face outwards.
	elif model_root != null:
		_adopt_model_wheels(model_root, model)


## Moves the wheel meshes of the imported model under the nearest wheel pivot,
## re-centred on the axle so they spin in place.
func _adopt_model_wheels(model_root: Node3D, model: CarModel) -> void:
	var filter: String = model.wheel_mesh_filter.to_lower()
	for node in model_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or not String(mi.name).to_lower().contains(filter):
			continue
		var centre: Vector3 = mi.global_transform * mi.get_aabb().get_center()
		var best: int = 0
		var best_d: float = INF
		for i in _pivots.size():
			var d: float = _pivots[i].global_position.distance_squared_to(centre)
			if d < best_d:
				best_d = d
				best = i
		# Snap the pivot onto the mesh centre (measured data may be a few mm off).
		_pivots[best].global_position = centre
		mi.reparent(_spinners[best], true)


func _process(delta: float) -> void:
	if _wheels.is_empty():
		return
	for i in _wheels.size():
		var w: VehicleWheel3D = _wheels[i]
		var pivot: Node3D = _pivots[i]
		var grounded: bool = w.is_in_contact()
		var k: float = 1.0 - exp(-(suspension_smoothing if grounded else airborne_smoothing) * delta)
		# VehicleBody3D moves the wheel node along its suspension every physics tick.
		pivot.position.y = lerpf(pivot.position.y, w.position.y, k)
		pivot.rotation.y = w.steering
		_spin[i] = wrapf(_spin[i] + w.get_rpm() / 60.0 * TAU * delta, 0.0, TAU)
		_spinners[i].rotation.x = _spin[i]


## Turns the animation on or off (TrafficManager does this by distance).
func set_animated(on: bool) -> void:
	set_process(on)
