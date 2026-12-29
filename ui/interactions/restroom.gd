class_name Restroom
extends Node3D
## The Pine Ridge restroom: two taps that run, the toilet's lid and flush, and with the door shut the `pee` key
## (P, held) while the player is inside. Built at runtime by LevelInteractions on the props of the station's model.

const LID_SOUND := preload("res://ui/audio/restroom/lid_plastic.res")
const TAP_SOUND := preload("res://ui/audio/restroom/tap.res")
const FLUSH_SOUND := preload("res://ui/audio/restroom/flush.res")
const IN_WATER_SOUND := preload("res://ui/audio/restroom/trickle_water.res")
const ON_HARD_SOUND := preload("res://ui/audio/restroom/trickle_hard.res")

## The room between its walls, in the model's space.
const ROOM := AABB(Vector3(-4.8, 0.0, -2.47), Vector3(3.0, 2.8, 2.27))
const FLUSH_TIME := 6.0
const CLEAR := Color(0.36, 0.45, 0.46, 0.62)
const YELLOW := Color(0.78, 0.62, 0.1, 0.8)
const FITTINGS := ["Toilet", "Basin", "Mirror", "Soap", "Towels", "Roll", "WC_Wainscot", "WC_Wainscot_001",
	"WC_Wainscot_002", "PrivacyBlind", "Hinge_RESTROOM"]
const TAPS := {"HotLever": -0.156, "ColdLever": 0.156}

var door: HingedDoor
var lid: TurningPart
var taps: Array[TurningPart] = []
var stream: PeeStream
var yellow := 0.0                 ## How much of it is in the bowl, 0..1.
var flushing := false

var _model: Node3D
var _player: CharacterBody3D
var _toilet: Node3D
var _water: MeshInstance3D
var _water_rest: Vector3
var _water_mat: StandardMaterial3D
var _flush_sound: AudioStreamPlayer3D
var _wet_sound: AudioStreamPlayer3D
var _hard_sound: AudioStreamPlayer3D


func setup(model: Node3D, solids: StaticBody3D, p_door: HingedDoor, player: CharacterBody3D) -> void:
	_model = model
	door = p_door
	_player = player
	_toilet = model.get_node("Toilet") as Node3D
	_build_toilet()
	_build_taps()

	stream = PeeStream.new()
	stream.name = "PeeStream"
	stream.solids = solids
	add_child(stream)
	stream.in_water.connect(func(_at: Vector3) -> void:
		if not flushing:
			yellow = minf(yellow + 0.006, 1.0))
	if solids:
		for c in solids.get_children():
			if c is CollisionShape3D and String(c.name).begins_with("Toilet"):
				_split_solid(solids, c)
			if c is CollisionShape3D and (String(c.name).begins_with("Toilet") or String(c.name).begins_with("Basin")):
				stream.skip.append(c)
	for n: String in FITTINGS:
		var mi := model.get_node_or_null(n) as MeshInstance3D
		if mi == null:
			continue
		_detail(mi)
		for c in mi.get_children():
			if c is MeshInstance3D:
				var body := _detail(c)
				if c == _water:
					stream.water = body


## The station's solids have one tall box for the whole toilet, which hides the bowl from someone standing at it:
## one box for the bowl and one for the tank instead.
func _split_solid(solids: StaticBody3D, whole: CollisionShape3D) -> void:
	var frame := solids.global_transform.affine_inverse() * _toilet.global_transform
	for b: AABB in [AABB(Vector3(-0.12, 0.0, -0.19), Vector3(0.455, 0.44, 0.38)), AABB(Vector3(-0.4, 0.0, -0.248), Vector3(0.28, 0.815, 0.496))]:
		var box := BoxShape3D.new()
		box.size = b.size
		var cs := whole
		if b.position.x < -0.2:
			cs = CollisionShape3D.new()
			cs.name = "ToiletTank"
			solids.add_child(cs)
			stream.skip.append(cs)
		cs.shape = box
		cs.transform = frame * Transform3D(Basis.IDENTITY, b.get_center())


## The prop's own triangles, for the drops only.
func _detail(mi: MeshInstance3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Detail"
	body.collision_layer = PeeStream.DETAIL
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := mi.mesh.create_trimesh_shape()
	shape.backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	mi.add_child(body)
	return body


func _player_3d(parent: Node3D, stream_: AudioStream, at: Vector3, db: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream_
	p.bus = &"SFX"
	p.unit_size = 2.5
	p.max_distance = 18.0
	p.volume_db = db
	p.position = at
	parent.add_child(p)
	return p


# ---------------------------------------------------------------- toilet
func _build_toilet() -> void:
	_water = _toilet.get_node("Water") as MeshInstance3D
	_water_rest = _water.position
	_water_mat = StandardMaterial3D.new()
	_water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_water_mat.albedo_color = CLEAR
	_water_mat.roughness = 0.06
	_water.material_override = _water_mat

	lid = TurningPart.new()
	lid.name = "ToiletLid"
	add_child(lid)
	# Aimed at over the bowl whether it is up or down: the seat, and the raised lid in front of the tank.
	lid.setup(_toilet.get_node("Lid") as Node3D, Vector3.BACK, 84.0, _toilet, AABB(Vector3(-0.1, 0.2, -0.21), Vector3(0.46, 0.3, 0.42)))
	lid.set_texts("OPEN LID", "CLOSE LID")
	lid.set_sounds(null, LID_SOUND, -7.0)
	lid.swing_time = 0.55
	lid.toggled.connect(func(open: bool) -> void: _raised.disabled = not open)
	_raised = lid.area.add_box(Vector3(0.06, 0.42, 0.38), Vector3(-0.07, 0.7, 0.0))
	_raised.disabled = true

	var tank := Interactable.new()
	tank.name = "Flush"
	tank.custom_text = "FLUSH"
	tank.max_distance = 2.4
	tank.available_check = func() -> bool: return not flushing
	# The tank's top and its lever; the raised lid covers the rest of its front.
	tank.add_box(Vector3(0.28, 0.12, 0.5), Vector3(-0.27, 0.8, 0.0))
	tank.add_box(Vector3(0.12, 0.13, 0.14), Vector3(-0.13, 0.71, 0.2))
	tank.add_box(Vector3(0.24, 0.36, 0.48), Vector3(-0.29, 0.58, 0.0))
	tank.interacted.connect(func(_by: Node) -> void: flush())
	_toilet.add_child(tank)

	_flush_sound = _player_3d(_toilet, FLUSH_SOUND, Vector3(-0.1, 0.5, 0.0), -2.0)
	_wet_sound = _player_3d(_toilet, IN_WATER_SOUND, Vector3(0.07, 0.3, 0.0), -80.0)
	_hard_sound = _player_3d(_toilet, ON_HARD_SOUND, Vector3(0.3, 0.1, 0.0), -80.0)


var _raised: CollisionShape3D


func flush() -> void:
	if flushing:
		return
	flushing = true
	_flush_sound.play()
	var lever := _toilet.get_node("Lever") as Node3D
	var press := create_tween().set_trans(Tween.TRANS_SINE)
	press.tween_property(lever, "rotation:x", deg_to_rad(28.0), 0.16)
	press.tween_interval(0.35)
	press.tween_property(lever, "rotation:x", 0.0, 0.3)
	# The bowl swells and swirls, empties, and fills up clear again.
	var tw := create_tween().set_trans(Tween.TRANS_SINE)
	tw.tween_interval(0.25)
	tw.tween_method(_level, 0.0, 0.018, 0.5)
	tw.parallel().tween_property(self, "yellow", yellow * 0.5, 0.9)
	tw.tween_method(_level, 0.018, -0.085, 1.9).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(self, "yellow", 0.0, 1.9)
	tw.parallel().tween_property(_water, "rotation:y", TAU * 3.0, 1.9)
	tw.tween_interval(0.7)
	tw.tween_method(_level, -0.085, 0.0, FLUSH_TIME - 4.05)
	tw.tween_callback(func() -> void:
		_water.rotation.y = 0.0
		flushing = false)


func _level(y: float) -> void:
	_water.position = _water_rest + Vector3.UP * y
	var s := clampf(1.0 + y * 5.0, 0.4, 1.06)      # The bowl narrows further down.
	_water.scale = Vector3(s, 1.0, s)


# ---------------------------------------------------------------- taps
func _build_taps() -> void:
	var basin := _model.get_node("Basin") as Node3D
	for n: String in TAPS:
		var x: float = TAPS[n]
		var t := TurningPart.new()
		t.name = n
		add_child(t)
		t.setup(basin.get_node(n) as Node3D, Vector3.UP, 75.0 if x < 0.0 else -75.0, basin,
			AABB(Vector3(x - 0.09, 0.36, -0.14), Vector3(0.18, 0.16, 0.18)))
		t.set_texts("TURN ON TAP", "TURN OFF TAP")
		t.swing_time = 0.3
		taps.append(t)
		var flow := _flow(basin, x)
		t.toggled.connect(func(open: bool) -> void: _run_tap(flow, open))


## The water of one tap: a thin glassy column from the spout, drops where it lands, and its sound.
func _flow(basin: Node3D, x: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Flow"
	root.position = Vector3(x, 0.385, 0.013)
	root.visible = false
	basin.add_child(root)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.78, 0.86, 0.88, 0.42)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.05
	mat.rim_enabled = true
	mat.rim = 0.6
	var col := CylinderMesh.new()
	col.top_radius = 0.0062
	col.bottom_radius = 0.0042
	col.height = 0.122
	col.radial_segments = 10
	col.rings = 1
	var mi := MeshInstance3D.new()
	mi.name = "Column"
	mi.mesh = col
	mi.material_override = mat
	mi.position.y = -0.061
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var drop := SphereMesh.new()
	drop.radius = 0.0022
	drop.height = 0.0044
	drop.radial_segments = 6
	drop.rings = 3
	var splash := CPUParticles3D.new()
	splash.name = "Splash"
	splash.mesh = drop
	splash.material_override = mat
	splash.amount = 26
	splash.lifetime = 0.22
	splash.position.y = -0.118
	splash.direction = Vector3.UP
	splash.spread = 65.0
	splash.initial_velocity_min = 0.25
	splash.initial_velocity_max = 0.7
	splash.gravity = Vector3(0.0, -9.8, 0.0)
	splash.emitting = false
	root.add_child(splash)
	var snd := _player_3d(basin, TAP_SOUND, Vector3(x, 0.3, 0.0), -12.0)
	root.set_meta(&"sound", snd)
	return root


func _run_tap(flow: Node3D, on: bool) -> void:
	var col := flow.get_node("Column") as Node3D
	var snd := flow.get_meta(&"sound") as AudioStreamPlayer3D
	(flow.get_node("Splash") as CPUParticles3D).emitting = on
	var tw := create_tween()
	if on:
		flow.visible = true
		snd.play(randf() * 2.0)
		col.scale = Vector3(0.3, 1.0, 0.3)
		tw.tween_property(col, "scale", Vector3.ONE, 0.25)
	else:
		tw.tween_property(col, "scale", Vector3(0.15, 1.0, 0.15), 0.25)
		tw.tween_callback(func() -> void:
			flow.visible = false
			snd.stop())


# ---------------------------------------------------------------- the key
func can_pee() -> bool:
	if not is_instance_valid(_player) or bool(_player.get("stunned")) or not (_player.get_node("Head/Camera3D") as Camera3D).current:
		return false
	if door == null or door.is_open or door.is_moving():
		return false
	return ROOM.has_point(_model.to_local(_player.global_position + Vector3.UP * 0.3))


func _physics_process(delta: float) -> void:
	var can := can_pee()
	var want := can and Input.is_action_pressed(&"pee")
	if want and not stream.running:
		stream.start(_player)
	elif not want and stream.running:
		stream.stop()
	var hud := get_node_or_null("/root/InteractionHUD")
	if hud:
		hud.call("set_side_hint", self, &"pee", "HOLD TO PEE" if can and not stream.running else "")
	_water_mat.albedo_color = CLEAR.lerp(YELLOW, yellow)
	_mix(_wet_sound, stream.hits_water, -6.0, delta)
	_mix(_hard_sound, stream.hits_hard, -14.0, delta)


func _mix(p: AudioStreamPlayer3D, level: float, db: float, delta: float) -> void:
	var to := db + linear_to_db(maxf(level, 0.0001))
	p.volume_db = move_toward(p.volume_db, to, 220.0 * delta)
	if level > 0.01 and not p.playing:
		p.play(randf() * 2.0)
	elif level <= 0.0 and p.playing and p.volume_db < -60.0:
		p.stop()


func _exit_tree() -> void:
	var hud := get_node_or_null("/root/InteractionHUD")
	if hud:
		hud.call("set_side_hint", self, &"pee", "")
