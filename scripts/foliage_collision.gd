extends Node3D
## Collision for MultiMesh trees and big rocks next to the roads: one static body per 64 m cell, made through
## PhysicsServer3D when the scene starts (no node per tree). Written by tools/build_forest_highway_environment.gd.

@export var trunks := PackedVector3Array()      ## trunk base positions (shared cylinder shape)
@export var rocks := PackedVector3Array()       ## boulder centres
@export var rock_radii := PackedFloat32Array()

const CELL := 64.0
const TRUNK_H := 5.0

var _rids: Array[RID] = []


func _ready() -> void:
	var space := get_world_3d().space
	var cyl := PhysicsServer3D.cylinder_shape_create()
	PhysicsServer3D.shape_set_data(cyl, {"radius": 0.22, "height": TRUNK_H})
	_rids.append(cyl)
	var bodies := {}
	for p in trunks:
		PhysicsServer3D.body_add_shape(_body(bodies, p, space), cyl,
			Transform3D(Basis.IDENTITY, p + Vector3.UP * (TRUNK_H * 0.5 - 0.3)))
	for i in rocks.size():
		var s := PhysicsServer3D.sphere_shape_create()
		PhysicsServer3D.shape_set_data(s, rock_radii[i])
		_rids.append(s)
		PhysicsServer3D.body_add_shape(_body(bodies, rocks[i], space), s, Transform3D(Basis.IDENTITY, rocks[i]))


func _body(bodies: Dictionary, p: Vector3, space: RID) -> RID:
	var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not bodies.has(key):
		var b := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_space(b, space)
		PhysicsServer3D.body_attach_object_instance_id(b, get_instance_id())
		bodies[key] = b
		_rids.push_front(b)
	return bodies[key]


func _exit_tree() -> void:
	for r in _rids:
		PhysicsServer3D.free_rid(r)
	_rids.clear()
