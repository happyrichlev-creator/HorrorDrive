extends Node3D
## Extra glowing decoration on the flat instrument panel, in the style of an
## 80s digital cluster: small 7-segment readouts in thin frames, status squares,
## turn arrows, bar scales and little labels (km/h, TEMP, FUEL, ...).
## Purely decorative: it does not follow the driving, it only lights up with the
## ignition and fades like the real gauges. Everything is built in _ready, in the
## Car/Interior space (x = left of the driver, y = up, z = forward).

@export var car: RigidBody3D
## Brightness of the lit details (the real gauges use 1.4).
@export var energy: float = 1.2
## Brightness of the faint "unlit" segments of the readouts.
@export_range(0.0, 1.0) var ghost_level: float = 0.025
@export var fade_in_time: float = 0.35
@export var fade_out_time: float = 0.8
## Distance in front of the panel face (towards the driver).
@export var surface_z: float = 0.5465

const GREEN := Color(0.15, 1.0, 0.35)
const CYAN := Color(0.1, 0.85, 1.0)
const AMBER := Color(1.0, 0.55, 0.05)
const RED := Color(1.0, 0.13, 0.0)
const DIGITS := ["abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg"]

var _illum := 0.0
var _mats := {}            # Color -> [lit material, ghost material]
var _labels: Array[Label3D] = []
var _label_colors: Array[Color] = []


func _ready() -> void:
	if car == null:
		car = owner as RigidBody3D
	if not ("ignition_on" in car):
		push_error("%s: '%s' has no car_controller.gd script (check the Car node's Script in the map scene)." % [name, car.name if car else "null"])
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	# --- readouts in frames (left: VOLT, right: OIL)
	_frame(0.461, 0.903, 0.064, 0.046, CYAN)
	_number(0.461, 0.907, "14", GREEN)
	_label(0.461, 0.884, "VOLT", CYAN, 14)
	_frame(0.180, 0.903, 0.052, 0.046, CYAN)
	_number(0.180, 0.907, "45", GREEN)
	_label(0.180, 0.884, "OIL", AMBER, 14)

	# --- speed unit and tach scale
	_label(0.276, 0.872, "km/h", CYAN, 18)
	_label(0.400, 0.832, "x1000 r/min", GREEN, 11)

	# --- temperature (driver's left) and fuel (driver's right) scale marks
	_label(0.533, 0.893, "H", RED, 16)
	_label(0.533, 0.852, "C", CYAN, 16)
	_label(0.512, 0.840, "TEMP", GREEN, 12)
	_label(0.117, 0.893, "F", GREEN, 16)
	_label(0.117, 0.852, "E", RED, 16)
	_label(0.140, 0.840, "FUEL", GREEN, 12)

	# --- turn arrows and their labels in the outer corners
	_arrow(0.552, 0.925, true)
	_label(0.552, 0.912, "LEFT", GREEN, 12)
	_arrow(0.100, 0.925, false)
	_label(0.100, 0.912, "RIGHT", GREEN, 12)

	# --- row of status squares along the top
	var row := [GREEN, CYAN, CYAN, AMBER, GREEN, RED]
	for i in row.size():
		_box(0.385 - i * 0.0115 - (0.068 if i >= 3 else 0.0), 0.927, 0.0075, 0.0055, row[i])

	# --- small lamp columns at the outer edges
	for i in 3:
		_box(0.556, 0.862 + i * 0.012, 0.008, 0.006, [AMBER, GREEN, CYAN][i])
		_box(0.096, 0.862 + i * 0.012, 0.008, 0.006, [RED, AMBER, RED][i])
	_label(0.556, 0.851, "AUTO", CYAN, 12)
	_label(0.096, 0.851, "CHECK", RED, 12)

	# --- little horizontal bar scale under the left readout
	for i in 10:
		_box(0.487 - i * 0.0052, 0.874, 0.0036, 0.003 + i * 0.0003, GREEN if i < 7 else AMBER)
	_apply()


func _process(delta: float) -> void:
	var on: bool = car != null and car.ignition_on
	var before := _illum
	if on:
		_illum = move_toward(_illum, 1.0, delta / fade_in_time)
	else:
		_illum = move_toward(_illum, 0.0, delta / fade_out_time)
	if _illum != before:
		_apply()


func _apply() -> void:
	for c in _mats:
		_mats[c][0].emission_energy_multiplier = energy * _illum
		_mats[c][1].emission_energy_multiplier = energy * ghost_level * _illum
	for i in _labels.size():
		var col := _label_colors[i]
		_labels[i].modulate = Color(col.r, col.g, col.b, _illum)
		_labels[i].visible = _illum > 0.001


# ---------------------------------------------------------------- builders

func _mat(color: Color, ghost := false) -> StandardMaterial3D:
	if not _mats.has(color):
		var pair := []
		for g in 2:
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.01, 0.01, 0.01)
			m.roughness = 0.6
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = 0.0
			pair.append(m)
		_mats[color] = pair
	return _mats[color][1 if ghost else 0]


## A flat glowing rectangle centred at (x, y) on the panel face.
func _box(x: float, y: float, w: float, h: float, color: Color, ghost := false) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, h, 0.0012)
	mi.mesh = bm
	mi.material_override = _mat(color, ghost)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(x, y, surface_z)
	add_child(mi)


func _label(x: float, y: float, text: String, color: Color, size: int) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = size * 4
	l.pixel_size = 0.0001
	l.outline_size = 0
	l.double_sided = false
	l.no_depth_test = false
	l.position = Vector3(x, y, surface_z - 0.0004)
	l.rotation = Vector3(0, PI, 0)   # Face the driver.
	add_child(l)
	_labels.append(l)
	_label_colors.append(color)


## Thin outline rectangle.
func _frame(x: float, y: float, w: float, h: float, color: Color) -> void:
	var t := 0.0011
	_box(x, y + h * 0.5, w, t, color)
	_box(x, y - h * 0.5, w, t, color)
	_box(x + w * 0.5, y, t, h, color)
	_box(x - w * 0.5, y, t, h, color)


## Static 7-segment number centred at (x, y); unlit segments glow faintly.
func _number(x: float, y: float, text: String, color: Color) -> void:
	var pitch := 0.019
	var start := (text.length() - 1) * pitch * 0.5
	for i in text.length():
		# Driver's right is -x, so the first character sits at the larger x.
		_digit(x + start - i * pitch, y, int(text[i]), color)


func _digit(cx: float, cy: float, value: int, color: Color) -> void:
	var w := 0.013
	var h := 0.027
	var t := 0.0034
	var on: String = DIGITS[value]
	# u = to the driver's right (-x), v = up.
	var segs := {
		"a": [0.0, h * 0.5, w, t], "d": [0.0, -h * 0.5, w, t], "g": [0.0, 0.0, w, t],
		"b": [w * 0.5, h * 0.25, t, h * 0.5], "c": [w * 0.5, -h * 0.25, t, h * 0.5],
		"f": [-w * 0.5, h * 0.25, t, h * 0.5], "e": [-w * 0.5, -h * 0.25, t, h * 0.5],
	}
	for s in segs:
		var d: Array = segs[s]
		_box(cx - d[0], cy + d[1], d[2] - 0.0008, d[3] - 0.0008, color, not on.contains(s))


## Turn arrow made of stepped bars, pointing to the driver's left or right.
func _arrow(x: float, y: float, left: bool) -> void:
	var dir := 1.0 if left else -1.0   # +x is the driver's left.
	_box(x - dir * 0.003, y, 0.012, 0.0025, GREEN)
	for i in 4:
		var hh := 0.0105 - i * 0.0028
		_box(x + dir * (0.0035 + i * 0.0018), y, 0.0018, hh, GREEN)
