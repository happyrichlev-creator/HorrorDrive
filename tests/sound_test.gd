extends SceneTree
## Checks the outdoor sound and footsteps of ForestHighway and records what is really heard.
##   godot --headless --path <project> -s res://tests/sound_test.gd -- <folder for recordings>
## Do not add --fixed-fps: the recordings need real time.

const Builder = preload("res://scripts/tools/build_forest_highway_road.gd")

var _s: Node
var _p: CharacterBody3D
var _car: RigidBody3D
var _amb: Node
var _data
var _hw: Curve3D
var _rec := AudioEffectRecord.new()
var _out := ""
var _fails := 0
var _log: Array = []
var _clock := 0.0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	_out = a[0] if a.size() > 0 else ""
	change_scene_to_file("res://scenes/ForestHighway.tscn")
	_run()


func _check(name: String, ok: bool, text: String) -> void:
	_fails += 0 if ok else 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, text])


func _wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		var pm: Node = root.get_node("PauseMenu")
		if bool(pm.get("is_open")):
			pm.set("is_open", false)
			pm.set("visible", false)
			root.get_node("UiAudio").call("ambience", false, 0.0)
		paused = false
		await physics_frame


func _side(o: float, lat: float) -> Vector3:
	var t := _hw.sample_baked(o + 1.0) - _hw.sample_baked(o - 1.0)
	t = Vector3(t.x, 0, t.z).normalized()
	var p := _hw.sample_baked(o) + Vector3(t.z, 0, -t.x) * lat
	p.y = maxf(p.y, float(_data.get_height(p))) if absf(lat) < 4.0 else float(_data.get_height(p))
	return p


func _put(at: Vector3) -> void:
	_p.global_position = at + Vector3.UP * 0.15
	_p.velocity = Vector3.ZERO


## Loudness of the master output over some seconds; also saved as a file.
func _record(name: String, seconds: float) -> float:
	_rec.set_recording_active(true)
	await _wait(seconds)
	_rec.set_recording_active(false)
	var w := _rec.get_recording()
	if w == null:
		return -99.0
	if _out != "":
		w.save_to_wav(_out.path_join(name + ".wav"))
	var d := w.data
	var sum := 0.0
	var peak := 0.0
	var n := 0
	for i in range(0, d.size() - 1, 6):
		var v := d.decode_s16(i) / 32768.0
		sum += v * v
		peak = maxf(peak, absf(v))
		n += 1
	var rms := linear_to_db(sqrt(sum / maxi(n, 1)) + 1e-9)
	print("     %-14s rms %.1f dB, peak %.1f dB" % [name, rms, linear_to_db(peak + 1e-9)])
	return rms


func _bed(n: String) -> float:
	return (_amb.get_node(n) as AudioStreamPlayer).volume_db


func _run() -> void:
	await _wait(2.0)
	_s = current_scene
	_p = _s.get_node("Player")
	_car = _s.get_node("Car")
	_amb = _s.get_node("WorldAmbience")
	_data = _s.get_node("Terrain3D").data
	_hw = Builder.highway_curve(_s.get_node("RoadManager/Highway"))
	var tm: Node = root.get_node("TrafficManager")
	tm.set("active_traffic_count", 0)
	for c in (tm.get("active_cars") as Array).duplicate():
		tm.call("recycle", c)
	AudioServer.add_bus_effect(0, _rec)
	_rec.format = AudioStreamWAV.FORMAT_16_BITS
	_spots_to(&"Quiet")
	await _zones()
	_spots_to(&"Outdoor")
	await _steps()
	await _cabin()
	_timetable()
	print("RESULT %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)


## Birds and gusts come by chance and would spoil the comparison of the steady sounds.
func _spots_to(bus: StringName) -> void:
	if AudioServer.get_bus_index(&"Quiet") < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, &"Quiet")
		AudioServer.set_bus_mute(AudioServer.bus_count - 1, true)
	for v in _amb.find_children("Spot*", "AudioStreamPlayer3D", true, false):
		(v as AudioStreamPlayer3D).bus = bus


func _zones() -> void:
	_put(_side(900.0, 1.0))
	await _wait(4.0)
	_check("road", _amb.in_forest < 0.05 and _bed("ForestBed") < -70.0 and _bed("WindBed") > -30.0, "forest %.2f" % _amb.in_forest)
	var road: float = await _record("road", 12.0)
	_put(_side(900.0, 12.0))
	await _wait(4.0)
	_check("forest", _amb.in_forest > 0.95 and _bed("ForestBed") > -25.0 and _bed("WindBed") < -35.0, "forest %.2f, wind bed %.0f dB" % [_amb.in_forest, _bed("WindBed")])
	var forest: float = await _record("forest", 12.0)
	# water
	var pts: PackedVector3Array = _amb.get("_points")
	var lake: Array = _amb.get("_is_lake")
	var river := -1
	var shore := -1
	for i in pts.size():
		if lake[i]:
			shore = i if shore < 0 or pts[i].distance_to(Vector3(-205, 18, -1520)) < pts[shore].distance_to(Vector3(-205, 18, -1520)) else shore
		else:
			if river < 0 or _amb.road_distance(pts[i]) < _amb.road_distance(pts[river]):
				river = i
	print("     %d river and %d lake points; river is %.0f m from the road at its nearest" % [lake.count(false), lake.count(true), _amb.road_distance(pts[river]) if river >= 0 else -1.0])
	_put(pts[river] + Vector3.UP * 0.3)
	await _wait(4.0)
	var at_river: float = await _record("river", 8.0)
	_put(pts[shore] + Vector3.UP * 0.3)
	await _wait(4.0)
	var at_lake: float = await _record("lake", 8.0)
	var water := -99.0
	for i in 4:
		var v := _amb.get_node("Water%d" % i) as AudioStreamPlayer3D
		if v.playing:
			water = maxf(water, v.volume_db)
	_check("river", at_river > forest + 3.0, "%.1f dB at the bank, %.1f in the forest" % [at_river, forest])
	_check("lake", at_lake < at_river - 3.0 and water > -40.0 and water < -20.0, "%.1f dB at the shore, water voice %.0f dB" % [at_lake, water])
	_check("beds alike", absf(road - forest) < 6.0, "road %.1f, forest %.1f dB" % [road, forest])


func _steps() -> void:
	var st := _p.get_node("Footsteps")
	for s: String in st.get("_sounds"):
		var n: int = st.get("_sounds")[s].size()
		var seen := {}
		var repeat := false
		var last := -1
		for i in n * 3:
			var k: int = st.call("_draw_sound", s, n)
			repeat = repeat or k == last
			last = k
			seen[k] = true
		_check("steps " + s, n >= 12 and seen.size() == n and not repeat, "%d sounds, no repeats in a row" % n)
	var lake_pts: PackedVector3Array = _amb.get("_points")
	for c in [["asphalt", _side(700.0, 1.0)], ["off_road", _side(700.0, 9.0)], ["lake", lake_pts[0] + Vector3.UP * 0.3]]:
		_put(c[1])
		var t := _hw.sample_baked(702.0) - _hw.sample_baked(700.0)
		_p.look_at(_p.global_position + Vector3(t.x, 0, t.z).normalized())
		await _wait(3.5)
		Input.action_press(&"move_forward")
		await _record("walk_" + c[0], 7.0)
		Input.action_release(&"move_forward")
		print("     surface: ", st.get("surface"))


func _cabin() -> void:
	_car.set("_player", _p)
	_car.call("_set_player_active", false)
	(_car.get("_camera") as Camera3D).make_current()
	_car.set("driving", true)
	_car.set("ignition_on", true)
	await _wait(4.0)
	var gain := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("CarEngine"))
	_check("engine in the cabin", absf(gain + 3.0) < 0.1 and _bed("WindBed") < -70.0 and _bed("ForestBed") < -70.0, "engine bus %.1f dB" % gain)
	await _record("cabin_idle", 5.0)
	Input.action_press(&"car_accelerate")
	await _wait(4.0)
	await _record("cabin_driving", 5.0)
	print("     speed %.0f km/h" % (_car.linear_velocity.length() * 3.6))
	Input.action_release(&"car_accelerate")
	_car.set("driving", false)
	_car.set("ignition_on", false)
	(_p.get_node("Head/Camera3D") as Camera3D).make_current()


## Half an hour of the timetable, run by hand in a place with birds and in one without.
func _timetable() -> void:
	_amb.set_process(false)
	_amb.set("inside_car", 0.0)
	_amb.set("in_forest", 0.0)
	_amb.set("near_river", 0.0)
	_amb.spot_started.connect(func(k: String, l: float, _at: Vector3) -> void: _log.append([_clock, k, l]))
	var cam := _p.get_node("Head/Camera3D") as Camera3D
	var groves := 0
	var total := 0
	for want in [true, false]:
		for o in range(100, 3400, 25):
			var at := _side(o, 0.0)
			if _amb.birds_live_at(at) == want:
				_p.global_position = at
			if want:
				total += 1
				groves += 1 if _amb.birds_live_at(at) else 0
		cam.force_update_transform()
		_log.clear()
		_clock = 0.0
		while _clock < 1800.0:
			_amb.call("_run_spots", 0.05, cam)
			_clock += 0.05
		var count := {}
		var gap := INF
		var most := 0
		var clash := false
		var busy := 0.0
		for i in _log.size():
			var e: Array = _log[i]
			count[e[1]] = int(count.get(e[1], 0)) + 1
			busy += e[2]
			var same := 1
			for j in i:
				var b: Array = _log[j]
				if b[0] + b[2] > e[0] + 0.06:
					same += 1
					clash = clash or (b[1] in ["bird", "creak"] and e[1] in ["bird", "creak"])
			most = maxi(most, same)
			if i > 0:
				gap = minf(gap, e[0] - _log[i - 1][0])
		_check("timetable, birds %s" % want, most <= 2 and not clash and gap > 2.4 and count.has("bird") == want and count.size() >= 3,
			"30 min: %s, at most %d at once, shortest gap %.1f s, something sounds %.0f%% of the time" % [count, most, gap, busy / 18.0])
	print("     birds live along %d%% of the road" % (100 * groves / total))
