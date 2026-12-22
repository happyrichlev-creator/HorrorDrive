extends Node3D
## In-dash single-DIN radio head unit (no brand markings). Built from simple
## meshes in RadioHeadUnit.tscn. The front faces -Z (towards the driver).
## - Red button backlight and knob ring glow while the ignition is on.
## - The display shows the station frequency while the radio plays and
##   blinks "SEEK" while it tunes through the interference.

@export var radio: Node                 ## RadioController (parent by default).
@export var display: Label3D
@export var backlight_material: StandardMaterial3D   ## Shared by every red-lit part.
@export var screen_material: StandardMaterial3D      ## Display glass.

@export_group("Illumination")
## Dim red glow, same strength as the lit dashboard digits (DashboardController 1.4).
@export var glow_color := Color(1.0, 0.08, 0.04)
@export var backlight_energy: float = 1.4
@export var screen_energy: float = 0.15
@export var text_color := Color(1.0, 0.18, 0.1)
@export var fade_time: float = 0.3

var _backlight := 0.0
var _screen := 0.0
var _blink := 0.0


func _ready() -> void:
	if radio == null:
		radio = get_parent()
	if backlight_material:
		backlight_material.emission_energy_multiplier = 0.0
	if screen_material:
		screen_material.emission_energy_multiplier = 0.0
	if display:
		display.text = ""


func _process(delta: float) -> void:
	if radio == null:
		return
	var car = radio.car
	var powered: bool = car != null and car.driving and car.ignition_on
	var playing: bool = radio.is_playing()
	_backlight = move_toward(_backlight, 1.0 if powered or playing else 0.0, delta / fade_time)
	_screen = move_toward(_screen, 1.0 if playing else 0.0, delta / fade_time)
	if backlight_material:
		backlight_material.emission = glow_color
		backlight_material.emission_energy_multiplier = backlight_energy * _backlight
	if screen_material:
		screen_material.emission = glow_color
		screen_material.emission_energy_multiplier = screen_energy * _screen
	if display == null:
		return
	if _screen <= 0.001:
		display.text = ""
		return
	var text := "FM %5.1f" % radio.frequency()
	if radio.is_tuning():
		_blink += delta
		text = "SEEK" if fmod(_blink, 0.4) < 0.2 else ""
	else:
		_blink = 0.0
	display.text = text
	display.modulate = Color(text_color, _screen * 0.85)
