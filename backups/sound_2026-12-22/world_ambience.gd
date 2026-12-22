extends Node3D
## Outdoor sound of ForestHighway: wind and the main menu's quiet ambience theme, and the water of the lake and river.
## Outside they play in full. In the driver's seat the wind is gone, the water is a faint, muffled rest.
## Under a roof (the gas station) everything outside gets quieter and duller.
## Volumes follow Settings > Audio > Ambient.

const WIND := "res://ui/audio/ambience/wind_ambience.wav"
const THEME := "res://ui/audio/ambience/horror_ambience.mp3"
const LAKE := ["res://terrain/audio/lake_shore_1.wav", "res://terrain/audio/lake_shore_2.wav"]
const RIVER := "res://terrain/audio/river.wav"
const BUS := &"Outdoor"
const LAKE_CENTRE := Vector2(230.0, -1470.0)
const LAKE_RADIUS := 400.0
const POINT_GAP := 14.0           # shore points this far apart
const VOICES := 4
const VOICE_GAP := 22.0           # playing points at least this far apart

@export var wind_db := -13.0
@export var theme_db := -23.0
@export var water_db := -3.0
@export var car_muffle_hz := 500.0
@export var car_water_db := -20.0
@export var roof_muffle_hz := 1500.0
@export var roof_db := -9.0
@export var water_reach := 75.0

var inside_car := 0.0             ## 0 outside, 1 in the driver's seat (smoothed)
var under_roof := 0.0

var _wind: AudioStreamPlayer
var _theme: AudioStreamPlayer
var _bus := -1
var _lowpass: AudioEffectLowPassFilter
var _points := PackedVector3Array()
var _cells := {}                  # Vector2i -> Array of point index
var _voices: Array[AudioStreamPlayer3D] = []
var _at: Array[int] = []          # shore point of each voice, -1 = silent
var _next: Array[int] = []
var _gain: Array[float] = []
var _car: Node
var _roofed := false
var _look := 0.0
var _gust := FastNoiseLite.new()
var _time := 0.0


func _ready() -> void:
	_car = get_node_or_null("../Car")
	_gust.frequency = 0.07
	_time = randf() * 500.0
	_setup_bus()
	_wind = _bed(WIND, "WindBed")
	_theme = _bed(THEME, "AmbienceBed")
	_shore_points()
	for i in VOICES:
		var p := AudioStreamPlayer3D.new()
		p.name = "Water%d" % i
		p.bus = BUS
		p.unit_size = 7.0
		p.max_distance = water_reach
		p.attenuation_filter_cutoff_hz = 9000.0
		p.volume_db = -80.0
		add_child(p)
		_voices.append(p)
		_at.append(-1)
		_next.append(-1)
		_gain.append(0.0)


func _setup_bus() -> void:
	_bus = AudioServer.get_bus_index(BUS)
	if _bus == -1:
		AudioServer.add_bus()
		_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_bus, BUS)
		AudioServer.set_bus_send(_bus, &"Ambient" if AudioServer.get_bus_index(&"Ambient") != -1 else &"Master")
	for i in AudioServer.get_bus_effect_count(_bus):
		if AudioServer.get_bus_effect(_bus, i) is AudioEffectLowPassFilter:
			_lowpass = AudioServer.get_bus_effect(_bus, i)
	if _lowpass == null:
		_lowpass = AudioEffectLowPassFilter.new()
		_lowpass.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(_bus, _lowpass)
	_lowpass.cutoff_hz = 20000.0


static func looped(path: String) -> AudioStream:
	var s: AudioStream = load(path).duplicate()      # the shared file keeps its own loop setting
	if s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	else:
		s.set("loop", true)
	return s


func _bed(path: String, bed_name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = bed_name
	p.stream = looped(path)
	p.bus = BUS
	p.volume_db = -80.0
	add_child(p)
	p.play(randf() * maxf(p.stream.get_length() - 1.0, 0.0))
	return p


## Evenly spaced points along the knee-deep line, from the invisible border that already follows it.
func _shore_points() -> void:
	var borders := get_node_or_null("../Roadside/InvisibleBorders")
	if borders == null:
		return
	var line: PackedVector3Array = borders.get("lake")
	var left := 0.0
	for i in range(0, line.size() - 1, 2):
		var a := line[i]
		var b := line[i + 1]
		var l := a.distance_to(b)
		while left < l:
			var p := a.lerp(b, left / maxf(l, 0.001))
			var c := Vector2i(floori(p.x / water_reach), floori(p.z / water_reach))
			if not _cells.has(c):
				_cells[c] = []
			_cells[c].append(_points.size())
			_points.append(p)
			left += POINT_GAP
		left -= l


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var seat: bool = _car != null and bool(_car.get("driving")) and cam == _car.get("_camera")
	inside_car = move_toward(inside_car, 1.0 if seat else 0.0, delta / 0.35)
	_look -= delta
	if _look <= 0.0:
		_look = 0.25
		_roofed = not seat and _has_roof(cam)
		_choose(cam.global_position)
	under_roof = move_toward(under_roof, 1.0 if _roofed else 0.0, delta / 0.6)
	_time += delta

	var hz := lerpf(log(20000.0), log(roof_muffle_hz), under_roof)
	_lowpass.cutoff_hz = exp(lerpf(hz, log(car_muffle_hz), inside_car))
	var gust := _gust.get_noise_1d(_time) * 5.0         # slow swells of a few dB
	_level(_wind, wind_db + gust + roof_db * under_roof, 1.0 - inside_car)
	_level(_theme, theme_db + roof_db * 0.5 * under_roof, 1.0 - inside_car)
	for i in VOICES:
		var p := _voices[i]
		var stay := _at[i] == _next[i] and _at[i] >= 0
		_gain[i] = move_toward(_gain[i], 1.0 if stay else 0.0, delta / 0.7)
		if _gain[i] <= 0.0 and not stay:
			_at[i] = _next[i]
			if _at[i] < 0:
				p.stop()
				continue
			var at := _points[_at[i]]
			var lake := Vector2(at.x, at.z).distance_to(LAKE_CENTRE) < LAKE_RADIUS
			p.global_position = at
			p.stream = looped(LAKE[i % 2] if lake else RIVER)
			p.pitch_scale = randf_range(0.94, 1.06)
			p.play(randf() * p.stream.get_length() * 0.95)
		p.volume_db = water_db + lerpf(0.0, car_water_db, inside_car) + roof_db * under_roof + linear_to_db(maxf(_gain[i], 0.001))


func _level(p: AudioStreamPlayer, db: float, gain: float) -> void:
	p.volume_db = db + linear_to_db(gain) if gain > 0.001 else -80.0


## The nearest stretches of water, spread out so they surround the listener.
func _choose(at: Vector3) -> void:
	var c := Vector2i(floori(at.x / water_reach), floori(at.z / water_reach))
	var near: Array = []
	for x in range(-1, 2):
		for y in range(-1, 2):
			for i: int in _cells.get(c + Vector2i(x, y), []):
				var d := _points[i].distance_to(at)
				if d < water_reach:
					near.append([d, i])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var want: Array[int] = []
	# keep what still fits, so voices do not hop from point to point
	for i in VOICES:
		if _next[i] >= 0 and not near.is_empty() and _points[_next[i]].distance_to(at) < minf(water_reach, near[0][0] + 12.0):
			want.append(_next[i])
	for e in near:
		if want.size() >= VOICES:
			break
		var free := true
		for w in want:
			free = free and _points[w].distance_to(_points[e[1]]) > VOICE_GAP
		if free:
			want.append(e[1])
	for i in VOICES:
		if _next[i] in want:
			want.erase(_next[i])
		else:
			_next[i] = -1
	for i in VOICES:
		if _next[i] < 0 and not want.is_empty():
			_next[i] = want.pop_front()


func _has_roof(cam: Camera3D) -> bool:
	var from := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * 9.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and String((hit.collider as Node).get_path()).contains("PineRidge")
