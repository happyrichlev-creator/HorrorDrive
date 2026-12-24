class_name LevelInteractions
extends RefCounted
## Hooks the existing objects of a level up to the interaction system at runtime,
## so the scene files stay untouched:
##   - Pine Ridge doors (hinge meshes + "Door..." blockers in PineRidge/Solids);
##     the staff-only doors are locked
##   - the chiller glass doors
##   - the two fuel dispensers, the lanes beside them that park the car, and the
##     car's fuel door (fills the car's real fuel level)
##   - the drivable car (ENTER VEHICLE; the car's own controller does the entering)
## Objects placed in a scene as Interactable nodes need nothing from here.

const DOOR_HINGES := [
	"EntryHinge_L", "EntryHinge_R", "Hinge_OFFICE", "Hinge_RESTROOM", "Hinge_STOCK",
]
const LOCKED_HINGES := ["Hinge_STAFF_ONLY", "Hinge_STAFF_ONLY_001", "Hinge_STAFF_ONLY_002"]
## The lanes either side of the pump islands, from the pump across the island (site
## space), and how far along them the car may stop before the kerb.
const FUEL_LANES := [-2.25, 2.25]
const FUEL_LANE_LIMIT := Vector2(-6.0, 12.0)


static func setup(scene: Node) -> void:
	if scene == null or scene.has_meta(&"interactions_ready"):
		return
	scene.set_meta(&"interactions_ready", true)
	var holder := Node.new()
	holder.name = "Interactions"
	scene.add_child(holder)
	var car := scene.get_node_or_null("Car") as Node3D
	if car and car.has_method("_player_at_door"):
		_setup_car(car)
	var site := scene.get_node_or_null("PineRidge") as Node3D
	if site:
		_setup_pine_ridge(site, holder, car)


# ---------------------------------------------------------------- car
static func _setup_car(car: Node3D) -> void:
	var body := car.get_node_or_null("BodyCollision") as CollisionShape3D
	if body == null:
		return
	var area := Interactable.new()
	area.name = "EnterInteraction"
	area.kind = Interactable.Kind.ENTER_VEHICLE
	area.max_distance = 3.0
	var cs := CollisionShape3D.new()
	cs.shape = body.shape
	cs.transform = body.transform
	area.add_child(cs)
	area.available_check = func() -> bool:
		return not bool(car.get("driving")) and not bool(car.get("_busy")) and not bool(car.get("fuel_locked")) and car.call("_player_at_door") != null
	area.interacted.connect(func(by: Node) -> void:
		if by is CharacterBody3D:
			car.call("_enter_car", by))
	car.add_child(area)


# ---------------------------------------------------------------- Pine Ridge
static func _setup_pine_ridge(site: Node3D, holder: Node, car: Node3D) -> void:
	var model := site.get_node_or_null("Model")
	var solids := site.get_node_or_null("Solids") as StaticBody3D
	if model == null:
		return
	var door_shapes: Array[CollisionShape3D] = []
	if solids:
		for c in solids.get_children():
			if c is CollisionShape3D and String(c.name).begins_with("Door"):
				door_shapes.append(c)

	for hinge_name in DOOR_HINGES:
		var hinge := model.get_node_or_null(hinge_name) as MeshInstance3D
		if hinge == null:
			continue
		var leaf := hinge.get_aabb()
		var blocker := _nearest_shape(door_shapes, hinge.global_transform * leaf.get_center())
		# The doors are modelled standing open; closed is a quarter turn, towards
		# whichever side the doorway (not the wall) is.
		var closed := _free_quarter_turn(hinge, leaf, solids, door_shapes)
		var door := HingedDoor.new()
		door.name = "Door_" + hinge_name
		holder.add_child(door)
		door.setup(hinge, leaf, true, closed, blocker)

	for hinge_name in LOCKED_HINGES:
		var hinge := model.get_node_or_null(hinge_name) as MeshInstance3D
		if hinge == null:
			continue
		var door := LockedDoor.new()
		door.name = "Door_" + hinge_name
		holder.add_child(door)
		door.setup(hinge, hinge.get_aabb())

	for c in model.get_children():
		if String(c.name).begins_with("Chiller"):
			var hinge := _child_starting(c, "ChillerHinge") as MeshInstance3D
			if hinge == null:
				continue
			var leaf := hinge.get_aabb()
			var door := HingedDoor.new()
			door.name = "Chiller_" + String(c.name)
			door.swing_time = 0.45
			door.sound_db = -14.0
			door.sound_pitch = 1.35
			holder.add_child(door)
			door.setup(hinge, leaf, false, _outward_quarter_turn(hinge, leaf))

	var fuel_door := car.get_node_or_null("FuelDoor") as FuelDoor if car else null
	for c in model.get_children():
		if String(c.name).begins_with("Dispenser") and c is Node3D:
			var pump := FuelPump.new()
			pump.name = "Pump_" + String(c.name)
			holder.add_child(pump)
			pump.setup(c, _local_bounds(c), car)
			if fuel_door == null:
				continue
			fuel_door.pumps.append(pump)
			for offset in FUEL_LANES:
				var bay := FuelBay.new()
				bay.name = "FuelBay_%s_%s" % [c.name, "N" if offset < 0.0 else "S"]
				var p: Vector3 = (c as Node3D).position
				bay.setup(site, pump, car, Vector3(p.x, 0.0, p.z + offset), FUEL_LANE_LIMIT)
				site.add_child(bay)


static func _child_starting(n: Node, prefix: String) -> Node:
	for c in n.get_children():
		if String(c.name).begins_with(prefix):
			return c
	return null


static func _nearest_shape(shapes: Array[CollisionShape3D], p: Vector3) -> CollisionShape3D:
	var best: CollisionShape3D = null
	var best_d := 0.5
	for s in shapes:
		var d := Vector2(s.global_position.x - p.x, s.global_position.z - p.z).length()
		if d < best_d:
			best_d = d
			best = s
	return best


## hinge.rotation.y a quarter turn either way, whichever leaves the leaf in free
## space (the doorway) rather than inside the wall next to it.
static func _free_quarter_turn(hinge: Node3D, leaf: AABB, solids: StaticBody3D, ignore: Array[CollisionShape3D]) -> float:
	var space := hinge.get_world_3d().direct_space_state
	var best_angle := hinge.rotation.y + PI * 0.5
	var best_hits := 1 << 20
	for sgn in [1.0, -1.0]:
		var angle: float = hinge.rotation.y + sgn * PI * 0.5
		var t := _hinge_global(hinge, angle)
		var box := BoxShape3D.new()
		box.size = Vector3(leaf.size.x * 0.7, leaf.size.y * 0.6, 0.05)
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = box
		q.transform = Transform3D(t.basis, t * leaf.get_center())
		q.collide_with_areas = false
		var hits := 0
		for hit in space.intersect_shape(q, 16):
			var col := hit.get("collider") as Object
			if col is CharacterBody3D or col is RigidBody3D:
				continue   # The player or the car isn't a wall.
			if col == solids:
				var owner_id: int = solids.shape_find_owner(int(hit.get("shape")))
				if ignore.has(solids.shape_owner_get_owner(owner_id)):
					continue
			hits += 1
		if hits < best_hits:
			best_hits = hits
			best_angle = angle
	return best_angle


## A quarter turn that swings the leaf out of its cabinet (+z of the cabinet).
static func _outward_quarter_turn(hinge: Node3D, leaf: AABB) -> float:
	var best := hinge.rotation.y + PI * 0.5
	var best_z := -INF
	for sgn in [1.0, -1.0]:
		var angle: float = hinge.rotation.y + sgn * PI * 0.5
		var local := Transform3D(Basis(Vector3.UP, angle), hinge.position)
		var z := (local * leaf.get_center()).z
		if z > best_z:
			best_z = z
			best = angle
	return best


static func _hinge_global(hinge: Node3D, angle: float) -> Transform3D:
	var local := Transform3D(Basis(Vector3.UP, angle), hinge.position)
	var parent := hinge.get_parent() as Node3D
	return parent.global_transform * local if parent else local


## Combined bounds of a node's meshes, in the node's own space.
static func _local_bounds(n: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for c in n.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			var b := mi.transform * mi.get_aabb()
			if first:
				out = b
				first = false
			else:
				out = out.merge(b)
	return out
