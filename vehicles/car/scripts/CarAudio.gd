extends Node3D
## Dynamic car audio, driven by the car controller's read-outs (ignition_on,
## engine_rpm, gear, _throttle, brake_pedal, velocity). Nothing is generated:
## every sound is a file slot below. A slot that is empty or points to a
## missing file is simply skipped, so missing audio never causes errors.
##
##   Engine     start-up one-shot, then:
##                car standing still -> "stopped" loop (Car_Engine_Loop_2)
##                car moving         -> "moving" loop  (Car_Engine_Loop)
##              both pitched by RPM and crossfaded smoothly. Pressing the gas
##              from a standstill plays the acceleration sound once on top.
##              Ignition off -> shut-down one-shot, loops fade out.
##   Gears      one-shot on every gear change, with a short engine-volume dip.
##   Tyres      skid (Tire_Skid_01 / 02, picked at random) while braking.
##   Impacts    one-shot on sudden velocity changes, louder for harder hits.
##              Silent against the invisible borders: there is nothing to be heard.
##   Horn       H, while held, only from the driver's seat.
##   Camera     all car sounds go through the "CarSFX" bus: quieter and a bit
##              muffled from the driver's seat, louder from outside.

@export var car: RigidBody3D

@export_group("Audio files")
@export_file("*.ogg", "*.wav", "*.mp3") var engine_start_path: String = "res://vehicles/CarSFX/Car_Engine_Start_Up.ogg"
## Loop 1: engine while the car is moving.
@export_file("*.ogg", "*.wav", "*.mp3") var engine_moving_path: String = "res://vehicles/CarSFX/Car_Engine_Loop.ogg"
## Loop 2: engine while the car stands still. Empty/missing = use loop 1.
@export_file("*.ogg", "*.wav", "*.mp3") var engine_stopped_path: String = "res://vehicles/CarSFX/Car_Engine_Loop_2.ogg"
@export_file("*.ogg", "*.wav", "*.mp3") var engine_off_path: String = "res://vehicles/CarSFX/Car_Engine_Turning_Off.ogg"
## Played once when you press the gas from a standstill.
@export_file("*.ogg", "*.wav", "*.mp3") var acceleration_path: String = "res://vehicles/CarSFX/Car_Acceleration.ogg"
@export_file("*.ogg", "*.wav", "*.mp3") var gear_shift_path: String = "res://vehicles/CarSFX/Car_Parking_Brake.ogg"
## One is picked at random each time the tyres start to skid.
@export var skid_paths: PackedStringArray = PackedStringArray(["res://vehicles/CarSFX/Tire_Skid_01.wav", "res://vehicles/CarSFX/Tire_Skid_02.wav"])
@export_file("*.ogg", "*.wav", "*.mp3") var impact_path: String = "res://vehicles/CarSFX/Car_Hood_Close.ogg"
## Horn: one honk per press of the horn key; release it to honk again (only while sitting in the car).
@export_file("*.ogg", "*.wav", "*.mp3") var horn_path: String = "res://vehicles/CarSFX/Car_Horn.ogg"
@export var horn_key: Key = KEY_H
## Door: played when you get into and out of the car.
@export_file("*.ogg", "*.wav", "*.mp3") var door_close_path: String = "res://vehicles/CarSFX/Car_Door_Close.ogg"

@export_group("Volume (dB)")
@export var master_volume_db: float = 0.0
@export var start_volume_db: float = -2.0
@export var moving_volume_db: float = -5.0
@export var stopped_volume_db: float = -6.0
@export var acceleration_volume_db: float = -2.0
@export var off_volume_db: float = -3.0
@export var gear_shift_volume_db: float = -28.0   ## Almost inaudible.
@export var skid_volume_db: float = 12.0
@export var impact_volume_db: float = 0.0
@export var horn_volume_db: float = -2.0
@export var door_volume_db: float = -2.0

@export_group("Inside / outside")
## Volume of all car sounds heard from the driver's seat (first person).
@export var inside_volume_db: float = -12.5
## Volume of all car sounds heard from outside / the third-person camera.
@export var outside_volume_db: float = 3.0
## Muffling from inside the cabin (low-pass cutoff). 20000 = off.
@export var inside_cutoff_hz: float = 3000.0
## The engine alone: bodywork and the firewall let only its low rumble into the cabin.
@export var inside_engine_cutoff_hz: float = 520.0
@export var inside_engine_volume_db: float = -10.0   ## -10 dB is heard as half as loud.
@export var outside_cutoff_hz: float = 20000.0
@export var view_fade_time: float = 0.25
@export var bus_name: String = "CarSFX"
@export var engine_bus_name: String = "CarEngine"      ## Sends into bus_name.

@export_group("Engine")
@export var moving_pitch: Vector2 = Vector2(0.85, 1.9)   ## Loop 1 pitch at idle RPM / redline.
@export var stopped_pitch: Vector2 = Vector2(1.0, 1.8)   ## Loop 2 pitch at idle RPM / redline (revving in place).
@export var stopped_speed: float = 0.6          ## Below this speed (m/s) the car counts as stopped.
@export var loops_start_delay: float = 0.9      ## Seconds into the start-up sound before the loops fade in.
@export var loop_fade_in: float = 0.6
@export var loop_fade_out: float = 0.25
@export var crossfade_time: float = 0.5         ## Stopped <-> moving loop crossfade.
@export_range(0.0, 1.0) var acceleration_duck: float = 0.5  ## Loops get quieter under the acceleration sound.
@export var acceleration_release_fade: float = 0.6  ## Seconds the acceleration sound takes to fade into the loop when you let off the gas.
@export_range(0.0, 1.0) var moving_gain_slow: float = 0.55  ## Moving-loop level at low speed (1 = full).
@export var loud_at_speed: float = 25.0         ## Speed (m/s) where the moving loop reaches full volume.
@export var pitch_smoothing: float = 10.0
@export var shift_dip: float = 0.45             ## Engine volume drop during a gear change (0-1).
@export var shift_dip_time: float = 0.18

@export_group("Tyres")
@export var skid_min_speed: float = 1.5         ## Braking above this speed (m/s) skids.
@export var skid_full_speed: float = 15.0       ## Speed for a full-volume skid.
@export var skid_pitch: Vector2 = Vector2(0.9, 1.1)
@export var skid_fade_in: float = 8.0
@export var skid_fade_out: float = 1.2   ## Lower = the skid rings on longer after braking.
@export var skid_min_time: float = 0.9          ## A skid lasts at least this long once braking starts.

@export_group("Impacts")
@export var impact_threshold: float = 22.0      ## Velocity change (m/s per s) that counts as a hit.
@export var impact_full: float = 120.0          ## Velocity change for a full-volume hit.
@export var impact_cooldown: float = 0.25

@export_group("Speaker positions (car space)")
@export var engine_position: Vector3 = Vector3(0, 0.6, 1.6)
@export var tyre_position: Vector3 = Vector3(0, 0.2, 0)
@export var door_position: Vector3 = Vector3(0.9, 0.9, 0.1)

var _start: AudioStream
var _moving: AudioStream
var _stopped: AudioStream
var _off: AudioStream
var _accel: AudioStream
var _shift: AudioStream
var _skids: Array[AudioStream] = []
var _impact: AudioStream
var _horn: AudioStream
var _door: AudioStream
var _p_door: AudioStreamPlayer3D
var _was_driving := false
var _horn_held := false

var _p_oneshot: AudioStreamPlayer3D
var _p_moving: AudioStreamPlayer3D
var _p_stopped: AudioStreamPlayer3D
var _p_accel: AudioStreamPlayer3D
var _p_shift: AudioStreamPlayer3D
var _p_skid: AudioStreamPlayer3D
var _p_impact: AudioStreamPlayer3D
var _p_horn: AudioStreamPlayer3D

var _bus := -1
var _lowpass: AudioEffectLowPassFilter
var _engine_bus := -1
var _engine_lowpass: AudioEffectLowPassFilter
var _inside := 0.0        # 0 = outside, 1 = driver's seat (smoothed)

var _was_on := false
var _run_time := 0.0
var _engine := 0.0        # Master fade of the engine loops, 0..1.
var _w_stopped := 1.0     # 1 = stopped loop, 0 = moving loop.
var _duck := 0.0
var _gas_was := false
var _rpm_n := 0.0         # Smoothed RPM, 0 = idle .. 1 = redline.
var _last_gear := 1
var _dip := 0.0
var _skid := 0.0
var _skid_hold := 0.0
var _was_braking := false
var _accel_gain := 0.0
var _prev_vel := Vector3.ZERO
var _impact_wait := 0.0


func _ready() -> void:
	if car == null:
		car = get_parent() as RigidBody3D
	if not ("ignition_on" in car):
		push_error("%s: '%s' has no car_controller.gd script (check the Car node's Script in the map scene)." % [name, car.name if car else "null"])
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	_setup_bus()
	_start = _load(engine_start_path)
	_moving = _load(engine_moving_path, true)
	_stopped = _load(engine_stopped_path, true)
	if _stopped == null:
		_stopped = _moving
	_off = _load(engine_off_path)
	_accel = _load(acceleration_path)
	_shift = _load(gear_shift_path)
	for p in skid_paths:
		var s := _load(p, true)
		if s:
			_skids.append(s)
	_impact = _load(impact_path)
	_horn = _load(horn_path)
	_door = _load(door_close_path)

	_p_oneshot = _player("EngineOneShot", engine_position)
	_p_moving = _player("EngineMoving", engine_position, _moving)
	_p_stopped = _player("EngineStopped", engine_position, _stopped)
	_p_accel = _player("Acceleration", engine_position)
	_p_shift = _player("GearShift", engine_position + Vector3(0, -0.1, -1.0))
	_p_skid = _player("Skid", tyre_position)
	_p_impact = _player("Impact", Vector3(0, 0.5, 0))
	for p: AudioStreamPlayer3D in [_p_oneshot, _p_moving, _p_stopped, _p_accel, _p_shift]:
		p.bus = engine_bus_name
	_p_horn = _player("Horn", engine_position + Vector3(0, 0, 0.6), _horn)
	_p_door = _player("Door", door_position)
	_was_on = car.ignition_on
	_was_driving = car.driving
	_last_gear = car.gear
	_prev_vel = car.linear_velocity
	_impact_wait = 1.5   # Let the car settle on spawn without a "crash".


## A bus for all car sounds, so the inside/outside volume and muffling
## apply to everything at once. Created at runtime if the project has none.
func _setup_bus() -> void:
	_bus = AudioServer.get_bus_index(bus_name)
	if _bus == -1:
		AudioServer.add_bus()
		_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_bus, bus_name)
		AudioServer.set_bus_send(_bus, "Master")
	for i in AudioServer.get_bus_effect_count(_bus):
		if AudioServer.get_bus_effect(_bus, i) is AudioEffectLowPassFilter:
			_lowpass = AudioServer.get_bus_effect(_bus, i)
	if _lowpass == null:
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.cutoff_hz = outside_cutoff_hz
		AudioServer.add_bus_effect(_bus, _lowpass)
	_engine_bus = AudioServer.get_bus_index(engine_bus_name)
	if _engine_bus == -1:
		AudioServer.add_bus()
		_engine_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_engine_bus, engine_bus_name)
		AudioServer.set_bus_send(_engine_bus, bus_name)
	for i in AudioServer.get_bus_effect_count(_engine_bus):
		if AudioServer.get_bus_effect(_engine_bus, i) is AudioEffectLowPassFilter:
			_engine_lowpass = AudioServer.get_bus_effect(_engine_bus, i)
	if _engine_lowpass == null:
		_engine_lowpass = AudioEffectLowPassFilter.new()
		_engine_lowpass.db = AudioEffectFilter.FILTER_12DB
		_engine_lowpass.resonance = 0.4
		AudioServer.add_bus_effect(_engine_bus, _engine_lowpass)


## Loads an audio file if it exists; otherwise returns null quietly.
func _load(path: String, loop := false) -> AudioStream:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var s := load(path) as AudioStream
	if s and loop:
		s = s.duplicate() as AudioStream
		if s is AudioStreamOggVorbis or s is AudioStreamMP3:
			s.set("loop", true)
		elif s is AudioStreamWAV:
			var w := s as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(w.get_length() * w.mix_rate)
	return s


func _player(player_name: String, pos: Vector3, stream: AudioStream = null) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = player_name
	p.position = pos
	p.stream = stream
	p.unit_size = 6.0
	p.max_distance = 80.0
	p.volume_db = -80.0
	p.max_db = 24.0   # Default cap is +3 dB, which silently limited loud slots.
	p.bus = bus_name
	add_child(p)
	return p


func _play_once(p: AudioStreamPlayer3D, stream: AudioStream, db: float, pitch := 1.0) -> void:
	if stream == null:
		return
	p.stream = stream
	p.volume_db = master_volume_db + db
	p.pitch_scale = pitch
	p.play()


## Keeps a loop player running at `gain` (0..1); stops it when silent.
func _drive_loop(p: AudioStreamPlayer3D, gain: float, db: float, pitch: float) -> void:
	if p.stream == null:
		return
	if gain <= 0.002:
		if p.playing:
			p.stop()
		return
	if not p.playing:
		p.play(randf() * maxf(p.stream.get_length() - 0.1, 0.0))
	p.volume_db = master_volume_db + db + linear_to_db(gain)
	p.pitch_scale = maxf(pitch, 0.05)


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	_update_view(delta)
	_update_door()
	_update_engine(delta)
	_update_skid(delta)
	_update_horn()


## Quieter and muffled from the driver's seat, louder from outside.
func _update_view(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var inside: bool = car.driving and cam != null and cam == car.get("_camera")
	_inside = move_toward(_inside, 1.0 if inside else 0.0, delta / maxf(view_fade_time, 0.01))
	if _bus >= 0:
		AudioServer.set_bus_volume_db(_bus, lerpf(outside_volume_db, inside_volume_db, _inside))
	if _lowpass:
		# Interpolate the cutoff on a log scale so the muffling fades evenly.
		_lowpass.cutoff_hz = exp(lerpf(log(outside_cutoff_hz), log(inside_cutoff_hz), _inside))
	if _engine_lowpass:
		_engine_lowpass.cutoff_hz = exp(lerpf(log(outside_cutoff_hz), log(inside_engine_cutoff_hz), _inside))
		AudioServer.set_bus_volume_db(_engine_bus, inside_engine_volume_db * _inside)


func _update_engine(delta: float) -> void:
	var on: bool = car.ignition_on
	if on and not _was_on:
		_run_time = 0.0
		_play_once(_p_oneshot, _start, start_volume_db)
	elif _was_on and not on:
		_play_once(_p_oneshot, _off, off_volume_db)
		_p_accel.stop()
	_was_on = on

	var target := 0.0
	if on:
		_run_time += delta
		var delay := loops_start_delay if _start else 0.0
		target = 1.0 if _run_time >= delay else 0.0
	_engine = move_toward(_engine, target, delta / (loop_fade_in if target > _engine else loop_fade_out))
	var running := on and _engine > 0.5

	var idle_rpm: float = car.idle_rpm
	var red: float = car.redline_rpm
	var rpm_n := clampf((car.engine_rpm - idle_rpm) / maxf(red - idle_rpm, 1.0), 0.0, 1.2)
	_rpm_n = lerpf(_rpm_n, rpm_n, clampf(delta * pitch_smoothing, 0.0, 1.0))

	# Stopped loop vs moving loop.
	var speed: float = absf(car.forward_speed())
	var stopped := speed < stopped_speed
	_w_stopped = move_toward(_w_stopped, 1.0 if stopped else 0.0, delta / maxf(crossfade_time, 0.01))

	# Acceleration sound: once, when the gas is pressed from a standstill.
	# Letting off the gas fades it out smoothly into the engine loop.
	var gas: bool = car.driving and absf(car._throttle) > 0.05
	if gas and not _gas_was and stopped and running:
		_play_once(_p_accel, _accel, acceleration_volume_db)
		_accel_gain = 1.0
	_gas_was = gas
	if _p_accel.playing:
		if not gas:
			_accel_gain = move_toward(_accel_gain, 0.0, delta / maxf(acceleration_release_fade, 0.01))
			if _accel_gain <= 0.001:
				_p_accel.stop()
		_p_accel.volume_db = master_volume_db + acceleration_volume_db + linear_to_db(maxf(_accel_gain, 0.0001))
	_duck = move_toward(_duck, _accel_gain if _p_accel.playing else 0.0, delta / 0.3)
	# The faster the car goes, the louder the engine loop.
	var speed_gain := lerpf(moving_gain_slow, 1.0, clampf(speed / maxf(loud_at_speed, 0.1), 0.0, 1.0))

	# Gear change: one-shot plus a short dip in engine volume.
	var gear: int = car.gear
	if gear != _last_gear:
		if on and car.driving:
			_play_once(_p_shift, _shift, gear_shift_volume_db, randf_range(0.95, 1.05))
			_dip = 1.0
		_last_gear = gear
	_dip = move_toward(_dip, 0.0, delta / maxf(shift_dip_time, 0.01))

	var master := _engine * (1.0 - shift_dip * _dip) * (1.0 - acceleration_duck * _duck)
	var r := _rpm_n
	if _stopped == _moving:
		# Only one loop file: a single player, pitched for whichever state.
		var pitch := lerpf(lerpf(moving_pitch.x, moving_pitch.y, r), lerpf(stopped_pitch.x, stopped_pitch.y, r), _w_stopped)
		_drive_loop(_p_moving, master * lerpf(speed_gain, 1.0, _w_stopped), lerpf(moving_volume_db, stopped_volume_db, _w_stopped), pitch)
		_drive_loop(_p_stopped, 0.0, 0.0, 1.0)
	else:
		_drive_loop(_p_moving, master * (1.0 - _w_stopped) * speed_gain, moving_volume_db, lerpf(moving_pitch.x, moving_pitch.y, r))
		_drive_loop(_p_stopped, master * _w_stopped, stopped_volume_db, lerpf(stopped_pitch.x, stopped_pitch.y, r))


# ---------------------------------------------------------------- tyres

## Skid while braking, louder at higher speed. Every new press of the brake
## starts Tire_Skid_01 or 02 at random, and the skid rings on a little after.
func _update_skid(delta: float) -> void:
	var target := 0.0
	var speed: float = absf(car.forward_speed())
	var braking: bool = car.brake_pedal and speed > skid_min_speed and car._rear_contact
	if braking and not _was_braking and _skids.size() > 0:
		_p_skid.stream = _skids.pick_random()
		_skid = maxf(_skid, 0.05)
		_p_skid.play(0.0)   # Start the new sample from its beginning.
		_skid_hold = skid_min_time
	_was_braking = braking
	_skid_hold = maxf(_skid_hold - delta, 0.0)
	if braking or _skid_hold > 0.0:
		target = clampf(speed / maxf(skid_full_speed, 0.1), 0.6, 1.0) if speed > 0.5 else 0.0
	_skid = move_toward(_skid, target, delta * (skid_fade_in if target > _skid else skid_fade_out))
	if _skid > 0.002 and not _p_skid.playing and _p_skid.stream == null and _skids.size() > 0:
		_p_skid.stream = _skids.pick_random()
	if _p_skid.stream:
		var pitch := lerpf(skid_pitch.x, skid_pitch.y, clampf(speed / 25.0, 0.0, 1.0))
		_drive_loop(_p_skid, _skid, skid_volume_db, pitch)


# ---------------------------------------------------------------- door

## Door slam when getting in and when getting out.
func _update_door() -> void:
	var d: bool = car.driving
	if d != _was_driving:
		_play_once(_p_door, _door, door_volume_db, randf_range(0.97, 1.03))
	_was_driving = d


# ---------------------------------------------------------------- horn

## One honk per press of H: holding it does nothing more, release and press again to honk again.
func _update_horn() -> void:
	var held: bool = car.driving and Input.is_physical_key_pressed(horn_key) and get_window().has_focus()
	if held and not _horn_held:
		_play_once(_p_horn, _horn, horn_volume_db)
	_horn_held = held


# ---------------------------------------------------------------- impacts

func _physics_process(delta: float) -> void:
	var v: Vector3 = car.linear_velocity
	# Only the change along the ground counts, so suspension bumps and landings
	# on the springs don't sound like crashes.
	var dv := (v - _prev_vel)
	dv -= car.global_basis.y * dv.dot(car.global_basis.y)
	var change := dv.length() / maxf(delta, 0.0001)
	_prev_vel = v
	_impact_wait = maxf(_impact_wait - delta, 0.0)
	if change > impact_threshold and _impact_wait <= 0.0 and _impact and not _at_invisible_wall():
		var strength := clampf((change - impact_threshold) / maxf(impact_full - impact_threshold, 1.0), 0.0, 1.0)
		_play_once(_p_impact, _impact, impact_volume_db + linear_to_db(lerpf(0.25, 1.0, strength)), randf_range(0.9, 1.1))
		_impact_wait = impact_cooldown

## The car is up against an invisible border (physics layer 8, used by nothing else).
func _at_invisible_wall() -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(3.6, 1.2, 6.6)          # the body (1.8 x 5.0) and the distance it bounces in a tick or two
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = car.global_transform.translated_local(Vector3(0, 0.9, 0))
	q.collision_mask = 1 << 7
	return not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
