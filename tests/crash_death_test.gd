extends SceneTree
## Crash cutscene test on ForestHighway. Cases (after --):
##   --case=headon   player 90 km/h into an oncoming traffic car
##   --case=rear     player 110 km/h into a slow car in the same lane
##   --case=slow     player 40 km/h into a parked car: must NOT start the cutscene
##   --case=tree     player 70 km/h into a tree
##   --case=drive    3 km of plain road at up to 120 km/h: must NOT start the cutscene
##   --case=restart  headon, then presses the restart button
##   --case=footkill  on foot, a car at 60 km/h: thrown and killed
##   --case=footknock on foot, a car at 22 km/h: falls and gets up
##   --case=footslow  on foot, a car at 8 km/h: nothing happens
##   --case=pause    ESC in mid-cutscene freezes it
##   --out=<folder> saves screenshots (windowed run only)
## The player's save / settings / hints files are the caller's to back up.

const AT := 1700.0
const SHOTS := [0.06, 0.16, 0.5, 0.9, 1.25, 1.45, 2.0, 3.5, 7.0, 11.0, 13.5, 15.3, 17.0, 20.3]

var _case := "headon"
var _out := ""
var _f := 0
var _car: RigidBody3D
var _cut: Node
var _other: TrafficAI
var _lane: TrafficLane
var _t := -1.0
var _shot := 0
var _start := Vector3.ZERO
var _off := 0.0
var _speed_at_crash := 0.0
var _old_scene: Node
var _pressed := false
var _keep_pause := false
var _pause_t := 0.0
var _hist: Array[Array] = []
var _pause_grow := -1.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--case="):
			_case = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			_out = a.get_slice("=", 1)
	change_scene_to_file("res://scenes/ForestHighway.tscn")


func _physics_process(delta: float) -> bool:
	_f += 1
	var pm: Node = root.get_node("PauseMenu")
	if bool(pm.get("is_open")) and not _keep_pause:   # Focus loss pauses the game.
		pm.set("is_open", false)
		pm.set("visible", false)
		paused = false
	if _f == 90:
		_setup()
	if _f < 91:
		return false
	if _case == "footknock" or _case == "footslow":
		return _knock(delta)
	if _case == "drive":
		return _drive()
	if _case == "restart" and _pressed:
		if current_scene != null and current_scene != _old_scene and not bool(root.get_node("SceneTransition").get("busy")):
			var c := current_scene.get_node("Car")
			_result(not bool(c.get("crashed")) and bool(root.get_node("VehicleHUD").get("visible")),
				"new scene, SFX bus %.1f dB, mouse mode %d" % [AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX")), Input.mouse_mode])
			return true
		return false
	var phase: int = _cut.get("phase")
	if phase == 0:
		if not is_instance_valid(_other) or _case == "tree" or _case == "slow":
			_car.linear_velocity = _car.linear_velocity.slide(Vector3.UP).limit_length(60.0) + Vector3.UP * _car.linear_velocity.y
		_speed_at_crash = _car.linear_velocity.length()
		if _f > 90 + 360:
			_result(_case == "slow", "no cutscene, distance to the other body %.1f m" % _car.global_position.distance_to(_other.global_position if _other else _start))
			return true
		return false
	if _t < 0.0:
		_t = 0.0
		_start = _car.global_position
		print("CRASH at %.1f km/h" % (_speed_at_crash * 3.6))
	_t += delta
	if _case == "pause" and _t > 5.0:
		return _check_pause(pm)
	var cam: Camera3D = _cut.get_node("CrashCamera")
	if _shot < SHOTS.size() and _t >= SHOTS[_shot]:
		print("t=%5.2f phase=%d cam_to_car=%5.2f cam_above_landing=%5.2f car_moved=%5.2f car_v=%4.1f current=%s" % [_t, phase,
			cam.global_position.distance_to(_other.global_position if _case == "footkill" else _car.global_position),
			cam.global_position.y - (_cut.get_node("Landing") as Node3D).global_position.y,
			_car.global_position.distance_to(_start), _car.linear_velocity.length(), cam.current])
		if _out != "":
			_save("%s/%s_%05.2f.png" % [_out, _case, SHOTS[_shot]])
		_shot += 1
	if _t > 21.0:
		if _case == "restart" and not _pressed:
			_pressed = true
			_old_scene = current_scene
			(_cut.get("restart_button") as Button).pressed.emit()
			return false
		var other_v := _other.linear_velocity.length() if is_instance_valid(_other) else 0.0
		_result(_case != "slow" and phase == 4 and (_cut.get("screen") as Control).visible, "death screen shown, other car speed %.2f" % other_v)
		return true
	return false


## Pauses for 2 s in mid-cutscene: nothing may move on.
func _check_pause(pm: Node) -> bool:
	var mat := (_cut.get_node("Landing/BloodPool") as MeshInstance3D).material_override as ShaderMaterial
	if not paused:
		if _pause_grow < 0.0:
			_pause_grow = float(mat.get_shader_parameter("grow"))
			var ev := InputEventAction.new()
			ev.action = "ui_cancel"
			ev.pressed = true
			root.push_input(ev)
			_keep_pause = true
		return false
	_pause_t += 1.0 / 60.0
	if _pause_t > 2.0:
		var now := float(mat.get_shader_parameter("grow"))
		_result(bool(pm.get("is_open")) and absf(now - _pause_grow) < 0.02, "paused by ESC, pool %.3f -> %.3f" % [_pause_grow, now])
		return true
	return false


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)


func _result(ok: bool, text: String) -> void:
	print("RESULT %s %s: %s" % [_case, "PASS" if ok else "FAIL", text])
	quit(0 if ok else 1)


func _setup() -> void:
	var tm: Node = root.get_node("TrafficManager")
	tm.set("active_traffic_count", 0)
	for c in (tm.get("active_cars") as Array).duplicate():
		tm.call("recycle", c)
	var lanes: Array = tm.get("lanes")
	_lane = lanes[0] as TrafficLane
	_car = current_scene.get_node("Car") as RigidBody3D
	_cut = current_scene.get_node("DeathCutscene")
	if _case.begins_with("foot"):
		_on_foot(tm, lanes)
		return
	# Sit the player in without the door fade.
	var p := current_scene.get_node("Player") as CharacterBody3D
	_car.set("_player", p)
	_car.call("_set_player_active", false)
	(_car.get("_camera") as Camera3D).position = _car.get("camera_offset")
	_car.set("_pitch_target", deg_to_rad(-9.0))
	(_car.get("_camera") as Camera3D).make_current()
	_car.set("driving", true)
	_car.set("ignition_on", true)
	var models: Array = tm.get("car_models")
	match _case:
		"headon", "restart", "pause":
			_put(AT, 90.0)
			_spawn(lanes, 0, AT + 45.0, 40.0, models[0], true)
		"rear":
			_put(AT, 118.0)
			_spawn(lanes, 0, AT + 40.0, 30.0, models[2], false)
		"slow":
			_put(AT, 40.0)
			_spawn(lanes, 0, AT + 14.0, 0.0, models[1], false)
			_other.wreck()
		"tree":
			var fc: Node3D
			for n in current_scene.find_children("*", "Node3D", true, false):
				if "trunks" in n:
					fc = n
					break
			var best := Vector3.ZERO
			var bd := INF
			for t: Vector3 in fc.get("trunks"):
				var o := _lane.closest_offset(t)
				var d := _lane.position_at(o).distance_to(t)
				if d < bd and d > 4.0 and _in_the_open(t, _lane.position_at(o - 24.0)):
					bd = d
					best = t
			var off := _lane.closest_offset(best) - 24.0
			_put(off, 70.0)
			var to := best - _car.global_position
			to.y = 0.0
			_car.global_transform = Transform3D(Basis(Vector3.UP, atan2(to.x, to.z)), _car.global_position + Vector3.UP * 0.2)
			_car.linear_velocity = to.normalized() * 72.0 / 3.6
			print("tree %.1f m from the lane" % bd)
		"drive":
			_off = 60.0
			_put(_off, 80.0)
	tm.set("active_cars", tm.get("active_cars"))


## No guardrail, fence, sign or invisible border between the road and the tree.
func _in_the_open(tree: Vector3, from: Vector3) -> bool:
	for h: float in [0.5, 0.9]:
		var q := PhysicsRayQueryParameters3D.create(from + Vector3.UP * h, tree + Vector3.UP * h, _car.collision_mask, [_car.get_rid()])
		var hit := _car.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty() or hit.collider == null or not String((hit.collider as Node).get_path()).contains("Environment/Collision"):
			return false
	return true


## The player stands in the lane just off its centre, looking at the coming car.
func _on_foot(tm: Node, lanes: Array) -> void:
	var p := current_scene.get_node("Player") as CharacterBody3D
	var xf := _lane.transform_at(AT)
	p.global_transform = Transform3D(Basis(Vector3.UP, atan2(xf.basis.z.x, xf.basis.z.z)), xf.origin - xf.basis.x * 0.3 + Vector3.UP * 0.1)
	p.velocity = Vector3.ZERO
	_off = {"footkill": 60.0, "footknock": 22.0, "footslow": 8.0}[_case]
	_spawn(lanes, 0, AT - {"footkill": 8.0, "footknock": 4.6, "footslow": 3.6}[_case], _off, (tm.get("car_models") as Array)[0], false)
	_other.cruise_speed = _off / 3.6
	_other.set_physics_process(false)   # A driver who does not brake.
	_hist.append([p.global_position])


func _knock(delta: float) -> bool:
	_t = maxf(_t, 0.0) + delta
	var p := current_scene.get_node("Player") as CharacterBody3D
	if _t > 0.5 and not _other.is_physics_processing() and int(_cut.get("phase")) == 5:
		_other.set_physics_process(true)
	var shots := [0.4, 0.8, 1.3, 2.2, 3.4, 4.6, 7.0]
	if _shot < shots.size() and _t >= shots[_shot]:
		print("t=%4.2f phase=%d head_y=%4.2f roll=%4.0f moved=%4.2f stunned=%s car_v=%4.1f gap=%4.1f" % [_t, int(_cut.get("phase")),
			(p.get("head") as Node3D).position.y, rad_to_deg((p.get("head") as Node3D).rotation.z), p.global_position.distance_to(_hist[0][0] as Vector3),
			p.get("stunned"), _other.linear_velocity.length() if is_instance_valid(_other) else -1.0, p.global_position.distance_to(_other.global_position)])
		if bool(p.get("stunned")):
			_pressed = true
		if _out != "":
			_save("%s/%s_%05.2f.png" % [_out, _case, shots[_shot]])
		_shot += 1
	if _t > 7.5:
		var up: bool = not bool(p.get("stunned")) and int(_cut.get("phase")) == 0 and (p.get("head") as Node3D).position.y > 1.5
		_result(up and _pressed == (_case == "footknock"), "fell=%s, standing=%s, stains=%d" % [_pressed, up, _cut.get_node("Debris").get_child_count()])
		return true
	return false


func _put(off: float, kmh: float) -> void:
	var xf := _lane.transform_at(off)
	_car.global_transform = Transform3D(xf.basis, xf.origin + Vector3.UP * 0.1)
	_car.linear_velocity = xf.basis.z * kmh / 3.6
	_car.angular_velocity = Vector3.ZERO


func _spawn(lanes: Array, lane: int, off: float, kmh: float, model: CarModel, oncoming: bool) -> void:
	var tm: Node = root.get_node("TrafficManager")
	_other = (tm.get("car_scene") as PackedScene).instantiate()
	current_scene.get_node("Traffic").add_child(_other)
	_other.apply_model(model)
	_other.set("manager", tm)
	_other.place(lanes[lane] as TrafficLane, off, kmh / 3.6, false)
	if oncoming:   # Wrong-way driver: same lane, turned around, AI off.
		var xf := _other.global_transform
		_other.global_transform = Transform3D(xf.basis.rotated(Vector3.UP, PI), xf.origin + xf.basis.x * 0.4)
		_other.linear_velocity = -xf.basis.z * kmh / 3.6
		_other.set_physics_process(false)
	(tm.get("active_cars") as Array).append(_other)


## Follows the lane with real physics, steering the body like a rail.
func _drive() -> bool:
	_off = _lane.closest_offset(_car.global_position)
	if int(_cut.get("phase")) != 0:
		_result(false, "false crash at offset %.0f, speed %.0f km/h" % [_off, _speed_at_crash * 3.6])
		return true
	if _off > _lane.length - 60.0:
		_result(true, "whole road (%.0f m) without a false crash" % _lane.length)
		return true
	var tgt := _lane.position_at(_off + 12.0) - _car.global_position
	var v := minf(118.0 / 3.6, _lane.corner_speed(_off, 80.0, 7.0, 4.0) * 1.1)
	_speed_at_crash = v
	var up := _car.linear_velocity.y
	var flat := Vector3(tgt.x, 0.0, tgt.z).normalized()
	_car.linear_velocity = flat * v + Vector3.UP * up
	var yaw_err := wrapf(atan2(flat.x, flat.z) - _car.global_rotation.y, -PI, PI)
	_car.angular_velocity.y = yaw_err * 6.0
	return false
