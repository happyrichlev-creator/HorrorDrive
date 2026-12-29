class_name FuelNozzle
extends Node3D
## One nozzle of a dispenser: hangs on its hook, is carried in the player's hand on a
## 1.5 m hose with physics (FuelHose), sits in the car's filler, goes back on the hook.
## While it is in the hand the hose holds the player back (player.gd: leash_*).

enum State { HUNG, HELD, IN_CAR }

const CLICK := preload("res://ui/audio/sfx_fuel_done.wav")
const HOSE_LENGTH := 1.5                               ## Metres, as is how far the player gets.
const TIP := Vector3(0.249, 0.338, 0.0)                ## Spout tip in the nozzle mesh (hose inlet at its origin).
const SOCKET := Vector3(0.502, 0.685, 0.079)           ## Where the hose leaves the cabinet, dispenser space.
const IN_HAND := Vector3(0.27, -0.43, -0.5)            ## Camera space.
const POINTS_TO := Vector3(-0.22, 0.05, -1.0)          ## The spout in the hand, camera space.

var pump: FuelPump
var state := State.HUNG
var moving := false
var side := 1.0                                        ## -1: the W side of the pump, 1: the E side.

var _model: MeshInstance3D                             # The nozzle as modelled on the pump.
var _loop: MeshInstance3D                              # The modelled hose with the hook.
var _loop_mesh: Mesh
var _hook_mesh: ArrayMesh                              # The same without the rubber.
var _body: MeshInstance3D                              # The nozzle that moves about.
var _hose: FuelHose
var _area: Interactable
var _holder: CharacterBody3D
var _camera: Camera3D
var _goal := Callable()                                # -> Transform3D, world space.
var _from := Transform3D()
var _k := 1.0
var _swing := Basis()
var _short_for := 0.0                                  # Seconds the reach has been cut like that.
var _reach := HOSE_LENGTH                              # Less while the hose is caught around a post.


func setup(p_pump: FuelPump, model: MeshInstance3D, loop: MeshInstance3D) -> void:
	pump = p_pump
	_model = model
	_loop = loop
	side = signf(model.position.x)
	if loop:
		_loop_mesh = loop.mesh
		_hook_mesh = _without_rubber(loop.mesh as ArrayMesh)

	_body = MeshInstance3D.new()
	_body.name = "Body"
	_body.mesh = model.mesh
	_body.top_level = true
	_body.visible = false
	add_child(_body)
	_hose = FuelHose.new()
	_hose.name = "Hose"
	_hose.length = HOSE_LENGTH
	add_child(_hose)

	_area = Interactable.new()
	_area.name = "Interaction"
	_area.custom_text = "TAKE NOZZLE"
	_area.max_distance = 2.2
	_area.available_check = _can_use_hook
	_area.add_box(Vector3(0.3, 0.52, 0.3), Vector3(side * 0.67, 0.75, 0.0))
	_area.interacted.connect(_on_hook_used)
	add_child(_area)


## The hose and the hook are one mesh; the hook has to stay when the hose leaves.
static func _without_rubber(mesh: ArrayMesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i)
		if m and m.resource_path.get_file() == "rubber.tres":
			continue
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(i), [], {}, mesh.surface_get_format(i))   # Keeps the wear data of the shaders.
		out.surface_set_material(out.get_surface_count() - 1, m)
	return out


func socket() -> Vector3:
	return pump.dispenser.global_transform * Vector3(SOCKET.x * side, SOCKET.y, SOCKET.z)


## Does the hose reach a nozzle whose inlet is at `inlet`?
func reaches(inlet: Vector3) -> bool:
	return socket().distance_to(inlet) <= HOSE_LENGTH * 0.96


# ---------------------------------------------------------------- hook
func _can_use_hook() -> bool:
	if moving:
		return false
	return state == State.HELD or (state == State.HUNG and pump.can_serve())


func _on_hook_used(by: Node) -> void:
	if state == State.HUNG:
		take(by as CharacterBody3D)
	elif state == State.HELD:
		hang_up()


func take(by: CharacterBody3D) -> void:
	if by == null or moving or not pump.can_serve():
		return
	state = State.HELD
	_area.custom_text = "HANG UP NOZZLE"
	pump.fuel_door.nozzle_taken(self)
	_body.global_transform = _model.global_transform
	_body.visible = true
	_model.visible = false
	if _loop:
		_loop.mesh = _hook_mesh
	_hose.exclude = [by.get_rid()]
	var out := Transform3D(pump.dispenser.global_basis, socket())
	_hose.attach(out, _body.global_transform)
	click(1.35)
	_hold(by)
	await _move(_hand, 0.45)


func hang_up() -> void:
	if state != State.HELD or moving:
		return
	_let_go()
	await _move(func() -> Transform3D: return _model.global_transform, 0.45)
	click(1.1)
	state = State.HUNG
	_goal = Callable()
	_area.custom_text = "TAKE NOZZLE"
	_hose.detach()
	_body.visible = false
	_model.visible = true
	if _loop:
		_loop.mesh = _loop_mesh
	pump.fuel_door.nozzle_hung()


# ---------------------------------------------------------------- car
## `at`: Callable(out: float) -> Transform3D, the nozzle in the filler, `out` metres short of all the way in.
func insert(at: Callable) -> void:
	if state != State.HELD or moving:
		return
	_let_go()
	await _move(at.bind(0.16), 0.5)
	await _move(at.bind(0.0), 0.28)
	click(1.35)
	state = State.IN_CAR


func pull_out(by: CharacterBody3D, at: Callable) -> void:
	if state != State.IN_CAR or moving or by == null:
		return
	click(1.35)
	await _move(at.bind(0.18), 0.3)
	state = State.HELD
	_hold(by)
	await _move(_hand, 0.4)


func _hold(by: CharacterBody3D) -> void:
	_holder = by
	_camera = by.get_node("Head/Camera3D")
	_swing = _camera.global_basis.orthonormalized()
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	by.set("leash_from", socket())
	by.set("leash_hand", IN_HAND)
	by.set("leash_length", HOSE_LENGTH)


func _let_go() -> void:
	if is_instance_valid(_holder):
		_holder.set("leash_length", 0.0)
	_holder = null
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


# ---------------------------------------------------------------- motion
func _move(goal: Callable, seconds: float) -> void:
	moving = true
	_from = _body.global_transform
	_goal = goal
	_k = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(self, "_k", 1.0, seconds)
	await tw.finished
	moving = false


## In the player's hand; it turns a touch later than the view, as something with weight does.
func _hand() -> Transform3D:
	return Transform3D(_swing * aim(POINTS_TO, Vector3.UP), _camera.global_transform * IN_HAND)


## Nozzle orientation with the spout towards `dir`. The two sides of a pump carry mirrored meshes.
func aim(dir: Vector3, up: Vector3) -> Basis:
	var x := dir.normalized() * -side
	var z := x.cross(up).normalized()
	return Basis(x, z.cross(x), z)


func tip() -> Vector3:
	return Vector3(TIP.x * -side, TIP.y, 0.0)


func _process(delta: float) -> void:
	if not _goal.is_valid() or not _body.visible:
		return
	if is_instance_valid(_camera):
		_swing = _swing.slerp(_camera.global_basis.orthonormalized(), 1.0 - exp(-16.0 * delta)).orthonormalized()
	var to: Transform3D = _goal.call()
	var now := to if _k >= 1.0 else _from.interpolate_with(to, _k)
	# Whatever the hand does, the hose gives no more than its length.
	var root := socket()
	var pull := now.origin - root
	now.origin = root + pull.limit_length(_reach * 0.985)
	_body.global_transform = now
	_hose.move_end(now)


## A hose caught around a post or the pump's corner reaches less far: shorten the player's
## leash until the hose has its own length again, and give it back once there is slack.
func _physics_process(delta: float) -> void:
	if _holder == null or moving:
		_reach = HOSE_LENGTH
		return
	var over := _hose.current_length() - HOSE_LENGTH
	if over > 0.05:
		_reach = maxf(_reach - over * 6.0 * delta, 0.6)
	elif over < 0.02:
		_reach = minf(_reach + 0.5 * delta, HOSE_LENGTH)
	_holder.set("leash_length", _reach)
	# Wound round a post with the way back free: it comes loose instead of keeping the player short.
	_short_for = _short_for + delta if _reach < HOSE_LENGTH * 0.92 else 0.0
	if _short_for > 0.8 and _hose.is_way_clear():
		_short_for = 0.0
		_hose.slip_off()


func click(pitch: float) -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = CLICK
	p.bus = &"SFX"
	p.volume_db = -14.0
	p.pitch_scale = pitch
	add_child(p)
	p.global_position = _body.global_position
	p.play()
	p.finished.connect(p.queue_free)