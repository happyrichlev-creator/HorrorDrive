extends SceneTree
## Builds the traffic CarModel resources (vehicles/traffic/car_models/*.tres) from the
## imported .glb models, and the road-noise loop (vehicles/traffic/sfx/road_noise_loop.wav).
## Run headless from the project folder:
##   godot --headless --path . -s res://scripts/tools/build_traffic_car_models.gd
## It measures each model (which way it faces, where its wheels are, its size) and
## writes the model transform, wheel positions and collision box so every car fits
## the shared TrafficCar.tscn. Handling and sound values come from PRESETS below.
## Re-running overwrites the .tres files.

const MODEL_DIR := "res://vehicles/traffic/models/"
const OUT_DIR := "res://vehicles/traffic/car_models/"
const ROAD_NOISE := "res://vehicles/traffic/sfx/road_noise_loop.wav"

## Per model: handling (based on the player's car: 1200 kg, 6500 N, 13000 N brake,
## 36 m/s, grip 1.15/1.05) and sounds.
var PRESETS: Dictionary = {
	"fairheaven_sw_84": {
		"display_name": "Fairheaven SW 84", "spawn_weight": 4.0,
		"mass": 1250.0, "engine_force": 6500.0, "brake_force": 13000.0, "max_speed": 36.0,
		"friction_front": 1.15, "friction_rear": 1.05, "suspension_stiffness": 31.7,
		"cruise_factor": 1.0, "corner_lateral_accel": 3.2,
		"engine": "res://vehicles/CarSFX/Car_Engine_Loop.ogg", "engine_pitch": Vector2(0.8, 1.8),
		"tire": "res://vehicles/CarSFX/Tire_Skid_01.wav", "impact": "res://vehicles/CarSFX/Car_Hood_Close.ogg",
	},
	"shvan_92": {
		"display_name": "Shvan 92", "spawn_weight": 3.0,
		"mass": 1650.0, "engine_force": 7600.0, "brake_force": 16000.0, "max_speed": 33.0,
		"friction_front": 1.05, "friction_rear": 1.0, "suspension_stiffness": 27.0,
		"cruise_factor": 0.95, "corner_lateral_accel": 2.8,
		"engine": "res://vehicles/CarSFX/Car_Engine_Loop.ogg", "engine_pitch": Vector2(0.7, 1.55),
		"tire": "res://vehicles/CarSFX/Tire_Skid_02.wav", "impact": "res://vehicles/CarSFX/Car_Hood_Close.ogg",
		"redline_rpm": 5600.0,
	},
	"lct_3000_95": {
		"display_name": "LCT 3000 95", "spawn_weight": 1.5,
		"mass": 3300.0, "engine_force": 15000.0, "brake_force": 33000.0, "max_speed": 26.0,
		"friction_front": 1.0, "friction_rear": 0.95, "suspension_stiffness": 24.0,
		"cruise_factor": 0.82, "corner_lateral_accel": 2.2, "max_steer_deg": 34.0, "steer_speed": 1.6,
		"engine": "res://vehicles/CarSFX/Car_Engine_Loop_2.ogg", "engine_pitch": Vector2(0.55, 1.2),
		"engine_volume_db": -1.0, "redline_rpm": 4200.0, "idle_rpm": 650.0,
		"gear_top_speeds": PackedFloat32Array([6.0, 11.0, 17.0, 23.0, 28.0]),
		"tire": "res://vehicles/CarSFX/Tire_Skid_02.wav", "impact": "res://vehicles/CarSFX/Car_Door_Close.ogg",
		"impact_volume_db": 5.0, "road_volume_db": -3.0,
	},
	"bokaroo_67": {
		"display_name": "Bokaroo 67", "spawn_weight": 1.0,
		"mass": 1450.0, "engine_force": 8200.0, "brake_force": 12500.0, "max_speed": 40.0,
		"friction_front": 1.1, "friction_rear": 1.0, "suspension_stiffness": 28.0,
		"cruise_factor": 1.08, "corner_lateral_accel": 3.4,
		"engine": "res://vehicles/CarSFX/Car_Engine_Loop.ogg", "engine_pitch": Vector2(0.62, 1.5),
		"engine_volume_db": -1.5, "redline_rpm": 5400.0, "idle_rpm": 700.0,
		"tire": "res://vehicles/CarSFX/Tire_Skid_01.wav", "impact": "res://vehicles/CarSFX/Car_Hood_Close.ogg",
	},
}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_build_road_noise()
	for model_name: String in PRESETS:
		_build_model(model_name, PRESETS[model_name])
	quit()


# ---------------------------------------------------------------- models

func _build_model(model_name: String, preset: Dictionary) -> void:
	var path: String = MODEL_DIR + model_name + ".glb"
	var ps: PackedScene = load(path)
	if ps == null:
		push_error("missing " + path)
		return
	var root: Node3D = ps.instantiate()
	var wheels: Array[Dictionary] = []   # {name, centre, size}
	var parts: Array[Dictionary] = []    # {xf, aabb}
	_walk(root, Transform3D.IDENTITY, wheels, parts)
	root.free()
	if wheels.size() != 4:
		push_error("%s: found %d wheel meshes, need 4" % [model_name, wheels.size()])
		return

	# Longitudinal axis = the horizontal axis the wheels are spread along most.
	var mean := Vector3.ZERO
	for w in wheels:
		mean += w.centre as Vector3
	mean /= 4.0
	var spread_x: float = 0.0
	var spread_z: float = 0.0
	for w in wheels:
		var c: Vector3 = w.centre
		spread_x += absf(c.x - mean.x)
		spread_z += absf(c.z - mean.z)
	var axis: Vector3 = Vector3.RIGHT if spread_x > spread_z else Vector3.BACK
	var axle_a: Array[Dictionary] = []
	var axle_b: Array[Dictionary] = []
	for w in wheels:
		if ((w.centre as Vector3) - mean).dot(axis) > 0.0:
			axle_a.append(w)
		else:
			axle_b.append(w)
	var front: Array[Dictionary] = axle_a
	var rear: Array[Dictionary] = axle_b
	var a_is_front: bool = false
	for w in axle_a:
		if String(w.name).contains("_F"):
			a_is_front = true
	if not a_is_front:
		front = axle_b
		rear = axle_a
	var fwd_m: Vector3 = (_avg(front) - _avg(rear))
	fwd_m.y = 0.0
	fwd_m = fwd_m.normalized()
	var left_m: Vector3 = Vector3.UP.cross(fwd_m).normalized()
	# Model space -> car space (+X left, +Y up, +Z forward).
	var r: Basis = Basis(left_m, Vector3.UP, fwd_m).transposed()

	var radius: float = 0.0
	for w in wheels:
		radius += (w.size as Vector3).y * 0.5 * 0.25
	var car_wheels: Array[Vector3] = []
	var mid := Vector3.ZERO
	for w in wheels:
		var p: Vector3 = r * (w.centre as Vector3)
		car_wheels.append(p)
		mid += p * 0.25
	var ground: float = mid.y - radius
	var offset := Vector3(-mid.x, -ground, -mid.z)
	var to_car := Transform3D(r, offset)

	# FL, FR, RL, RR (front = +Z, left = +X).
	var by_z: Array[Vector3] = []
	for p in car_wheels:
		by_z.append(p + offset)
	by_z.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.z > b.z)
	var fr: Array[Vector3] = [by_z[0], by_z[1]]
	var rr: Array[Vector3] = [by_z[2], by_z[3]]
	fr.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x > b.x)
	rr.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x > b.x)
	var wheel_positions := PackedVector3Array([fr[0], fr[1], rr[0], rr[1]])

	var body := AABB()
	var first: bool = true
	for part in parts:
		var a: AABB = (to_car * (part.xf as Transform3D)) * (part.aabb as AABB)
		if first:
			body = a
			first = false
		else:
			body = body.merge(a)
	var bottom: float = maxf(radius * 0.85, body.position.y + 0.1)
	var top: float = body.end.y - (body.size.y * 0.04)
	var dims := Vector3(body.size.x * 0.88, top - bottom, body.size.z * 0.97)

	var m := CarModel.new()
	m.model_scene = ps
	m.model_rotation_deg = r.get_euler() * (180.0 / PI)
	m.model_offset = offset
	m.wheel_mesh_filter = "WheelStock"
	m.dimensions = dims
	m.collision_center = Vector3(body.get_center().x, (top + bottom) * 0.5, body.get_center().z)
	m.center_of_mass = Vector3(0.0, radius + 0.15 * dims.y, body.get_center().z * 0.3)
	m.wheel_radius = radius
	m.wheel_positions = wheel_positions
	m.engine_stream = load(String(preset.engine))
	m.tire_stream = load(String(preset.tire))
	m.impact_stream = load(String(preset.impact))
	m.road_stream = load(ROAD_NOISE)
	for key: String in preset:
		if key in ["engine", "tire", "impact"]:
			continue
		m.set(key, preset[key])
	var out: String = OUT_DIR + model_name + ".tres"
	var err: int = ResourceSaver.save(m, out)
	print("%s -> %s (err %d): radius %.3f, wheelbase %.2f, dims %s, rot %s, offset %s" % [
		model_name, out, err, radius, m.wheel_base(), dims.snapped(Vector3.ONE * 0.01),
		m.model_rotation_deg.snapped(Vector3.ONE * 0.1), offset.snapped(Vector3.ONE * 0.001)])


func _walk(node: Node, parent_xf: Transform3D, wheels: Array[Dictionary], parts: Array[Dictionary]) -> void:
	var xf: Transform3D = parent_xf
	if node is Node3D:
		xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var a: AABB = xf * mi.mesh.get_aabb()
		if String(mi.name).contains("WheelStock"):
			wheels.append({"name": String(mi.name), "centre": a.get_center(), "size": a.size})
		else:
			parts.append({"xf": xf, "aabb": mi.mesh.get_aabb()})
	for c in node.get_children():
		_walk(c, xf, wheels, parts)


func _avg(ws: Array[Dictionary]) -> Vector3:
	var s := Vector3.ZERO
	for w in ws:
		s += w.centre as Vector3
	return s / maxf(ws.size(), 1.0)


# ---------------------------------------------------------------- road noise

## Tyre/road roar: low-passed noise with a slow surface "grain", 4 s seamless loop.
func _build_road_noise() -> void:
	if FileAccess.file_exists(ROAD_NOISE):
		return  # Delete the file to rebuild it (then run --import before this tool again).
	var rate: int = 22050
	var frames: int = rate * 4
	var fade: int = rate / 2
	var rng := RandomNumberGenerator.new()
	rng.seed = 96
	var raw := PackedFloat32Array()
	raw.resize(frames + fade)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var grain: float = 0.0
	for i in raw.size():
		var white: float = rng.randf_range(-1.0, 1.0)
		lp1 += (white - lp1) * 0.12     # ~450 Hz roll-off
		lp2 += (lp1 - lp2) * 0.25
		grain += (rng.randf_range(-1.0, 1.0) - grain) * 0.002
		raw[i] = lp2 * (0.75 + grain * 6.0) + white * 0.025
	# Cross-fade the tail into the head so the loop has no click.
	var out := PackedFloat32Array()
	out.resize(frames)
	for i in frames:
		var v: float = raw[i]
		if i < fade:
			var t: float = float(i) / fade
			v = raw[i] * t + raw[frames + i] * (1.0 - t)
		out[i] = v
	var peak: float = 0.0001
	for v in out:
		peak = maxf(peak, absf(v))
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		data.encode_s16(i * 2, int(clampf(out[i] / peak * 0.8, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = frames
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROAD_NOISE.get_base_dir()))
	var err: int = wav.save_to_wav(ROAD_NOISE)
	print("road noise -> %s (err %d)" % [ROAD_NOISE, err])
