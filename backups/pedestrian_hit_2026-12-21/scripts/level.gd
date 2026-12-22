extends Node
## Катсцена смерти при аварии (от первого лица, около 20 с) и экран смерти.
## Запускается сигналом crashed от датчика машины (crash_sensor.gd).
## Мир не сбрасывается: машины, осколки и кровь остаются до перезапуска.

@export var car: RigidBody3D
@export var throw_distance: float = 5.0        ## Дальность вылета от машины, м.
@export var throw_height: float = 1.5          ## Высота дуги, м.
@export var throw_angle_deg: float = 70.0      ## Разброс направления от носа машины.
@export var lens_height: float = 0.2           ## Камера над асфальтом, м.

# Время событий от удара, с.
const T_LAUNCH := 0.18
const T_FLIGHT := 1.15
const T_LAND := T_LAUNCH + T_FLIGHT
const T_BREATH := 3.2
const T_FREEZE := 5.0
const T_RED := 11.5
const RED_TIME := 4.8
const T_BLACK := 16.0
const BLACK_TIME := 2.8
const T_SCREEN := 19.0
const CAR_DAMP := 4.0      # Гасит разгон машины после удара.

enum Phase { NONE, IN_CAR, FLIGHT, LYING, DEAD }

@onready var cam: Camera3D = $CrashCamera
@onready var landing: Node3D = $Landing
@onready var pool: MeshInstance3D = $Landing/BloodPool
@onready var blood: GPUParticles3D = $Landing/BloodBurst
@onready var blocker_shape: CollisionShape3D = $Landing/BodyBlocker/Shape
@onready var glass: GPUParticles3D = $GlassBurst
@onready var debris_root: Node3D = $Debris
@onready var sounds: Node = $Sounds
@onready var overlay: CanvasLayer = $Overlay
@onready var vignette: ColorRect = $Overlay/RedVignette
@onready var blood_glass: ColorRect = $Overlay/BloodOnGlass
@onready var black: ColorRect = $Overlay/Black
@onready var screen: Control = $Overlay/DeathScreen
@onready var restart_button: Button = %Restart

var phase := Phase.NONE
var _shake := 0.0
var _time := 0.0
var _eye: Camera3D
var _start: Transform3D
var _end: Transform3D
var _car_start := Vector3.ZERO
var _car_shift := Vector3.ZERO      # Сколько машина ещё проедет по расчёту.
var _tumble_axis := Vector3.RIGHT
var _tumble_turns := 1
var _muted := false


func _ready() -> void:
	overlay.visible = false
	restart_button.pressed.connect(_on_restart)
	if car == null:
		push_error("level.gd: не задана машина игрока")
		return
	car.get_node("CrashSensor").connect(&"crashed", _on_crashed)


func _exit_tree() -> void:
	if _muted:
		Settings._apply_audio()   # Вернуть громкость шин.
	if phase != Phase.NONE:
		VehicleHUD.visible = true


## Во время катсцены клавиши машины не работают, пауза (ESC) доступна.
func _input(event: InputEvent) -> void:
	if phase == Phase.NONE or phase == Phase.DEAD or event.is_action("ui_cancel"):
		return
	if event is InputEventKey or event is InputEventMouse or event is InputEventJoypadButton:
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- сценарий

func _on_crashed(body: Node, _speed: float) -> void:
	if phase != Phase.NONE:
		return
	phase = Phase.IN_CAR
	car.call("crash")
	if body is TrafficAI:
		(body as TrafficAI).wreck()
	VehicleHUD.visible = false
	overlay.visible = true
	black.modulate.a = 0.0
	screen.visible = false
	_eye = car.get("_camera")
	_shake = 1.0
	_follow_eye()
	cam.make_current()

	# Удар: металл, стекло и первая часть крика вместе.
	_play("Impact")
	_play("ImpactMetal")
	_play("Scream1")

	# Один Tween на всю катсцену, у каждого шага своя задержка.
	var tw := create_tween().set_parallel()
	_uniform(tw, vignette, "amount", 0.0, 0.62, 0.0, 0.3)
	_uniform(tw, blood_glass, "amount", 0.0, 0.85, 0.05, 0.2)
	_uniform(tw, blood_glass, "reveal", 0.0, 1.0, 0.05, 1.6)
	_uniform(tw, blood_glass, "frame", 0.0, 15.0, 0.0, T_BLACK)
	tw.tween_callback(_play.bind("BloodOnScreen")).set_delay(0.08)
	tw.tween_callback(_play.bind("SecondHit")).set_delay(0.34)
	tw.tween_callback(_play.bind("Scrape")).set_delay(0.25)

	# Вылет через лобовое стекло.
	tw.tween_callback(_launch.bind(body)).set_delay(T_LAUNCH)
	tw.tween_callback(_play.bind("Scream2")).set_delay(0.5)
	tw.tween_method(_fly, 0.0, 1.0, T_FLIGHT).set_delay(T_LAUNCH + 0.01)
	_uniform(tw, vignette, "amount", 0.62, 0.3, 0.4, 0.8)

	# Приземление.
	tw.tween_callback(_land).set_delay(T_LAND + 0.02)
	_uniform(tw, vignette, "amount", 0.66, 0.36, T_LAND + 0.02, 2.2)
	_uniform(tw, pool.material_override, "grow", 0.0, 1.0, T_LAND + 0.25, 9.0, Tween.EASE_OUT)
	tw.tween_callback(_play.bind("BloodSquirt")).set_delay(T_LAND + 0.12)
	tw.tween_callback(_play.bind("Scream3")).set_delay(T_LAND + 0.7)
	tw.tween_callback(_play.bind("BloodPour")).set_delay(T_LAND + 0.9)
	_uniform(tw, blood_glass, "amount", 0.85, 0.0, T_LAND + 0.6, 4.0)
	tw.tween_callback(_play.bind("Breath")).set_delay(T_BREATH)
	tw.tween_callback(_freeze_car).set_delay(T_FREEZE)

	# Красное, затем чёрное, затем экран смерти.
	tw.tween_callback(_play.bind("BloodOnScreen")).set_delay(T_RED)
	_uniform(tw, blood_glass, "amount", 0.0, 0.6, T_RED, RED_TIME)
	_uniform(tw, vignette, "amount", 0.36, 1.0, T_RED, RED_TIME)
	tw.tween_property(black, "modulate:a", 1.0, BLACK_TIME).set_delay(T_BLACK).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(_mute_world).set_delay(T_RED)
	tw.tween_callback(_show_death_screen).set_delay(T_SCREEN)


## Плавно ведёт uniform шейдера.
func _uniform(tw: Tween, target: Object, uniform_name: String, from: float, to: float,
		delay: float, time: float, easing := Tween.EASE_IN_OUT) -> void:
	var mat: ShaderMaterial = target as ShaderMaterial
	if mat == null:
		mat = (target as CanvasItem).material as ShaderMaterial
	tw.tween_method(func(v: float) -> void: mat.set_shader_parameter(uniform_name, v), from, to, time) \
			.set_delay(delay).set_trans(Tween.TRANS_SINE).set_ease(easing)


func _play(sound: String) -> void:
	(sounds.get_node(sound) as AudioStreamPlayer).play()


# ---------------------------------------------------------------- камера

func _process(delta: float) -> void:
	_time += delta
	_shake = move_toward(_shake, 0.0, delta * 1.6)
	match phase:
		Phase.IN_CAR:
			_follow_eye()
		Phase.LYING:
			# Слабое дыхание, к концу затихает.
			var life := clampf(1.0 - (_time - 1.0) / 10.0, 0.0, 1.0)
			var t := _end
			t.origin.y += sin(_time * 2.6) * 0.006 * life
			t.basis = t.basis * Basis(Vector3.BACK, sin(_time * 1.3) * 0.012 * life)
			cam.global_transform = t * _shake_xf()


func _follow_eye() -> void:
	cam.global_transform = _eye.global_transform.orthonormalized() * _shake_xf()


func _shake_xf() -> Transform3D:
	var s := _shake * _shake
	return Transform3D(Basis.from_euler(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.07 * s),
			Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * 0.05 * s)


## Камера отрывается от машины и летит в случайную сторону.
func _launch(hit_body: Node) -> void:
	phase = Phase.FLIGHT
	_start = _eye.global_transform.orthonormalized()
	_car_start = car.global_position
	car.linear_damp = CAR_DAMP
	car.angular_damp = 3.0
	_car_shift = _predict_shift(car)
	_pick_landing()
	_tumble_axis = Vector3(1.0, randf_range(-0.4, 0.4), randf_range(-0.4, 0.4)).normalized()
	_tumble_turns = 1 + randi() % 2
	_break_windshield()
	_break_front(hit_body)
	_play("WindshieldExit")


## Путь до остановки при торможении 10 м/с² и затухании CAR_DAMP.
func _predict_shift(body: RigidBody3D) -> Vector3:
	var v := Vector3(body.linear_velocity.x, 0.0, body.linear_velocity.z)
	var s := v.length()
	if s < 0.1:
		return Vector3.ZERO
	return v / s * maxf(s / CAR_DAMP - 10.0 / (CAR_DAMP * CAR_DAMP) * log(1.0 + CAR_DAMP * s / 10.0), 0.0)


## Ищет свободное место примерно в throw_distance от машины: сначала асфальт, потом что угодно.
func _pick_landing() -> void:
	var fwd := car.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var from := _start.origin + _car_shift
	var spot := from + fwd * throw_distance
	spot.y = car.global_position.y
	var normal := Vector3.UP
	for attempt in 60:
		var yaw := deg_to_rad(randf_range(-throw_angle_deg, throw_angle_deg))
		var dir := fwd.rotated(Vector3.UP, yaw)
		var hit := _ground(from + dir * throw_distance * randf_range(0.92, 1.08))
		if hit.is_empty() or (attempt < 40 and (hit.collider as Object).is_class("Terrain3D")):
			continue
		if not _is_clear(hit.position as Vector3):
			continue
		spot = hit.position
		normal = hit.normal
		break
	landing.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)), spot)
	# Лёжа на боку, лицом к разбитой машине.
	var look := car.global_position + _car_shift - spot
	look.y = 0.0
	look = look.normalized().rotated(Vector3.UP, randf_range(-0.2, 0.2))
	look = (look - normal * look.dot(normal)).normalized()
	var side := 1.0 if randf() < 0.5 else -1.0
	var b := Basis.looking_at(look, normal) * Basis(Vector3.RIGHT, deg_to_rad(2.0))
	b = b * Basis(Vector3.BACK, deg_to_rad(randf_range(62.0, 78.0)) * side)
	_end = Transform3D(b, spot + normal * lens_height)


## Земля под точкой. Машина вместо земли = место занято.
func _ground(p: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.0, p + Vector3.DOWN * 8.0, 1)
	var hit := car.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.collider is RigidBody3D or (hit.normal as Vector3).y < 0.6:
		return {}
	return hit


## Нет ли стен и деревьев на пути и машин на месте падения.
func _is_clear(p: Vector3) -> bool:
	var space := car.get_world_3d().direct_space_state
	var ignore: Array[RID] = [car.get_rid()]
	for n in _near_cars():
		ignore.append(n.get_rid())
		# Где машина окажется, когда остановится.
		var xf := n.global_transform
		xf.origin += _predict_shift(n)
		var l := xf.affine_inverse() * p
		if absf(l.x) < 1.7 and absf(l.z) < 3.3:
			return false
		if n != car and _path_hits(xf, p):
			return false
	var sphere := SphereShape3D.new()
	sphere.radius = 0.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = sphere
	q.transform.origin = p + Vector3.UP * 0.85
	q.exclude = ignore
	if not space.intersect_shape(q, 1).is_empty():
		return false
	var top := (_start.origin + p) * 0.5 + Vector3.UP * throw_height
	for seg: Array in [[_start.origin, top], [top, p + Vector3.UP * 0.4]]:
		var ray := PhysicsRayQueryParameters3D.create(seg[0], seg[1], 1, ignore)
		if not space.intersect_ray(ray).is_empty():
			return false
	return true


func _path_hits(car_xf: Transform3D, p: Vector3) -> bool:
	var inv := car_xf.affine_inverse()
	for i in range(2, 21):
		var k := i / 20.0
		var pos := (_start.origin + _car_shift).lerp(p, k) + Vector3.UP * 4.0 * throw_height * k * (1.0 - k)
		var l := inv * pos
		if absf(l.x) < 1.2 and absf(l.z) < 2.8 and l.y < 2.3:
			return true
	return false


func _near_cars() -> Array[RigidBody3D]:
	var list: Array[RigidBody3D] = [car]
	for c: TrafficAI in TrafficManager.active_cars:
		if is_instance_valid(c) and c.global_position.distance_to(car.global_position) < 25.0:
			list.append(c)
	return list


## t = 0..1: дуга плюс кувырки. Пока машина катится, полёт сдвигается вместе с ней.
func _fly(t: float) -> void:
	if phase != Phase.FLIGHT:
		return
	var car_move := car.global_position - _car_start
	var pos := _start.origin.lerp(_end.origin - _car_shift, t) + car_move.lerp(_car_shift, t)
	pos.y = lerpf(_start.origin.y, _end.origin.y, t) + 4.0 * throw_height * t * (1.0 - t)
	var q := _start.basis.get_rotation_quaternion().slerp(_end.basis.get_rotation_quaternion(), smoothstep(0.0, 1.0, t))
	q = q * Quaternion(_tumble_axis, -TAU * _tumble_turns * t)
	cam.global_transform = Transform3D(Basis(q), pos)


func _land() -> void:
	phase = Phase.LYING
	_shake = 1.0
	(sounds.get_node("Scream2") as AudioStreamPlayer).stop()   # Крик обрывается ударом.
	(sounds.get_node("Scream1") as AudioStreamPlayer).stop()
	_play("BodyThud")
	_play("BodySplat")
	(pool.material_override as ShaderMaterial).set_shader_parameter("seed", randf() * 50.0)
	pool.visible = true
	blood.restart()
	blood.emitting = true
	blocker_shape.set_deferred("disabled", false)   # Машины не наедут на камеру.


# ---------------------------------------------------------------- разрушения

func _break_windshield() -> void:
	var shield := car.get_node("Car/Body/Glass/Windshield") as MeshInstance3D
	shield.visible = false
	glass.global_transform = Transform3D(car.global_basis, shield.to_global(shield.get_aabb().get_center()))
	var mat := glass.process_material as ParticleProcessMaterial
	mat.direction = Vector3(0, 0.25, 1)
	glass.restart()
	glass.emitting = true


## Капот поднимается, передний бампер отлетает и остаётся на дороге.
func _break_front(hit_body: Node) -> void:
	var hood := car.get_node("Car/Body/Hood") as Node3D
	create_tween().tween_property(hood, "rotation:x", deg_to_rad(-randf_range(18.0, 30.0)), 0.25) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var bumper := car.get_node("Car/Body/BumperFront") as MeshInstance3D
	var box := bumper.get_aabb()
	var part := RigidBody3D.new()
	part.name = "BumperDebris"
	part.mass = 8.0
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = box.size
	shape.shape = bs
	part.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = bumper.mesh
	for i in bumper.get_surface_override_material_count():
		mesh.set_surface_override_material(i, bumper.get_surface_override_material(i))
	mesh.position = -box.get_center()
	part.add_child(mesh)
	debris_root.add_child(part)
	part.global_transform = Transform3D(bumper.global_basis.orthonormalized(), bumper.to_global(box.get_center()))
	part.add_collision_exception_with(car)
	if hit_body is PhysicsBody3D:
		part.add_collision_exception_with(hit_body)
	part.linear_velocity = car.linear_velocity * 0.5 + car.global_basis.x * randf_range(-3.0, 3.0) + Vector3.UP * 2.5
	part.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4))
	bumper.visible = false


func _freeze_car() -> void:
	car.freeze = true
	car.set_physics_process(false)


# ---------------------------------------------------------------- экран смерти

## Мир затихает вместе с картинкой, громкость вернётся в _exit_tree.
func _mute_world() -> void:
	_muted = true
	var tw := create_tween().set_parallel()
	for b: StringName in [&"SFX", &"Ambient", &"Radio"]:
		var i := AudioServer.get_bus_index(b)
		if i != -1:
			tw.tween_method(func(v: float) -> void: AudioServer.set_bus_volume_db(i, v),
					AudioServer.get_bus_volume_db(i), -70.0, 3.5).set_delay(T_BLACK - T_RED)


func _show_death_screen() -> void:
	phase = Phase.DEAD
	owner_scene().add_to_group(&"no_pause")   # Пауза поверх экрана смерти не нужна.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	screen.modulate.a = 0.0
	screen.visible = true
	var tw := create_tween()
	tw.tween_property(screen, "modulate:a", 1.0, 1.0).set_trans(Tween.TRANS_SINE)
	GrooveMenuButton.mute_hover(300)
	restart_button.grab_focus()


func owner_scene() -> Node:
	return owner if owner != null else get_tree().current_scene


## Общий путь перезапуска: последний чекпойнт или начало уровня.
func _on_restart() -> void:
	restart_button.disabled = true
	SaveManager.restart_checkpoint()
