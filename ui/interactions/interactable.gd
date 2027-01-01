class_name Interactable
extends Area3D
## Reusable interaction target. Put one under any object (with a CollisionShape3D
## child, or call add_box()), pick its kind, and react to `interacted`.
## The InteractionHUD autoload ray-casts from the player's camera, shows
## "[KEY] ACTION" while this is in range and available, and calls interact().
##
## Availability and the prompt can be driven from code:
##   available_check: Callable -> bool    (default: `enabled`)
##   kind_getter:     Callable -> Kind    (e.g. OPEN_DOOR / CLOSE_DOOR)
##   busy_text:       shown without a key while an action is running ("REFUELING")

signal interacted(by: Node)

enum Kind { INTERACT, OPEN_DOOR, CLOSE_DOOR, PICK_UP, TALK, CONTINUE, REFUEL, ENTER_VEHICLE }

const LABELS := {
	Kind.INTERACT: "INTERACT",
	Kind.OPEN_DOOR: "OPEN DOOR",
	Kind.CLOSE_DOOR: "CLOSE DOOR",
	Kind.PICK_UP: "PICK UP",
	Kind.TALK: "TALK",
	Kind.CONTINUE: "CONTINUE",
	Kind.REFUEL: "REFUEL",
	Kind.ENTER_VEHICLE: "ENTER VEHICLE",
}

## Physics layer 20, used only by interaction areas (nothing collides with it).
const LAYER := 1 << 19

@export var kind: Kind = Kind.INTERACT
@export var custom_text: String = ""          ## Overrides the label of `kind` when set.
@export var max_distance: float = 2.4         ## Metres from the camera.
@export var enabled: bool = true
@export var action: StringName = &"interact"  ## InputMap action shown in the prompt.
## Set = the prompt stands on the object, at this point of this node's space, instead of low on the screen.
@export var prompt_offset := Vector3.INF

var available_check: Callable
var kind_getter: Callable
var busy_text: String = ""


func _init() -> void:
	collision_layer = LAYER
	collision_mask = 0
	monitoring = false
	monitorable = true
	add_to_group(&"interactable")


func is_available() -> bool:
	if not enabled or not is_inside_tree():
		return false
	if not busy_text.is_empty():
		return true   # Still shown (without a key) while busy.
	if available_check.is_valid():
		return bool(available_check.call())
	return true


func current_kind() -> int:
	if kind_getter.is_valid():
		return int(kind_getter.call())
	return int(kind)


func prompt_text() -> String:
	if not busy_text.is_empty():
		return busy_text
	if not custom_text.is_empty():
		return custom_text.to_upper()
	return LABELS.get(current_kind(), "INTERACT")


func is_busy() -> bool:
	return not busy_text.is_empty()


func interact(by: Node) -> void:
	if is_busy() or not is_available():
		return
	interacted.emit(by)


## Convenience: adds a box collision shape in this area's local space.
func add_box(size: Vector3, center: Vector3 = Vector3.ZERO, rot: Basis = Basis()) -> CollisionShape3D:
	var box := BoxShape3D.new()
	box.size = size
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.transform = Transform3D(rot, center)
	add_child(cs)
	return cs
