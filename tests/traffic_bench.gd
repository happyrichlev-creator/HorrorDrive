extends SceneTree
## FPS benchmark of the traffic on ForestHighway (needs the real renderer, not headless).
## A camera stands beside the highway at a few points while TrafficManager fills the road;
## average frame time is measured, then a wide and a close-up screenshot are saved.
##   godot --path <project> -s res://tests/traffic_bench.gd -- --preset=high --out=<folder> [--traffic=20] [--tag=traffic]
## The user's settings.cfg is not touched (values are changed in memory only, vsync off).

const SCENE := "res://scenes/ForestHighway.tscn"
const POINTS := [700.0, 1700.0, 2600.0]   # forward-lane offsets, metres
const WARM_S := 12.0
const MEASURE_S := 6.0

var _scene: Node
var _cam: Camera3D
var _f: int = 0
var _i: int = -1
var _t: float = 0.0
var _phase: int = 0
var _out: String = "user://traffic_bench"
var _tag: String = "traffic"
var _preset: String = "high"
var _traffic: int = 20
var _sum_ms: float = 0.0
var _n: int = 0
var _gpu: float = 0.0
var _rows: Array[String] = []
var _cars_seen: int = 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--preset="):
			_preset = a.get_slice("=", 1)
		elif a.begins_with("--out="):
			_out = a.get_slice("=", 1)
		elif a.begins_with("--tag="):
			_tag = a.get_slice("=", 1)
		elif a.begins_with("--traffic="):
			_traffic = int(a.get_slice("=", 1))
	DirAccess.make_dir_recursive_absolute(_out)
	_scene = load(SCENE).instantiate()
	_scene.add_to_group(&"no_pause")
	root.add_child(_scene)
	current_scene = _scene


func _tm() -> Node:
	return root.get_node_or_null("TrafficManager")


func _process(delta: float) -> bool:
	_f += 1
	paused = false
	if _f == 5:
		var s: Node = root.get_node_or_null("Settings")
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
		_tm().set("active_traffic_count", _traffic)
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		_cam = Camera3D.new()
		_cam.fov = 75.0
		_cam.far = 4000.0
		_scene.add_child(_cam)
		return false
	if _f < 30:
		return false
	if _i < 0:
		_next()
		return false
	_t += delta
	if _phase == 0 and _t > WARM_S:
		_phase = 1
		_t = 0.0
	elif _phase == 1:
		_sum_ms += delta * 1000.0
		_n += 1
		_gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		_cars_seen = maxi(_cars_seen, _count_physics())
		if _t > MEASURE_S:
			var ms: float = _sum_ms / _n
			_rows.append("point %d (o=%4.0f): %6.2f ms  %6.1f fps  GPU %5.2f ms  cars %d (physics %d)" % [
				_i, POINTS[_i], ms, 1000.0 / ms, _gpu / _n, (_tm().get("active_cars") as Array).size(), _cars_seen])
			print(_rows[-1])
			root.get_texture().get_image().save_png("%s/%s_p%d_wide.png" % [_out, _tag, _i])
			_phase = 2
			_t = 0.0
			_frame_nearest_car()
	elif _phase == 2:
		_frame_nearest_car()
		if _t > 1.5:
			root.get_texture().get_image().save_png("%s/%s_p%d_close.png" % [_out, _tag, _i])
			if _i + 1 >= POINTS.size():
				_finish()
				return true
			_next()
	return false


func _count_physics() -> int:
	var n: int = 0
	for c in _tm().get("active_cars"):
		if (c as TrafficAI).mode == TrafficAI.Mode.PHYSICS:
			n += 1
	return n


func _lane(idx: int) -> TrafficLane:
	return (_tm().get("lanes") as Array)[idx] as TrafficLane


func _next() -> void:
	_i += 1
	_t = 0.0
	_phase = 0
	_sum_ms = 0.0
	_gpu = 0.0
	_n = 0
	_cars_seen = 0
	var lane := _lane(0)
	var xf: Transform3D = lane.transform_at(POINTS[_i])
	var ahead: Vector3 = lane.position_at(POINTS[_i] + 60.0)
	# Stand on the right verge, eye height, looking along the road.
	_cam.global_position = xf.origin - xf.basis.x * 4.0 + Vector3.UP * 1.7
	_cam.look_at(ahead + xf.basis.x * 2.0 + Vector3.UP * 1.0)
	_cam.make_current()


## Close-up: follow the nearest physics car from behind and to the side.
func _frame_nearest_car() -> void:
	var best: TrafficAI = null
	var bd: float = INF
	for c in _tm().get("active_cars"):
		var car := c as TrafficAI
		if car.mode != TrafficAI.Mode.PHYSICS:
			continue
		var d: float = car.global_position.distance_to(_cam.global_position)
		if d < bd:
			bd = d
			best = car
	if best == null:
		return
	var b: Basis = best.global_basis
	var target: Vector3 = best.global_position + Vector3.UP * 0.8
	_cam.global_position = target - b.z * 7.5 - b.x * 3.5 + Vector3.UP * 1.2
	_cam.look_at(target)


func _finish() -> void:
	var total: float = 0.0
	for r in _rows:
		total += float(r.get_slice(" ms", 0).get_slice(":", 1))
	var avg: float = total / _rows.size()
	_rows.append("%s, preset %s, traffic %d, %dx%d: average %.2f ms = %.1f fps" % [_tag, _preset, _traffic,
		root.size.x, root.size.y, avg, 1000.0 / avg])
	print(_rows[-1])
	var f := FileAccess.open("%s/%s_report.txt" % [_out, _tag], FileAccess.WRITE)
	f.store_string("\n".join(_rows) + "\n")
	f.close()
	quit()
