extends SceneTree
## Plays the Pine Ridge station through: the one-time story stop at the right-hand pump, the whole
## fill-up by hand (nozzle, hose, fuel door, button, hook), coming back after a reload, filling up
## at the other pump, the locked staff doors and the ordinary ones. Prints PASS / FAIL lines.
##   godot --path <project> --audio-driver Dummy -s res://tests/refuel_test.gd -- [--out=<folder>] [--quick] [--fps=N] --part=story|leash|column|fill|again|other|doors|icon
## Getting out of the car writes a checkpoint: run it with APPDATA pointing somewhere else.

var _out := ""
var _quick := false
var _part := ""            ## Which part to run; each starts from a fresh level, so they can run side by side.
var _fps := 0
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
		elif a.begins_with("--fps="):     # A slow machine: the frame rate is held down to this.
			_fps = int(a.get_slice("=", 1))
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


func _pump(name: String) -> FuelPump:
	for p in _door.pumps:
		if p.dispenser.name == name:
			return p
	return null


func _put_car(at: Vector3, yaw: float, speed: float) -> void:
	_car.global_transform = Transform3D(Basis(Vector3.UP, yaw), _site.global_position + at)
	_car.linear_velocity = _car.global_basis.z * speed
	_car.angular_velocity = Vector3.ZERO


## Drives onto the forecourt from the road; returns whether the story took the car.
func _drive_on(seconds: float) -> bool:
	_put_car(Vector3(6.0, 0.3, 20.0), PI, 0.0)
	await _secs(0.5)
	_car.set("ignition_on", true)
	_put_car(Vector3(6.0, 0.3, 14.0), PI, 7.0)
	var t := 0.0
	while t < seconds:
		await physics_frame
		t += 1.0 / 60.0
		if bool(_car.get("_parking")):
			return true
		var p := _car.global_position - _site.global_position
		Input.action_press(&"car_brake" if p.z < 9.0 else &"car_accelerate")
		if p.z < 9.0:
			Input.action_release(&"car_accelerate")
	Input.action_release(&"car_brake")
	Input.action_release(&"car_accelerate")
	return false


func _look(at: Vector3) -> void:
	var d := at - (_player.get_node("Head") as Node3D).global_position
	_player.rotation = Vector3(0.0, atan2(-d.x, -d.z), 0.0)
	(_player.get_node("Head") as Node3D).rotation.x = atan2(d.y, Vector2(d.x, d.z).length())


## Walks with the movement keys, the way a player does. False if it does not get there.
func _walk(to: Vector3, near := 0.12, seconds := 5.0) -> bool:
	var t := 0.0
	while t < seconds:
		var way := to - _player.global_position
		way.y = 0.0
		if way.length() < near:
			break
		_look(_player.global_position + way.normalized() * 3.0 + Vector3.UP * 1.3)
		Input.action_press(&"move_forward")
		await physics_frame
		t += 1.0 / 60.0
	Input.action_release(&"move_forward")
	await _secs(0.25)
	return t < seconds


## Looks at a point and gives the HUD a moment; returns the prompt.
func _aim(at: Vector3) -> String:
	for i in 14:
		_look(at)
		await physics_frame
	return _prompt()


func _use(at: Vector3, want: String, wait: float) -> void:
	var got := await _aim(at)
	# On a slow machine a long frame can end the wait before the nozzle has finished moving.
	var late := 0
	while got != want and late < 6:
		late += 1
		print("      waiting for %s: got %s, nozzle moving: %s, player at %s" % [want, got, _door.nozzle.moving if _door.nozzle else false, (_player.global_position - _site.global_position).snapped(Vector3.ONE * 0.01)])
		got = await _aim(at)
	_check(got == want, "prompt \"%s\" (got \"%s\")" % [want, got])
	await _press()
	await _secs(wait)

func _run() -> void:
	change_scene_to_file("res://scenes/ForestHighway.tscn")
	for i in 90:
		await physics_frame
	root.get_node("TrafficManager").process_mode = Node.PROCESS_MODE_DISABLED
	var s := root.get_node("Settings")
	s.values.graphics.vsync = false
	s.values.gameplay.vhs = 0.0
	s.values.graphics.display_mode = "windowed"
	s.values.graphics.resolution = "1280x720"
	s.apply_all()
	if _fps > 0:
		Engine.max_fps = _fps
		await _secs(1.5)
		print("      running at %d FPS" % Engine.get_frames_per_second())
	_hud = root.get_node("InteractionHUD")
	_find_nodes()
	_check(_door.pumps.size() == 2 and _door.pumps.all(func(p: FuelPump) -> bool: return p.nozzles.size() == 2), "two pumps, two nozzles each")
	if _quick:
		for p in _door.pumps:
			p.fill_time = 4.0

	match _part:
		"icon": await _icon()
		"story": await _story()
		"leash": await _leash(-1.0)          # The open side of the pump.
		"column": await _leash(1.0)          # The canopy's column stands beside this nozzle.
		"fill": await _fill()
		"again": await _again()
		"other": await _other()
		"doors": await _doors()
		_: await _extra()
	print("RESULT: ", "PASS" if _fails == 0 else "%d FAILED" % _fails)
	quit()


## Parts of tests built on this one (station_test.gd).
func _extra() -> void:
	_check(false, "--part= is missing or unknown")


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


func _story() -> void:
	var sm := root.get_node("SaveManager")
	var pump := _pump("Dispenser_001")
	var d := pump.dispenser.global_transform
	_check(d.origin.x > _pump("Dispenser").dispenser.global_position.x and d.origin.x > (_site.get_node("Model/EntrySurround") as Node3D).global_position.x, "the story pump is right of the entrance")

	# --- the story stop
	_car.call("_enter_car", _player)
	await _secs(1.6)
	_dash.set("fuel_level", 0.4)
	_check(await _drive_on(6.0), "first time on the forecourt: the story takes the car")
	Input.action_release(&"car_brake")
	Input.action_release(&"car_accelerate")
	await _secs(2.6)
	_check(not bool(_car.get("_busy")) and not bool(_car.get("driving")) and bool(_car.get("fuel_locked")), "driver out, car locked")
	var filler := _car.global_transform * FuelDoor.FILLER
	var off := d.affine_inverse() * filler
	_check(absf(off.x) < 0.03, "fuel door level with the middle of the pump, off by %.3f m" % off.x)
	_check(_car.global_basis.x.dot(-d.basis.z) > 0.9995, "fuel door faces the pump squarely (%.5f)" % _car.global_basis.x.dot(-d.basis.z))
	print("      fuel door %.2f m from the middle of the pump, car y %.3f" % [off.z, _car.global_position.y - _site.global_position.y])
	await _shot("01_out_of_the_car")
	await _shot_from("02_parked", d * Vector3(4.6, 2.6, 6.6), d * Vector3(0.6, 0.5, 1.4))
	await _shot_from("03_from_above", d * Vector3(0.9, 3.6, 1.6), d * Vector3(0.8, 0.0, 1.2))
	await _secs(1.0)
	var cfg := ConfigFile.new()
	sm.call("save_checkpoint", _scene, "car_exit")
	cfg.load("user://savegame.cfg")
	_check(cfg.get_value("story", "flags", {}) == {"fuel_stop_done": true, "fuel_stop_pending": true}, "the save remembers the stop")
	_check(await _aim(_car.global_transform * Vector3(0.6, 0.9, -0.1)) == "-", "no ENTER VEHICLE while locked")
	_check(await _aim(filler) == "-", "nothing to do at the fuel door without the nozzle")


## The nozzle in the hand and the hose's hold on the player.
func _leash(s: float) -> void:
	await _arrive()
	var pump := _pump("Dispenser_001")
	var d := pump.dispenser.global_transform
	var filler := _car.global_transform * FuelDoor.FILLER
	var n: FuelNozzle = pump.nozzles.filter(func(x: FuelNozzle) -> bool: return x.side == s)[0]
	var hose: FuelHose = n.get_node("Hose")
	var grip := d * Vector3(0.7 * s, 0.78, 0.0)
	_check(await _walk(d * Vector3(1.25 * s, 0.0, 1.0)), "walks up to the nozzle")
	await _use(grip, "TAKE NOZZLE", 0.8)
	_check(n.state == FuelNozzle.State.HELD, "nozzle in the hand")
	await _shot("04_nozzle_in_hand")
	await _shot_from("05_hose_from_outside", d * Vector3(3.2 * s, 1.7, -1.2), d * Vector3(0.8 * s, 0.6, 0.6))
	_check(not (pump.dispenser.get_node("Nozzle_%s_001" % ("E" if s > 0.0 else "W")) as Node3D).visible and pump.dispenser.get_node("FuelHose_%s_001" % ("E" if s > 0.0 else "W")).mesh.get_surface_count() == 2, "hook stays on the pump, nozzle and modelled hose are gone")

	# --- the hose holds the player back, whichever way they run
	var worst := 0.0
	var worst_hose := 0.0
	var worst_jump := 0.0
	var lowest := INF
	for k in [Vector3(9, 0, 1), Vector3(5, 0, -6), Vector3(9, 0, 4), Vector3(0, 0, -9)]:
		var goal: Vector3 = d * Vector3(k.x * s, k.y, k.z)
		Input.action_press(&"sprint")
		Input.action_press(&"move_forward")
		var last := _player.global_position
		var longest := 0.0
		var long_for := 0
		for i in 150:
			_look(goal + Vector3.UP * 1.2)
			await physics_frame
			worst_jump = maxf(worst_jump, last.distance_to(_player.global_position))
			last = _player.global_position
			longest = maxf(longest, hose.current_length())
			long_for += int(hose.current_length() > 1.6)
			if i > 110:
				worst = maxf(worst, n.get_node("Body").global_position.distance_to(n.socket()))
				worst_hose = maxf(worst_hose, hose.current_length())
			for p in hose.points():
				lowest = minf(lowest, p.y - _site.global_position.y)
		var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
		var stood := _player.global_position - n.socket()
		stood.y = 0.0
		print("      running to %s: stopped %.2f m from the hose fitting, speed %.2f, hose %.3f m, at most %.3f m, over 1.6 m for %.1f s" % [k, stood.length(), speed, hose.current_length(), longest, long_for / 60.0])
		_check(stood.length() < 1.7, "the hose stops the player")
		if k == Vector3(9, 0, 1):
			await _shot("06_hose_taut")
			await _shot_from("07_hose_taut_outside", d * Vector3(2.6, 1.6, 3.2), d * Vector3(1.0, 0.7, 0.2))
		Input.action_release(&"move_forward")
		Input.action_release(&"sprint")
		await _walk(d * Vector3(1.25 * s, 0.0, 1.0), 0.15, 3.0)
	# --- around the post beside the nozzle and off: the hose must not stay caught on it
	var round_it: Array[Vector3] = [Vector3(1.75, 0, 0.75), Vector3(1.8, 0, -0.7), Vector3(0.95, 0, -0.75), Vector3(1.25, 0, 1.0)]
	if s > 0.0:      # The column stands in the way of the short cut: back the same way.
		round_it = [Vector3(1.75, 0, 0.75), Vector3(1.8, 0, -0.7), Vector3(1.8, 0, 0.75), Vector3(1.25, 0, 1.0)]
	for k in round_it:
		await _walk(d * Vector3(k.x * s, k.y, k.z), 0.2, 2.0)
	await _secs(1.5)
	_check(hose.current_length() < 1.58 and float(_player.get("leash_length")) > 1.3, "after a round about the post the hose is free (%.3f m, reach %.2f)" % [hose.current_length(), _player.get("leash_length")])
	_check(worst <= 1.5, "nozzle never further than 1.5 m from the pump (%.3f)" % worst)
	_check(worst_hose < 1.62, "hose keeps its length (%.3f m at most)" % worst_hose)
	_check(lowest > -0.03, "hose stays above the ground (%.3f)" % lowest)
	_check(worst_jump < 0.12, "no jerks (largest step %.3f m)" % worst_jump)


## The whole fill-up: fuel door, nozzle in, button, half a minute, nozzle out, back on the hook.
func _fill() -> void:
	await _arrive()
	var pump := _pump("Dispenser_001")
	var d := pump.dispenser.global_transform
	var filler := _car.global_transform * FuelDoor.FILLER
	var n: FuelNozzle = pump.nozzles.filter(func(x: FuelNozzle) -> bool: return x.side > 0.0)[0]
	var hose: FuelHose = n.get_node("Hose")
	var grip := d * Vector3(0.7, 0.78, 0.0)
	await _walk(d * Vector3(1.25, 0.0, 1.0))
	await _use(grip, "TAKE NOZZLE", 0.8)
	_check(await _walk(_car.global_transform * Vector3(1.5, 0.0, -1.5), 0.15), "walks to the fuel door with the nozzle")
	_check(await _aim(d * Vector3(0.0, 0.55, 0.27)) == "-", "no START PUMP with the nozzle still in the hand")
	await _use(filler, "OPEN FUEL DOOR", 0.6)
	await _shot("08_flap_open")
	var getting := await _aim(filler)
	_check(getting == "INSERT NOZZLE", "prompt \"INSERT NOZZLE\" (got \"%s\")" % getting)
	await _press()
	await _secs(0.4)
	await _shot("09_going_in")
	await _secs(1.0)
	_check(n.state == FuelNozzle.State.IN_CAR and not pump.is_filling(), "nozzle in the car, the pump waits for the button")
	await _shot("10_inserted")
	var c := _car.global_transform
	await _shot_from("11_nozzle_close", c * Vector3(1.75, 1.15, -2.9), c * Vector3(0.95, 0.6, -1.9))
	await _shot_from("12_hose_hanging", d * Vector3(2.7, 1.5, 1.6), d * Vector3(0.2, 0.4, 0.8))
	_check(_player.get("leash_length") == 0.0, "the player is free again")
	var got := await _aim(d * Vector3(0.0, 0.55, 0.27))
	await _shot("13_buttons")
	_check(got == "START PUMP", "prompt \"START PUMP\" (got \"%s\")" % got)
	var before: float = _dash.get("fuel_level")
	await _press()
	await _secs(0.5)
	_check(pump.is_filling(), "the button starts the pump")
	await _shot("14_running")
	_check(await _aim(filler) == "REFUELING", "prompt while filling: %s" % _prompt())
	await _press()
	var t := 0.8
	while pump.is_filling() and t < 60.0:
		await physics_frame
		t += 1.0 / 60.0
	_check(is_equal_approx(float(_dash.get("fuel_level")), 1.0) and before < 0.5 and absf(t - pump.fill_time) < 1.0, "tank full after %.1f s" % t)
	_check(bool(_car.get("fuel_locked")) and n.state == FuelNozzle.State.IN_CAR, "the nozzle stays in until it is taken out")
	await _secs(1.0)
	_check(hose._rest > 40, "the hose has come to rest")

	# --- nozzle out, back on the hook
	await _walk(_car.global_transform * Vector3(1.5, 0.0, -1.5), 0.15)
	await _use(filler, "TAKE OUT NOZZLE", 1.3)
	_check(n.state == FuelNozzle.State.HELD and absf((_door.get_node("Hinge") as Node3D).rotation.y) < 0.01, "nozzle in the hand again, fuel door shut")
	_check(await _aim(filler) == "-", "a full tank takes no nozzle")
	_check(bool(_car.get("fuel_locked")), "car locked until the nozzle hangs")
	await _walk(d * Vector3(1.25, 0.0, 1.0), 0.15)
	await _use(grip, "HANG UP NOZZLE", 0.9)
	_check(n.state == FuelNozzle.State.HUNG and (pump.dispenser.get_node("Nozzle_E_001") as Node3D).visible and pump.dispenser.get_node("FuelHose_E_001").mesh.get_surface_count() == 3 and not hose.visible, "nozzle and hose back on the pump")
	_check(not bool(_car.get("fuel_locked")) and _player.get("leash_length") == 0.0, "car unlocked")
	await _shot("15_hung_up")
	_check(await _aim(grip) == "-", "nothing more to take with a full tank")


## Driving off and coming back with room in the tank, then the same after loading a save.
func _again() -> void:
	await _arrive()
	var sm := root.get_node("SaveManager")
	sm.story.erase(FuelStop.PENDING)      # As after a fill-up.
	_car.set("fuel_locked", false)
	await _walk(_car.global_transform * Vector3(1.45, 0.05, -0.1), 0.2)
	await _use(_car.global_transform * Vector3(0.6, 0.9, -0.1), "ENTER VEHICLE", 1.8)
	_check(bool(_car.get("driving")), "the player can get in again")
	_dash.set("fuel_level", 0.4)
	_check(not await _drive_on(5.0) and bool(_car.get("driving")), "second time: nobody takes the car")

	# --- the same after loading a checkpoint written after the fill-up
	sm.call("save_checkpoint", _scene, "car_exit")
	sm.story = {}
	sm.call("restart_checkpoint")
	await _secs(6.0)
	_find_nodes()
	for i in 60:
		await physics_frame
	_check(sm.story == {"fuel_stop_done": true} and not bool(_car.get("fuel_locked")), "loaded: the stop is done, car free (%s)" % sm.story)
	_car.call("_enter_car", _player)
	await _secs(1.6)
	_check(not await _drive_on(5.0) and bool(_car.get("driving")), "after loading: nobody takes the car")


## Filling up on one's own at the other pump.
func _other() -> void:
	var pump := _pump("Dispenser")
	pump.fill_time = 3.0
	var d := pump.dispenser.global_transform
	root.get_node("SaveManager").story = {FuelStop.DONE: true}
	_car.call("_enter_car", _player)
	await _secs(1.6)
	_dash.set("fuel_level", 0.5)
	_put_car(Vector3(d.origin.x - _site.global_position.x - 1.7, 0.1, -0.25), -PI * 0.5 + 0.05, 0.0)
	await _secs(1.0)
	_car.call("_exit_car")
	await _secs(1.6)
	var filler := _car.global_transform * FuelDoor.FILLER
	var n: FuelNozzle = pump.nozzles.filter(func(x: FuelNozzle) -> bool: return x.side < 0.0)[0]
	var grip := d * Vector3(-0.7, 0.78, 0.0)
	await _stand(d * Vector3(-1.0, -0.1, 1.0), grip)
	await _use(grip, "TAKE NOZZLE", 0.8)
	await _shot("16_other_side_in_hand")
	await _use(grip, "HANG UP NOZZLE", 0.8)
	_check(not bool(_car.get("fuel_locked")), "changed one's mind: car free")
	await _use(grip, "TAKE NOZZLE", 0.8)
	await _stand(d * Vector3(-0.5, -0.1, 1.0), filler)
	await _use(filler, "OPEN FUEL DOOR", 0.6)
	await _use(filler, "INSERT NOZZLE", 1.3)
	await _shot("17_other_side_inserted")
	await _use(d * Vector3(-0.2475, 0.55, 0.27), "START PUMP", 4.0)
	await _use(filler, "TAKE OUT NOZZLE", 1.3)
	await _use(grip, "HANG UP NOZZLE", 0.9)
	_check(not bool(_car.get("fuel_locked")) and float(_dash.get("fuel_level")) > 0.99, "filled up at the other pump")

	# --- parked with the wrong side to the pump: the hose does not reach
	_dash.set("fuel_level", 0.5)
	_put_car(Vector3(d.origin.x - _site.global_position.x + 1.9, 0.1, -0.25), PI * 0.5, 0.0)
	await _secs(1.0)
	_player.global_position = d * Vector3(-1.0, 0.0, 1.0)
	await _use(grip, "TAKE NOZZLE", 0.8)
	_check(not n.reaches(_door.inserted(0.0).origin), "wrong side: the hose does not reach")
	await _use(grip, "HANG UP NOZZLE", 0.8)


## To the state after the story stop.
func _arrive() -> void:
	_car.call("_enter_car", _player)
	await _secs(1.6)
	_dash.set("fuel_level", 0.4)
	_check(await _drive_on(6.0), "the story takes the car")
	Input.action_release(&"car_brake")
	Input.action_release(&"car_accelerate")
	await _secs(2.8)


func _find_nodes() -> void:
	_scene = current_scene
	_site = _scene.get_node("PineRidge")
	_car = _scene.get_node("Car")
	_player = _scene.get_node("Player")
	_dash = _car.get_node("DashboardController")
	_door = _car.get_node("FuelDoor")


func _doors() -> void:
	# --- doors
	var model := _site.get_node("Model")
	for d in [["Hinge_STAFF_ONLY", Vector3(0, 0, -1.3)], ["Hinge_STAFF_ONLY_001", Vector3(-1.3, 0, 0)], ["Hinge_STAFF_ONLY_002", Vector3(1.3, 0, 0)], ["Hinge_OFFICE", Vector3(1.2, 0, 0)], ["Hinge_STOCK", Vector3(1.2, 0, 0)]]:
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
	for d in [["EntryHinge_L", Vector3(2.6, 0.1, 1.6)], ["Hinge_RESTROOM", Vector3(-1.0, 0.1, -1.3)]]:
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
