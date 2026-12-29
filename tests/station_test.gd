extends "res://tests/refuel_test.gd"
## The Pine Ridge station around the pumps: lamps, till, bins, restroom, the end of the road for traffic and the
## invisible borders. Same options as refuel_test.gd, with --part=look|bins|wc|pee|road|foot|car


func _extra() -> void:
	match _part:
		"look": await _lamps()
		"bins": await _bins()
		"wc": await _wc()
		"pee": await _pee()
		"road": await _road()
		"foot": await _on_foot()
		"car": await _by_car()
		_: _check(false, "--part= is missing or unknown")


func _at(x: float, y: float, z: float) -> Vector3:
	return _site.global_position + Vector3(x, y, z)


## Site position of a point in the space of a prop of the model.
func _prop(name: String, p := Vector3.ZERO) -> Vector3:
	return (_site.get_node("Model/" + name) as Node3D).global_transform * p


func _lamps() -> void:
	var lamps := _site.get_node("CanopyLamps")
	var outside := 0
	for l in _site.find_children("*", "OmniLight3D", true, false):
		var at := (l as Node3D).global_position - _site.global_position
		if at.z > -3.0 and (l as Node3D).is_visible_in_tree():
			outside += 1
	await _secs(1.2)
	_check(outside == 0 and not lamps.lit, "by day nothing shines outside (%d lights)" % outside)
	for i in 6:
		var tube := _site.get_node("Model/TwinFluorescent" + ("" if i == 0 else "_%03d" % i)) as MeshInstance3D
		var m := tube.get_active_material(1) as StandardMaterial3D
		_check(not m.emission_enabled, "canopy tube %d is dark" % i)
	_check(_site.get_node("Model/Dispenser_001").global_basis.z.dot(Vector3.FORWARD) > 0.999 and _site.get_node("Model/Dispenser").global_basis.z.dot(Vector3.FORWARD) > 0.999, "both pumps face the shop")
	await _shot_from("20_canopy_day", _at(-9.5, 1.7, 9.5), _at(1.0, 2.6, 0.0))
	await _shot_from("21_pumps_from_door", _at(-0.2, 1.7, -2.9), _at(1.2, 1.1, 2.2))
	await _shot_from("22_till", _at(2.2, 1.75, -8.0), _at(3.5, 1.2, -7.9))
	await _shot_from("23_till_close", _prop("Checkout", Vector3(-0.75, 1.65, -0.35)), _prop("Checkout", Vector3(0.0, 1.15, 0.15)))
	await _shot_from("24_yard", _at(-14.0, 2.6, -18.6), _at(3.0, 0.4, -13.6))
	await _shot_from("25_yard_edge", _at(8.0, 1.7, -13.2), _at(-15.0, 0.0, -16.0))
	await _shot_from("26_yard_top", _at(0.0, 24.0, -13.0), _at(0.0, 0.0, -13.5))

	var sun := _scene.get_node("DirectionalLight3D") as DirectionalLight3D
	sun.visible = false
	var env := (_scene.get_node("WorldEnvironment") as WorldEnvironment)
	env.set_process(false)
	_site.get_node("../PineRidge").set_process(false)
	env.environment = env.environment.duplicate()
	env.environment.background_energy_multiplier = 0.02
	env.environment.ambient_light_energy = 0.03
	await _secs(1.3)
	var on := 0
	for l in lamps.get_children():
		on += int((l as Node3D).visible)
	_check(lamps.lit and on == 2, "at night exactly two lamps (%d)" % on)
	await _shot_from("27_canopy_night", _at(-9.5, 1.7, 9.5), _at(1.0, 2.2, 0.0))
	await _shot_from("28_lamp_close", _prop("PR_Column_001", Vector3(1.6, 1.7, 2.6)), _prop("PR_Column_001", Vector3(0.0, 2.6, 0.4)))


func _bins() -> void:
	await _stand(_at(-9.9, 0.15, -7.75), _prop("Dumpster", Vector3(-0.3, 1.2, 0.3)))
	for lid: Array in [["Dumpster", "LidA", Vector3(-0.55, 1.2, -0.5), -8.25], ["Dumpster", "LidB", Vector3(-0.55, 1.2, 0.5), -7.25]]:
		var part := _site.get_node("Model/Dumpster/" + lid[1]) as Node3D
		await _stand(_at(-10.1, 0.15, lid[3]), _prop("Dumpster", lid[2]))
		_check(_prompt() == "OPEN LID", "%s: %s" % [lid[1], _prompt()])
		await _press()
		await _secs(1.1)
		var tip := (part.global_transform * Vector3(-1.1, 0.0, 0.0)).y - _site.global_position.y
		_check(tip > 2.2 and _prompt() == "CLOSE LID", "%s stands open, edge %.2f m up, %s" % [lid[1], tip, _prompt()])
	await _shot("30_dumpster_open")
	await _shot_from("31_dumpster_inside", _at(-10.2, 2.4, -7.75), _prop("Dumpster", Vector3(0.0, 0.8, 0.0)))
	await _secs(0.3)
	await _press()
	await _secs(1.1)
	_check((_site.get_node("Model/Dumpster/LidB") as Node3D).basis.is_equal_approx(Basis.IDENTITY), "lid shuts again")
	await _stand(_at(-6.5, 0.15, -2.7), _prop("Refuse", Vector3(0.0, 0.85, 0.1)))
	_check(_prompt() == "OPEN LID", "bin by the entrance: %s" % _prompt())
	await _press()
	await _secs(0.8)
	await _shot("32_bin_open")
	await _shot_from("33_bin_inside", _prop("Refuse", Vector3(0.35, 1.5, 0.85)), _prop("Refuse", Vector3(0.0, 0.7, 0.0)))
	await _secs(0.3)
	_check(_prompt() == "CLOSE LID", "bin open: %s" % _prompt())


func _enter_wc() -> Node:
	await _stand(_at(-6.15, 0.15, -5.77), _prop("Toilet", Vector3(0.1, 0.45, 0.0)))
	return _scene.get_node("Interactions/Restroom")


func _wc() -> void:
	var room := await _enter_wc()
	var toilet := _site.get_node("Model/Toilet") as Node3D
	await _shot("40_wc")
	await _use(_prop("Toilet", Vector3(0.2, 0.47, 0.0)), "OPEN LID", 0.9)
	_check(room.lid.is_open and (toilet.get_node("Lid") as Node3D).rotation.z > 1.4, "toilet lid is up")
	await _shot("41_lid_open")
	var got := await _aim(_prop("Toilet", Vector3(-0.27, 0.86, 0.0)))
	_check(got == "FLUSH", "tank with the lid up: %s" % got)
	await _press()
	await _secs(0.2)
	var lever := (toilet.get_node("Lever") as Node3D).rotation.x
	_check(room.flushing and lever > 0.1, "flushing, lever down (%.2f)" % lever)
	await _secs(1.6)
	await _shot_from("42_flushing", _prop("Toilet", Vector3(0.45, 1.05, 0.1)), _prop("Toilet", Vector3(0.05, 0.3, 0.0)))
	await _secs(6.0)
	_check(not room.flushing and (toilet.get_node("Water") as Node3D).position.is_equal_approx(room._water_rest), "bowl full again")
	await _use(_prop("Toilet", Vector3(-0.07, 0.72, 0.0)), "CLOSE LID", 0.9)
	_check(not room.lid.is_open, "toilet lid is down")
	await _stand(_at(-5.5, 0.15, -5.75), _prop("Basin", Vector3(-0.156, 0.45, -0.05)))
	for x: float in [-0.156, 0.156]:
		await _use(_prop("Basin", Vector3(x, 0.45, -0.05)), "TURN ON TAP", 0.5)
	var flows := _site.get_node("Model/Basin").get_children().filter(func(n: Node) -> bool: return n.has_meta(&"sound") and n.visible)
	_check(flows.size() == 2, "both taps run (%d)" % flows.size())
	_aim(_prop("Basin", Vector3(0.0, 0.3, 0.0)))
	await _secs(0.4)
	await _shot("43_taps")
	await _shot_from("44_tap_close", _prop("Basin", Vector3(-0.35, 0.68, 0.45)), _prop("Basin", Vector3(-0.1, 0.35, 0.0)))
	for x: float in [-0.156, 0.156]:
		await _use(_prop("Basin", Vector3(x, 0.45, -0.05)), "TURN OFF TAP", 0.5)
	_check(flows.all(func(n: Node) -> bool: return not n.visible and not n.get_meta(&"sound").playing), "taps shut, no sound")


func _hold(down: bool) -> void:
	var e := InputMap.action_get_events(&"pee")[0].duplicate() as InputEventKey
	e.pressed = down
	Input.parse_input_event(e)


func _pee() -> void:
	_check((InputMap.action_get_events(&"pee")[0] as InputEventKey).physical_keycode == KEY_P, "the key is P")
	var room := await _enter_wc()
	var s: PeeStream = room.stream
	_hold(true)
	await _secs(0.4)
	_check(not s.running, "nothing with the door open")
	_hold(false)
	room.door.toggle()
	await _secs(0.9)
	_check(not room.door.is_open and room.can_pee(), "door shut: the key works")
	room.lid.toggle()
	await _secs(0.8)
	await _aim(_prop("Toilet", Vector3(0.12, 0.3, 0.0)))
	await _shot("50_hint")
	_hold(true)
	var wet := 0.0
	var best := -90.0
	# Looks up and down until the stream meets the water, as a player would.
	for deg in range(-70, -9, 4):
		_player.get_node("Head").rotation.x = deg_to_rad(deg)
		s.hits_water = 0.0
		await _secs(0.5)
		if s.hits_water > wet:
			wet = s.hits_water
			best = deg
	print("      best aim %d deg, share in the water %.2f" % [best, wet])
	_check(wet > 0.5, "the stream reaches the water")
	_player.get_node("Head").rotation.x = deg_to_rad(best)
	await _secs(3.0)
	await _shot("51_into_the_bowl")
	await _shot_from("52_stream_side", _at(-6.1, 1.35, -4.75), _at(-6.4, 0.55, -5.7))
	_check(room.yellow > 0.3, "the water turns yellow (%.2f)" % room.yellow)
	# --- floor, wall, basin
	for k: Array in [["floor", _at(-5.0, 0.1, -4.9)], ["wall", _at(-6.0, 1.0, -4.5)], ["basin", _prop("Basin", Vector3(0.0, 0.3, 0.1))]]:
		await _aim(k[1])
		await _secs(1.6)
		_check(s.trace_count() > 40, "traces on the %s (%d)" % [k[0], s.trace_count()])
		await _shot("53_traces_" + k[0])
	_hold(false)
	await _secs(0.5)
	_check(not s.running, "stops when the key is let go")
	var t := 0.5
	while s.trace_count() > 0 and t < 6.0:
		await physics_frame
		t += 1.0 / 60.0
	_check(t < 3.2 and s.is_idle(), "every trace is gone %.1f s after the last drop left" % t)
	var oldest := 0.0
	_hold(true)
	for i in 240:
		await physics_frame
		for tr in s._traces:
			oldest = maxf(oldest, tr.age)
	_hold(false)
	_check(oldest <= 2.02 and oldest > 1.9, "a trace lives 2 s (%.2f)" % oldest)
	room.flush()
	await _secs(7.0)
	_check(room.yellow < 0.01 and not room.flushing, "flushed: the water is clear")


## Traffic: gone at the end of the road, and after 5 s when it cannot get there; the wall does not stop it.
func _road() -> void:
	var tm := root.get_node("TrafficManager")
	tm.process_mode = Node.PROCESS_MODE_INHERIT
	await _stand(_at(12.0, 0.15, 2.0), _at(40.0, 1.0, -20.0))
	await _secs(1.0)
	tm.active_traffic_count = 0
	for c in tm.active_cars.duplicate():
		tm.recycle(c)
	var lane: TrafficLane = tm.lanes.filter(func(l: TrafficLane) -> bool: return String(l.name) == "Highway_fwd")[0]
	var put := func(off: float, speed: float) -> TrafficAI:
		var c: TrafficAI = tm._obtain(tm.car_models[0])
		c.manager = tm
		c.place(lane, off, speed, false)
		tm.active_cars.append(c)
		return c
	# --- one that drives: past the wall and off at the end, in full view
	var a: TrafficAI = put.call(lane.length - 230.0, 15.0)
	var t := 0.0
	var last := 0.0
	var slowest := INF
	while tm.active_cars.has(a) and t < 40.0:
		await physics_frame
		t += 1.0 / 60.0
		last = a.lane_offset if a.lane else last
		slowest = minf(slowest, a.forward_speed()) if a.lane else slowest
	_check(t < 40.0 and lane.length - last < 8.0, "a car drives through the wall and vanishes %.1f m from the end after %.1f s (never slower than %.1f m/s)" % [lane.length - last, t, slowest])
	# --- one that stands still short of the end
	var b: TrafficAI = put.call(lane.length - 90.0, 0.0)
	b.cruise_speed = 0.0
	t = 0.0
	while tm.active_cars.has(b) and t < 12.0:
		await physics_frame
		t += 1.0 / 60.0
	_check(absf(t - 5.0) < 0.5, "a car stuck on the way vanishes after %.1f s" % t)
	# --- one standing before the station stays
	var c: TrafficAI = put.call(lane.length - 330.0, 0.0)
	c.cruise_speed = 0.0
	await _secs(6.5)
	_check(tm.active_cars.has(c), "a car waiting on the road before the station stays")


## Runs from the lot towards the forest all round: the wall must hold, but not right at the asphalt.
func _on_foot() -> void:
	for k: Array in [["west", _at(-14.0, 0.2, -6.0), Vector3(-1, 0, 0), 15.0], ["behind", _at(2.0, 0.2, -15.0), Vector3(0, 0, -1), 16.3],
			["behind left", _at(-13.0, 0.2, -15.0), Vector3(-0.7, 0, -0.7), 0.0], ["behind right", _at(13.0, 0.2, -15.0), Vector3(0.7, 0, -0.7), 0.0],
			["north-east", _at(16.0, 0.2, -10.0), Vector3(0.6, 0, -0.8), 0.0], ["up the highway", _at(24.0, 0.6, 4.0), Vector3(0.6, 0, -0.8), 0.0],
			["across the highway", _at(48.0, 1.0, 12.0), Vector3(0.0, 0, -1), 0.0]]:
		_player.global_position = k[1]
		_player.velocity = Vector3.ZERO
		await _secs(0.4)
		var goal: Vector3 = _player.global_position + k[2] * 60.0
		Input.action_press(&"sprint")
		Input.action_press(&"move_forward")
		var went := 0.0
		for i in 220:
			_look(goal + Vector3.UP * 1.65)
			await physics_frame
		went = (_player.global_position - (k[1] as Vector3)).dot(k[2])
		Input.action_release(&"move_forward")
		Input.action_release(&"sprint")
		var p := _player.global_position - _site.global_position
		print("      %s: stopped at %s after %.1f m" % [k[0], p.snapped(Vector3.ONE * 0.1), went])
		var beyond := Vector2(p.x - 28.35, p.z + 5.6).cross(Vector2(51.45, 30.8).normalized())      # Of the slanted wall.
		_check(went < 14.0 and p.y > -4.0 and (absf(p.x) < 17.2 and p.z > -18.5 or p.x > 17.2 and beyond < 0.0), "%s: held by the wall" % k[0])
		if float(k[3]) > 0.0:
			var gap := absf(p.dot(k[2])) - float(k[3])
			_check(gap > 0.3 and gap < 3.0, "%s: %.1f m beyond the asphalt" % [k[0], gap])
	# --- the ways that must stay open
	for k: Array in [["highway, away from the wall", _at(18.0, 0.4, 16.0), Vector3(0.1, 0, 1)], ["lake road", _at(-9.0, 0.3, 21.0), Vector3(-0.72, 0, -0.69)]]:
		_player.global_position = k[1]
		await _secs(0.4)
		Input.action_press(&"sprint")
		Input.action_press(&"move_forward")
		for i in 240:
			_look(_player.global_position + k[2] * 20.0 + Vector3.UP * 1.65)
			await physics_frame
		Input.action_release(&"move_forward")
		Input.action_release(&"sprint")
		var went := (_player.global_position - (k[1] as Vector3)).length()
		_check(went > 14.0, "%s is free (%.1f m)" % [k[0], went])


## The player's car against the wall across the highway: stops, no crash, no sound of its own.
func _by_car() -> void:
	_car.call("_enter_car", _player)
	await _secs(1.6)
	_car.set("ignition_on", true)
	var lane: TrafficLane = null
	for l: TrafficLane in root.get_node("TrafficManager").lanes:
		if String(l.name) == "Highway_fwd":
			lane = l
	var near := lane.closest_offset(_site.global_position)
	var crashed := [false]
	var sensor := _car.find_children("*", "Area3D", true, false).filter(func(n: Node) -> bool: return n.has_signal(&"crashed"))[0] as Area3D
	sensor.crashed.connect(func(_b: Node, _s: float) -> void: crashed[0] = true)
	var from := lane.transform_at(near - 25.0)
	_car.global_transform = Transform3D(from.basis, from.origin + Vector3.UP * 0.3)
	_car.linear_velocity = from.basis.z * 18.0
	_car.angular_velocity = Vector3.ZERO
	var before := {}
	for p in _scene.find_children("*", "AudioStreamPlayer3D", true, false) + _scene.find_children("*", "AudioStreamPlayer", true, false):
		before[p] = p.playing
	var started := []
	var far := 0.0
	var hit_speed := 0.0
	var prev := 18.0
	Input.action_press(&"car_accelerate")
	for i in 330:
		var ahead := lane.transform_at(lane.closest_offset(_car.global_position) + 12.0).origin
		var x := _car.to_local(ahead).x
		for a in [&"car_steer_left", &"car_steer_right"]:
			Input.action_release(a)
		if absf(x) > 0.4 and _car.linear_velocity.length() > 4.0:
			Input.action_press(&"car_steer_left" if x > 0.0 else &"car_steer_right")
		await physics_frame
		far = maxf(far, lane.closest_offset(_car.global_position) - near)
		var v := _car.linear_velocity.length()
		if prev - v > 3.0:
			hit_speed = maxf(hit_speed, prev)
			for p in before:
				if is_instance_valid(p) and p.playing and not before[p] and not String(p.name).begins_with("Engine") and not String(p.name).begins_with("Water"):
					started.append(p.name)
		prev = v
	for a in [&"car_accelerate", &"car_steer_left", &"car_steer_right"]:
		Input.action_release(a)
	var at := _car.global_position - _site.global_position
	var edge := Vector2(at.x - clampf(at.x, -15.0, 15.0), at.z - clampf(at.z, -16.3, 7.2)).length()
	print("      hit at %.0f km/h, stopped at %s, %.1f m along the road past the station, %.1f m from the asphalt" % [hit_speed * 3.6, at.snapped(Vector3.ONE * 0.1), far, edge])
	_check(hit_speed > 5.0 and edge > 9.0 and edge < 14.5, "the wall stops the car about 10 m from the station")
	_check(not crashed[0] and bool(_car.get("driving")), "no crash scene")
	_check(started.is_empty(), "no sound from the wall %s" % [started])
	await _shot("60_car_at_wall")
