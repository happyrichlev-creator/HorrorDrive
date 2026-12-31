extends Node3D
## Invisible borders: 10 m from the highway's asphalt (open at the intersection and at the way out to the lake) and
## along the knee-deep line in the lake and the river. Written by tools/build_forest_highway_roadside.gd.
## They live on their own physics layer that only the player and the player's car collide with, so the crash sensor,
## the suspension, traffic and other checks never see them.

const LAYER := 1 << 7
const CELL := 128.0
const ROAD_THICK := 1.0
const LAKE_THICK := 0.5
const WIRE_THICK := 0.06

@export var road := PackedVector3Array()      ## pairs of points
@export var lake := PackedVector3Array()      ## pairs of points at the water level
@export var wire := PackedVector3Array()      ## pairs of points on the ground right under barbed wire: as thin and as high as the wire

var _rids: Array[RID] = []
var _bodies := {}


func _ready() -> void:
	var space := get_world_3d().space
	for i in range(0, road.size() - 1, 2):
		_wall(road[i], road[i + 1], 14.0, 0.0, ROAD_THICK, space)
	for i in range(0, lake.size() - 1, 2):
		_wall(lake[i], lake[i + 1], 6.0, 1.0, LAKE_THICK, space)
	for i in range(0, wire.size() - 1, 2):
		_wall(wire[i], wire[i + 1], 1.6, 0.65, WIRE_THICK, space)
	for n in ["Car", "Player"]:
		var body := get_node_or_null("../../" + n) as CollisionObject3D
		if body:
			body.collision_mask |= LAYER


func _wall(a: Vector3, b: Vector3, height: float, lift: float, thick: float, space: RID) -> void:
	var v := b - a
	var flat := Vector3(v.x, 0.0, v.z)
	if flat.length() < 0.05:
		return
	var x := flat.normalized()
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, Vector3(flat.length() * 0.5 + 0.1, height * 0.5 + absf(v.y) * 0.5, thick * 0.5))
	_rids.append(shape)
	var mid := (a + b) * 0.5 + Vector3.UP * lift
	PhysicsServer3D.body_add_shape(_body(mid, space), shape, Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), mid))


func _body(p: Vector3, space: RID) -> RID:
	var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not _bodies.has(key):
		var b := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_space(b, space)
		PhysicsServer3D.body_set_collision_layer(b, LAYER)
		PhysicsServer3D.body_set_collision_mask(b, 0)
		PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, 0.0)      # slide along, do not stick
		PhysicsServer3D.body_attach_object_instance_id(b, get_instance_id())
		_bodies[key] = b
		_rids.push_front(b)
	return _bodies[key]


func _exit_tree() -> void:
	for r in _rids:
		PhysicsServer3D.free_rid(r)
	_rids.clear()
	_bodies.clear()
