extends SceneTree
## Headless check: do traffic cars react to the player's car?
## The player's car is parked in the forward lane at offset STOP_AT; three traffic cars
## come up behind it at cruise speed, one passes in the other lane.
##   godot --headless --path . --fixed-fps 60 -s res://tests/traffic_player_test.gd
## With the environment variable TRAFFIC_GHOST=1 the cars run as far-away "ghosts".

const STOP_AT := 1700.0

var _f: int = 0
var _cars: Array[TrafficAI] = []
var _pcar: RigidBody3D
var _lane: TrafficLane
var _hints_existed: bool = false


func _initialize() -> void:
	_hints_existed = FileAccess.file_exists("user://hints.cfg")
	change_scene_to_file("res://scenes/ForestHighway.tscn")


func _physics_process(_d: float) -> bool:
	_f += 1
	var tm: Node = root.get_node("TrafficManager")
	if _f == 60:
		tm.set("active_traffic_count", 0)
		for c in (tm.get("active_cars") as Array).duplicate():
			tm.call("recycle", c)
		var lanes: Array = tm.get("lanes")
		_lane = lanes[0] as TrafficLane
		var xf: Transform3D = _lane.transform_at(STOP_AT)
		_pcar = current_scene.get_node("Car") as RigidBody3D
		_pcar.global_transform = Transform3D(xf.basis, xf.origin + Vector3.UP * 0.3)
		_pcar.linear_velocity = Vector3.ZERO
		var player := current_scene.get_node_or_null("Player") as Node3D
		player.global_position = xf.origin - xf.basis.x * 8.0 + Vector3.UP * 1.5
		var models: Array = tm.get("car_models")
		var scene: PackedScene = tm.get("car_scene")
		var specs := [[0, STOP_AT - 220.0, 0], [0, STOP_AT - 280.0, 2], [0, STOP_AT - 340.0, 1], [1, _lane.length - STOP_AT - 150.0, 3]]
		for s in specs:
			var car: TrafficAI = scene.instantiate()
			current_scene.add_child(car)
			car.apply_model(models[s[2]] as CarModel)
			car.place(lanes[s[0]] as TrafficLane, s[1], -1.0, OS.get_environment("TRAFFIC_GHOST") == "1")
			_cars.append(car)
	if _f > 60 and (_f - 60) % 120 == 0:
		var line := "t=%2.0f player_car_speed=%.1f" % [(_f - 60) / 60.0, _pcar.linear_velocity.length()]
		var p_off: float = _lane.closest_offset(_pcar.global_position)
		for car in _cars:
			var gap: String = ""
			if car.lane == _lane:
				gap = " gap_to_player=%.1f" % (p_off - 2.4 - car.lane_offset - car.half_length)
			line += "  | %s %s off=%.0f v=%.1f tgt=%.1f brk=%.2f%s" % [car.model.display_name.substr(0, 4), car.lane.name.right(3), car.lane_offset, car.forward_speed(), car.target_speed, car.braking, gap]
		print(line)
	if _f > 60 + 60 * 30:
		if not _hints_existed and FileAccess.file_exists("user://hints.cfg"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://hints.cfg"))
		quit()
	return false
