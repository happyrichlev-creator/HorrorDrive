extends Node3D
## Cinematic 3D backdrop for the main menu.
## Streams in the real ForestHighway level, strips everything that plays (player, car),
## grades it to dusk for this instance only and frames Pine Ridge with a static camera.

signal ready_to_show

const LEVEL_PATH := "res://scenes/ForestHighway.tscn"

## Static shot: camera position and look-at target (world space).
@export var camera_position := Vector3(426.0, 22.25, -940.0)
@export var camera_target := Vector3(418.0, 22.8, -1000.0)
@export var camera_fov := 52.0
## Very slow drift so the shot breathes without reading as a camera move.
@export var drift_amount := 0.18
@export var drift_speed := 0.05

var level: Node3D
var camera: Camera3D
var _t := 0.0
var _base: Transform3D


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "MenuCamera"
	camera.fov = camera_fov
	camera.far = 6000.0
	add_child(camera)
	camera.look_at_from_position(camera_position, camera_target, Vector3.UP)
	camera.make_current()
	_base = camera.global_transform
	ResourceLoader.load_threaded_request(LEVEL_PATH)
	set_process(true)


func _process(delta: float) -> void:
	if level == null:
		var st := ResourceLoader.load_threaded_get_status(LEVEL_PATH)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			_spawn_level(ResourceLoader.load_threaded_get(LEVEL_PATH))
		elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			push_warning("Main menu: could not load %s" % LEVEL_PATH)
			ready_to_show.emit()
			set_process(false)
		return
	_t += delta * drift_speed
	var off := Vector3(sin(_t * 1.3), sin(_t * 0.7) * 0.4, cos(_t)) * drift_amount
	camera.global_transform = _base.translated(off)


func _spawn_level(packed: PackedScene) -> void:
	level = packed.instantiate() as Node3D
	# Nothing interactive in the backdrop: drop the player and the drivable car before they
	# enter the tree (the player grabs the mouse and a camera in _ready).
	for n in ["Player", "Car"]:
		var node := level.get_node_or_null(n)
		if node:
			level.remove_child(node)
			node.free()
	var overview := level.get_node_or_null("Camera3D") as Camera3D
	if overview:
		overview.current = false
	# Grade before entering the tree: PineRidge/junction.gd snapshots the environment and sun
	# energy in its _ready and blends from those, so it has to see the dusk values.
	# Lighting is left exactly as in the game (user request); apply_dusk_grade() is kept
	# available but no longer used.
	add_child(level)
	camera.make_current()
	# Give Terrain3D / foliage a few frames to stream around the camera before fading in.
	await get_tree().create_timer(0.6).timeout
	ready_to_show.emit()


## Dusk grade applied to duplicated resources, so the shared level resources the game
## uses later stay untouched.
static func apply_dusk_grade(root: Node) -> void:
	var we := root.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we and we.environment:
		var env: Environment = we.environment.duplicate()
		if env.sky:
			env.sky = env.sky.duplicate()
			var mat := env.sky.sky_material
			if mat is ShaderMaterial:
				mat = mat.duplicate()
				mat.set_shader_parameter("exposure", 0.25)
				mat.set_shader_parameter("below_horizon", Color(0.05, 0.06, 0.08))
				env.sky.sky_material = mat
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.32, 0.38, 0.52)
		env.ambient_light_energy = 1.0
		env.fog_enabled = true
		env.fog_light_color = Color(0.05, 0.06, 0.09)
		env.fog_density = 0.0011
		env.fog_aerial_perspective = 0.8
		env.fog_sky_affect = 0.35
		env.tonemap_exposure = 1.0
		env.glow_enabled = true
		env.glow_intensity = 0.6
		env.glow_bloom = 0.05
		env.glow_hdr_threshold = 0.9
		env.adjustment_enabled = true
		env.adjustment_saturation = 0.62
		env.adjustment_contrast = 1.08
		env.adjustment_brightness = 0.9
		we.environment = env
	var sun := root.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun:
		sun.light_energy = 0.6
		sun.light_color = Color(0.55, 0.62, 0.85)
		sun.rotation_degrees.x = -32.0
	var practicals := root.get_node_or_null("PineRidge/Practicals")
	if practicals:
		for l in practicals.get_children():
			if l is Light3D:
				l.visible = true
				(l as Light3D).light_color = Color(1.0, 0.82, 0.58)
				(l as Light3D).light_energy *= 1.6
