extends CanvasLayer
## Autoload "VehicleHUD": the in-car control prompts (bottom-left) and the radio
## station caption. Shown only while the player drives. Reads the car's real
## state (engine, radio, headlights, speed) and the keys bound in the InputMap.
##
## Hints stay out of the way (Settings > Gameplay > Control Hints):
## - First ride only (or every ride with "Always"): the full list. Driving rows
##   (accelerate / brake / steer) hide after a few seconds of driving; car rows
##   (engine, radio, stations, headlights, exit) show while standing still and
##   briefly after you use one. Labels follow the state (START / STOP ENGINE...).
## - Later rides: nothing, except one faint "[G] START ENGINE" if you sit in the
##   car a few seconds without starting it. "Off" shows no control hints at all.
## - Switching the radio on or changing station shows "FM 88.1  STATION NAME".
## The 3D dashboard (speedometer, tachometer, gauges) is left as it is.

const TUTORIAL_ID := "car_controls"
const FADE := 0.45
const LEARN_TIME := 6.0       ## Seconds of driving before the driving rows hide.
const ATTENTION_TIME := 4.0   ## Car rows stay this long after a state change at speed.
const STILL_SPEED := 1.5      ## m/s: below this the car counts as standing.
const STATION_TIME := 3.0
const ENGINE_HINT_DELAY := 4.0

const IVORY := Color(0.87, 0.83, 0.74, 0.7)
const IVORY_DIM := Color(0.87, 0.83, 0.74, 0.5)
const AMBER := Color(0.83, 0.60, 0.27, 0.75)


class Row:
	var id: String
	var actions: Array[StringName] = []
	var box: HBoxContainer
	var keys: Array[Label] = []
	var label: Label
	var alpha := 0.0


var car: RigidBody3D
var radio: Node
var lights: Node

var _root: Control
var _list: VBoxContainer
var _rows: Array[Row] = []
var _station_box: VBoxContainer
var _station_freq: Label
var _station_name: Label
var _volume: Label
var _volume_shown := -1
var _station_alpha := 0.0
var _station_left := 0.0

var _scene: Node
var _was_driving := false
var _moving_time := 0.0
var _attention := 0.0
var _state_sig := ""
var _radio_sig := ""
var _tutorial := false
var _ride_time := 0.0
var _engine_used := false


func _ready() -> void:
	layer = 35
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


# ---------------------------------------------------------------- layout
func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.theme = preload("res://ui/themes/groove_theme.tres")
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_list = VBoxContainer.new()
	_list.name = "Controls"
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_theme_constant_override("separation", 4)
	_list.anchor_left = 0.0
	_list.anchor_right = 0.0
	_list.anchor_top = 1.0
	_list.anchor_bottom = 1.0
	_list.offset_left = 44
	_list.offset_right = 420
	_list.offset_bottom = -44
	_list.offset_top = -44
	_list.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_list)

	_add_row("accelerate", [&"car_accelerate"])
	_add_row("brake", [&"car_brake"])
	_add_row("left", [&"car_steer_left"])
	_add_row("right", [&"car_steer_right"])
	_add_row("engine", [&"car_ignition"])
	_add_row("radio", [&"radio_toggle"])
	_add_row("station", [&"radio_prev", &"radio_next"])
	_add_row("volume", [&"radio_volume_up", &"radio_volume_down"])
	_add_row("lights", [&"car_headlights"])
	_add_row("exit", [&"interact"])

	_station_box = VBoxContainer.new()
	_station_box.name = "Station"
	_station_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_station_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_station_box.add_theme_constant_override("separation", 2)
	_station_box.anchor_left = 0.0
	_station_box.anchor_right = 1.0
	_station_box.anchor_top = 0.1
	_station_box.anchor_bottom = 0.1
	_station_box.offset_bottom = 48
	_station_box.modulate.a = 0.0
	_root.add_child(_station_box)
	_station_freq = _make_label(11, AMBER)
	_station_freq.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_station_box.add_child(_station_freq)
	_station_name = _make_label(14, IVORY)
	_station_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_station_box.add_child(_station_name)
	_volume = _make_label(11, IVORY_DIM)
	_volume.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_station_box.add_child(_volume)


func _make_label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.theme_type_variation = &"HintLabel"
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _add_row(id: String, actions: Array[StringName]) -> void:
	var r := Row.new()
	r.id = id
	r.actions = actions
	r.box = HBoxContainer.new()
	r.box.name = "Row_" + id
	r.box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.box.add_theme_constant_override("separation", 5)
	r.box.modulate.a = 0.0
	r.box.visible = false
	for a in actions:
		var k := Label.new()
		k.theme_type_variation = &"KeyLabel"
		k.add_theme_font_size_override("font_size", 11)
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		k.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		k.custom_minimum_size = Vector2(20, 20)
		r.box.add_child(k)
		r.keys.append(k)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(5, 0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.box.add_child(gap)
	r.label = _make_label(12, IVORY)
	r.box.add_child(r.label)
	_list.add_child(r.box)
	_rows.append(r)


# ---------------------------------------------------------------- per frame
func _process(delta: float) -> void:
	var tree := get_tree()
	if tree.current_scene != _scene:
		_scene = tree.current_scene
		_find_car()
		_was_driving = false   # A new level is not "getting out of the car".

	# Ride bookkeeping follows the car itself (pausing is not getting out);
	# the hints are only drawn while the HUD may be on screen.
	var in_car := car != null and is_instance_valid(car) and bool(car.get("driving"))
	var driving := in_car and _is_driving()
	if in_car and not _was_driving:
		_moving_time = 0.0
		_ride_time = 0.0
		_engine_used = false
		_attention = ATTENTION_TIME
		_state_sig = _state_signature()
		_radio_sig = ""   # Getting in with the radio on names the station.
		_tutorial = HintMemory.want_tutorial(TUTORIAL_ID)
	elif _was_driving and not in_car:
		if _tutorial and _ride_time > 4.0:
			HintMemory.mark_seen(TUTORIAL_ID)   # Got in, looked, got out: seen.
		if car != null and is_instance_valid(car) and _ride_time > 5.0:
			_checkpoint_after_exit()
	_was_driving = in_car

	var speed := 0.0
	if driving:
		speed = absf(float(car.call("forward_speed")))
		if not tree.paused:
			_ride_time += delta
			if speed > STILL_SPEED:
				_moving_time += delta
		if _moving_time >= LEARN_TIME and _tutorial:
			HintMemory.mark_seen(TUTORIAL_ID)
		if bool(car.get("ignition_on")):
			_engine_used = true
		var sig := _state_signature()
		if sig != _state_sig:
			_state_sig = sig
			_attention = ATTENTION_TIME
		_attention = maxf(_attention - delta, 0.0)
		_update_station(delta)
	else:
		_station_left = 0.0

	# First ride (or "Always"): the full list. Afterwards only a single faint
	# hint when it's actually needed: sitting still with the engine off.
	var show_car_rows := driving and _tutorial and (speed < STILL_SPEED or _attention > 0.0)
	var show_driving_rows := driving and _tutorial and _moving_time < LEARN_TIME
	var engine_hint := driving and not _tutorial and HintMemory.contextual_enabled() \
			and not _engine_used and speed < STILL_SPEED and _ride_time > ENGINE_HINT_DELAY
	for r in _rows:
		var want := false
		match r.id:
			"accelerate", "brake", "left", "right":
				want = show_driving_rows
			"station", "volume":
				want = show_car_rows and bool(radio.get("radio_on")) if radio else false
			"radio":
				want = show_car_rows and radio != null
			"lights":
				want = show_car_rows and lights != null
			"exit":
				want = show_car_rows and speed < float(car.get("exit_speed_limit"))
			"engine":
				want = show_car_rows or engine_hint
			_:
				want = show_car_rows
		if want:
			_update_row(r)
		r.alpha = move_toward(r.alpha, 1.0 if want else 0.0, delta / FADE)
		r.box.modulate.a = r.alpha
		r.box.visible = r.alpha > 0.001

	var st_want := 1.0 if driving and _station_left > 0.0 else 0.0
	_station_left = maxf(_station_left - delta, 0.0)
	_station_alpha = move_toward(_station_alpha, st_want, delta / (0.25 if st_want > 0.0 else 0.7))
	_station_box.modulate.a = _station_alpha


## Getting out of the car after a drive is a natural checkpoint: save where the
## player and the car (and its fuel) are, once the player stands outside.
func _checkpoint_after_exit() -> void:
	var scene := _scene
	var c := car
	while is_instance_valid(c) and bool(c.get("_busy")):
		await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	if not is_instance_valid(scene) or scene != get_tree().current_scene or get_tree().paused:
		return
	if is_instance_valid(c) and bool(c.get("driving")):
		return   # Got straight back in.
	var trans := get_node_or_null("/root/SceneTransition")
	if trans and bool(trans.get("busy")):
		return
	SaveManager.save_checkpoint(scene, "car_exit")


func _find_car() -> void:
	car = null
	radio = null
	lights = null
	if _scene == null:
		return
	for n in _scene.find_children("*", "RigidBody3D", true, false):
		if n.has_method("forward_speed") and "driving" in n:
			car = n as RigidBody3D
			break
	if car == null:
		return
	radio = car.get_node_or_null("Car/Interior/Radio")
	for c in car.get_children():
		if "headlights" in c:
			lights = c
			break


func _is_driving() -> bool:
	if car == null or not is_instance_valid(car):
		return false
	if get_tree().paused or not bool(car.get("driving")):
		return false
	var trans := get_node_or_null("/root/SceneTransition")
	if trans and bool(trans.get("busy")):
		return false
	return true


func _state_signature() -> String:
	var s := str(car.get("ignition_on"))
	if radio:
		s += "|" + str(radio.get("radio_on")) + "|" + str(radio.get("station"))
	if lights:
		s += "|" + str(lights.get("headlights"))
	return s


func _update_row(r: Row) -> void:
	for i in r.keys.size():
		r.keys[i].text = KeyGlyphs.for_action(r.actions[i])
	var text := ""
	var color := IVORY
	match r.id:
		"accelerate":
			text = "ACCELERATE"
		"brake":
			text = "BRAKE / REVERSE"
		"left":
			text = "STEER LEFT"
		"right":
			text = "STEER RIGHT"
		"engine":
			var on := bool(car.get("ignition_on"))
			text = "STOP ENGINE" if on else "START ENGINE"
			color = IVORY if on else AMBER   # The next thing to do after getting in.
		"radio":
			text = "RADIO OFF" if bool(radio.get("radio_on")) else "RADIO ON"
		"station":
			text = "CHANGE STATION"
			color = IVORY_DIM
		"volume":
			text = "RADIO VOLUME"
			color = IVORY_DIM
		"lights":
			text = "HEADLIGHTS OFF" if bool(lights.get("headlights")) else "HEADLIGHTS ON"
		"exit":
			text = "EXIT VEHICLE"
	if r.label.text != text:
		r.label.text = text
	r.label.add_theme_color_override("font_color", color)


# ---------------------------------------------------------------- radio caption
func _radio_signature() -> String:
	if radio == null:
		return ""
	return str(radio.get("radio_on")) + "|" + str(radio.get("station"))


func _update_station(_delta: float) -> void:
	if radio == null:
		return
	# Turning the knob shows the caption with the volume, a station change shows it without.
	var v := int(radio.get("volume"))
	if v != _volume_shown:
		if _volume_shown >= 0 and bool(radio.get("radio_on")):
			_volume.text = "VOLUME  %d / 10" % v
			_volume.visible = true
			_station_left = STATION_TIME
		_volume_shown = v
	elif _station_alpha <= 0.0:
		_volume.visible = false
	var sig := _radio_signature()
	if sig == _radio_sig:
		return
	_radio_sig = sig
	if not bool(radio.get("radio_on")):
		_station_left = 0.0
		return
	_station_freq.text = "FM %.1f" % float(radio.call("frequency"))
	_station_name.text = station_name(radio.call("current_stream") as AudioStream)
	_station_left = STATION_TIME


## "res://.../station_neon_afterglow.mp3" -> "NEON AFTERGLOW"; an empty slot is static.
static func station_name(stream: AudioStream) -> String:
	if stream == null:
		return "NO SIGNAL"
	var base := stream.resource_path.get_file().get_basename()
	if base.is_empty():
		return "UNKNOWN STATION"
	base = base.trim_prefix("station_")
	return base.replace("_", " ").to_upper()
