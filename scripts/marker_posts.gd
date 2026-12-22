extends Node3D
## The small plastic marker posts along the highway. Drawn as MultiMeshes; when a car runs one over, that post snaps
## off and flies away as a light physics body. It cannot stop or crash the car: the loose post is on no physics layer,
## so neither the car, its suspension nor the crash sensor notices it. Written by build_forest_highway_roadside.gd.

signal knocked(at: Vector3)

const CELL := 16.0
const BLOCK := 128.0
const HALF_WIDTH := 0.98          # of the car
const FRONT := 2.45
const REAR := -2.35
const MIN_SPEED := 1.5            # m/s
const MAX_LOOSE := 12
const HIT_SOUND := preload("res://vehicles/car/audio/post_hit.wav")

@export var mesh: Mesh
@export var posts := PackedVector3Array()      ## position, facing, position, facing, ...

var _cells := {}                  # Vector2i -> Array of post index
var _slot := {}                   # post index -> [MultiMesh, instance]
var _loose: Array[RigidBody3D] = []
var _car: RigidBody3D
var _shape := BoxShape3D.new()


func _ready() -> void:
	_shape.size = Vector3(0.08, 1.2, 0.045)
	mesh = mesh.duplicate()
	for s in mesh.get_surface_count():      # white plastic with a white reflector, instead of bare steel
		var m := StandardMaterial3D.new()
		var plate := "Delineator" in mesh.surface_get_material(s).resource_path
		m.albedo_color = Color(0.95, 0.95, 0.9) if plate else Color(0.74, 0.74, 0.7)
		m.roughness = 0.25 if plate else 0.55
		mesh.surface_set_material(s, m)
	_car = get_node_or_null("../../Car") as RigidBody3D
	var blocks := {}
	for i in posts.size() / 2:
		var p := posts[i * 2]
		var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		if not _cells.has(c):
			_cells[c] = []
		_cells[c].append(i)
		var b := Vector2i(floori(p.x / BLOCK), floori(p.z / BLOCK))
		if not blocks.has(b):
			blocks[b] = []
		blocks[b].append(i)
	for b in blocks:
		var org := posts[blocks[b][0] * 2]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = blocks[b].size()
		for k in blocks[b].size():
			var t := _transform(blocks[b][k])
			t.origin -= org
			mm.set_instance_transform(k, t)
			_slot[blocks[b][k]] = [mm, k]
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.position = org
		mi.visibility_range_end = 400.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _transform(i: int) -> Transform3D:
	var z := posts[i * 2 + 1]
	return Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), posts[i * 2])


func standing() -> int:
	return _slot.size()


func _physics_process(_delta: float) -> void:
	if _car == null or _car.linear_velocity.length_squared() < MIN_SPEED * MIN_SPEED:
		return
	var at := _car.global_position
	var c := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
	for x in range(-1, 2):
		for y in range(-1, 2):
			var list: Array = _cells.get(c + Vector2i(x, y), [])
			for k in range(list.size() - 1, -1, -1):
				var i: int = list[k]
				var l := _car.to_local(posts[i * 2])
				if absf(l.x) < HALF_WIDTH and l.z < FRONT and l.z > REAR and absf(l.y) < 1.5:
					list.remove_at(k)
					_knock(i, l.x)


func _knock(i: int, local_x: float) -> void:
	var s: Array = _slot[i]
	_slot.erase(i)
	var mm: MultiMesh = s[0]
	mm.set_instance_transform(s[1], Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), mm.get_instance_transform(s[1]).origin))
	var t := _transform(i)
	var body := RigidBody3D.new()
	body.mass = 0.8
	body.collision_layer = 0
	body.collision_mask = 1
	body.continuous_cd = true
	body.angular_damp = 1.2
	body.linear_damp = 0.25
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position.y = -0.6
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	cs.shape = _shape
	body.add_child(cs)
	body.add_collision_exception_with(_car)
	add_child(body)
	body.global_transform = Transform3D(t.basis, t.origin + Vector3.UP * 0.65)
	var v := _car.linear_velocity
	var side := _car.global_basis.x * signf(local_x if absf(local_x) > 0.05 else randf() - 0.5)
	body.linear_velocity = v * randf_range(0.75, 1.0) + side * (1.0 + v.length() * 0.12) + Vector3.UP * (1.2 + v.length() * 0.14)
	body.angular_velocity = _car.global_basis.x * (3.0 + v.length() * 0.5) + side.cross(Vector3.UP) * randf_range(-3.0, 3.0)
	_loose.append(body)
	if _loose.size() > MAX_LOOSE:
		_loose.pop_front().queue_free()
	var a := AudioStreamPlayer3D.new()
	a.stream = HIT_SOUND
	a.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	a.volume_db = clampf(-10.0 + v.length() * 0.35, -10.0, 1.0)
	a.pitch_scale = randf_range(0.9, 1.12)
	a.unit_size = 6.0
	a.finished.connect(a.queue_free)
	add_child(a)
	a.global_position = t.origin + Vector3.UP * 0.6
	a.play()
	knocked.emit(t.origin)
