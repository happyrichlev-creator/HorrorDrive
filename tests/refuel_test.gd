extends SceneTree
## Plays the Pine Ridge station through: parks at a pump, fills up from the fuel door, tries the
## locked staff doors and the ordinary ones. Prints PASS / FAIL lines.
##   godot --path <project> --audio-driver Dummy -s res://tests/refuel_test.gd -- [--out=<folder>] [--quick] [--part=fill|rest|icon]
## Getting out of the car writes a checkpoint: run it with APPDATA pointing somewhere else.

var _out := ""
var _quick := false
var _part := ""            ## "fill": one whole refuel; "rest": other lanes and the doors; "icon": the fuel symbol; empty: all.
var _fails := 0
var _scene: Node
var _site: Node3D
var _car: RigidBody3D
var _player: CharacterBody3D
var _hud: Node
var _dash: Node
var _door: FuelDoor


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1)
			DirAccess.make_dir_recursive_absolute(_out)
		elif a.begins_with("--part="):
			_part = a.get_slice("=", 1)
		elif a == "--quick":
			_quick = true
	_run.call_deferred()


func _process(_d: float) -> bool:
	var pm := root.get_node_or_null("PauseMenu")      # Losing focus pauses the game.
	if pm and bool(pm.get("is_open")):
		pm.set("is_open", false)
		pm.set("visible", false)
	paused = false
	return false


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		_fails += 1


func _secs(t: float) -> Signal:
	return create_timer(t, false).timeout


func _shot(name: String) -> void:
	if _out == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_jpg("%s/%s.jpg" % [_out, name], 0.9)


func _shot_from(name: String, from: Vector3, to: Vector3) -> void:
	var before := root.get_camera_3d()
	var c := Camera3D.new()
	c.fov = 60.0
	_scene.add_child(c)
	c.global_position = from
	c.look_at(to)
	c.make_current()
	await process_frame
	await _shot(name)
	before.make_current()
	c.queue_free()


func _press() -> void:
	var e := InputMap.action_get_events(&"interact")[0].duplicate() as InputEventKey
	e.pressed = true
	Input.parse_input_event(e)
	await process_frame
	var r := e.duplicate() as InputEventKey
	r.pressed = false
	Input.parse_input_event(r)


func _stand(at: Vector3, look: Vector3) -> void:
	_player.global_position = at
	_player.velocity = Vector3.ZERO
	for i in 20:
		var eye := _player.global_position + Vector3.UP * 1.65
		var d := look - eye
		_player.rotation = Vector3(0.0, atan2(-d.x, -d.z), 0.0)
		(_player.get_node("Head") as Node3D).rotation = Vector3(atan2(d.y, Vector2(d.x, d.z).length()), 0.0, 0.0)
		await physics_frame


func _prompt() -> String:
	var t: Interactable = _hud.get("target")
	return t.prompt_text() if t else "-"


func _drive_in(at: Vector3, yaw: float, fuel: float, speed: float) -> void:
	if not bool(_car.get("driving")):
		_car.call("_enter_car", _player)
		await _secs(1.6)
	# Out of every lane first, so none of them still counts the car as inside.
	_car.global_transform = Transform3D(Basis(Vector3.UP, 0.0), _site.global_position + Vector3(-9.0, 0.05, 11.5))
	_car.linear_velocity = Vector3.ZERO
	for i in 6:
		await physics_frame
	_dash.set("fuel_level", fuel)
	_car.global_transform = Transform3D(Basis(Vector3.UP, yaw), _site.global_position + at)
	_car.set("ignition_on", true)
	_car.linear_velocity = _car.global_basis.z * speed
	_car.angular_velocity = Vector3.ZERO


## Drives into a lane and checks that the car ends up on the marks with the driver outside.
func _park_case(name: String, at: Vector3, yaw: float, speed: float, want: Vector3) -> void:
	await _drive_in(at, yaw, 0.35, speed)
	Input.action_press(&"car_accelerate")
	var t := 0.0
	while not bool(_car.get("_parking")) and t < 6.0:
		await physics_frame
		t += 1.0 / 60.0
	var took_over := bool(_car.get("_parking"))
	_check(took_over, "%s: the lane takes the car over (at %s)" % [name, (_car.global_position - _site.global_position).snapped(Vector3.ONE * 0.1)])
	var last := _car.global_position
	var jump := 0.0
	var rolled := 0.0
	var turned := 0.0
	var spin: float = _car.get("_wheels")[2].spin
	t = 0.0
	while (bool(_car.get("_parking")) or bool(_car.get("_busy"))) and t < 16.0:
		await physics_frame
		t += 1.0 / 60.0
		jump = maxf(jump, _car.global_position.distance_to(last))
		if _car.freeze:
			rolled += _car.global_position.distance_to(last)
			turned += absf(float(_car.get("_wheels")[2].spin) - spin) * 0.303
		spin = _car.get("_wheels")[2].spin
		last = _car.global_position
	Input.action_release(&"car_accelerate")
	var off := _car.global_position - _site.global_position - want
	_check(off.length() < 0.06, "%s: on the marks, off by %.3f m, %.1f s, largest step %.2f m" % [name, off.length(), t, jump])
	_check(absf(_car.global_basis.z.x) > 0.999, "%s: parallel to the island (%.4f)" % [name, _car.global_basis.z.x])
	_check(not bool(_car.get("driving")) and not bool(_car.get("ignition_on")), "%s: driver out, ignition off" % name)
	_check(bool(_car.get("fuel_locked")), "%s: car locked" % name)
	print("      glided %.2f m, wheels rolled %.2f m" % [rolled, turned])
	var here := _player.global_position
	await _secs(0.5)
	_check(_car.global_position.distance_to(last) < 0.03 and _player.global_position.distance_to(here) < 0.3, "%s: car and player stay put" % name)


func _go_to_flap() -> void:
	await _stand(_car.global_transform * Vector3(1.62, 0.05, -2.0), _car.global_transform * FuelDoor.FILLER)


func _run() -> void:
	change_scene_to_file("res://scenes/ForestHighway.tscn")
	for i in 90:
		await physics_frame
	_scene = current_scene
	root.get_node("TrafficManager").process_mode = Node.PROCESS_MODE_DISABLED
	var s := root.get_node("Settings")
	s.values.graphics.vsync = false
	s.values.gameplay.vhs = 0.0
	s.values.graphics.display_mode = "windowed"
	s.values.graphics.resolution = "1280x720"
	s.apply_all()
	_site = _scene.get_node("PineRidge")
	_car = _scene.get_node("Car")
	_player = _scene.get_node("Player")
	_hud = root.get_node("InteractionHUD")
	_dash = _car.get_node("DashboardController")
	_door = _car.get_node("FuelDoor")
	_check(_door.pumps.size() == 2 and _site.find_children("FuelBay_*", "", false, false).size() == 4, "two pumps, four lanes")
	if _quick:
		for p in _door.pumps:
			p.fill_time = 4.0

	if _part in ["", "icon"]:
		await _icon()
	if _part in ["", "fill"]:
		await _fill()
	if _part in ["", "rest"]:
		await _rest()
	print("RESULT: ", "PASS" if _fails == 0 else "%d FAILED" % _fails)
	quit()


## The fuel symbol beside the speedometer: off at 60 m, blinking at 45 m, gone again further out.
func _icon() -> void:
	var hud := _car.get_node("HUDLayer/SpeedHUD")
	_car.call("_enter_car", _player)
	await _secs(1.6)
	_car.freeze = true
	var pump: Node3D = _door.pumps[0].dispenser
	for k in [[60.0, false], [45.0, true], [60.0, false]]:
		_car.global_position = pump.global_position + Vector3(-k[0], 0.5, 0.0)
		await _secs(0.6)
		_check(bool(hud.near_station) == k[1] and (float(hud._badge) > 0.99) == k[1], "fuel symbol %s at %d m" % ["on" if k[1] else "off", k[0]])
		if k[1]:
			var low := 1.0
			var high := -1.0
			for i in 90:
				await physics_frame
				var b := sin(TAU * float(hud._blink))
				if b > 0.95 and high < 0.95:
					await _shot("19_fuel_symbol_lit")
				low = minf(low, b)
				high = maxf(high, b)
			_check(low < -0.9 and high > 0.9, "fuel symbol blinks")
	# Pulling up at a pump puts it out until the car has left the station; so does a full tank.
	for k in [["on again on coming back", 45.0, false, 0.6, true], ["out at the pump", 45.0, true, 0.6, false],
			["still out after filling up", 45.0, false, 0.6, false], ["out at 60 m", 60.0, false, 0.6, false],
			["on for the next visit", 45.0, false, 0.6, true], ["out with a full tank", 45.0, false, 1.0, false]]:
		_car.global_position = pump.global_position + Vector3(-k[1], 0.5, 0.0)
		_car.set("fuel_locked", k[2])
		_dash.set("fuel_level", k[3])
		await _secs(0.6)
		_check((float(hud._badge) > 0.99) == k[4] and (k[4] or float(hud._badge) < 0.01), "fuel symbol " + k[0])
	_car.freeze = false


func _fill() -> void:
	# --- the main run: lane south of the first pump, coming in crooked
	await _park_case("south lane", Vector3(-6.5, 0.05, 8.9), PI * 0.5 + 0.12, 6.0, Vector3(6.32, 0.0, 7.95))
	await _shot("01_out_of_the_car")
	await _shot_from("02_parked", _site.global_position + Vector3(-1.0, 3.2, 14.0), _car.global_position)
	await _stand(_car.global_transform * Vector3(1.45, 0.05, -0.1), _car.global_transform * Vector3(0.6, 0.9, -0.1))
	_check(_prompt() == "-", "no ENTER VEHICLE while locked (prompt: %s)" % _prompt())
	await _press()
	await _secs(1.5)
	_check(not bool(_car.get("driving")), "E at the driver's door does nothing")

	await _go_to_flap()
	await _shot("03_at_the_flap")
	_check(_prompt() == "USE", "prompt at the fuel door: %s" % _prompt())
	await _press()
	await _secs(0.35)
	await _shot("04_flap_open")
	await _secs(0.5)
	await _shot("05_nozzle_in_hand")
	await _secs(0.65)
	await _shot("06_going_in")
	var t := 0.0
	while not bool(_door.pumps[0].get("_filling")) and t < 4.0:
		await physics_frame
		t += 1.0 / 60.0
	_check(bool(_door.pumps[0].get("_filling")), "the pump runs")
	var began := Time.get_ticks_msec()
	await _secs(0.3)
	await _shot("07_filling")
	var c := _car.global_transform
	await _shot_from("08_nozzle_close", c * Vector3(1.75, 1.15, -2.7), c * Vector3(0.85, 0.65, -1.9))
	await _shot_from("09_hose", c * Vector3(3.2, 1.9, -4.6), c * Vector3(1.0, 0.4, -1.4))
	for i in 5:
		await physics_frame
	_check(_prompt() == "REFUELING", "prompt while filling: %s" % _prompt())
	var before: float = _dash.get("fuel_level")
	var display: Node3D = _door.pumps[0].get("_display")
	var early: String = display.total_text()
	var at := _door.pumps[0].dispenser.global_transform
	await _shot_from("17_display_running", at * Vector3(0.1, 1.25, 1.1), at * Vector3(0.08, 0.8, 0.25))
	await _stand(_site.global_position + Vector3(1.0, 0.15, -1.9), _site.global_position + Vector3(1.0, 1.4, -6.0))
	await _secs(1.0)
	await _shot("10_in_the_shop")
	_check(float(_dash.get("fuel_level")) > before and bool(_door.pumps[0].get("_filling")), "keeps filling with the player %.1f m away" % _player.global_position.distance_to(_door.pumps[0].dispenser.global_position))
	t = 0.0
	while bool(_door.pumps[0].get("_filling")) and t < 90.0:
		await physics_frame
		t += 1.0 / 60.0
	var due := (1.0 - float(_door.pumps[0].get("_start_level"))) * FuelPump.TANK_GALLONS
	_check(display.total_text() != early and absf(float(display.gallons_text()) - due) < 0.06 and absf(float(display.total_text()) - due * FuelPump.PRICE) < 0.006,
		"display: %s then $%s for %s gallons" % [early, display.total_text(), display.gallons_text()])
	await _secs(0.5)
	var rang := false
	for a in _door.pumps[0].dispenser.get_children():
		rang = rang or (a is AudioStreamPlayer3D and a.playing and a.stream == FuelPump.REGISTER_SOUND)
	_check(rang, "the cash register rings")
	await _shot_from("18_display_done", at * Vector3(0.1, 1.5, 2.6), at * Vector3(0.0, 0.8, 0.25))
	_check(is_equal_approx(float(_dash.get("fuel_level")), 1.0), "tank full after %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	await _secs(3.0)
	var flap: Node3D = _door.get_node("Hinge")
	_check(absf(flap.rotation.y) < 0.01, "flap shut again")
	_check((_door.pumps[0].dispenser.get_node("Nozzle_E") as Node3D).visible and (_door.pumps[0].dispenser.get_node("Nozzle_W") as Node3D).visible, "nozzles back on the pump")
	_check(not bool(_car.get("fuel_locked")), "car unlocked")
	await _stand(_car.global_transform * Vector3(1.45, 0.05, -0.1), _car.global_transform * Vector3(0.6, 0.9, -0.1))
	_check(_prompt() == "ENTER VEHICLE", "prompt at the car: %s" % _prompt())
	await _press()
	await _secs(1.8)
	_check(bool(_car.get("driving")), "the player can get in again")
	_car.set("ignition_on", true)
	Input.action_press(&"car_accelerate")
	await _secs(1.5)
	Input.action_release(&"car_accelerate")
	_check(not bool(_car.get("_parking")) and _car.global_position.distance_to(c.origin) > 1.0, "drives off, not caught again with a full tank")


func _rest() -> void:
	var c: Transform3D
	var t := 0.0
	# --- the other lanes and directions
	for p in _door.pumps:
		p.fill_time = 3.0
	for k in [["north lane", Vector3(15.5, 0.05, 2.9), -PI * 0.5 - 0.1, 4.0, Vector3(10.42, 0.0, 3.45), "11"],
			["wrong side", Vector3(-6.0, 0.05, 3.6), PI * 0.5, 5.0, Vector3(6.32, 0.0, 3.45), "12"],
			["second pump", Vector3(4.6, 0.05, 13.2), PI * 0.5 + 0.55, 5.0, Vector3(12.0, 0.0, 7.95), "13"]]:
		await _park_case(k[0], k[1], k[2], k[3], k[4])
		await _go_to_flap()
		_check(_prompt() == "USE", "%s: prompt %s" % [k[0], _prompt()])
		await _press()
		await _secs(2.6)
		c = _car.global_transform
		await _shot_from(k[5] + "_" + String(k[0]).replace(" ", "_"), c * Vector3(3.4, 2.4, -5.4), c * Vector3(0.0, 0.4, -1.4))
		t = 0.0
		while bool(_car.get("fuel_locked")) and t < 12.0:
			await physics_frame
			t += 1.0 / 60.0
		_check(not bool(_car.get("fuel_locked")) and float(_dash.get("fuel_level")) > 0.999, "%s: filled and released" % k[0])

	# --- too fast: just passing through
	await _drive_in(Vector3(-5.0, 0.05, 8.6), PI * 0.5, 0.35, 14.0)
	await _secs(0.5)
	_check(not bool(_car.get("_parking")), "50 km/h through the lane is left alone")
	_dash.set("fuel_level", 1.0)
	_car.global_transform = Transform3D(Basis(Vector3.UP, 0.0), _site.global_position + Vector3(-7.0, 0.1, 9.5))
	_car.linear_velocity = Vector3.ZERO
	await _secs(1.0)
	_car.call("_exit_car")
	await _secs(1.6)

	# --- doors
	var model := _site.get_node("Model")
	for d in [["Hinge_STAFF_ONLY", Vector3(0, 0, -1.3)], ["Hinge_STAFF_ONLY_001", Vector3(-1.3, 0, 0)], ["Hinge_STAFF_ONLY_002", Vector3(1.3, 0, 0)]]:
		var h := model.get_node(d[0]) as MeshInstance3D
		var mid := h.global_transform * h.get_aabb().get_center()
		await _stand(Vector3(mid.x, _site.global_position.y + 0.1, mid.z) + d[1], mid + Vector3(0, 0.2, 0))
		var rest := h.rotation.y
		var text := _prompt()
		if d[0] == "Hinge_STAFF_ONLY_002":
			await _shot("14_staff_door")
		await _press()
		var most := 0.0
		var heard := false
		for i in 50:
			await physics_frame
			most = maxf(most, absf(h.rotation.y - rest))
			for a in h.find_children("*", "AudioStreamPlayer3D", true, false):
				heard = heard or (a as AudioStreamPlayer3D).playing
		_check(text == "OPEN DOOR" and most > 0.01 and most < 0.03 and is_equal_approx(h.rotation.y, rest) and heard,
			"%s: %s, sways %.1f deg, stays shut, sound %s" % [d[0], text, rad_to_deg(most), heard])
	for d in [["EntryHinge_L", Vector3(2.6, 0.1, 1.6)], ["Hinge_OFFICE", Vector3(-1.0, 0.1, -3.62)], ["Hinge_STOCK", Vector3(-1.0, 0.1, -6.18)], ["Hinge_RESTROOM", Vector3(-1.0, 0.1, -1.3)]]:
		var h := model.get_node(d[0]) as MeshInstance3D
		var door := _scene.get_node("Interactions/Door_" + d[0]) as HingedDoor
		var was := h.rotation.y
		_player.global_position = _site.global_position + Vector3(1.4, 0.15, -1.9)
		await _secs(0.2)
		door.toggle()
		await _secs(0.9)
		var leaf := h.global_transform * h.get_aabb().get_center() - _site.global_position
		print("      %s shut: leaf centre %s, rotated %.0f deg" % [d[0], leaf.snapped(Vector3.ONE * 0.01), rad_to_deg(h.rotation.y - was)])
		_check(not door.is_open and absf(absf(h.rotation.y - was) - PI * 0.5) < 0.01, "%s closes" % d[0])
	await _shot_from("15_doors_shut", _site.global_position + Vector3(2.6, 1.7, 5.0), _site.global_position + Vector3(2.6, 1.3, 0.0))
	var chiller := _scene.get_node("Interactions/Chiller_Chiller_002") as HingedDoor
	chiller.toggle()
	await _secs(0.8)
	await _shot_from("16_chiller", _site.global_position + Vector3(3.4, 1.6, -4.4), _site.global_position + Vector3(2.2, 1.2, -7.2))
	_check(chiller.is_open, "chiller opens")
