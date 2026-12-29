class_name PeeStream
extends Node3D
## Yellow drops thrown from hip height where the player looks. Every drop falls on its own and leaves a trace on
## whatever it hits (toilet, floor, walls, fittings); a trace is gone after TRACE_LIFE seconds. Drops that reach
## the bowl's water leave no trace and are reported through `in_water`.

signal in_water(at: Vector3)

const RATE := 70.0                ## Drops per second.
const MAX_SPEED := 3.0            ## Along the ground, m/s.
const DROP_LIFE := 2.0
const TRACE_LIFE := 2.0
const TRACE_FADE := 0.45          ## The last part of that life, fading.
const MAX_DROPS := 220
const MAX_TRACES := 420
const COLOR := Color(0.93, 0.76, 0.14)
const DETAIL := 1 << 21           ## The restroom's fittings in full detail, for the drops only.

var running := false
var solids: StaticBody3D          ## The station's box solids; the ones in `skip` have detail shapes instead.
var skip: Array[CollisionShape3D] = []
var water: StaticBody3D
var hits_water := 0.0             ## 0..1, share of the last drops that went into the water, for the sound.
var hits_hard := 0.0

var _player: CharacterBody3D
var _pos: Array[Vector3] = []
var _vel: Array[Vector3] = []
var _age: Array[float] = []
var _small: Array[bool] = []      ## Splashes: they do not splash again.
var _traces: Array[Dictionary] = []
var _due := 0.0
var _drops_mm: MultiMesh
var _traces_mm: MultiMesh


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	var ball := SphereMesh.new()
	ball.radius = 0.0042
	ball.height = 0.0084
	ball.radial_segments = 8
	ball.rings = 4
	_drops_mm = _multimesh(ball, MAX_DROPS, _liquid(false))
	var quad := QuadMesh.new()
	_traces_mm = _multimesh(quad, MAX_TRACES, _liquid(true))


func _liquid(flat: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(COLOR, 0.8)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.12
	if flat:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.62, 0.86, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.85), Color(0.86, 0.8, 0.7, 0.9), Color(1, 1, 1, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.98, 0.5)
		m.albedo_texture = t
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _multimesh(mesh: Mesh, count: int, mat: Material) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-1e4, -1e4, -1e4), Vector3(2e4, 2e4, 2e4))
	add_child(node)
	return mm


func start(player: CharacterBody3D) -> void:
	_player = player
	running = true


func stop() -> void:
	running = false


func is_idle() -> bool:
	return not running and _pos.is_empty() and _traces.is_empty()


func trace_count() -> int:
	return _traces.size()


func _physics_process(delta: float) -> void:
	hits_water = move_toward(hits_water, 0.0, delta * 3.0)
	hits_hard = move_toward(hits_hard, 0.0, delta * 3.0)
	if running and is_instance_valid(_player):
		_due += RATE * delta
		while _due >= 1.0:
			_due -= 1.0
			_throw(_due / RATE)
	_fly(delta)
	_age_traces(delta)


## From the hips to where the player looks, in a falling arc; too far or too high and it drops short.
func _throw(late: float) -> void:
	if _pos.size() >= MAX_DROPS:
		return
	var cam := _player.get_node("Head/Camera3D") as Camera3D
	var look := -cam.global_basis.z
	var flat := Vector3(look.x, 0.0, look.z)
	var ahead := flat.normalized() if flat.length() > 0.01 else -_player.global_basis.z
	var from := _player.global_position + Vector3.UP * 0.86 + ahead * 0.2
	var seen := _hit(cam.global_position, cam.global_position + look * 4.0)
	var way := (seen.position if not seen.is_empty() else cam.global_position + look * 4.0) as Vector3 - from
	var side := Vector3(way.x, 0.0, way.z)
	if side.dot(ahead) < 0.0:
		side = Vector3.ZERO           # Straight down in front of the feet.
	var secs := lerpf(0.34, 0.6, clampf(side.length() / 1.6, 0.0, 1.0))
	var v := side / secs
	v = v.limit_length(MAX_SPEED)
	v.y = clampf(way.y / secs + 4.9 * secs, -1.0, 1.9)
	var wide := 0.11 if randf() < 0.07 else 0.028          # A few stray ones.
	v += Vector3(randfn(0.0, wide), randfn(0.0, wide), randfn(0.0, wide))
	_add(from, v, false, late)

func _add(p: Vector3, v: Vector3, small: bool, late := 0.0) -> void:
	if _pos.size() >= MAX_DROPS:
		return
	_pos.append(p + v * late)
	_vel.append(v)
	_age.append(late)
	_small.append(small)


func _fly(delta: float) -> void:
	var i := 0
	while i < _pos.size():
		_vel[i] += Vector3.DOWN * 9.8 * delta
		_age[i] += delta
		var to := _pos[i] + _vel[i] * delta
		var hit := _hit(_pos[i], to)
		if hit.is_empty() and _age[i] < DROP_LIFE:
			_pos[i] = to
			i += 1
			continue
		if not hit.is_empty():
			_land(hit, _vel[i], _small[i])
		_pos.remove_at(i)
		_vel.remove_at(i)
		_age.remove_at(i)
		_small.remove_at(i)
	_drops_mm.visible_instance_count = _pos.size()
	for k in _pos.size():
		var along := _vel[k].normalized()
		var side := along.cross(Vector3.RIGHT if absf(along.x) < 0.9 else Vector3.BACK).normalized()
		var s := 0.55 if _small[k] else 1.0
		var b := Basis(side * s, along * s * (1.0 + _vel[k].length() * 0.55), side.cross(along) * s)
		_drops_mm.set_instance_transform(k, Transform3D(b, _pos[k]))
		_drops_mm.set_instance_color(k, Color.WHITE)


## The toilet and the basin are plain boxes in the station's solids: a drop passes those and meets the real shape.
func _hit(from: Vector3, to: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = []
	if is_instance_valid(_player):
		ex.append(_player.get_rid())
	var start := from
	var solid := {}
	for attempt in 4:
		var q := PhysicsRayQueryParameters3D.create(start, to, 1, ex)
		solid = space.intersect_ray(q)
		if solid.is_empty() or solid.collider != solids:
			break
		var shape := solids.shape_owner_get_owner(solids.shape_find_owner(int(solid.shape))) as CollisionShape3D
		if not skip.has(shape):
			break
		start = (solid.position as Vector3) + (to - from).normalized() * 0.002
		solid = {}
		if (to - start).dot(to - from) <= 0.0:
			break
	var fine := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, DETAIL))
	if fine.is_empty():
		return solid
	if solid.is_empty() or from.distance_squared_to(fine.position) <= from.distance_squared_to(solid.position):
		return fine
	return solid


func _land(hit: Dictionary, v: Vector3, small: bool) -> void:
	var at: Vector3 = hit.position
	var n: Vector3 = hit.normal
	if n.dot(v) > 0.0:
		n = -n
	if hit.collider == water:
		if not small:
			hits_water = minf(hits_water + 0.12, 1.0)
		in_water.emit(at)
		return
	if not small:
		hits_hard = minf(hits_hard + 0.12, 1.0)
		for k in 2:
			if randf() < 0.3:
				var out := (v.bounce(n) * 0.22 + n * 0.35 + Vector3(randfn(0, 0.3), randfn(0, 0.2), randfn(0, 0.3)))
				_add(at + n * 0.004, out, true)
	if _traces.size() >= MAX_TRACES:
		_traces.pop_front()
	# Runs down a wall, spreads on the floor.
	var size := randf_range(0.007, 0.012) if small else randf_range(0.016, 0.034)
	var x := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var y := x.cross(n) * (1.0 if absf(n.y) > 0.6 else randf_range(1.3, 2.6))
	if absf(n.y) > 0.9:
		var turn := randf() * TAU
		x = x.rotated(n, turn)
		y = y.rotated(n, turn) * randf_range(0.75, 1.0)
	if y.dot(Vector3.UP) < 0.0 and absf(n.y) <= 0.9:
		y = -y
	var b := Basis(x * size, y * size, n)
	_traces.append({"t": Transform3D(b, at + n * randf_range(0.0012, 0.0028)), "age": 0.0})


func _age_traces(delta: float) -> void:
	for t in _traces:
		t.age += delta
	while not _traces.is_empty() and float(_traces[0].age) >= TRACE_LIFE:
		_traces.pop_front()
	_traces_mm.visible_instance_count = _traces.size()
	for k in _traces.size():
		var age: float = _traces[k].age
		_traces_mm.set_instance_transform(k, _traces[k].t)
		_traces_mm.set_instance_color(k, Color(1, 1, 1, clampf((TRACE_LIFE - age) / TRACE_FADE, 0.0, 1.0)))
