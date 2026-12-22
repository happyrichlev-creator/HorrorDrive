extends SceneTree
## Review shots of the highway, its verges, signs and barriers from fixed places along the road.
##   godot --path <project> --audio-driver Dummy -s res://tests/roadside_preview.gd -- --out=<folder> [--only=name,name]
## Writes to the settings in memory only, never to the user's settings file.

const Builder = preload("res://scripts/tools/build_forest_highway_road.gd")
const SCENE := "res://scenes/ForestHighway.tscn"
# name, highway offset, side (m, + = left), height, yaw from the road (deg, + = left), pitch (deg), fov
const SHOTS := [
	["start", 30.0, -1.75, 1.5, 0.0, -4.0, 70.0],
	["edge_close", 120.0, -2.6, 1.6, -35.0, -30.0, 65.0],
	["edge_left", 980.0, 2.4, 1.6, 30.0, -25.0, 65.0],
	["bend", 640.0, -1.75, 1.5, 0.0, -4.0, 70.0],
	["mid", 1340.0, -1.75, 1.5, 0.0, -4.0, 70.0],
	["drop", 2120.0, -1.75, 1.5, 0.0, -4.0, 70.0],
	["late", 3090.0, -1.75, 1.5, 0.0, -4.0, 70.0],
	["junction", 3440.0, -1.75, 1.5, 0.0, -4.0, 70.0],
	["high", 700.0, 0.0, 14.0, 0.0, -35.0, 70.0],
]

var _scene: Node
var _cam: Camera3D
var _curve: Curve3D
var _f := 0
var _t0 := 0
var _i := -1
var _out := "user://roadside_preview"
var _shots: Array = []


func _initialize() -> void:
	var only := PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a.begins_with("--only="):
			only = a.get_slice("=", 1).split(",")
		elif a.begins_with("--shot="):          # name:offset:side:height:yaw:pitch:fov
			var p := a.get_slice("=", 1).split(":")
			_shots.append([p[0], float(p[1]), float(p[2]), float(p[3]), float(p[4]), float(p[5]), float(p[6])])
	var all := only.is_empty() and _shots.is_empty()
	for s in SHOTS:
		if all or s[0] in only:
			_shots.append(s)
	DirAccess.make_dir_recursive_absolute(_out)
	_scene = load(SCENE).instantiate()
	_scene.add_to_group(&"no_pause")
	root.add_child(_scene)
	current_scene = _scene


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
		_curve = Builder.highway_curve(_scene.get_node("RoadManager/Highway"))
		_cam = Camera3D.new()
		_cam.far = 4000.0
		_scene.add_child(_cam)
		_next()
	elif _i >= 0 and _f - _t0 == 150:
		root.get_texture().get_image().save_png("%s/%s.png" % [_out, _shots[_i][0]])
		print("saved ", _shots[_i][0])
		if _i + 1 >= _shots.size():
			quit()
			return true
		_next()
	return false


func _next() -> void:
	_i += 1
	_t0 = _f
	var s: Array = _shots[_i]
	var o: float = s[1]
	var p := _curve.sample_baked(o)
	var fwd := _curve.sample_baked(minf(o + 5.0, _curve.get_baked_length())) - _curve.sample_baked(maxf(o - 1.0, 0.0))
	fwd.y = 0.0
	fwd = fwd.normalized()
	var left := Vector3.UP.cross(fwd).normalized()
	_cam.global_position = p + left * float(s[2]) + Vector3.UP * float(s[3])
	_cam.look_at(_cam.global_position + fwd.rotated(Vector3.UP, deg_to_rad(s[4])))
	_cam.rotate_object_local(Vector3.RIGHT, deg_to_rad(s[5]))
	_cam.fov = s[6]
	_cam.make_current()
