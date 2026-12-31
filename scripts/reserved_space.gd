@tool
extends Node3D
## A prepared place for a model that comes later (cabin, basement, hunting tower, tent...). The box is only drawn in the
## editor; in the game the node is just a position. The model goes in as a child of this node, standing at its origin.

@export var id := &""
@export var size := Vector3.ONE:            ## width, height, depth in metres; the box stands on the node's origin
	set(v):
		size = v
		_draw_box()
@export var colour := Color(1.0, 0.65, 0.2):
	set(v):
		colour = v
		_draw_box()

var _box: MeshInstance3D


func _ready() -> void:
	_draw_box()


func _draw_box() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	if _box == null:
		_box = MeshInstance3D.new()
		add_child(_box, false, Node.INTERNAL_MODE_BACK)
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	mat.albedo_color = Color(colour, 0.22)
	mesh.material = mat
	_box.mesh = mesh
	_box.position = Vector3.UP * size.y * 0.5
