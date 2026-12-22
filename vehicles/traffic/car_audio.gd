class_name TrafficCarAudio
extends Node3D
## Sounds of one traffic car, all AudioStreamPlayer3D:
## - engine loop: pitch follows engine RPM, volume follows RPM and throttle,
## - tyre squeal: from VehicleWheel3D.get_skidinfo() plus hard braking / steering at speed,
## - road noise: louder and higher with speed, only while the wheels touch the ground,
## - impacts: on body_entered, scaled by the closing speed.
## Distance falloff uses each player's unit_size / max_distance / attenuation model.
## Doppler is the engine's own (doppler_tracking on these players and on the camera),
## no custom pitch code. TrafficManager only enables playback near the listener.

@export var bus: StringName = &"Traffic"
@export var max_distance: float = 95.0
@export var unit_size: float = 7.0
@export var attenuation: AudioStreamPlayer3D.AttenuationModel = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE

@export_group("Engine")
## Extra engine volume at full throttle (dB).
@export var throttle_boost_db: float = 4.0
## Engine volume at idle relative to the redline (dB).
@export var idle_drop_db: float = -7.0
@export var pitch_smoothing: float = 8.0

@export_group("Tyres")
@export_range(0.0, 1.0) var skid_threshold: float = 0.75   ## skidinfo below this squeals (1 = full grip).
@export var squeal_min_speed: float = 4.0
@export var brake_squeal: float = 0.35   ## Squeal amount from hard braking at speed (0-1).

@export_group("Road")
@export var road_full_speed: float = 30.0  ## m/s for full road-noise volume.
@export var road_pitch: Vector2 = Vector2(0.75, 1.35)

@export_group("Impacts")
@export var impact_min_speed: float = 2.0   ## Closing speed (m/s) that makes a sound.
@export var impact_full_speed: float = 14.0
@export var impact_cooldown: float = 0.3

var _car: TrafficAI
var _model: CarModel
var _engine: AudioStreamPlayer3D
var _tire: AudioStreamPlayer3D
var _road: AudioStreamPlayer3D
var _impact: AudioStreamPlayer3D
var _audible: bool = false
var _engine_pitch: float = 1.0
var _squeal: float = 0.0
var _impact_timer: float = 0.0


func setup(car: TrafficAI, model: CarModel) -> void:
	_car = car
	_model = model
	_engine = _make_player("Engine", _looped(model.engine_stream), Vector3(0.0, 0.6, model.dimensions.z * 0.35))
	_tire = _make_player("Tyres", _looped(model.tire_stream), Vector3(0.0, 0.2, 0.0))
	_road = _make_player("Road", _looped(model.road_stream), Vector3(0.0, 0.2, 0.0))
	_impact = _make_player("Impact", model.impact_stream, Vector3(0.0, 0.7, 0.0))
	if not car.body_entered.is_connected(_on_body_entered):
		car.body_entered.connect(_on_body_entered)
	set_audible(false)


func _make_player(player_name: String, stream: AudioStream, pos: Vector3) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = player_name
	p.stream = stream
	p.bus = bus  # Set before entering the tree so nothing re-routes it.
	p.max_distance = max_distance
	p.unit_size = unit_size
	p.attenuation_model = attenuation
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	p.position = pos
	p.volume_db = -80.0
	add_child(p)
	return p


## A copy of the stream set to loop (so the shared file is untouched).
func _looped(stream: AudioStream) -> AudioStream:
	if stream == null:
		return null
	var s: AudioStream = stream.duplicate()
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamMP3:
		(s as AudioStreamMP3).loop = true
	elif s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		if w.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			var frame_bytes: int = (2 if w.format == AudioStreamWAV.FORMAT_16_BITS else 1) * (2 if w.stereo else 1)
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = w.data.size() / maxi(frame_bytes, 1)
	return s


## Loops play only while the car is within hearing range.
func set_audible(on: bool) -> void:
	if on == _audible:
		return
	_audible = on
	set_process(on)
	for p: AudioStreamPlayer3D in [_engine, _tire, _road]:
		if p == null or p.stream == null:
			continue
		if on:
			p.volume_db = -80.0
			p.play(randf() * 0.5)
		else:
			p.stop()


func is_audible() -> bool:
	return _audible


func _process(delta: float) -> void:
	if _car == null:
		return
	_impact_timer = maxf(_impact_timer - delta, 0.0)
	var speed: float = absf(_car.forward_speed())
	_update_engine(delta)
	_update_tyres(delta, speed)
	_update_road(speed)


func _update_engine(delta: float) -> void:
	if _engine == null or _engine.stream == null:
		return
	var rpm_t: float = clampf((_car.engine_rpm - _model.idle_rpm) / maxf(_model.redline_rpm - _model.idle_rpm, 1.0), 0.0, 1.0)
	var target: float = lerpf(_model.engine_pitch.x, _model.engine_pitch.y, rpm_t)
	_engine_pitch = lerpf(_engine_pitch, target, 1.0 - exp(-pitch_smoothing * delta))
	_engine.pitch_scale = maxf(_engine_pitch, 0.05)
	_engine.volume_db = _model.engine_volume_db + lerpf(idle_drop_db, 0.0, rpm_t) + _car.throttle * throttle_boost_db


func _update_tyres(delta: float, speed: float) -> void:
	if _tire == null or _tire.stream == null:
		return
	var slip: float = 0.0
	for w in _car.wheels:
		if w.is_in_contact():
			# get_skidinfo(): 1 = full grip, 0 = sliding completely.
			slip = maxf(slip, clampf((skid_threshold - w.get_skidinfo()) / skid_threshold, 0.0, 1.0))
	var speed_t: float = clampf((speed - squeal_min_speed) / 12.0, 0.0, 1.0)
	var steer_t: float = absf(_car.steering) / deg_to_rad(_model.max_steer_deg)
	var target: float = maxf(slip, _car.braking * brake_squeal * speed_t) + steer_t * speed_t * 0.15
	target *= speed_t
	_squeal = move_toward(_squeal, clampf(target, 0.0, 1.0), delta * (6.0 if target > _squeal else 2.0))
	_tire.volume_db = _model.tire_volume_db + linear_to_db(maxf(_squeal, 0.0001))
	_tire.pitch_scale = 0.9 + _squeal * 0.2


func _update_road(speed: float) -> void:
	if _road == null or _road.stream == null:
		return
	var grounded: bool = false
	for w in _car.wheels:
		grounded = grounded or w.is_in_contact()
	var t: float = clampf(speed / road_full_speed, 0.0, 1.0) if grounded else 0.0
	_road.volume_db = _model.road_volume_db + linear_to_db(maxf(t, 0.0001))
	_road.pitch_scale = lerpf(road_pitch.x, road_pitch.y, t)


func _on_body_entered(body: Node) -> void:
	if not _audible or _impact == null or _impact.stream == null or _impact_timer > 0.0:
		return
	var other_v: Vector3 = Vector3.ZERO
	if body is RigidBody3D:
		other_v = (body as RigidBody3D).linear_velocity
	elif body is CharacterBody3D:
		other_v = (body as CharacterBody3D).velocity
	var closing: float = (_car.linear_velocity - other_v).length()
	# Rolling over the road itself is not an impact.
	if body is StaticBody3D and closing < impact_full_speed * 0.5 and _car.linear_velocity.y > -3.0:
		closing *= 0.25
	if closing < impact_min_speed:
		return
	var t: float = clampf((closing - impact_min_speed) / (impact_full_speed - impact_min_speed), 0.0, 1.0)
	_impact.volume_db = _model.impact_volume_db + lerpf(-14.0, 0.0, t)
	_impact.pitch_scale = randf_range(0.85, 1.05) - t * 0.15
	_impact.play()
	_impact_timer = impact_cooldown
