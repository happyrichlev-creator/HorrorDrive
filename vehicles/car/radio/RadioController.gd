extends Node3D
## Car radio. Sits on the dashboard, so all of its sound is 3D and comes from there.
##   R            - radio on/off (plays the enable sound, then tunes in through static)
##   Left / Right - previous / next station (a burst of interference while tuning)
##   Up / Down    - volume, 0 to 10 (hold to keep turning the knob)
## Each entry in `stations` is one station. Leave an entry EMPTY for a station
## that is nothing but static. Stations keep "broadcasting" while you're tuned
## away, so coming back to one continues the song where it would be by now.
## The radio only plays while you sit in the car.

@export var car: RigidBody3D

@export_group("Stations")
## One audio file per station. An empty slot is a dead, static-only station.
@export var stations: Array[AudioStream] = []
@export var start_station: int = 0
@export var first_frequency: float = 88.1     ## FM shown for station 0 (for the HUD).
@export var frequency_step: float = 2.4

@export_group("Sounds")
@export var static_loop: AudioStream          ## Empty-station / interference loop.
@export var enable_sound: AudioStream         ## Played when the radio is switched on.
@export var disable_sound: AudioStream        ## Optional, played when switched off.

@export_group("Volume")
@export var music_volume_db: float = -15.5
@export var static_volume_db: float = -19.5
@export var sfx_volume_db: float = -13.5
@export_range(0.0, 1.0) var static_under_music: float = 0.06  ## Faint hiss under the music.
@export var tune_time: float = 0.8            ## Seconds of interference on enable / station change.
@export var fade_time: float = 0.2

@export_group("Speaker (3D)")
@export var unit_size: float = 4.0
@export var max_distance: float = 30.0

@export_group("Keys")
@export var radio_key: Key = KEY_R
@export var prev_key: Key = KEY_LEFT
@export var next_key: Key = KEY_RIGHT
@export var volume_up_key: Key = KEY_UP
@export var volume_down_key: Key = KEY_DOWN

const VOLUME_MAX := 10
const VOLUME_START := 6       ## This step plays at the levels set under "Volume".
const VOLUME_STEP_DB := 3.0
static var volume := VOLUME_START      ## Keeps its position when the level restarts.

var radio_on := false
var station := 0

var _music: AudioStreamPlayer3D
var _static: AudioStreamPlayer3D
var _sfx: AudioStreamPlayer3D
var _clock := 0.0        # Broadcast time: every station plays "live" from the same clock.
var _power := 0.0        # 0..1 smoothed output level.
var _tune_left := 0.0
var _was_powered := false
var _knob_db := 0.0      # follows volume_offset_db() smoothly


func _ready() -> void:
	if car == null:
		car = owner as RigidBody3D
	if not ("ignition_on" in car):
		push_error("%s: '%s' has no car_controller.gd script (check the Car node's Script in the map scene)." % [name, car.name if car else "null"])
		set_process(false)
		set_physics_process(false)
		set_process_unhandled_input(false)
		return
	station = clampi(start_station, 0, maxi(stations.size() - 1, 0))
	_music = _make_player("Music")
	_static = _make_player("Static")
	_sfx = _make_player("Sfx")
	_music.finished.connect(_on_music_finished)
	_static.finished.connect(_on_static_finished)


## Songs and the static loop repeat for as long as the radio is on.
func _on_music_finished() -> void:
	if _music_gain_target() > 0.0:
		_music.play()


func _on_static_finished() -> void:
	if _power > 0.0:
		_static.play()


func _make_player(player_name: String) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = player_name
	p.unit_size = unit_size
	p.max_distance = max_distance
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	add_child(p)
	return p


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or not car.driving:
		return
	var key: Key = k.physical_keycode
	if radio_on and (key == volume_up_key or key == volume_down_key):
		set_volume(volume + (1 if key == volume_up_key else -1))
		get_viewport().set_input_as_handled()
		return
	if k.echo:
		return
	if key == radio_key:
		radio_on = not radio_on
		_play_sfx(enable_sound if radio_on else disable_sound)
		if radio_on:
			_tune_left = tune_time
		get_viewport().set_input_as_handled()
	elif radio_on and (key == prev_key or key == next_key) and stations.size() > 0:
		var dir := 1 if key == next_key else -1
		station = posmod(station + dir, stations.size())
		_tune_left = tune_time
		_music.stop()   # Restarts on the new station once tuned.
		get_viewport().set_input_as_handled()


func set_volume(v: int) -> void:
	volume = clampi(v, 0, VOLUME_MAX)


## The knob in decibels; 0 is silent.
func volume_offset_db() -> float:
	return -80.0 if volume <= 0 else (volume - VOLUME_START) * VOLUME_STEP_DB


func _play_sfx(stream: AudioStream) -> void:
	if stream == null:
		return
	_sfx.stream = stream
	_sfx.volume_db = sfx_volume_db + minf(volume_offset_db(), 0.0)
	_sfx.play()


# ---------------------------------------------------------------- playback

func current_stream() -> AudioStream:
	if station < 0 or station >= stations.size():
		return null
	return stations[station]


## FM frequency of the current station, for the HUD.
func frequency() -> float:
	return first_frequency + station * frequency_step


## True while switching on or changing station (interference burst).
func is_tuning() -> bool:
	return _tune_left > 0.0


## True while the radio is on and audible.
func is_playing() -> bool:
	return radio_on and car.driving


func _music_gain_target() -> float:
	return 1.0 if is_playing() and current_stream() != null else 0.0


func _process(delta: float) -> void:
	_clock += delta
	_knob_db = lerpf(_knob_db, volume_offset_db(), clampf(delta * 14.0, 0.0, 1.0))
	var powered := is_playing()
	if powered and not _was_powered:
		_tune_left = maxf(_tune_left, tune_time)   # Getting back in: tune in again.
	_was_powered = powered
	_power = move_toward(_power, 1.0 if powered else 0.0, delta / fade_time)
	_tune_left = maxf(_tune_left - delta, 0.0)

	var stream := current_stream()
	var music_gain := 0.0
	var static_gain := 1.0
	if stream != null:
		var tuned := 1.0 - clampf(_tune_left / maxf(tune_time, 0.001), 0.0, 1.0)
		music_gain = tuned * tuned
		static_gain = lerpf(1.0, static_under_music, tuned)
		# Small random crackle bursts while tuning.
		if _tune_left > 0.0:
			static_gain = clampf(static_gain * randf_range(0.6, 1.2), 0.0, 1.2)
	music_gain *= _power
	static_gain *= _power

	_drive_music(stream, music_gain)
	_drive_static(static_gain)


func _drive_music(stream: AudioStream, gain: float) -> void:
	if gain <= 0.001 or stream == null:
		if _music.playing:
			_music.stop()
		return
	if _music.stream != stream:
		_music.stop()
		_music.stream = stream
	if not _music.playing:
		var length := stream.get_length()
		_music.play(fmod(_clock, length) if length > 1.0 else 0.0)
	_music.volume_db = music_volume_db + _knob_db + linear_to_db(gain)


func _drive_static(gain: float) -> void:
	if static_loop == null:
		return
	if gain <= 0.001:
		if _static.playing:
			_static.stop()
		return
	if _static.stream != static_loop:
		_static.stream = static_loop
	if not _static.playing:
		var length := static_loop.get_length()
		_static.play(randf() * length * 0.9 if length > 0.5 else 0.0)
	_static.volume_db = static_volume_db + _knob_db + linear_to_db(gain)
