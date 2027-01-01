extends "res://tests/refuel_test.gd"
## Jeffrey behind the counter: the prompt on him, the whole conversation line by line, the player held
## in place until it ends, and never a second time. Same options as refuel_test.gd, with --part=talk|leave

var _jeff: Node3D           # Untyped: naming his class here would compile it before the autoloads exist.
var _run_: Node


func _extra() -> void:
	_jeff = _site.get_node("Jeffrey")
	_run_ = root.get_node("DialogueRunner")
	match _part:
		"talk": await _talk()
		"leave": await _leave()
		_: _check(false, "--part= is missing or unknown")


func _key(action: StringName) -> void:
	var e := InputMap.action_get_events(action)[0].duplicate() as InputEventKey
	e.pressed = true
	Input.parse_input_event(e)
	await process_frame
	var r := e.duplicate() as InputEventKey
	r.pressed = false
	Input.parse_input_event(r)
	await process_frame


func _before(x: float, z: float) -> Vector3:
	return _jeff.to_global(Vector3(x, 0.05, z))


func _clip() -> String:
	return _jeff.anim.current_animation


func _talk() -> void:
	var hum := _site.get_node("FridgeHum") as AudioStreamPlayer3D
	_check(hum.playing and (hum.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "the refrigerators hum")
	await _secs(1.0)
	_check(_clip() == "Idle_Tired_Adjusted", "alone he is tired (%s)" % _clip())
	await _shot_from("01_alone", _before(1.3, 2.6) + Vector3.UP * 1.65, _before(0.0, 0.0) + Vector3.UP * 1.2)
	await _stand(_before(0.0, -0.75), _before(0.0, 0.0) + Vector3.UP * 1.3)
	_check(_prompt() == "-", "no talk from behind the counter (%s)" % _prompt())
	await _stand(_before(0.9, 2.1), _before(0.0, 0.0) + Vector3.UP * 1.35)
	await _secs(1.6)
	_check(_clip() == "Standing_Idle", "straightens up for a customer (%s)" % _clip())
	_check(_prompt() == "TALK", "prompt on Jeffrey: %s" % _prompt())
	await _shot("02_prompt")
	await _press()
	await _secs(0.25)
	_check(_run_.active and _run_.index == 0, "E starts the conversation")
	# --- held: keys and mouse do nothing, and nothing goes on without Space
	await _secs(1.0)
	var at := _player.global_position
	var yaw := _player.rotation.y
	for a in [&"move_forward", &"move_left", &"sprint"]:
		Input.action_press(a)
	for i in 50:
		var m := InputEventMouseMotion.new()
		m.relative = Vector2(25, 10)
		Input.parse_input_event(m)
		await physics_frame
	for a in [&"move_forward", &"move_left", &"sprint"]:
		Input.action_release(a)
	_check(_player.global_position.distance_to(at) < 0.01 and absf(angle_difference(_player.rotation.y, yaw)) < 0.01, "the player cannot move or turn (%.3f m)" % _player.global_position.distance_to(at))
	await _press()
	_check(_prompt() == "-" and _run_.index == 0, "E does nothing meanwhile")
	await _secs(6.0)
	_check(_run_.index == 0 and _run_.is_typed(), "the first line waits for Space")
	await _shot("03_line_01_waits")
	await _key(&"dialogue_next")
	# --- every line: half typed, filled by one press, gone on by the next
	var want := ["", "Checkout", "Checkout", "Checkout", "Talking", "Standing_Idle", "Talking", "Checkout", "Talking", "Checkout", "Talking"]
	for n in range(1, 11):
		_check(_run_.index == n, "line %d is on" % (n + 1))
		await _secs(0.6 if n in [5, 8] else 1.5)
		var l: DialogueLine = _run_.line()
		_check(_clip() == want[n], "line %d: %s" % [n + 1, _clip()])
		await _shot("04_line_%02d" % (n + 1))
		if n == 2:
			await _mouth()
		if not _run_.is_typed():
			await _key(&"dialogue_next")
			_check(_run_.index == n and _run_.is_typed(), "Space brings out the rest of line %d" % (n + 1))
			await _secs(0.3)
			if l.text.length() > 90:
				await _shot("05_longest_line")
		_check(_player.held, "still held")
		await _key(&"dialogue_next")
	# --- over
	await _secs(1.2)
	_check(not _run_.active and not _player.held, "over: the player is free")
	_check(absf(_player.camera.fov - _player.fov) < 0.01, "field of view is back")
	_check(root.get_node("SaveManager").story.has(&"jeffrey_station"), "remembered in the save")
	_check(await _walk(_before(1.6, 2.3), 0.15, 4.0), "the player walks again")
	await _aim(_before(0.0, 0.0) + Vector3.UP * 1.35)
	_check(_prompt() == "-", "no second conversation (%s)" % _prompt())
	await _secs(1.0)
	await _shot("06_sees_off")
	_player.global_position = _before(20.0, 20.0)
	await _secs(2.0)
	_check(_clip() == "Idle_Tired_Adjusted", "alone again (%s)" % _clip())


## The jaw moves while the letters come, and only a little.
func _mouth() -> void:
	var sk: Skeleton3D = _jeff.find_children("*", "Skeleton3D", true, false)[0]
	var jaw := sk.find_bone("Jaw")
	var rest := sk.get_bone_rest(jaw).basis.get_rotation_quaternion()
	var most := [0.0]
	var watch := func() -> void: most[0] = maxf(most[0], rad_to_deg(rest.angle_to(sk.get_bone_pose_rotation(jaw))))
	sk.skeleton_updated.connect(watch)
	await _secs(0.6)
	sk.skeleton_updated.disconnect(watch)
	_check(most[0] > 1.5 and most[0] < 9.0, "the mouth moves (%.1f degrees)" % most[0])


## The level is left in the middle of a line (pause menu): nothing may stay stuck.
func _leave() -> void:
	await _stand(_before(0.0, 2.1), _before(0.0, 0.0) + Vector3.UP * 1.35)
	await _press()
	await _secs(1.0)
	_check(_run_.active, "talking")
	change_scene_to_file("res://scenes/ForestHighway.tscn")
	await _secs(2.5)
	_find_nodes()
	_check(not _run_.active and not _player.held, "a reloaded level starts free")
	_jeff = _site.get_node("Jeffrey")
	await _stand(_before(0.0, 2.1), _before(0.0, 0.0) + Vector3.UP * 1.35)
	_check(_prompt() == "TALK", "and the conversation can begin again: %s" % _prompt())
