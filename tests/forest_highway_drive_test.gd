extends SceneTree
## Drive test for the ForestHighway road with the Fairheaven car (car_controller.gd untouched: the test only
## presses keys, by physical keycode, like a player).
##   godot --headless --path <project> --fixed-fps 60 -s res://tests/forest_highway_drive_test.gd
## Phases: A) whole highway start -> lake end in the right lane,  B) pull off the highway onto the gas-station pad,
##         C) gravel turnaround at the highway's lake end (U-turn) and back onto the road,
##         D) from the highway through the junction onto the gravel road and along it to the beach,
##         E) U-turn in the gravel road's turnaround at the beach and back along the gravel road.
## Prints a report and exits with code 1 if a check fails.

const Builder = preload("res://scripts/tools/build_forest_highway_road.gd")
const Route = preload("res://scripts/tools/forest_highway_route.gd")
const SCENE := "res://scenes/ForestHighway.tscn"
const LANE := 1.75                # right-lane centre offset from the centreline
const HALF_ASPHALT := 3.85
const V_MAX := 25.0               # 90 km/h
const A_LAT := 3.0                # m/s2 allowed in bends
const WHEELBASE := 2.7

var _scene: Node
var _car: RigidBody3D
var _player: CharacterBody3D
var _container: Node
var _roads: Node
var _curve: Curve3D
var _len := 0.0
var _hw_curve: Curve3D
var _hw_len := 0.0
var _g_curve: Curve3D
var _g_len := 0.0
var _lane := LANE                 # lane centre offset of the road being driven
var _half := HALF_ASPHALT         # half width of its driven surface
var _verge := 1.5                 # width of its verge (gutter)
var _back := 100.0                # U-turn phases: drive back this far
var _junction_o := 0.0
var _frame := 0
var _phase := "boot"
var _phase_t := 0.0
var _keys := {}
var _fail: Array[String] = []
var _log: Array[String] = []

# phase state
var _dir := 1.0                   # +1 drive with the road (south -> north), -1 against it
var _target_speed := V_MAX
var _waypoints: Array[Vector3] = []
var _m := {}                      # metrics of the running phase
var _prev_vy := 0.0
var _pad_o0 := 0.0
var _pad_o1 := 0.0
var _turn_c := Vector3.ZERO
var _uturn := false
var _acc_now := 0.0
var _sd := 0.0


func _initialize() -> void:
	_scene = load(SCENE).instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	return _phase == "done"


func _physics_process(delta: float) -> bool:
	_frame += 1
	_phase_t += delta
	if _frame > 60 * 1800 and _phase != "done":
		_fail.append("overall time limit (30 min simulated)")
		_finish()
		return true
	match _phase:
		"boot":
			if _frame == 10:
				_setup()
		"enter":
			_enter_step()
		"A", "B", "C", "D", "E":
			_drive_step(delta)
	return _phase == "done"


func _setup() -> void:
	_car = _scene.get_node("Car")
	_player = _scene.get_node("Player")
	_container = _scene.get_node("RoadManager/Highway")
	_roads = _scene.get_node("RoadManager")
	_hw_curve = Builder.highway_curve(_container)
	_hw_len = _hw_curve.get_baked_length()
	var gravel := _scene.get_node("RoadManager/GravelRoad")
	_g_curve = Builder.highway_curve(gravel)
	_g_len = _g_curve.get_baked_length()
	_junction_o = _hw_curve.get_closest_offset(_g_curve.sample_baked(0.0))
	var gb := 0
	for s in gravel.get_segments():
		gb += s.find_children("*", "StaticBody3D", true, false).size()
	_note("gravel road: %d road points, %d segments, %d collision bodies, centreline %.1f m, junction at highway o=%.0f" % [
		gravel.get_child_count(), gravel.get_segments().size(), gb, _g_len, _junction_o])
	if gb < gravel.get_segments().size():
		_fail.append("gravel road segments without collision")
	_use_highway()
	var segs: Array = _container.get_segments()
	var bodies := 0
	for s in segs:
		for c in s.find_children("*", "StaticBody3D", true, false):
			bodies += 1
	_note("road: %d road points, %d segments, %d collision bodies, centreline %.1f m" % [
		_container.get_child_count(), segs.size(), bodies, _len])
	if bodies < segs.size():
		_fail.append("road segments without collision: %d bodies for %d segments" % [bodies, segs.size()])
	var route := Route.new()
	_pad_o0 = _curve.get_closest_offset(_v3(Route.pad_point(Route.PAD_ROAD_U, 70.0)))
	_pad_o1 = _curve.get_closest_offset(_v3(Route.pad_point(Route.PAD_ROAD_U, -70.0)))
	var e := _curve.sample_baked(_len)
	var et := (e - _curve.sample_baked(_len - 6.0)).normalized()
	_turn_c = e + et * 12.0
	_phase = "enter"
	_phase_t = 0.0


func _use_highway() -> void:
	_curve = _hw_curve
	_len = _hw_len
	_lane = LANE
	_half = HALF_ASPHALT
	_verge = 1.5


func _use_gravel() -> void:
	_curve = _g_curve
	_len = _g_len
	_lane = 0.0
	_half = 2.0
	_verge = 0.8


func _v3(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)


# ------------------------------------------------------------------- get in

func _enter_step() -> void:
	if _phase_t < 0.5:
		return
	if not _car.driving and not _keys.has("E_done"):
		_tap(KEY_E)
		_keys["E_done"] = true
		return
	if _car.driving and not _car._busy:
		if not _car.ignition_on:
			_tap(KEY_G)
			return
		_note("got in with E at t=%.1fs, ignition on with G" % _phase_t)
		_start_phase("A", 0.0)
		return
	if _phase_t > 6.0:
		_fail.append("could not get into the car with E (player at the driver's door)")
		_finish()


func _tap(key: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.keycode = key
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


func _hold(key: Key, on: bool) -> void:
	if bool(_keys.get(key, false)) == on:
		return
	_keys[key] = on
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.keycode = key
	ev.pressed = on
	Input.parse_input_event(ev)


func _release_all() -> void:
	for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
		_hold(k, false)


# ------------------------------------------------------------------- phases

## Places the car on the road at offset o (right lane for direction dir), at rest.
func _teleport(o: float, dir: float) -> void:
	var p := _curve.sample_baked(o)
	var t := (_curve.sample_baked(o + 2.0) - _curve.sample_baked(o - 2.0)).normalized() * dir
	var left := Vector3.UP.cross(t).normalized()
	_car.global_transform = Transform3D(Basis(left, t.cross(left), t), p - left * _lane + Vector3.UP * 0.4)
	_car.linear_velocity = Vector3.ZERO
	_car.angular_velocity = Vector3.ZERO


func _start_phase(name: String, start_o: float) -> void:
	_release_all()
	_phase = name
	_phase_t = 0.0
	_dir = 1.0
	_uturn = false
	_sd = 0.0
	_waypoints.clear()
	_m = {"frames": 0, "dist": 0.0, "max_lat": 0.0, "off_asphalt": 0, "wheel_not_road": 0, "airborne": 0,
		"max_acc_y": 0.0, "max_dv": 0.0, "max_speed": 0.0, "min_clear": INF, "last_pos": _car.global_position,
		"max_pitch_rate": 0.0}
	match name:
		"A":
			pass
		"B":
			_teleport(_pad_o0 - 120.0, 1.0)
		"C":
			_teleport(_len - 160.0, 1.0)
		"D":
			_use_highway()
			_teleport(_junction_o - 250.0, 1.0)
		"E":
			var e := _curve.sample_baked(_len)
			_turn_c = e + (e - _curve.sample_baked(_len - 6.0)).normalized() * 6.0
			_back = 60.0
	if name != "A":
		_m["last_pos"] = _car.global_position
	_prev_vy = 0.0


func _drive_step(delta: float) -> void:
	var pos := _car.global_position
	var speed: float = _car.forward_speed()
	var o := _curve.get_closest_offset(pos)
	var cp := _curve.sample_baked(o)
	var ct := (_curve.sample_baked(minf(o + 1.0, _len)) - _curve.sample_baked(maxf(o - 1.0, 0.0))).normalized()
	var left := Vector3.UP.cross(ct).normalized()
	var lat := (pos - cp).dot(left)                    # + = left of the centreline
	var settle := _phase_t < 2.0

	# ---------------- metrics
	_m.frames += 1
	_m.dist += Vector2(pos.x - _m.last_pos.x, pos.z - _m.last_pos.z).length()
	_m.last_pos = pos
	_m.max_speed = maxf(_m.max_speed, speed)
	var vy := _car.linear_velocity.y
	_acc_now = (vy - _prev_vy) / delta
	if _frame % 30 == 0 and OS.get_cmdline_user_args().has("--trace"):
		print("%s t=%.1f o=%.0f lat=%.2f v=%.1f/%.1f steer=%.3f pos=%s" % [_phase, _phase_t, o, lat, speed,
			_target_speed, _car._steer, str(pos.round())])
	if not settle:
		var acc_y := (vy - _prev_vy) / delta
		if absf(acc_y) > _m.max_acc_y:
			_m["max_acc_at"] = "o=%.0f lat=%.2f speed %.1f" % [o, lat, speed]
		if absf(acc_y) > 5.0:
			_m["acc_over_5"] = _m.get("acc_over_5", 0) + 1
		_m.max_acc_y = maxf(_m.max_acc_y, absf(acc_y))
		_m.max_dv = maxf(_m.max_dv, absf(vy - _prev_vy))
		_m.max_pitch_rate = maxf(_m.max_pitch_rate, absf(_car.angular_velocity.dot(_car.global_basis.x)))
	_prev_vy = vy
	# on the gravel road the first 30 m are the junction taper, where the car is still partly on the highway
	var on_road_part := o > (30.0 if _phase == "D" else 1.0) and o < _len - 1.0
	var road_phase := (_phase == "A") or (_phase == "B" and not _m.has("pull_off_o")) or (_phase in ["C", "E"] and not _uturn and o < _len - 2.0) or (_phase == "D" and _m.has("on_gravel"))
	if road_phase and on_road_part and not settle:
		var dev := absf(lat - (-_lane * _dir))
		if dev > _m.max_lat:
			_m.max_lat = dev
			_m["max_lat_at"] = "o=%.0f speed %.1f m/s steer %.3f" % [o, speed, _car._steer]
	var all_road := true
	var grounded := 0
	for w in _car._wheels:
		if w.grounded:
			grounded += 1
		var wp: Vector3 = w.pivot.global_position
		var q := PhysicsRayQueryParameters3D.create(wp + Vector3.UP * 0.5, wp + Vector3.DOWN * 2.0)
		q.exclude = [_car.get_rid()]
		var hit := _car.get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			if not settle:
				if not _m.has("no_ground"):
					_note("%s: no ground under a wheel at %s, o=%.0f lat=%.2f speed %.1f" % [_phase, str(wp), o, lat, speed])
					_fail.append("%s: no ground (collision) under a wheel" % _phase)
				_m["no_ground"] = _m.get("no_ground", 0) + 1
			continue
		if not _roads.is_ancestor_of(hit.collider):
			all_road = false
		if road_phase and on_road_part:
			var wo := _curve.get_closest_offset(wp)
			var wl := (wp - _curve.sample_baked(wo)).dot(left)
			if absf(wl) > _half + _verge:
				all_road = false
			elif absf(wl) > _half:
				_m["wheel_on_verge"] = _m.get("wheel_on_verge", 0) + 1
	if grounded < 4 and not settle:
		_m.airborne += 1
	if road_phase and on_road_part and not all_road and not settle:
		_m.wheel_not_road += 1
	if road_phase and on_road_part and absf(lat) > _half and not settle:
		_m.off_asphalt += 1
	if on_road_part and road_phase:
		var clear := pos.y - cp.y
		_m.min_clear = minf(_m.min_clear, clear)
		if clear < -0.5 and not settle:
			_fail.append("%s: car %.2f m below the road surface at o=%.0f" % [_phase, clear, o])
			_finish()
			return

	# ---------------- control
	var target: Vector3
	match _phase:
		"A":
			if o >= _len - 25.0:
				_brake_to_stop("A")
				return
			target = _lane_target(o, speed, 1.0)
			_target_speed = _bend_speed(o, 1.0)
			if o > _len - 160.0:
				_target_speed = minf(_target_speed, maxf(4.0, (_len - 25.0 - o) * 0.25))
		"B":
			if not _m.has("pull_off_o") and o >= _pad_o0 + 35.0:
				_waypoints = [_v3(Route.pad_point(-30.0, Route.pad_uv(Vector2(pos.x, pos.z)).y - 25.0)) + Vector3.UP * Route.PAD_H,
					_v3(Route.pad_point(0.0, -10.0)) + Vector3.UP * Route.PAD_H,
					_v3(Route.pad_point(10.0, -45.0)) + Vector3.UP * Route.PAD_H]
				_m["pull_off_o"] = o
			if not _m.has("pull_off_o"):
				target = _lane_target(o, speed, 1.0)
				_target_speed = 13.0
			else:
				var uv := Route.pad_uv(Vector2(pos.x, pos.z))
				if uv.x > -48.0 and uv.x < -42.0:     # crossing the verge onto the pad
					_m["verge_acc"] = maxf(_m.get("verge_acc", 0.0), absf(_acc_now))
				if not _waypoints.is_empty() and Vector2(pos.x - _waypoints[0].x, pos.z - _waypoints[0].z).length() < 6.0:
					_waypoints.pop_front()
				if _waypoints.is_empty():
					_brake_to_stop("B")
					return
				target = _waypoints[0]
				_target_speed = 8.0
		"D":
			if not _m.has("on_gravel"):
				target = _lane_target(o, speed, 1.0)
				_target_speed = minf(_bend_speed(o, 1.0), 16.0)
				if o >= _junction_o - 22.0:
					_target_speed = 8.0
				if o >= _junction_o - 12.0:
					_use_gravel()
					_m["on_gravel"] = true
					_m["dist"] = 0.0
					_note("D: turned off the highway at highway o=%.0f, %.1f m/s" % [o, speed])
			else:
				if o >= _len - 6.0:
					_brake_to_stop("D")
					return
				target = _lane_target(o, speed, 1.0)
				_target_speed = minf(_bend_speed(o, 1.0), 15.0)
				if o > _len - 80.0:
					_target_speed = minf(_target_speed, maxf(3.0, (_len - 6.0 - o) * 0.25))
		"C", "E":
			if not _uturn:
				if o < _len - 3.0:
					target = _lane_target(o, speed, 1.0)
					_target_speed = minf(11.0, _bend_speed(o, 1.0))
				else:
					target = _turn_c
					_target_speed = 4.0
					if Vector2(pos.x - _turn_c.x, pos.z - _turn_c.z).length() < 5.0:
						_uturn = true
						_m["uturn_start"] = _phase_t
				if _uturn:
					return
			else:
				var end_t := (_curve.sample_baked(_len) - _curve.sample_baked(_len - 6.0)).normalized()
				var heading := _car.global_basis.z
				if not _m.has("reversed_at"):
					# full lock left at walking pace until the car faces back down the road
					_hold(KEY_A, true)
					_hold(KEY_D, false)
					_speed_keys(speed, 3.5)
					if heading.dot(end_t) < -0.9:
						_m["reversed_at"] = _phase_t
						_m["uturn_pos"] = pos
					if _phase_t > 60.0:
						_fail.append("%s: U-turn not completed in 60 s" % _phase)
						_finish()
					return
				if o < _len - _back:
					_brake_to_stop(_phase)
					return
				target = _lane_target(o, speed, -1.0)
				_target_speed = 9.0
	_steer_to(target, speed)
	_speed_keys(speed, _target_speed)
	if _phase_t > 600.0:
		_fail.append("%s: time limit" % _phase)
		_finish()


func _lane_target(o: float, speed: float, dir: float) -> Vector3:
	var look := clampf(5.0 + absf(speed) * 0.6, 8.0, 20.0)
	var to := clampf(o + look * dir, 0.0, _len)
	var p := _curve.sample_baked(to)
	var t := (_curve.sample_baked(minf(to + 1.0, _len)) - _curve.sample_baked(maxf(to - 1.0, 0.0))).normalized() * dir
	var left := Vector3.UP.cross(t).normalized()
	return p - left * _lane


func _bend_speed(o: float, dir: float) -> float:
	var v := V_MAX
	var ahead := 0.0
	while ahead < 140.0:
		var c := o + ahead * dir
		if c - 15.0 < 0.0 or c + 15.0 > _len:
			break
		var a := _curve.sample_baked(c - 15.0)
		var b := _curve.sample_baked(c)
		var d := _curve.sample_baked(c + 15.0)
		var r := _radius(Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(d.x, d.z))
		# allow braking: v^2 = v_bend^2 + 2*3*distance
		var vb := sqrt(A_LAT * r)
		v = minf(v, sqrt(vb * vb + 2.0 * 3.0 * maxf(ahead - 10.0, 0.0)))
		ahead += 10.0
	return v


static func _radius(A: Vector2, B: Vector2, C: Vector2) -> float:
	var cr := (B - A).cross(C - B)
	if absf(cr) < 1e-6:
		return 1e6
	return A.distance_to(B) * B.distance_to(C) * C.distance_to(A) / (2.0 * absf(cr))


func _steer_to(target: Vector3, speed: float) -> void:
	var local := _car.global_transform.affine_inverse() * target     # x = left, z = forward
	var ld := maxf(Vector2(local.x, local.z).length(), 1.0)
	var alpha := atan2(local.x, local.z)
	var want := atan(2.0 * WHEELBASE * sin(alpha) / ld)
	# Keys only turn the wheel at a fixed rate (or let it centre), so tap them like a driver does:
	# every frame move the wheel towards the wanted angle; it then dithers around it.
	var steer: float = _car._steer
	var a := false
	var d := false
	_sd = clampf(_sd + (want - steer) / 60.0, -0.02, 0.02)   # average wheel angle = wanted angle
	if steer + 0.0 < want + _sd * 30.0:
		a = not (steer < 0.0 and want <= 0.0)   # letting go returns towards 0
	else:
		d = not (steer > 0.0 and want >= 0.0)
	_hold(KEY_A, a)
	_hold(KEY_D, d)


func _speed_keys(speed: float, target: float) -> void:
	if speed < target - 0.3:
		_hold(KEY_W, true)
		_hold(KEY_S, false)
	elif speed > target + 1.5:
		_hold(KEY_W, false)
		_hold(KEY_S, true)
	else:
		_hold(KEY_W, false)
		_hold(KEY_S, false)


func _brake_to_stop(name: String) -> void:
	_hold(KEY_A, false)
	_hold(KEY_D, false)
	_hold(KEY_W, false)
	var speed: float = _car.forward_speed()
	_hold(KEY_S, speed > 0.8)
	if absf(speed) < 0.3:
		_end_phase(name)


func _end_phase(name: String) -> void:
	_release_all()
	var pos := _car.global_position
	var m := _m
	var line := "%s: %.0f m in %.1f s (max %.0f km/h), max lane deviation %.2f m, frames off asphalt %d, wheel not on road %d, " % [
		name, m.dist, _phase_t, m.max_speed * 3.6, m.max_lat, m.off_asphalt, m.wheel_not_road]
	line += "frames with <4 wheels grounded %d / %d, max vertical accel %.2f m/s2 (max dv %.3f m/s per frame), max pitch rate %.2f rad/s, min height over centreline %.2f m" % [
		m.airborne, m.frames, m.max_acc_y, m.max_dv, m.max_pitch_rate, m.min_clear]
	_note(line)
	if m.has("max_lat_at"):
		_note("%s: largest lane deviation at %s" % [name, m.max_lat_at])
	if m.has("max_acc_at"):
		_note("%s: largest vertical accel at %s; frames over 5 m/s2: %d" % [name, m.max_acc_at, m.get("acc_over_5", 0)])
	match name:
		"A":
			var o := _curve.get_closest_offset(pos)
			_note("A: stopped at %s, %.1f m before the end of the road" % [str(pos.round()), _len - o])
			if m.dist < _len - 80.0:
				_fail.append("A: did not reach the lake end")
			if m.off_asphalt > 0 or m.wheel_not_road > 0:
				_fail.append("A: left the road")
			if m.max_acc_y > 12.0:
				_fail.append("A: vertical jolt %.1f m/s2" % m.max_acc_y)
			_start_phase("B", 0.0)
		"B":
			var uv := Route.pad_uv(Vector2(pos.x, pos.z))
			var on_pad := Route.in_pad(Vector2(pos.x, pos.z), -2.0)
			_note("B: pulled off at o=%.0f, stopped on the pad at u=%.1f v=%.1f, y=%.2f (pad %.2f), verge crossing max vertical accel %.2f m/s2" % [
				m.get("pull_off_o", -1.0), uv.x, uv.y, pos.y, Route.PAD_H, m.get("verge_acc", 0.0)])
			if not on_pad:
				_fail.append("B: car did not end on the pad")
			if absf(pos.y - Route.PAD_H) > 0.6:
				_fail.append("B: car height %.2f not at pad level" % pos.y)
			if m.get("verge_acc", 0.0) > 12.0:
				_fail.append("B: jolt crossing onto the pad")
			_start_phase("C", 0.0)
		"C", "E":
			var o := _curve.get_closest_offset(pos)
			var p := _curve.sample_baked(o)
			var t := (_curve.sample_baked(o + 1.0) - _curve.sample_baked(o - 1.0)).normalized()
			var lat := (pos - p).dot(Vector3.UP.cross(t).normalized())
			var facing := _car.global_basis.z.dot(-t)
			_note("%s: U-turn %s (reversed after %.1f s at %s), back on the road %.0f m from the end, lateral %.2f m (+ = left of centre), facing back %.2f" % [
				name, "done" if m.has("reversed_at") else "NOT done", m.get("reversed_at", -1.0) - m.get("uturn_start", 0.0),
				str((m.get("uturn_pos", Vector3.ZERO) as Vector3).round()), _len - o, lat, facing])
			if not m.has("reversed_at") or facing < 0.9:
				_fail.append("%s: turnaround failed" % name)
			if absf(lat) > _half:
				_fail.append("%s: not back on the road" % name)
			if name == "C":
				_start_phase("D", 0.0)
			else:
				_finish()
		"D":
			var o := _curve.get_closest_offset(pos)
			_note("D: %.0f m on the gravel road, stopped %.1f m before its end at %s; wheels on the verge %d frames" % [
				m.dist, _len - o, str(pos.round()), m.get("wheel_on_verge", 0)])
			if not m.has("on_gravel") or _len - o > 15.0:
				_fail.append("D: did not reach the end of the gravel road")
			if m.off_asphalt > 0 or m.wheel_not_road > 0:
				_fail.append("D: left the gravel road")
			_start_phase("E", 0.0)


func _note(s: String) -> void:
	print(s)
	_log.append(s)


func _finish() -> void:
	_release_all()
	_note("RESULT: " + ("PASS" if _fail.is_empty() else "FAIL"))
	for f in _fail.slice(0, 20):
		_note("  - " + f)
	_phase = "done"
	if not _fail.is_empty():
		quit(1)
	else:
		quit(0)
