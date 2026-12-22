extends SceneTree
## FPS benchmark of ForestHighway vegetation: a free camera stands at fixed points along the highway, at eye height,
## looking down the road. Each point: warm-up, then the average frame time over MEASURE frames. Saves a screenshot per
## point. Not headless (needs the real renderer).
##   godot --path <project> -s res://tests/vegetation_perf_bench.gd -- --preset=high --out=<folder> [--tag=before]
## The user's settings.cfg is not touched (values are changed in memory only, vsync off).

const Builder = preload("res://scripts/tools/build_forest_highway_road.gd")
const SCENE := "res://scenes/ForestHighway.tscn"
const POINTS := [60.0, 420.0, 900.0, 1400.0, 1950.0, 2500.0]   # highway offsets, metres
const WARM := 150
const MEASURE := 300

var _scene: Node
var _cam: Camera3D
var _curve: Curve3D
var _f := 0
var _i := -1
var _t := 0.0
var _n := 0
var _calls := 0.0
var _prims := 0.0
var _out := "user://bench"
var _tag := "run"
var _preset := "high"
var _rows: Array[String] = []
var _sum_ms := 0.0
var _hide: PackedStringArray = []
var _gpu := 0.0
var _drop: PackedStringArray = []      # cost experiments: streamed tiers whose mesh file name contains one of these
var _gpu_rows: Array[float] = []


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--preset="):
			_preset = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a.begins_with("--tag="):
			_tag = a.get_slice("=", 1)
		elif a.begins_with("--drop="):
			_drop = a.get_slice("=", 1).split(",")
		elif a.begins_with("--hide="):
			_hide = a.get_slice("=", 1).split(",")
	DirAccess.make_dir_recursive_absolute(_out)
	_scene = load(SCENE).instantiate()
	_scene.add_to_group(&"no_pause")
	root.add_child(_scene)
	current_scene = _scene


func _settings() -> Node:
	return root.get_node_or_null("Settings")


func _process(delta: float) -> bool:
	_f += 1
	paused = false
	if _f == 5:
		var s := _settings()
		if s:
			var g: Dictionary = s.values.graphics
			for k in s.PRESETS[_preset]:
				g[k] = s.PRESETS[_preset][k]
			g.preset = _preset
			g.vsync = false
			g.fps_limit = 0
			g.display_mode = "windowed"
			g.resolution = "1920x1080"
			s.apply_all()
		var forest := _scene.get_node_or_null("Environment/Forest")
		if forest and not _drop.is_empty():
			for tier in forest.data.tiers:
				for d in _drop:
					if String(tier.mesh.resource_path.get_file()).contains(d):
						tier.out = -10000.0
		for h in _hide:      # cost experiments: hide whole node branches
			var n := _scene.get_node_or_null(h)
			if n:
				n.visible = false
		_curve = Builder.highway_curve(_scene.get_node("RoadManager/Highway"))
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		_cam = Camera3D.new()
		_cam.fov = 75.0
		_cam.far = 4000.0
		_scene.add_child(_cam)
		_next()
		return false
	if _i < 0:
		return false
	var k := _f - _t
	var warm := WARM * 4 if _i == 0 else WARM      # first point also waits for shader compilation
	k -= warm - WARM
	if k > WARM and k <= WARM + MEASURE:
		_sum_ms += delta * 1000.0
		_n += 1
		_gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		_calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		_prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	elif k == WARM + MEASURE + 1:
		var ms := _sum_ms / _n
		_gpu_rows.append(_gpu / _n)
		_rows.append("point %d (o=%4.0f): %6.2f ms  %6.1f fps  GPU %5.2f ms  draw calls %5.0f  primitives %8.0f" % [
			_i, POINTS[_i], ms, 1000.0 / ms, _gpu / _n, _calls / _n, _prims / _n])
		print(_rows[-1])
		var img := root.get_texture().get_image()
		img.save_png("%s/%s_p%d.png" % [_out, _tag, _i])
		if _i + 1 >= POINTS.size():
			_finish()
			return true
		_next()
	return false


func _next() -> void:
	_i += 1
	_t = _f
	_sum_ms = 0.0
	_gpu = 0.0
	_n = 0
	_calls = 0.0
	_prims = 0.0
	var o: float = POINTS[_i]
	var p := _curve.sample_baked(o)
	var ahead := _curve.sample_baked(o + 40.0)
	var side := (ahead - p).normalized().cross(Vector3.UP)
	var eye := p + side * 1.75 + Vector3.UP * 1.6
	_cam.global_position = eye
	_cam.look_at(ahead + side * 1.75 + Vector3.UP * 1.2)
	_cam.make_current()


func _finish() -> void:
	var total := 0.0
	for r in _rows:
		total += float(r.get_slice(" ms", 0).get_slice(":", 1))
	var avg := total / _rows.size()
	var gpu := 0.0
	for g in _gpu_rows:
		gpu += g
	gpu /= _gpu_rows.size()
	_rows.append("%s, preset %s, %dx%d: average %.2f ms = %.1f fps, GPU %.2f ms" % [_tag, _preset,
		root.size.x, root.size.y, avg, 1000.0 / avg, gpu])
	print(_rows[-1])
	var f := FileAccess.open("%s/%s_report.txt" % [_out, _tag], FileAccess.WRITE)
	f.store_string("\n".join(_rows) + "\n")
	f.close()
	quit()
