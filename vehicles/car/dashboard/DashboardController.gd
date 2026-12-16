extends Node
## Drives the Fairheaven instrument cluster (Fairheaven_Dashboard.glb) from the car:
##   - Speedometer: three 7-segment digits, km/h from the car's real forward speed.
##   - Tachometer: 24 LED segments from the car's engine_rpm (green, then red zone).
##   - Illumination: everything dark with the ignition off; with it on, a self-test
##     (all lamps + tach sweep), then normal running with faint "ghost" segments.
##   - Extras: odometer (last digit is tenths of a km), fuel and temperature bars,
##     seat-belt reminder, and a weak glow light that lights the driver's hands.
## Every segment gets its own material copy, and a material is only touched when
## its value changes, so this costs next to nothing per frame.

@export var car: RigidBody3D
@export var dashboard: Node3D
@export var glow_light: OmniLight3D

@export_group("Gauges")
@export var tach_max_rpm: float = 8000.0       ## RPM shown by the last tach LED.
@export var odometer_start_km: float = 84213.7
@export_range(0.0, 1.0) var fuel_level: float = 0.62
@export var fuel_use_per_km: float = 0.004     ## Tank fraction used per km at full throttle.
@export var warm_up_time: float = 45.0         ## Seconds for the temperature to settle.

@export_group("Illumination")
@export var green := Color(0.15, 1.0, 0.35)
@export var red := Color(1.0, 0.13, 0.0)
@export var blue := Color(0.15, 0.5, 1.0)
@export var lit_energy: float = 1.4
@export_range(0.0, 1.0) var ghost_level: float = 0.03   ## Unlit segments with the ignition on.
@export var fade_in_time: float = 0.35
@export var fade_out_time: float = 0.8
@export var self_test_time: float = 1.6
@export var glow_energy: float = 0.08

## Which segments of a 7-segment digit are on for 0-9 (segments a..g).
const DIGITS := ["abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg"]
const SEGS := "abcdefg"
const TACH_COUNT := 24
const TACH_RED_FROM := 18
const BAR_COUNT := 8

var _mats := {}          # node name -> StandardMaterial3D
var _state := {}         # node name -> Vector4(color.r, g, b, level) last written
var _illum := 0.0        # 0..1 backlight fade
var _on_time := 0.0      # seconds since ignition on
var _was_on := false
var _odometer_km := 0.0
var _temp := 0.0         # 0..1
var _dark := true        # All segments written as fully off.


func _ready() -> void:
	if car == null:
		car = get_parent() as RigidBody3D
	_odometer_km = odometer_start_km
	for mi in dashboard.find_children("*", "MeshInstance3D", true, false):
		var n := String(mi.name)
		if n.begins_with("Cluster_"):
			continue
		var mat := (mi as MeshInstance3D).mesh.surface_get_material(0).duplicate() as StandardMaterial3D
		mat.emission_enabled = true
		(mi as MeshInstance3D).set_surface_override_material(0, mat)
		_mats[n] = mat
	_apply_all_dark()


func _process(delta: float) -> void:
	var on: bool = car.ignition_on
	if on and not _was_on:
		_on_time = 0.0
	_was_on = on
	if on:
		_on_time += delta
		_illum = move_toward(_illum, 1.0, delta / fade_in_time)
	else:
		_illum = move_toward(_illum, 0.0, delta / fade_out_time)

	var speed_ms: float = absf(car.forward_speed())
	_odometer_km += car.linear_velocity.length() * delta / 1000.0
	if on:
		fuel_level = maxf(fuel_level - absf(car._throttle) * speed_ms * delta / 1000.0 * fuel_use_per_km, 0.0)
		_temp = move_toward(_temp, 0.55, delta / warm_up_time)
	else:
		_temp = move_toward(_temp, 0.0, delta / (warm_up_time * 6.0))

	if glow_light:
		glow_light.light_energy = glow_energy * _illum
		glow_light.visible = _illum > 0.001
	if _illum <= 0.0 and not on:
		if not _dark:
			_apply_all_dark()
		return
	_dark = false

	var testing := on and _on_time < self_test_time
	_update_speed(speed_ms * 3.6, testing)
	_update_tach(testing)
	_update_odometer()
	_update_bars("Fuel_Bar_", fuel_level, 2, testing)
	_update_bars("Temp_Bar_", _temp, -2, testing)
	_update_lamps(testing)


# ---------------------------------------------------------------- gauges

func _update_speed(kmh: float, testing: bool) -> void:
	var value := clampi(roundi(kmh), 0, 999)
	var text := "888" if testing else str(value).lpad(3, " ")
	for i in 3:
		_draw_digit("Speed_Digits_D%d_" % i, text[i], green)


func _update_odometer() -> void:
	var tenths := posmod(int(_odometer_km * 10.0), 1000000)
	var text := str(tenths).lpad(6, "0")
	for i in 6:
		_draw_digit("Odometer_D%d_" % i, text[i], red if i == 5 else green)


func _update_tach(testing: bool) -> void:
	var lit: float
	if testing:
		# Needle sweep: up to full in the first half of the test, back down in the second.
		var t := _on_time / self_test_time
		lit = (1.0 - absf(t * 2.0 - 1.0)) * TACH_COUNT
	else:
		lit = clampf(car.engine_rpm / tach_max_rpm, 0.0, 1.0) * TACH_COUNT
	for i in TACH_COUNT:
		var c := red if i >= TACH_RED_FROM else green
		_set_seg("Tach_%02d" % i, c, 1.0 if i < roundi(lit) else ghost_level)


## Bar gauge: `warn_bars` > 0 marks that many bars at the bottom red (fuel),
## < 0 that many at the top red (temperature).
func _update_bars(prefix: String, level: float, warn_bars: int, testing: bool) -> void:
	var lit: int = BAR_COUNT if testing else ceili(clampf(level, 0.0, 1.0) * BAR_COUNT - 0.01)
	for i in BAR_COUNT:
		var is_red: bool = (i < warn_bars) if warn_bars > 0 else (i >= BAR_COUNT + warn_bars)
		_set_seg(prefix + str(i), red if is_red else green, 1.0 if i < lit else ghost_level)


func _update_lamps(testing: bool) -> void:
	var low_fuel := fuel_level < 0.12
	var belt := _on_time < 8.0 and fmod(_on_time, 1.0) < 0.5
	_set_seg("Warn_abs", red, 1.0 if testing else ghost_level)
	_set_seg("Warn_battery", red, 1.0 if testing else ghost_level)
	_set_seg("Warn_oil", red, 1.0 if testing else ghost_level)
	_set_seg("Warn_engine", red, 1.0 if testing or low_fuel else ghost_level)
	_set_seg("Warn_brake", red, 1.0 if testing else ghost_level)
	_set_seg("Warn_belt", red, 1.0 if testing or belt else ghost_level)
	var model = car.get_node_or_null("Car")
	var high_beam: bool = model != null and model.headlights_on
	_set_seg("Ind_high_beam", blue, 1.0 if testing or high_beam else ghost_level)
	_set_seg("Ind_fog_light", blue, 1.0 if testing else ghost_level)
	_set_seg("Ind_turn_left", green, 1.0 if testing else ghost_level)
	_set_seg("Ind_turn_right", green, 1.0 if testing else ghost_level)


# ---------------------------------------------------------------- segments

func _draw_digit(prefix: String, ch: String, color: Color) -> void:
	var on_segs := ""
	if ch == "8" or ch.is_valid_int():
		on_segs = DIGITS[int(ch)]
	for s in SEGS:
		_set_seg(prefix + s, color, 1.0 if on_segs.contains(s) else ghost_level)


## level 1 = lit, ghost_level = unlit but powered. Scaled by the backlight fade.
func _set_seg(seg_name: String, color: Color, level: float) -> void:
	var mat: StandardMaterial3D = _mats.get(seg_name)
	if mat == null:
		return
	var key := Vector4(color.r, color.g, color.b, level * _illum)
	if _state.get(seg_name) == key:
		return
	_state[seg_name] = key
	mat.emission = color
	mat.emission_energy_multiplier = lit_energy * key.w


func _apply_all_dark() -> void:
	for n in _mats:
		var mat: StandardMaterial3D = _mats[n]
		mat.emission_energy_multiplier = 0.0
		_state[n] = Vector4(0, 0, 0, 0)
	_dark = true
