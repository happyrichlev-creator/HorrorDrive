extends SceneTree
## Review shots and frame times around the Pine Ridge station.
##   godot --path <project> --audio-driver Dummy -s res://tests/pine_ridge_preview.gd -- --out=<folder> [--only=name,name]
## Writes to the settings in memory only, never to the user's settings file.

const SCENE := "res://scenes/ForestHighway.tscn"
# name, camera, target (metres from the station's origin)
const SHOTS := [
	["forecourt", Vector3(-3.0, 1.7, 12.5), Vector3(5.0, 1.6, 2.0)],
	["pumps", Vector3(1.6, 1.6, 9.0), Vector3(5.2, 0.9, 5.4)],
	["shopfront", Vector3(1.0, 1.6, 7.5), Vector3(2.6, 1.7, 0.0)],
	["highway", Vector3(-22.0, 3.0, 24.0), Vector3(4.0, 1.5, 0.0)],
	["parking", Vector3(-12.0, 2.2, 8.5), Vector3(-3.5, 0.6, 0.0)],
	["aisle", Vector3(2.6, 1.65, -1.0), Vector3(1.0, 1.2, -7.0)],
	["checkout", Vector3(4.7, 1.65, -1.6), Vector3(7.0, 1.2, -4.5)],
	["staff_west", Vector3(-7.6, 1.6, -7.6), Vector3(-4.9, 1.2, -6.0)],
	["east", Vector3(13.0, 1.7, -4.0), Vector3(8.8, 1.3, -1.5)],
	["pylon", Vector3(10.0, 1.7, 19.0), Vector3(5.7, 1.7, 14.0)],
	["pump_close", Vector3(4.6, 1.35, 7.3), Vector3(5.1, 0.9, 5.9)],
	["above", Vector3(-9.0, 14.0, 20.0), Vector3(2.0, 0.0, 0.0)],
]

var _cam: Camera3D
var _f := 0
var _t0 := 0
var _i := -1
var _out := "user://pine_ridge_preview"
var _only := PackedStringArray()
var _shots: Array = []
var _usec := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a.begins_with("--only="):
			_only = a.get_slice("=", 1).split(",")
	for s in SHOTS:
		if _only.is_empty() or s[0] in _only:
			_shots.append(s)
	DirAccess.make_dir_recursive_absolute(_out)
	var scene: Node = load(SCENE).instantiate()
	scene.add_to_group(&"no_pause")
	root.add_child(scene)
	current_scene = scene


func _process(_d: float) -> bool:
	_f += 1
	paused = false
	if _f == 5:
		var s := root.get_node_or_null("Settings")
		if s:
			s.values.graphics.vsync = false
			s.values.gameplay.vhs = 0.0
			s.values.graphics.display_mode = "windowed"
			s.values.graphics.resolution = "1600x900"
			s.apply_all()
		for n in ["TrafficManager", "VehicleHUD", "InteractionHUD"]:
			if root.has_node(n):
				root.get_node(n).process_mode = Node.PROCESS_MODE_DISABLED
		_cam = Camera3D.new()
		_cam.far = 4000.0
		_cam.fov = 70.0
		current_scene.add_child(_cam)
		_next()
	elif _i >= 0 and _f - _t0 == 60:
		_usec = Time.get_ticks_usec()
	elif _i >= 0 and _f - _t0 == 160:
		var ms := (Time.get_ticks_usec() - _usec) / 100000.0
		root.get_texture().get_image().save_jpg("%s/%s.jpg" % [_out, _shots[_i][0]], 0.9)
		print("SHOT %s %.1f ms draws %d prims %d vram %d MB" % [_shots[_i][0], ms, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
		if _i + 1 >= _shots.size():
			quit()
			return true
		_next()
	return false


func _next() -> void:
	_i += 1
	_t0 = _f
	var o: Vector3 = (current_scene.get_node("PineRidge") as Node3D).global_position
	_cam.global_position = o + (_shots[_i][1] as Vector3)
	_cam.look_at(o + (_shots[_i][2] as Vector3))
	_cam.make_current()
