extends Node3D
## The wooden gate behind the bridge, on the way to the cabin. The story closes it until the reveal and opens it after.
## It is open for now, so the whole map can be walked: set "closed" in the inspector, or gate.closed = true.

@export var closed := false:
	set(v):
		closed = v
		_apply()


func _ready() -> void:
	_apply()


func _apply() -> void:
	if not is_node_ready():
		return
	($Leaf as Node3D).rotation.y = 0.0 if closed else deg_to_rad(-105.0)
	($Body/Shape as CollisionShape3D).set_deferred(&"disabled", not closed)
