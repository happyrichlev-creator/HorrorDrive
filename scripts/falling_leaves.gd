extends Node3D
## Wind and falling leaves of ForestHighway.
## - Wind: slowly turning direction and strength, written to the global shader value "veg_wind" that every
##   vegetation shader reads (shaders/veg_wind.gdshaderinc), so trees, grass and leaves agree.
## - Leaves: one GPUParticles3D box that follows the camera (a little ahead of it when driving). Particles stay in
##   the world, so the car drives through them. How many fall, and of which kind, follows the trees around the
##   camera (forest data of the streamer): birch, broadleaf, autumn maple, pine needles.
## Settings (autoload) calls apply_quality() with the Vegetation Quality setting.

const PROCESS_SHADER := preload("res://shaders/falling_leaves_process.gdshader")
const DRAW_SHADER := preload("res://shaders/falling_leaf.gdshader")
const ATLAS := preload("res://textures/leaves/leaf_atlas.res")
const MAX_LEAVES := 600
const LIFETIME := 20.0
const CELL := 32.0

@export var forest_path := NodePath("../Environment/Forest")
@export var wind_angle_deg := 35.0          ## main wind direction (0 = +X, 90 = +Z)
@export var wind_strength := 0.85
@export var leaves_enabled := true

var _particles: GPUParticles3D
var _process_mat: ShaderMaterial
var _quality := 1.0                         # 0 off, 0.5 medium, 1 high
var _flutter := 1.0
var _counts := {}                           # Vector2i(32 m cell) -> Vector4(birch, broad, autumn, pine)
var _scan_at := Vector3.INF
var _density := 1.0
var _last_cam := Vector3.INF
var _lead := Vector3.ZERO
var _t := 0.0
var _ray_t := 0.0


func _ready() -> void:
	_build_counts()
	_process_mat = ShaderMaterial.new()
	_process_mat.shader = PROCESS_SHADER
	var draw := ShaderMaterial.new()
	draw.shader = DRAW_SHADER
	draw.set_shader_parameter("atlas", ATLAS)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = draw
	_particles = GPUParticles3D.new()
	_particles.name = "Leaves"
	_particles.amount = MAX_LEAVES
	_particles.lifetime = LIFETIME
	_particles.local_coords = false
	_particles.process_material = _process_mat
	_particles.draw_pass_1 = quad
	_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_particles.visibility_aabb = AABB(Vector3(-60, -30, -60), Vector3(120, 50, 120))
	_particles.fixed_fps = 30
	_particles.interpolate = true
	add_child(_particles)
	_apply()


## Vegetation Quality: "low" = no leaves, no leaf flutter; "medium" = half the leaves; "high" = all.
func apply_quality(level: String) -> void:
	_quality = {"low": 0.0, "medium": 0.5, "high": 1.0}.get(level, 1.0)
	_flutter = 0.0 if level == "low" else 1.0
	_apply()


func _apply() -> void:
	if _particles == null:
		return
	var on := leaves_enabled and _quality > 0.0
	_particles.emitting = on
	_particles.visible = on
	_particles.amount_ratio = clampf(_quality * _density, 0.05, 1.0)


func _build_counts() -> void:
	var forest := get_node_or_null(forest_path)
	var data: Resource = forest.get("data") if forest else null
	if data == null:
		return
	var slot := {"Tree_01_Birch": 0, "Tree_02_BroadGreen": 1, "Tree_03_AutumnSmall": 2}
	for kind in data.kinds:
		var s: int = slot.get(kind, 3 if String(kind).begins_with("Pine") else -1)
		if s < 0:
			continue
		var cells: PackedInt32Array = data.kinds[kind].cells
		for i in range(0, cells.size(), 4):
			var key := Vector2i(cells[i], cells[i + 1])
			var v: Vector4 = _counts.get(key, Vector4.ZERO)
			v[s] += cells[i + 3]
			_counts[key] = v


## Trees of each kind in the 3 x 3 cells (about 48 m) around p.
func _scan(p: Vector3) -> void:
	var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	var sum := Vector4.ZERO
	for x in range(-1, 2):
		for z in range(-1, 2):
			sum += _counts.get(c + Vector2i(x, z), Vector4.ZERO)
	# pines shed less that you can see: their needles count little
	var mix := Vector4(sum.x, sum.y, sum.z * 1.5, sum.w * 0.12)
	var total := mix.x + mix.y + mix.z + mix.w
	if total <= 0.01:
		mix = Vector4(0.2, 0.2, 0.2, 1.0)
	_process_mat.set_shader_parameter("species", mix)
	_density = clampf(total / 18.0, 0.12, 1.0) if not _counts.is_empty() else 1.0
	_apply()


func _process(delta: float) -> void:
	_t += delta
	# wind: turns a few tens of degrees and breathes over minutes
	var ang := deg_to_rad(wind_angle_deg + 25.0 * sin(_t * 0.013) + 8.0 * sin(_t * 0.051))
	var strength := wind_strength * (0.8 + 0.2 * sin(_t * 0.021 + 1.0) + 0.1 * sin(_t * 0.083))
	RenderingServer.global_shader_parameter_set(&"veg_wind", Vector4(cos(ang), sin(ang), strength, _flutter))
	if _particles == null or not _particles.emitting:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var p := cam.global_position
	# lead the box in the direction of travel so leaves are already falling where the car is going
	if _last_cam != Vector3.INF and delta > 0.0:
		var v := (p - _last_cam) / delta
		v.y = 0.0
		if v.length() > 60.0:          # teleport
			v = Vector3.ZERO
		_lead = _lead.lerp(v * 2.2, clampf(delta * 2.0, 0.0, 1.0))
	_last_cam = p
	_particles.global_position = p + _lead + Vector3.UP * 4.0
	if _scan_at.distance_squared_to(p) > 100.0:
		_scan_at = p
		_scan(p)
	_ray_t -= delta
	if _ray_t <= 0.0:
		_ray_t = 0.25
		_ground(p)


## Plane of the ground (road or terrain) under the camera, for the leaves to land on.
func _ground(p: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 30.0)
	var ex: Array[RID] = []
	for path in ["../Car", "../Player"]:
		var body := get_node_or_null(path) as CollisionObject3D
		if body:
			ex.append(body.get_rid())
	q.exclude = ex
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return
	var n: Vector3 = hit.normal
	if n.y < 0.6:
		n = Vector3.UP
	_process_mat.set_shader_parameter("ground", Vector4(n.x, n.y, n.z, n.dot(hit.position)))

