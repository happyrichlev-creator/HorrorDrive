extends Node3D
## Outdoor sound of ForestHighway.
##   Beds    By the road: wind, foliage and the main menu's quiet theme. Away from it the forest loop takes over.
##   Water   The river is heard from afar, the lake barely and only at the shore.
##   Spots   Now and then: birds (only in some places), a gust in the leaves, rustling grass, a creaking trunk.
##           One timetable for all of them: starts are spread out, at most two sound at once, and birds, creaks
##           never share the moment. Beds step back a little for spots and for the river, so nothing fights.
## In the driver's seat only a faint rest of the water is left. Under a roof everything gets quieter and duller.
## Volumes follow Settings > Audio > Ambient. Sounds: scripts/tools/make_outdoor_sounds.py.

signal spot_started(kind: String, length: float, at: Vector3)

const WIND := "res://ui/audio/ambience/wind_ambience.wav"
const THEME := "res://ui/audio/ambience/horror_ambience.mp3"
const DIR := "res://audio/outdoor/"
const TREES := DIR + "wind_trees.ogg"
const FOREST := DIR + "forest_loop.ogg"
const RIVER := DIR + "river.ogg"
const BUS := &"Outdoor"
const RIVER_FROM := Vector2(540.0, -1250.0)      # the river leaves the lake here, towards +x +z
const STATION := Vector2(413.0, -1003.0)
const STATION_RADIUS := 45.0      # the gas station's lot counts as road
const POINT_GAP := 14.0           # shore points this far apart
const VOICES := 4
const VOICE_GAP := 22.0           # playing points at least this far apart

## wait: seconds from the end of one to the next. dist, height: where it sounds, in metres from the listener.
## alone: never together with another "alone" kind. bout: how many follow each other, with short pauses.
const SPOTS := {
	"bird": {"wait": Vector2(28, 75), "dist": Vector2(16, 38), "height": Vector2(5, 11), "db": -9.0, "alone": true, "bout": 3},
	"leaves": {"wait": Vector2(16, 42), "dist": Vector2(10, 20), "height": Vector2(4, 8), "db": -10.0, "alone": false, "bout": 1},
	"grass": {"wait": Vector2(14, 36), "dist": Vector2(4, 9), "height": Vector2(-1.4, -1.0), "db": -17.0, "alone": false, "bout": 1},
	"creak": {"wait": Vector2(45, 120), "dist": Vector2(12, 28), "height": Vector2(1, 5), "db": -11.0, "alone": true, "bout": 1},
}
const SPOT_VOICES := 2
const SPOT_GAP := 2.5             # seconds between two starts, at least

## The whole outdoor sound: beds, water and spots together.
@export var loudness_db := -7.0
@export var wind_db := -14.0
@export var trees_db := -19.0
@export var forest_db := -15.0
@export var theme_db := -27.0
@export var river_db := -9.0
@export var lake_db := -21.0
@export var car_muffle_hz := 500.0
@export var car_water_db := -20.0
@export var roof_muffle_hz := 1500.0
@export var roof_db := -9.0
@export var river_reach := 110.0
@export var lake_reach := 40.0
## Off the road: metres from the centre line where the forest loop starts and where it has fully taken over.
@export var forest_from := 6.0
@export var forest_full := 10.0

var inside_car := 0.0             ## 0 outside, 1 in the driver's seat (smoothed)
var under_roof := 0.0
var in_forest := 0.0              ## 0 by the road, 1 off it (smoothed)
var near_river := 0.0             ## 0 far, 1 at the bank (smoothed)

var _wind: AudioStreamPlayer
var _trees: AudioStreamPlayer
var _forest: AudioStreamPlayer
var _theme: AudioStreamPlayer
var _bus := -1
var _lowpass: AudioEffectLowPassFilter
var _points := PackedVector3Array()
var _is_lake: Array[bool] = []
var _cells := {}                  # Vector2i -> Array of point index
var _voices: Array[AudioStreamPlayer3D] = []
var _at: Array[int] = []          # shore point of each voice, -1 = silent
var _next: Array[int] = []
var _gain: Array[float] = []
var _river: AudioStream
var _roads: Array[Curve3D] = []
var _car: Node
var _roofed := false
var _off_road := 0.0
var _river_near := 0.0
var _look := 0.0
var _gust := FastNoiseLite.new()
var _groves := FastNoiseLite.new()
var _time := 0.0

var _spot_sounds := {}            # kind -> Array[AudioStream]
var _spot_bag := {}
var _spot_due := {}               # kind -> seconds left
var _spot_bout := {}              # kind -> calls left in this bout
var _spots: Array[AudioStreamPlayer3D] = []
var _spot_kind: Array[String] = []
var _spot_left: Array[float] = []
var _since_spot := 0.0
var _duck := 0.0


func _ready() -> void:
	_car = get_node_or_null("../Car")
	_gust.frequency = 0.07
	_groves.frequency = 1.0 / 260.0
	_groves.seed = 7
	_time = randf() * 500.0
	_setup_bus()
	_wind = _bed(WIND, "WindBed")
	_trees = _bed(TREES, "TreesBed")
	_forest = _bed(FOREST, "ForestBed")
	_theme = _bed(THEME, "AmbienceBed")
	_river = looped(RIVER)
	for road in ["Highway", "GravelRoad"]:
		var n := get_node_or_null("../RoadManager/" + road)
		if n:
			_roads.append(_road_curve(n))
	_shore_points()
	for i in VOICES:
		_voices.append(_voice("Water%d" % i, 7.0, river_reach))
		_at.append(-1)
		_next.append(-1)
		_gain.append(0.0)
	for i in SPOT_VOICES:
		_spots.append(_voice("Spot%d" % i, 10.0, 90.0))
		_spot_kind.append("")
		_spot_left.append(0.0)
	for kind: String in SPOTS:
		var list: Array[AudioStream] = []
		for f in ResourceLoader.list_directory(DIR):
			if f.begins_with(kind + "_"):
				list.append(load(DIR + f))
		_spot_sounds[kind] = list
		_spot_due[kind] = randf_range(0.15, 1.0) * float(SPOTS[kind].wait.y)
		_spot_bout[kind] = randi_range(1, SPOTS[kind].bout)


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
	AudioServer.set_bus_volume_db(_bus, loudness_db)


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


func _voice(voice_name: String, unit: float, reach: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = voice_name
	p.bus = BUS
	p.unit_size = unit
	p.max_distance = reach
	p.attenuation_filter_cutoff_hz = 9000.0
	p.volume_db = -80.0
	add_child(p)
	return p


## The centre line, the way Road Generator draws it.
static func _road_curve(road: Node) -> Curve3D:
	var c := Curve3D.new()
	c.bake_interval = 2.0
	var points: Array[Node3D] = []
	for n in road.get_children():
		if n.has_method("is_road_point"):
			points.append(n)
	points.sort_custom(func(a: Node3D, b: Node3D) -> bool: return String(a.name) < String(b.name))
	for n in points:
		var t := n.global_transform
		c.add_point(t.origin, -t.basis.z * float(n.get("prior_mag")), t.basis.z * float(n.get("next_mag")))
	return c


## Metres from the nearest road's centre line in plan view, 0 on the gas station's lot.
func road_distance(at: Vector3) -> float:
	if Vector2(at.x, at.z).distance_to(STATION) < STATION_RADIUS or _roads.is_empty():
		return 0.0
	var best := INF
	for r in _roads:
		var p := r.get_closest_point(at)
		best = minf(best, Vector2(p.x - at.x, p.z - at.z).length())
	return best


## Evenly spaced points along the knee-deep line, from the invisible border that already follows it.
func _shore_points() -> void:
	var borders := get_node_or_null("../Roadside/InvisibleBorders")
	if borders == null:
		return
	var line: PackedVector3Array = borders.get("lake").duplicate()
	var creek := get_node_or_null("../LevelDesign/Borders")      # the creek in the forest, as quiet as the lake
	if creek:
		line.append_array(creek.get("lake"))
	var left := 0.0
	for i in range(0, line.size() - 1, 2):
		var a := line[i]
		var b := line[i + 1]
		var l := a.distance_to(b)
		while left < l:
			var p := a.lerp(b, left / maxf(l, 0.001))
			var c := _cell(p)
			if not _cells.has(c):
				_cells[c] = []
			_cells[c].append(_points.size())
			_points.append(p)
			_is_lake.append(p.x < RIVER_FROM.x or p.z < RIVER_FROM.y)
			left += POINT_GAP
		left -= l


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / river_reach), floori(p.z / river_reach))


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
		_off_road = 0.0 if seat else smoothstep(forest_from, forest_full, road_distance(cam.global_position))
		_choose(cam.global_position)
	under_roof = move_toward(under_roof, 1.0 if _roofed else 0.0, delta / 0.6)
	in_forest = move_toward(in_forest, _off_road, delta / 3.0)
	near_river = move_toward(near_river, _river_near, delta / 2.0)
	_time += delta

	var hz := lerpf(log(20000.0), log(roof_muffle_hz), under_roof)
	_lowpass.cutoff_hz = exp(lerpf(hz, log(car_muffle_hz), inside_car))
	_run_spots(delta, cam)

	var outside := 1.0 - inside_car
	var gust := _gust.get_noise_1d(_time) * 5.0               # slow swells of a few dB
	var late := _gust.get_noise_1d(_time - 1.5) * 7.0         # the leaves answer the wind a moment later
	var back := roof_db * under_roof - 6.0 * near_river - 2.5 * _duck
	var road_share := cos(in_forest * PI * 0.5)               # equal power: no dip and no bump on the way over
	_level(_wind, wind_db + gust + back, outside * road_share)
	_level(_trees, trees_db + late + back, outside * road_share)
	_level(_theme, theme_db + roof_db * 0.5 * under_roof - 2.0 * _duck, outside * road_share)
	_level(_forest, forest_db + gust * 0.4 + back, outside * sin(in_forest * PI * 0.5))
	_run_water(delta)


func _level(p: AudioStreamPlayer, db: float, gain: float) -> void:
	p.volume_db = db + linear_to_db(gain) if gain > 0.001 else -80.0


# ----------------------------------------------------------------------- water

func _run_water(delta: float) -> void:
	for i in VOICES:
		var p := _voices[i]
		var stay := _at[i] == _next[i] and _at[i] >= 0
		_gain[i] = move_toward(_gain[i], 1.0 if stay else 0.0, delta / 0.7)
		if _gain[i] <= 0.0 and not stay:
			_at[i] = _next[i]
			if _at[i] < 0:
				p.stop()
				continue
			p.global_position = _points[_at[i]]
			p.max_distance = lake_reach if _is_lake[_at[i]] else river_reach
			p.stream = _river
			p.pitch_scale = randf_range(0.94, 1.06)
			p.play(randf() * _river.get_length() * 0.95)
		var db := lake_db if _at[i] >= 0 and _is_lake[_at[i]] else river_db
		p.max_db = db             # near the water it stays at this level instead of growing by the metre
		p.volume_db = db + car_water_db * inside_car + roof_db * under_roof + linear_to_db(maxf(_gain[i], 0.001))


## The nearest stretches of water, spread out so they surround the listener.
func _choose(at: Vector3) -> void:
	var c := _cell(at)
	var near: Array = []
	var river := INF
	for x in range(-1, 2):
		for y in range(-1, 2):
			for i: int in _cells.get(c + Vector2i(x, y), []):
				var d := _points[i].distance_to(at)
				if d < (lake_reach if _is_lake[i] else river_reach):
					near.append([d, i])
				if not _is_lake[i]:
					river = minf(river, d)
	_river_near = 1.0 - smoothstep(8.0, 45.0, river)
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var want: Array[int] = []
	# keep what still fits, so voices do not hop from point to point
	for i in VOICES:
		if _next[i] >= 0 and not near.is_empty():
			var reach := lake_reach if _is_lake[_next[i]] else river_reach
			if _points[_next[i]].distance_to(at) < minf(reach, near[0][0] + 12.0):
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


# ----------------------------------------------------------------------- spots

## Lengths are counted here, not asked from the players, so the timetable holds at any game speed.
func _run_spots(delta: float, cam: Camera3D) -> void:
	_since_spot += delta
	var sounding := 0
	for i in SPOT_VOICES:
		_spot_left[i] = maxf(_spot_left[i] - delta, 0.0)
		if _spot_left[i] > 0.0:
			sounding += 1
			var db: float = SPOTS[_spot_kind[i]].db
			_spots[i].volume_db = db + roof_db * under_roof + linear_to_db(maxf((1.0 - inside_car) * (1.0 - 0.7 * in_forest), 0.0001))
		else:
			_spot_kind[i] = ""
	_duck = move_toward(_duck, 1.0 if sounding > 0 else 0.0, delta / 1.2)
	if inside_car > 0.0 or in_forest > 0.5:
		return                    # the timetable waits: the forest loop has a life of its own
	for kind: String in SPOTS:
		_spot_due[kind] -= delta
		if _spot_due[kind] > 0.0:
			continue
		if sounding < SPOT_VOICES and _since_spot >= SPOT_GAP and _may_sound(kind, cam.global_position):
			_start_spot(kind, cam)
			sounding += 1
		else:
			_spot_due[kind] = randf_range(2.0, 6.0)


func _may_sound(kind: String, at: Vector3) -> bool:
	if kind in _spot_kind or (_spot_sounds[kind] as Array).is_empty():
		return false
	if SPOTS[kind].alone:
		for k in _spot_kind:
			if k != "" and SPOTS[k].alone:
				return false
	if near_river > 0.6 and kind != "bird":
		return false              # the river covers it anyway
	return kind != "bird" or birds_live_at(at)


## Birds sing only in some stretches of the forest.
func birds_live_at(at: Vector3) -> bool:
	return _groves.get_noise_2d(at.x, at.z) > 0.0


func _start_spot(kind: String, cam: Camera3D) -> void:
	var rule: Dictionary = SPOTS[kind]
	var bag: Array = _spot_bag.get(kind, [])
	if bag.is_empty():
		bag = (_spot_sounds[kind] as Array).duplicate()
		bag.shuffle()
		_spot_bag[kind] = bag
	var i := _spot_left.find(0.0)
	var p := _spots[i]
	p.stream = bag.pop_back()
	p.pitch_scale = randf_range(0.94, 1.06)
	var length := p.stream.get_length() / p.pitch_scale
	var away := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * randf_range(rule.dist.x, rule.dist.y)
	p.global_position = cam.global_position + away + Vector3.UP * randf_range(rule.height.x, rule.height.y)
	p.volume_db = float(rule.db) + roof_db * under_roof
	p.play()
	_spot_kind[i] = kind
	_spot_left[i] = length
	_since_spot = 0.0
	_spot_bout[kind] -= 1
	if _spot_bout[kind] > 0:
		_spot_due[kind] = length + randf_range(1.5, 6.0)
	else:
		_spot_bout[kind] = randi_range(1, rule.bout)
		_spot_due[kind] = length + randf_range(rule.wait.x, rule.wait.y)
	spot_started.emit(kind, length, p.global_position)


func _has_roof(cam: Camera3D) -> bool:
	var from := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * 9.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return not hit.is_empty() and String((hit.collider as Node).get_path()).contains("PineRidge")
