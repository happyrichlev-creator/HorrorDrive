extends SceneTree
## Visual check of wind and falling leaves in ForestHighway: frames from fixed cameras, a few tenths of a second
## apart, plus a difference image (what moved between two frames, brightened).
##   godot --path <project> -s res://tests/vegetation_wind_preview.gd -- --out=<folder>

const Builder = preload("res://scripts/tools/build_forest_highway_road.gd")
const SCENE := "res://scenes/ForestHighway.tscn"
# [highway offset, side offset (m, + = left), height, look: yaw from the road (deg), pitch (deg), fov]
const SHOTS := [[60.0, -1.75, 1.6, 0.0, -2.0, 75.0], [60.0, -4.5, 1.6, -60.0, 8.0, 60.0], [900.0, -1.75, 1.6, 0.0, -6.0, 75.0],
	[1400.0, 4.0, 1.6, 75.0, -4.0, 60.0], [60.0, -1.75, 6.0, 0.0, -60.0, 75.0]]
const FRAMES := [0, 12, 24]      # frames (at 60 fps) after the warm-up

var _scene: Node
var _cam: Camera3D
var _curve: Curve3D
var _f := 0
var _shot := -1
var _t0 := 0
var _out := "user://wind_preview"
var _imgs: Array[Image] = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(_out)
	Engine.max_fps = 60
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
			s.values.graphics.resolution = "1920x1080"
			s.apply_all()
		if "--small-box" in OS.get_cmdline_user_args():
			_scene.get_node("WindAndLeaves")._process_mat.set_shader_parameter("extents", Vector3(3, 2, 3))
			_scene.get_node("WindAndLeaves")._process_mat.set_shader_parameter("size", 1.0)
		_curve = Builder.highway_curve(_scene.get_node("RoadManager/Highway"))
		_cam = Camera3D.new()
		_cam.far = 4000.0
		_scene.add_child(_cam)
		_next()
		return false
	if _shot < 0:
		return false
	var k := _f - _t0 - 1200
	if k in FRAMES:
		var img := root.get_texture().get_image()
		img.save_png("%s/shot%d_f%02d.png" % [_out, _shot, k])
		_imgs.append(img)
		if k == FRAMES[-1]:
			_diff()
			var leaves = _scene.get_node("WindAndLeaves")
			print("shot %d: leaves ratio %.2f, aabb %s, emitter %s, species %s, ground %s" % [_shot, leaves._particles.amount_ratio, leaves._particles.capture_aabb(), leaves._particles.global_position,
				leaves._process_mat.get_shader_parameter("species"), leaves._process_mat.get_shader_parameter("ground")])
			if _shot + 1 >= SHOTS.size():
				quit()
				return true
			_next()
	return false


func _diff() -> void:
	var a := _imgs[0]
	var b := _imgs[-1]
	var d := Image.create(a.get_width() / 2, a.get_height() / 2, false, Image.FORMAT_RGB8)
	for y in d.get_height():
		for x in d.get_width():
			var ca := a.get_pixel(x * 2, y * 2)
			var cb := b.get_pixel(x * 2, y * 2)
			var v := clampf((absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)) * 4.0, 0.0, 1.0)
			d.set_pixel(x, y, Color(v, v, v))
	d.save_png("%s/shot%d_motion.png" % [_out, _shot])
	_imgs.clear()


func _next() -> void:
	_shot += 1
	_t0 = _f
	var s: Array = SHOTS[_shot]
	var o: float = s[0]
	var p := _curve.sample_baked(o)
	var fwd := (_curve.sample_baked(o + 5.0) - p).normalized()
	var left := Vector3.UP.cross(fwd).normalized()
	_cam.global_position = p + left * s[1] + Vector3.UP * s[2]
	var dir := fwd.rotated(Vector3.UP, deg_to_rad(s[3]))
	_cam.look_at(_cam.global_position + dir)
	_cam.rotate_object_local(Vector3.RIGHT, deg_to_rad(s[4]))
	_cam.fov = s[5]
	_cam.make_current()
