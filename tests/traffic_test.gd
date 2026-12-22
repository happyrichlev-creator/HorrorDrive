extends SceneTree
## Headless check of the traffic system on ForestHighway.
##   godot --headless --path . --fixed-fps 60 -s res://tests/traffic_test.gd
## Prints lane/car stats, checks wheels, speeds, spacing, flips and resets.

var _t: float = 0.0
var _frame: int = 0
var _phase: int = 0
var _hints_existed: bool = false
var _tm: Node
var _max_speed_seen: float = 0.0
var _min_gap_seen: float = INF
var _flips: int = 0
var _rpm_sign_ok: int = 0
var _rpm_sign_bad: int = 0
var _wheel_moved: bool = false


func _initialize() -> void:
	_hints_existed = FileAccess.file_exists("user://hints.cfg")
	change_scene_to_file("res://scenes/ForestHighway.tscn")


func _process(delta: float) -> bool:
	_t += delta
	_frame += 1
	_tm = root.get_node_or_null("TrafficManager")
	if paused:
		paused = false
	if _tm == null:
		return false
	var cars: Array = _tm.get("active_cars")
	for c in cars:
		var car := c as TrafficAI
		if car.mode == TrafficAI.Mode.PHYSICS:
			var v: float = car.forward_speed()
			_max_speed_seen = maxf(_max_speed_seen, v)
			if car.global_basis.y.y < 0.0:
				_flips += 1
			if v > 3.0:
				var rpm: float = car.wheels[2].get_rpm()
				if rpm > 0.0: _rpm_sign_ok += 1
				else: _rpm_sign_bad += 1
				if absf(car.wheels[0].position.y - car.model.wheel_positions[0].y) > 0.005:
					_wheel_moved = true
			if car.leader_gap < INF:
				_min_gap_seen = minf(_min_gap_seen, car.leader_gap)
	if _frame % 300 == 0:
		_report()
	if _phase == 0 and _t > 25.0:
		_phase = 1
		_move_player_to_middle()
	if _t > 60.0:
		_report()
		print("RESULT max_speed=%.1f m/s, min_gap=%.1f m, flipped_samples=%d, rpm_sign ok/bad=%d/%d, wheels_follow_suspension=%s" % [_max_speed_seen, _min_gap_seen, _flips, _rpm_sign_ok, _rpm_sign_bad, _wheel_moved])
		if not _hints_existed and FileAccess.file_exists("user://hints.cfg"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://hints.cfg"))
		quit()
	return false


func _report() -> void:
	var lanes: Array = _tm.get("lanes")
	var cars: Array = _tm.get("active_cars")
	var n_phys: int = 0
	var n_ghost: int = 0
	var n_aud: int = 0
	var speeds: Array[String] = []
	for c in cars:
		var car := c as TrafficAI
		if car.mode == TrafficAI.Mode.PHYSICS:
			n_phys += 1
			speeds.append("%s:%.0f/%.0f" % [car.model.display_name.substr(0, 4), car.forward_speed(), car.target_speed])
		elif car.mode == TrafficAI.Mode.GHOST:
			n_ghost += 1
		if car.get_node("Audio").call("is_audible"):
			n_aud += 1
	for c in cars:
		var car := c as TrafficAI
		if car.mode == TrafficAI.Mode.PHYSICS and absf(car.forward_speed()) < 0.5:
			var contacts: int = 0
			for w in car.wheels:
				if w.is_in_contact(): contacts += 1
			var names: Array[String] = []
			for b in car.get_colliding_bodies():
				names.append(String(b.name))
			print("   STOPPED %s lane=%s off=%.0f/%.0f up=%.2f contacts=%d leader_gap=%.1f target=%.1f lat=%.1f thr=%.2f brk=%.2f ef=%.0f touching=%s" % [
				car.name, car.lane.name, car.lane_offset, car.lane.length, car.global_basis.y.y, contacts, car.leader_gap, car.target_speed,
				car.global_position.distance_to(car.lane.position_at(car.lane_offset)), car.throttle, car.braking, car.engine_force, names])
			var space := car.get_world_3d().direct_space_state
			var q := PhysicsRayQueryParameters3D.create(car.global_position + Vector3.UP * 3.0, car.global_position + Vector3.DOWN * 3.0)
			q.exclude = [car.get_rid()]
			var h := space.intersect_ray(q)
			var road_y: float = (h.position as Vector3).y if not h.is_empty() else NAN
			var ws: Array[String] = []
			for w in car.wheels:
				var cb: Node = w.get_contact_body()
				var wq := PhysicsRayQueryParameters3D.create(w.global_position + Vector3.UP * 1.0, w.global_position + Vector3.DOWN * 1.0, car.collision_mask)
				var wex: Array[RID] = [car.get_rid()]
				var whits: Array[String] = []
				for k in 3:
					wq.exclude = wex
					var wh := space.intersect_ray(wq)
					if wh.is_empty():
						break
					var wc: Object = wh.collider
					whits.append("%s:%s@%.2f" % [wc.get_class() if wc else "null", String((wc as Node).name) if wc is Node else "?", (wh.position as Vector3).y - road_y])
					wex.append(wh.rid as RID)
				ws.append("%s c=%s y=%.2f on=%s rays=%s" % [w.name, w.is_in_contact(), w.global_position.y - road_y, cb.name if cb else "-", ",".join(whits)])
			print("      origin-road=%.2f freeze=%s sleeping=%s lin=%s phys_proc=%s tick=%d/%d pos=%s %s" % [car.global_position.y - road_y, car.freeze, car.sleeping, car.linear_velocity.snapped(Vector3.ONE * 0.01), car.is_physics_processing(), car.get("_think_count"), car.think_interval, car.global_position.snapped(Vector3.ONE * 0.1), " ".join(ws)])
	var cam := root.get_viewport().get_camera_3d()
	print("t=%.1f lanes=%d cars=%d phys=%d ghost=%d audible=%d cam=%s fps=%d  %s" % [_t, lanes.size(), cars.size(), n_phys, n_ghost, n_aud, cam.global_position.snapped(Vector3.ONE) if cam else Vector3.ZERO, Engine.get_frames_per_second(), " ".join(speeds)])


func _move_player_to_middle() -> void:
	var lanes: Array = _tm.get("lanes")
	var lane := lanes[0] as TrafficLane
	var xf: Transform3D = lane.transform_at(lane.length * 0.45)
	var player := current_scene.get_node_or_null("Player") as Node3D
	if player:
		player.global_position = xf.origin + xf.basis.x * -7.0 + Vector3.UP * 1.5
		print("moved player to ", player.global_position.snapped(Vector3.ONE), " lane length ", lane.length)
