extends Node3D
## The two lanterns on the canopy's columns, the only lights outside the shop. Dim, and off by day:
## they come on when the scene's sun is down (below the horizon, hidden, or hardly shining).

const LAMP := preload("res://pine_ridge/open_apron/lamp_off.tres")
const COLUMNS := ["PR_Column", "PR_Column_001"]
const BULB := Vector3(0.0, 3.08, 0.685)      ## In the column's space.
const LAMP_SURFACE := 4                      ## The bulb in the column's mesh.
const COLOR := Color(1.0, 0.78, 0.5)

@export var energy := 0.45                   ## Dim: a pool of light round the column, no more.
@export var light_range := 6.5
@export var night_below := 0.35              ## A sun weaker than this counts as night.

var lit := false
var _lights: Array[OmniLight3D] = []
var _bulbs: Array[MeshInstance3D] = []
var _glow: StandardMaterial3D
var _wait := 0.0

@onready var _sun := get_node_or_null("../../DirectionalLight3D") as DirectionalLight3D


func _ready() -> void:
	_glow = LAMP.duplicate() as StandardMaterial3D
	_glow.emission_enabled = true
	_glow.emission = COLOR
	_glow.emission_energy_multiplier = 1.1
	for n: String in COLUMNS:
		var column := get_node_or_null("../Model/" + n) as MeshInstance3D
		if column == null:
			continue
		var l := OmniLight3D.new()
		l.light_color = COLOR
		l.light_energy = energy
		l.omni_range = light_range
		l.omni_attenuation = 1.4
		l.distance_fade_enabled = true
		l.distance_fade_begin = 85.0
		l.distance_fade_length = 18.0
		l.visible = false
		add_child(l)
		l.global_position = column.global_transform * BULB
		_lights.append(l)
		_bulbs.append(column)


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = 1.0
	var on := is_night()
	if on == lit:
		return
	lit = on
	for l in _lights:
		l.visible = lit
	for b in _bulbs:
		b.set_surface_override_material(LAMP_SURFACE, _glow if lit else LAMP)


func is_night() -> bool:
	if _sun == null or not _sun.is_visible_in_tree():
		return true
	return _sun.light_energy < night_below or _sun.global_basis.z.y < 0.02     # Light shines along -z.
