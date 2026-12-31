extends Node3D
## Footsteps of the player: one sound per foot plant, chosen by what is under the foot and played there in 3D.
## Sounds come from res://player/footsteps/<surface>/. Files under your own names win over "pack_*" (mixed by
## scripts/tools/make_outdoor_sounds.py), and those over the synthesised "step_*" (see README.md there).
## Every sound of a folder is heard once, in random order, before any comes back.

const DIR := "res://player/footsteps/"
const SURFACES := ["asphalt", "gravel", "dirt", "grass", "leaves", "floor", "sand", "water", "wade"]
## Terrain3D texture id -> surface
const TERRAIN := {0: "grass", 1: "leaves", 2: "dirt", 3: "gravel", 4: "asphalt", 5: "sand", 6: "gravel", 7: "grass"}
const VOLUME := {"asphalt": -6.0, "gravel": -5.0, "dirt": -6.5, "grass": -6.5, "leaves": -5.5, "floor": -6.0, "sand": -6.5, "water": -5.0, "wade": -4.0}
const LOUDNESS := -7.0           # all footsteps together, dB
const BUS := &"Steps"             # sends into SFX, with a touch of room
const ASPHALT_HALF := 3.8         # highway: asphalt this far from the centre line, gravel beyond
const WATER_LEVEL := 17.8
const WATER_DEPTH := 0.04         # ankle-deep and more sounds like water
const WADE_DEPTH := 0.25          # from here on every step is a splash

var surface := ""                 ## The surface of the last step.
var steps := 0

var _sounds := {}                 # surface -> Array[AudioStream]
var _bag := {}                    # surface -> indices still to be played
var _last := {}                   # surface -> index played last
var _reverb: AudioEffectReverb
var _voices: Array[AudioStreamPlayer3D] = []
var _voice := 0
var _left := false
var _highway: Curve3D
var _player: CharacterBody3D
var _air := 0.0
var _fall := 0.0


func _ready() -> void:
	_player = get_parent() as CharacterBody3D
	_player.connect(&"stepped", _on_stepped)
	for s: String in SURFACES:
		_sounds[s] = _load_folder(DIR + s + "/")
	_setup_bus()
	for i in 6:
		var p := AudioStreamPlayer3D.new()
		p.name = "Step%d" % i
		p.bus = BUS
		p.unit_size = 2.2
		p.panning_strength = 1.6
		p.max_distance = 30.0
		p.top_level = true
		add_child(p)
		_voices.append(p)


func _setup_bus() -> void:
	var b := AudioServer.get_bus_index(BUS)
	if b == -1:
		AudioServer.add_bus()
		b = AudioServer.bus_count - 1
		AudioServer.set_bus_name(b, BUS)
		AudioServer.set_bus_send(b, &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master")
		AudioServer.add_bus_effect(b, AudioEffectReverb.new())
	AudioServer.set_bus_volume_db(b, LOUDNESS)
	_reverb = AudioServer.get_bus_effect(b, 0)
	_reverb.hipass = 0.25
	_reverb.damping = 0.7
	_reverb.spread = 1.0


static func _load_folder(path: String) -> Array[AudioStream]:
	var own: Array[AudioStream] = []
	var pack: Array[AudioStream] = []
	var made: Array[AudioStream] = []
	for f in ResourceLoader.list_directory(path):
		if f.get_extension().to_lower() in ["wav", "ogg", "mp3"]:
			var a := load(path + f) as AudioStream
			if a:
				(made if f.begins_with("step_") else pack if f.begins_with("pack_") else own).append(a)
	return own if not own.is_empty() else pack if not pack.is_empty() else made


func _physics_process(delta: float) -> void:
	# landing after a drop
	if _player.is_on_floor():
		if _air > 0.25 and _fall < -2.5 and not _player.get("stunned"):
			_play(surface_below(), 3.0, 0.88)
		_air = 0.0
	else:
		_air += delta
		_fall = _player.velocity.y


func _on_stepped(running: bool) -> void:
	_left = not _left
	_play(surface_below(), 3.5 if running else 0.0, 1.05 if running else 1.0)


func _play(what: String, gain: float, pitch: float) -> void:
	surface = what
	steps += 1
	if what == "water" and _depth() > WADE_DEPTH:
		what = "wade"
	var list: Array = _sounds.get(what, [])
	if list.is_empty():
		list = _sounds["dirt"]
	if list.is_empty():
		return
	var i := _draw_sound(what, list.size())
	var indoors := what == "floor"
	_reverb.room_size = 0.4 if indoors else 0.2
	_reverb.wet = 0.16 if indoors else 0.04
	var p := _voices[_voice]
	_voice = (_voice + 1) % _voices.size()
	p.stream = list[i]
	p.volume_db = float(VOLUME.get(what, -8.0)) + gain + randf_range(-3.0, 0.8)
	p.pitch_scale = pitch * randf_range(0.93, 1.07)
	var b := _player.global_basis
	p.global_position = _player.global_position + b.x * (-0.3 if _left else 0.3) - b.z * randf_range(0.1, 0.35) + Vector3.UP * 0.05
	p.play()


## A random sound that has not been heard since the folder was last gone through.
func _draw_sound(what: String, count: int) -> int:
	var bag: Array = _bag.get(what, [])
	if bag.is_empty():
		bag = range(count)
		bag.shuffle()
		if count > 1 and bag.back() == int(_last.get(what, -1)):
			bag.push_front(bag.pop_back())
		_bag[what] = bag
	var i: int = bag.pop_back()
	_last[what] = i
	return i


func _depth() -> float:
	return WATER_LEVEL - _player.global_position.y


## What the player stands on.
func surface_below() -> String:
	var at := _player.global_position
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.4, at + Vector3.DOWN * 0.8, 1)
	q.exclude = [_player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return surface if surface != "" else "dirt"
	var col := hit.collider as Node
	if col == null:
		return "dirt"
	var path := String(col.get_path())
	if path.contains("PineRidge"):
		var shape := ""
		if col is CollisionObject3D:
			var c := col as CollisionObject3D
			shape = String((c.shape_owner_get_owner(c.shape_find_owner(hit.shape)) as Node).name)
		return "floor" if shape.contains("Floor") or shape.contains("Step") else "asphalt"
	if path.contains("LevelDesign"):
		return "floor"       # the planks of the bridge, fallen logs
	if (hit.position as Vector3).y < WATER_LEVEL - WATER_DEPTH and not path.contains("RoadManager"):
		return "water"
	if path.contains("RoadManager/Highway"):
		return "asphalt" if _from_centre(at) < ASPHALT_HALF else "gravel"
	if path.contains("RoadManager/GravelRoad"):
		return "gravel"
	if col.is_class("Terrain3D") or path.contains("Terrain3D"):
		return _terrain_surface(hit.position)
	return "asphalt"         # rocks and other hard things


func _terrain_surface(at: Vector3) -> String:
	var terrain := get_node_or_null("../../Terrain3D")
	if terrain == null:
		return "dirt"
	var id: Vector3 = terrain.get("data").get_texture_id(at)      # base, overlay, blend
	if is_nan(id.x):
		return "dirt"
	return TERRAIN.get(int(id.y) if id.z > 0.5 else int(id.x), "dirt")


## Distance from the highway's centre line in plan view. The curve is the one Road Generator draws.
func _from_centre(at: Vector3) -> float:
	if _highway == null:
		_highway = Curve3D.new()
		_highway.bake_interval = 1.0
		var points: Array[Node3D] = []
		for n in get_node("../../RoadManager/Highway").get_children():
			if n.has_method("is_road_point"):
				points.append(n)
		points.sort_custom(func(a: Node3D, b: Node3D) -> bool: return String(a.name) < String(b.name))
		for n in points:
			var t := n.global_transform
			_highway.add_point(t.origin, -t.basis.z * float(n.get("prior_mag")), t.basis.z * float(n.get("next_mag")))
	var c := _highway.get_closest_point(at)
	return Vector2(c.x - at.x, c.z - at.z).length()
