extends Node
## Keeps Terrain3D's LOD (clipmap) and collision centred on whatever camera is active.
## Terrain3D grabs one camera at start (the player's); when the player gets into the car the
## car's driver camera takes over, so without this the terrain detail would stay behind.

@export var terrain: Node3D


func _process(_delta: float) -> void:
	if terrain == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam and terrain.get_camera() != cam:
		terrain.set_camera(cam)
