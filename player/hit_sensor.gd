extends Area3D
## Датчик наезда: капсула чуть шире игрока. Работает, только когда игрок пешком
## (в машине он отключён вместе с узлом Player).
## Скорость машины выше KNOCK: игрок падает. Выше KILL: машина его сбивает насмерть.

signal knocked_down(vehicle: RigidBody3D, car_velocity: Vector3)
signal run_over(vehicle: RigidBody3D, car_velocity: Vector3)

const KNOCK_SPEED_KMH := 10.0
const KILL_SPEED_KMH := 30.0
const KNOCK_SPEED := KNOCK_SPEED_KMH / 3.6   # м/с
const KILL_SPEED := KILL_SPEED_KMH / 3.6     # м/с
const TRACK_DISTANCE := 20.0

@onready var player: CharacterBody3D = get_parent() as CharacterBody3D

var _history: Dictionary[RigidBody3D, Array] = {}   # Скорости машин за последние тики.
var _passing: Array[RigidBody3D] = []               # Уже сбившие машины: пропустить их мимо.


func _physics_process(_delta: float) -> void:
	_track()
	for v: RigidBody3D in _passing.duplicate():
		if not is_instance_valid(v) or v.global_position.distance_to(global_position) > 5.0:
			if is_instance_valid(v):
				player.remove_collision_exception_with(v)
			_passing.erase(v)
	for body in get_overlapping_bodies():
		var v := body as RigidBody3D
		if v == null or not _history.has(v) or _passing.has(v):
			continue
		var vel := _impact_velocity(v)
		# Задняя часть проезжающей машины не сбивает.
		if vel.length() <= KNOCK_SPEED or vel.dot(global_position - v.global_position) <= 0.0:
			continue
		if vel.length() > KILL_SPEED:
			run_over.emit(v, vel)
			return
		if not bool(player.get("stunned")):
			_passing.append(v)
			player.add_collision_exception_with(v)
			knocked_down.emit(v, vel)
			return


## Игрок для машины как стена и гасит её скорость за тик, поэтому помним прошлые.
func _track() -> void:
	var near: Array[RigidBody3D] = []
	for c: TrafficAI in TrafficManager.active_cars:
		if is_instance_valid(c):
			near.append(c)
	var scene := get_tree().current_scene
	var own := scene.get_node_or_null("Car") as RigidBody3D if scene else null
	if own:
		near.append(own)
	var next: Dictionary[RigidBody3D, Array] = {}
	for v in near:
		if v.global_position.distance_to(global_position) > TRACK_DISTANCE:
			continue
		var list: Array = _history.get(v, [])
		list.append(Vector3(v.linear_velocity.x, 0.0, v.linear_velocity.z))
		if list.size() > 4:
			list.pop_front()
		next[v] = list
	_history = next


func _impact_velocity(v: RigidBody3D) -> Vector3:
	var best := Vector3.ZERO
	for vel: Vector3 in _history[v]:
		if vel.length() > best.length():
			best = vel
	return best
