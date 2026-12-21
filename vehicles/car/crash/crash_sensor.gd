extends Area3D
## Датчик аварии: зона перед бампером машины игрока.
## Любой объект в зоне при скорости выше порога = смертельная авария.
## Скорость ниже порога: обычное столкновение, катсцены нет.

signal crashed(body: Node, speed: float)

const MIN_CRASH_SPEED_KMH := 50.0
const MIN_CRASH_SPEED := MIN_CRASH_SPEED_KMH / 3.6   # м/с

const RAY_REACH := 0.4            # Запас лучей перед бампером, м.
const GROUND_NORMAL_Y := 0.6      # Поверхность положе этого = дорога, а не препятствие.
const BARRIER_SPEED := 40.0 / 3.6 # Отбойники и заборы: смертельна скорость поперёк барьера, а не скольжение вдоль.
const RAY_X: Array[float] = [-0.72, -0.36, 0.0, 0.36, 0.72]
const RAY_Y: Array[float] = [0.55, 0.95]
const RAY_START_Z := 1.9

@onready var car: RigidBody3D = get_parent() as RigidBody3D

var _speeds: Array[float] = [0.0, 0.0, 0.0, 0.0]   # Скорость за последние тики.
var _done := false


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	_speeds.push_back(car.linear_velocity.length())
	_speeds.pop_front()
	if _armed() and impact_speed() > MIN_CRASH_SPEED:
		_check_static(delta)


## Скорость до удара: сам удар гасит её за один тик, поэтому берём максимум.
func impact_speed() -> float:
	return float(_speeds.max())


func _armed() -> bool:
	return not _done and bool(car.get("driving")) and not bool(car.get("_busy"))


## Подвижные тела: машины, люди, предметы.
func _on_body_entered(body: Node3D) -> void:
	if body == car or not _armed():
		return
	if body is RigidBody3D or body is CharacterBody3D or body is AnimatableBody3D:
		_try_crash(body)


## Деревья, столбы, стены. Земля и дорога тоже статичны, их отсеивает нормаль.
func _check_static(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	var nose := position.z - 0.25
	var reach := nose - RAY_START_Z + RAY_REACH + maxf(car.linear_velocity.dot(car.global_basis.z), 0.0) * delta
	for y in RAY_Y:
		for x in RAY_X:
			var from := car.to_global(Vector3(x, y, RAY_START_Z))
			var q := PhysicsRayQueryParameters3D.create(from, from + car.global_basis.z * reach, collision_mask)
			q.exclude = [car.get_rid()]
			var hit := space.intersect_ray(q)
			if hit.is_empty() or (hit.normal as Vector3).y > GROUND_NORMAL_Y:
				continue
			var body := hit.collider as Node
			if body and body.is_in_group(&"road_barrier") and -car.linear_velocity.dot(hit.normal) < BARRIER_SPEED:
				continue
			_try_crash(body)
			return


func _try_crash(body: Node) -> void:
	var speed := impact_speed()
	if speed <= MIN_CRASH_SPEED:
		return
	_done = true
	crashed.emit(body, speed)
