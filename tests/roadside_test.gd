extends SceneTree
## Checks the highway's roadside, the invisible borders, footsteps, outdoor sound and the radio knob in ForestHighway.
##   godot --headless --path <project> -s res://tests/roadside_test.gd
## Reads settings, writes none.

const Builder = preload("res://scripts/tools/build_forest_highway_road.gd")
const FENCE_AT := 1.25

var _s: Node
var _car: RigidBody3D
var _p: CharacterBody3D
var _hw: Curve3D
var _data
var _borders: Node
var _posts: Node
var _fails := 0
var _crashes := 0


func _initialize() -> void:
	change_scene_to_file("res://scenes/ForestHighway.tscn")
	_run()


func _check(name: String, ok: bool, text: String) -> void:
	if not ok:
		_fails += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, text])


func _wait(ticks: int) -> void:
	for i in ticks:
		var pm: Node = root.get_node("PauseMenu")
		if bool(pm.get("is_open")):
			pm.set("is_open", false)
			pm.set("visible", false)
		paused = false
		await physics_frame


func _tan(o: float) -> Vector3:
	var t := _hw.sample_baked(o + 1.0) - _hw.sample_baked(o - 1.0)
	return Vector3(t.x, 0.0, t.z).normalized()


func _at(o: float, lat: float) -> Vector3:
	var t := _tan(o)
	return _hw.sample_baked(o) + Vector3(t.z, 0.0, -t.x) * lat


func _lat(p: Vector3) -> float:
	var o := _hw.get_closest_offset(p)
	var t := _tan(o)
	return (p - _hw.sample_baked(o)).dot(Vector3(t.z, 0.0, -t.x))


func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, maxf(float(_data.get_height(p)), -500.0), p.z)


## Car at offset o, lat metres from the centre, turned by angle (deg, + = left) from the road, driving at kmh.
func _put_car(o: float, lat: float, angle: float, kmh: float) -> void:
	var d := _tan(o).rotated(Vector3.UP, deg_to_rad(angle))
	var pos := _at(o, lat)
	pos.y = maxf(pos.y, _ground(pos).y) + 0.12
	_car.global_transform = Transform3D(Basis(Vector3.UP, atan2(d.x, d.z)), pos)
	_car.linear_velocity = d * kmh / 3.6
	_car.angular_velocity = Vector3.ZERO
	var audio := _car.find_child("CarAudio", true, false)      # the jump to the start speed is not a hit
	audio.set("_prev_vel", _car.linear_velocity)
	audio.set("_impact_wait", 0.0)
	var sensor := _car.get_node("CrashSensor")
	sensor.set("_done", false)
	sensor.set("_speeds", [0.0, 0.0, 0.0, 0.0] as Array[float])


func _run() -> void:
	await _wait(60)
	_s = current_scene
	_car = _s.get_node("Car")
	_p = _s.get_node("Player")
	_data = _s.get_node("Terrain3D").data
	_borders = _s.get_node("Roadside/InvisibleBorders")
	_posts = _s.get_node("Roadside/MarkerPosts")
	_hw = Builder.highway_curve(_s.get_node("RoadManager/Highway"))
	var tm: Node = root.get_node("TrafficManager")
	tm.set("active_traffic_count", 0)
	for c in (tm.get("active_cars") as Array).duplicate():
		tm.call("recycle", c)
	# count fatal crashes instead of starting the cutscene
	var sensor := _car.get_node("CrashSensor")
	for c in sensor.get_signal_connection_list("crashed"):
		sensor.disconnect("crashed", c.callable)
	sensor.connect("crashed", func(_b: Node, _v: float) -> void: _crashes += 1)
	_static_checks()
	await _walk_checks()
	await _car_checks()
	await _radio_checks()
	print("RESULT %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)


# --------------------------------------------------------------------- placing

func _static_checks() -> void:
	var space := _p.get_world_3d().direct_space_state
	# poles stop things
	var env := _s.get_node("Environment")
	var poles := 0
	var solid := 0
	for kind in ["Pole_01_Transformer", "Pole_02_Standard"]:
		for mi in env.get_node(kind).get_children():
			for i in mi.multimesh.instance_count:
				var at: Vector3 = mi.position + mi.multimesh.get_instance_transform(i).origin
				if at.length() < 1.0 or DisplayServer.get_name() == "headless":
					continue
				poles += 1
				var q := PhysicsRayQueryParameters3D.create(at + Vector3(2, 1.2, 0), at + Vector3(0, 1.2, 0), 1)
				if not space.intersect_ray(q).is_empty():
					solid += 1
	if poles > 0:
		_check("poles", solid == poles, "%d of %d poles are solid" % [solid, poles])
	# signs: solid, out of the lane, feet in the ground
	var signs := 0
	var bad := PackedStringArray()
	for n in _s.get_node("Roadside/Signs").get_children():
		if not (n is StaticBody3D):
			continue
		signs += 1
		var at: Vector3 = n.global_position
		var lift := at.y - _ground(at).y
		var dist := absf(_lat(at)) if not String(n.name).contains("gravel") else 9.0
		if absf(lift) > 0.08 or dist < 4.9:
			bad.append("%s lift %.2f lat %.1f" % [n.name, lift, dist])
	_check("signs", signs >= 8 and signs <= 15 and bad.is_empty(), "%d signs, wrong: %s" % [signs, ", ".join(bad)])
	# barrier boxes: rails neither buried in the slope nor floating above it
	var buried := 0
	var floating := 0
	var count := 0
	var by_km := {}
	for cs in _s.get_node("Roadside/Barriers").get_children():
		count += 1
		var t: Transform3D = cs.global_transform
		var size: Vector3 = cs.shape.size
		var top := size.y * 0.5
		for x in [-0.45, 0.0, 0.45]:
			var q: Vector3 = t * Vector3(size.x * x, 0.0, 0.0)
			var over := q.y + top - _ground(q).y
			if over < 0.45:
				buried += 1
			elif over > 1.65:
				floating += 1
		var o := _hw.get_closest_offset(t.origin)
		if absf(_lat(t.origin)) < 9.0 and absf(t.origin.y - _hw.sample_baked(o).y) < 4.0:
			var km := int(o / 600.0)
			by_km[km] = int(by_km.get(km, 0)) + 1
	_check("barriers", buried == 0 and floating == 0, "%d pieces, %d buried points, %d floating" % [count, buried, floating])
	print("     barrier pieces per 600 m towards the intersection: ", by_km)


# --------------------------------------------------------------------- on foot

func _put_player(at: Vector3) -> void:
	_p.global_position = at + Vector3.UP * 0.15
	_p.velocity = Vector3.ZERO


func _walk_checks() -> void:
	var steps := _p.get_node("Footsteps")
	for c in [["asphalt", _at(700.0, 1.0)], ["gravel", _at(700.0, -4.7)], ["floor", Vector3(413, 21.3, -1003)],
			["gravel", _gravel_mid()], ["sand", _beach(steps)]]:
		var at: Vector3 = c[1]
		if c[0] != "floor":
			at.y = maxf(at.y, _ground(at).y)
		_put_player(at)
		await _wait(25)
		var got: String = steps.call("surface_below")
		_check("surface " + String(c[0]), got == c[0], "%s at %s" % [got, _p.global_position])
	var seen := {}
	for o in range(100, 3400, 60):
		for lat in [7.0, -9.0, 12.0]:
			var at := _ground(_at(o, lat))
			_put_player(at)
			await _wait(1)
			var k: String = steps.call("surface_below")
			seen[k] = int(seen.get(k, 0)) + 1
	_check("surface forest", seen.size() >= 2 and not seen.has("asphalt"), str(seen))
	# walking makes steps
	_put_player(_at(700.0, 1.0))
	_p.look_at(_p.global_position + _tan(700.0))
	await _wait(20)
	var before: int = steps.get("steps")
	Input.action_press(&"move_forward")
	await _wait(240)
	Input.action_release(&"move_forward")
	var n: int = int(steps.get("steps")) - before
	_check("steps", n >= 5 and n <= 9, "%d steps in 4 s, surface %s" % [n, steps.get("surface")])
	# road border: walk away from the road
	for c in [[900.0, 1.0], [2500.0, -1.0]]:
		var side: float = c[1]
		_put_player(_ground(_at(c[0], side * 11.0)))
		var out := _at(c[0], side * 40.0) - _at(c[0], 0.0)
		_p.look_at(_p.global_position + Vector3(out.x, 0, out.z).normalized())
		Input.action_press(&"move_forward")
		await _wait(260)
		Input.action_release(&"move_forward")
		var l := absf(_lat(_p.global_position))
		_check("road border %s" % ("left" if side > 0 else "right"), l > 12.0 and l < 14.0, "stopped %.1f m from the centre line" % l)
	# no border at the intersection
	_put_player(_ground(_at(3560.0, -10.0)))
	var away := _at(3560.0, -60.0) - _at(3560.0, 0.0)
	_p.look_at(_p.global_position + Vector3(away.x, 0, away.z).normalized())
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	await _wait(420)
	Input.action_release(&"sprint")
	Input.action_release(&"move_forward")
	_check("intersection open", absf(_lat(_p.global_position)) > 22.0, "got %.1f m from the centre line" % absf(_lat(_p.global_position)))
	# lake: wade in from the beach at the gravel road's end and from the highway's end
	for c in [["beach", _shore(Vector3(-205, 0, -1520), Vector3(230, 0, -1470))], ["highway end", _shore(Vector3(500, 0, -1190), Vector3(230, 0, -1470))]]:
		var start: Vector3 = c[1]
		_put_player(start)
		var to := Vector3(230, 0, -1470) - start
		_p.look_at(_p.global_position + Vector3(to.x, 0, to.z).normalized())
		Input.action_press(&"move_forward")
		var deepest := 0.0
		var wet := 0
		for i in 60:
			await _wait(12)
			deepest = maxf(deepest, 17.8 - _p.global_position.y)
			if steps.get("surface") == "water":
				wet += 1
		Input.action_release(&"move_forward")
		_check("lake from the " + String(c[0]), deepest > 0.25 and deepest < 0.75 and wet > 0, "waded to %.2f m deep, water steps %s" % [deepest, wet > 0])
	# water and wind outside
	var amb := _s.get_node("WorldAmbience")
	await _wait(120)
	var near := 0
	for i in 4:
		if (amb.get_node("Water%d" % i) as AudioStreamPlayer3D).playing:
			near += 1
	_check("water sound", near >= 1, "%d voices at the lake" % near)
	var wind := (amb.get_node("WindBed") as AudioStreamPlayer).volume_db
	var forest := (amb.get_node("ForestBed") as AudioStreamPlayer).volume_db
	_check("wind outside", maxf(wind, forest) > -30.0, "wind %.1f dB, forest loop %.1f dB" % [wind, forest])


func _gravel_mid() -> Vector3:
	return Builder.highway_curve(_s.get_node("RoadManager/GravelRoad")).sample_baked(400.0)


## A dry place with the sand texture near the water.
func _beach(steps: Node) -> Vector3:
	var line: PackedVector3Array = _borders.get("lake")
	for i in range(0, line.size(), 2):
		for turn in 8:
			var p := _ground(line[i] + Vector3(6, 0, 0).rotated(Vector3.UP, turn * TAU / 8.0))
			if p.y > 18.0 and p.y < 19.5 and steps.call("_terrain_surface", p) == "sand":
				return p
	return Vector3.ZERO


## The dry spot from which the water starts on the way from a to b.
func _shore(a: Vector3, b: Vector3) -> Vector3:
	var d := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
	var p := a
	for i in 400:
		if _ground(p).y < 17.85:
			return _ground(p - d * 1.0)
		p += d * 0.5
	return a


# ---------------------------------------------------------------------- the car

func _sit() -> void:
	_car.set("_player", _p)
	_car.call("_set_player_active", false)
	(_car.get("_camera") as Camera3D).make_current()
	_car.set("driving", true)
	_car.set("ignition_on", true)


func _car_checks() -> void:
	_sit()
	# marker posts
	var list: PackedVector3Array = _posts.get("posts")
	for kmh in [45.0, 100.0]:
		var pick := -1
		for i in range(0, list.size(), 2):
			var o := _hw.get_closest_offset(list[i])
			if o > (300.0 if kmh < 50.0 else 1000.0) and o < 3300.0 and _straight(o) and _lat(list[i]) < 0.0 and list[i] in _standing():
				pick = i
				break
		var o := _hw.get_closest_offset(list[pick])
		# the same coasting run in the lane, without a post, for comparison
		_put_car(o - 12.0, -1.75, 0.0, kmh)
		await _wait(int(16.0 / (kmh / 3.6) * 60.0))
		var free_v := _car.linear_velocity.length() * 3.6
		var before: int = _posts.call("standing")
		_crashes = 0
		_put_car(o - 12.0, _lat(list[pick]) + 0.3, 0.0, kmh)
		await _wait(int(16.0 / (kmh / 3.6) * 60.0))
		var v := _car.linear_velocity.length() * 3.6
		var gone: int = before - int(_posts.call("standing"))
		_check("marker post at %d km/h" % int(kmh), gone >= 1 and _crashes == 0 and v > free_v - 5.0, "%d knocked down, crashes %d, car at %.0f km/h, without a post %.0f" % [gone, _crashes, v, free_v])
	# invisible border at speed: stops the car, no death
	for o in [2000.0, 2700.0, 400.0, 3000.0]:
		var side := _open_side(o)
		if side == 0.0:
			continue
		_crashes = 0
		_put_car(o, side * 9.6, side * 65.0, 70.0)
		var far := 0.0
		var thud := _car.find_child("Impact", true, false) as AudioStreamPlayer3D
		thud.stop()
		var heard := false
		for i in 60:
			await _wait(2)
			heard = heard or (i < 20 and thud.playing)      # later the car may run on into a tree, which is heard
			far = maxf(far, absf(_lat(_car.global_position)))
		_check("border by car at %d m" % int(o), far < 14.2 and _crashes == 0 and not heard, "centre of the car got %.1f m from the centre line, crashes %d, impact sound %s" % [far, _crashes, heard])
	# guardrail: scraping along is survivable, straight into a fence is not
	var rail := _rail_place()
	_crashes = 0
	_put_car(rail.x, rail.y * 3.0, rail.y * 9.0, 85.0)
	var reach := 0.0
	for i in 60:
		await _wait(2)
		reach = maxf(reach, absf(_lat(_car.global_position)))
	_check("scraping a guardrail", _crashes == 0 and reach < 4.75, "crashes %d, car centre at most %.2f m from the centre line" % [_crashes, reach])
	_crashes = 0
	var bang := _car.find_child("Impact", true, false) as AudioStreamPlayer3D
	bang.stop()
	_put_car(rail.x, -rail.y * 2.0, rail.y * 85.0, 85.0)
	var banged := false
	for i in 30:
		await _wait(2)
		banged = banged or bang.playing
	_check("impact sound on a guardrail", banged, "heard %s" % banged)
	_check("head-on into a guardrail", _crashes == 1 and absf(_lat(_car.global_position)) < 5.0, "crashes %d" % _crashes)
	# sound in the cabin
	_put_car(300.0, -1.75, 0.0, 60.0)
	await _wait(60)
	var amb := _s.get_node("WorldAmbience")
	var wind := (amb.get_node("WindBed") as AudioStreamPlayer).volume_db
	var eb := AudioServer.get_bus_index("CarEngine")
	var cut := (AudioServer.get_bus_effect(eb, 0) as AudioEffectLowPassFilter).cutoff_hz
	_check("cabin", wind < -70.0 and cut < 600.0, "wind %.0f dB, engine low-pass %.0f Hz" % [wind, cut])


func _standing() -> PackedVector3Array:
	var out := PackedVector3Array()
	var list: PackedVector3Array = _posts.get("posts")
	for i: int in _posts.get("_slot"):
		out.append(list[i * 2])
	return out


func _straight(o: float) -> bool:
	return _tan(o - 14.0).angle_to(_tan(o + 8.0)) < 0.03


## A side of the road without rail, fence, trees or signs on the way to the border.
func _open_side(o: float) -> float:
	var space := _car.get_world_3d().direct_space_state
	for side in [1.0, -1.0]:
		var free := true
		for w in range(-3, 14):
			var a := _ground(_at(o + w, side * 9.0)) + Vector3.UP * 0.9
			var b := _ground(_at(o + w + 3.0, side * 16.5)) + Vector3.UP * 0.9
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1)).is_empty():
				free = false
		if free:
			return side
	return 0.0


func _rail_place() -> Vector2:
	var space := _car.get_world_3d().direct_space_state
	for o in range(120, 3000, 10):
		for side in [1.0, -1.0]:
			var ok := true
			for w in range(0, 60, 4):
				var a := _at(o + w, side * 2.0) + Vector3.UP * 0.35
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, _at(o + w, side * 6.0) + Vector3.UP * 0.35, 1))
				ok = ok and not hit.is_empty() and (hit.collider as Node).is_in_group(&"road_barrier")
			if ok and _tan(o).angle_to(_tan(o + 50.0)) < 0.2:
				return Vector2(o, side)
	return Vector2(130, 1)


# --------------------------------------------------------------------- the radio

func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = down
		root.push_input(e)
	await _wait(2)


func _radio_checks() -> void:
	var st: Node = root.get_node("Settings")
	_check("keys", (st.call("find_conflicts", st.call("default_bindings")) as Array).is_empty(), "no conflicts among the default keys")
	var radio := _car.get_node("Car/Interior/Radio")
	if not bool(radio.get("radio_on")):
		await _key(KEY_R)
	var start: int = radio.get("volume")
	await _wait(90)
	var music := radio.get_node("Music") as AudioStreamPlayer3D
	var db0 := music.volume_db
	var station: int = radio.get("station")
	await _key(KEY_UP)
	await _key(KEY_UP)
	await _wait(40)
	var up: int = radio.get("volume")
	var db1 := music.volume_db
	for i in 12:
		await _key(KEY_DOWN)
	await _wait(60)
	_check("radio knob", up == start + 2 and db1 > db0 + 4.0 and int(radio.get("volume")) == 0 and music.volume_db < -70.0 and int(radio.get("station")) == station,
		"%d -> %d (%.1f -> %.1f dB), then down to %d (%.0f dB); station unchanged" % [start, up, db0, db1, radio.get("volume"), music.volume_db])
	var hud: Node = root.get_node("VehicleHUD")
	_check("radio caption", String((hud.get("_volume") as Label).text).contains("0 / 10") and bool((hud.get("_volume") as Label).visible), (hud.get("_volume") as Label).text)
