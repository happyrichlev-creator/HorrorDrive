class_name FuelDoor
extends Node3D
## The fuel door on the car's left rear wing, and the whole act of filling up from
## it: the flap opens, the nozzle comes up in the player's hand, goes into the
## filler and stays there while the pump runs. When the tank is full the nozzle
## goes back to the pump, the flap shuts and the car can be entered again.
## Sits at the car's origin. LevelInteractions hands it the pumps of the level.

const CLICK := preload("res://ui/audio/sfx_fuel_done.wav")
const OPEN_ANGLE := -1.85                              ## Swings out, hinged at its front edge.
const FILLER := Vector3(0.806, 0.688, -1.92)           ## Middle of the filler, car space.
const TIP := Vector3(0.249, 0.338, 0.0)                ## Spout tip in the nozzle mesh (inlet at its origin).
const IN_HAND := Vector3(0.27, -0.43, -0.5)           ## Camera space.
const HOSE_RADIUS := 0.0125
const HOSE_RINGS := 44
const HOSE_SIDES := 7

var pumps: Array[FuelPump] = []

@onready var _hinge: MeshInstance3D = $Hinge
@onready var _cap: Node3D = $Cap
@onready var _neck: Node3D = $Neck
@onready var _car: Node3D = get_parent_node_3d()

var _door: HingedDoor
var _area: Interactable
var _nozzle: MeshInstance3D
var _side := 1.0
var _socket := Vector3.ZERO
var _hose: MeshInstance3D
var _hose_live := false


func _ready() -> void:
	_cap.visible = false                               # Behind the flap.
	_neck.visible = false
	_door = HingedDoor.new()
	_door.name = "Flap"
	_door.swing_time = 0.35
	_door.sound_db = -18.0
	_door.sound_pitch = 1.9
	_door.can_be_blocked = false                       # It lies against the car's own hull.
	add_child(_door)
	_door.setup(_hinge, _hinge.get_aabb(), false, OPEN_ANGLE)
	_door.set_interactive(false)                       # Opened from here, not by hand.

	_area = Interactable.new()
	_area.name = "Interaction"
	_area.custom_text = "USE"
	_area.max_distance = 2.2
	_area.available_check = func() -> bool: return _pump_in_reach() != null
	# Stands proud of the car's hull, whose own prompt covers the rest of the body.
	_area.add_box(Vector3(0.3, 0.24, 0.26), FILLER + Vector3(0.09, 0.0, 0.0))
	_area.interacted.connect(_refuel)
	add_child(_area)


func _pump_in_reach() -> FuelPump:
	var best: FuelPump
	for p in pumps:
		if is_instance_valid(p) and p.can_serve() and (best == null or p.distance_to_car() < best.distance_to_car()):
			best = p
	return best


func _wait(seconds: float) -> Signal:
	return get_tree().create_timer(seconds, false).timeout


func _refuel(by: Node) -> void:
	var pump := _pump_in_reach()
	var camera := by.get_node_or_null("Head/Camera3D") as Camera3D
	if pump == null or camera == null:
		return
	_area.busy_text = "REFUELING"
	_car.set("fuel_locked", true)
	_door.toggle()
	await _wait(0.08)
	_cap.visible = true
	_neck.visible = true
	await _wait(0.34)
	_cap.visible = false

	# The nozzle comes up at the bottom right of the view...
	var taken := pump.take_nozzle(global_transform * FILLER)
	_side = taken.side
	_socket = to_local(taken.socket)
	_nozzle = MeshInstance3D.new()
	_nozzle.mesh = taken.mesh
	_nozzle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.add_child(_nozzle)
	_nozzle.transform = Transform3D(_aim(Vector3(-0.22, 0.05, -1.0), Vector3.UP), IN_HAND + Vector3(0.06, -0.3, 0.08))
	_hose_live = true
	var tw := _nozzle.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(_nozzle, "position", IN_HAND, 0.4)
	tw.tween_interval(0.35)
	await tw.finished

	# ...and goes across into the filler.
	_nozzle.reparent(self)
	_nozzle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	await _move(_inserted(0.16), 0.55)
	await _move(_inserted(0.0), 0.3)
	_click()
	_draw_hose()
	_hose_live = false
	pump.start()
	await pump.filled

	await _wait(0.5)
	_hose_live = true
	_click()
	await _move(_inserted(0.18), 0.35)
	await _move(global_transform.affine_inverse() * (taken.home as Transform3D), 0.8)
	_hose_live = false
	_nozzle.queue_free()
	_nozzle = null
	_hose.visible = false
	pump.return_nozzle()
	_cap.visible = true
	_door.toggle()
	await _wait(0.3)
	_cap.visible = false
	_neck.visible = false
	await _wait(0.1)
	_area.busy_text = ""
	_car.set("fuel_locked", false)


## Nozzle orientation with the spout towards `dir`. The two sides of a pump carry mirrored meshes.
func _aim(dir: Vector3, up: Vector3) -> Basis:
	var x := dir.normalized() * -_side
	var z := x.cross(up).normalized()
	return Basis(x, z.cross(x), z)


## In the filler (car space), `out` metres short of all the way in.
func _inserted(out: float) -> Transform3D:
	var dir := Vector3(-cos(0.52), -sin(0.52), 0.0)
	var b := _aim(dir, Vector3.UP)
	var tip := Vector3(TIP.x * -_side, TIP.y, 0.0)
	return Transform3D(b, FILLER + Vector3(-0.045 + out, out * 0.15, 0.0) - b * tip)


func _move(to: Transform3D, seconds: float) -> Signal:
	var from := _nozzle.transform
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_method(func(k: float) -> void: _nozzle.transform = from.interpolate_with(to, k), 0.0, 1.0, seconds)
	return tw.finished


func _click() -> void:
	var p := AudioStreamPlayer3D.new()
	p.stream = CLICK
	p.bus = &"SFX"
	p.volume_db = -14.0
	p.pitch_scale = 1.35
	p.position = FILLER
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


# ---------------------------------------------------------------- hose
func _process(_delta: float) -> void:
	if _hose_live and is_instance_valid(_nozzle):
		_draw_hose()


## A slack hose from the pump to the nozzle, lying on the ground in between. If the
## pump is on the car's other side it runs around the tail.
func _draw_hose() -> void:
	if _hose == null:
		_hose = MeshInstance3D.new()
		_hose.mesh = ArrayMesh.new()
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.035, 0.035, 0.035)
		m.roughness = 0.55
		_hose.material_override = m
		add_child(_hose)
	_hose.visible = true
	var end := to_local(_nozzle.global_position)
	var tail := to_local(_nozzle.global_transform * Vector3(0.0, -0.18, 0.0))
	# Down the pump, over the island's kerb (0.5 m from the pump, 0.12 high), then along the ground.
	var goal := end if _socket.x > 0.0 else Vector3(-1.25, 0.0, -2.3)
	var pts: Array[Vector3] = [_socket, _socket + Vector3(0.0, -0.36, 0.0) + _towards(goal, 0.06)]
	for step: Vector2 in [Vector2(0.24, 0.17), Vector2(0.45, 0.16), Vector2(0.66, 0.035)]:
		var p := _socket + _towards(goal, step.x)
		pts.append(Vector3(p.x, step.y, p.z))
	if _socket.x < 0.0:
		pts.append(Vector3(-1.2, 0.03, -2.4))
		pts.append(Vector3(-0.55, 0.03, -2.95))
		pts.append(Vector3(0.65, 0.03, -2.95))
		pts.append(Vector3(1.3, 0.05, -2.35))
	pts.append(tail)
	pts.append(end)
	var curve := Curve3D.new()
	curve.bake_interval = 0.05
	for i in pts.size():
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]) / 6.0
		curve.add_point(pts[i], -t, t)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var ix := PackedInt32Array()
	var length := curve.get_baked_length()
	for i in HOSE_RINGS + 1:
		var d := length * i / HOSE_RINGS
		var p := curve.sample_baked(d, true)
		var f := (curve.sample_baked(minf(d + 0.02, length), true) - curve.sample_baked(maxf(d - 0.02, 0.0), true)).normalized()
		var s := f.cross(Vector3.UP if absf(f.y) < 0.95 else Vector3.RIGHT).normalized()
		var u := s.cross(f)
		for k in HOSE_SIDES:
			var a := TAU * k / HOSE_SIDES
			var r := s * cos(a) + u * sin(a)
			v.append(p + r * HOSE_RADIUS)
			n.append(r)
			if i < HOSE_RINGS:
				var q := i * HOSE_SIDES + k
				var w := i * HOSE_SIDES + (k + 1) % HOSE_SIDES
				ix.append_array([q, w, q + HOSE_SIDES, w, w + HOSE_SIDES, q + HOSE_SIDES])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_INDEX] = ix
	var mesh := _hose.mesh as ArrayMesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## Flat step from the pump towards `goal` that gets `across` metres away from the island's middle line.
func _towards(goal: Vector3, across: float) -> Vector3:
	var way := Vector3(goal.x - _socket.x, 0.0, goal.z - _socket.z)
	return way * minf(across / maxf(absf(way.x), 0.1), 0.8)
