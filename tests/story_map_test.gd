extends SceneTree
## Checks the story map in ForestHighway: every place can be reached, nothing outside the borders can, the trails can be
## walked by the real player, the cabin hill has room for the basement, no trees stand on the shore below the cliff.
##   godot --headless --fixed-fps 60 --path <project> -s res://tests/story_map_test.gd -- [borders] [walk] [walk2]
## Without a word after "--" everything runs. Reads settings, writes none.

const Plan = preload("res://scripts/tools/story_map_plan.gd")
const Roads = preload("res://scripts/tools/build_forest_highway_road.gd")
const LAYER := 1 << 7
const X0 := -640
const Z0 := -1760
const W := 1200
const H := 960

var _s: Node
var _p: CharacterBody3D
var _data
var _fails := 0
var _seen := PackedByteArray()


func _initialize() -> void:
	change_scene_to_file("res://scenes/ForestHighway.tscn")
	_run()


func _check(name: String, ok: bool, text: String) -> void:
	if not ok:
		_fails += 1
	print("%s %s: %s" % ["PASS" if ok else "FAIL", name, text])


func _wait(ticks: int) -> void:
	for i in ticks:
		var pm: Node = root.get_node("PauseMenu")
		if bool(pm.get("is_open")):
			pm.set("is_open", false)
			pm.set("visible", false)
		paused = false
		await physics_frame


func _h(p: Vector2) -> float:
	return float(_data.get_height(Vector3(p.x, 0, p.y)))


func _run() -> void:
	await _wait(30)
	_s = current_scene
	_p = _s.get_node("Player")
	_data = _s.get_node("Terrain3D").data
	var tm: Node = root.get_node("TrafficManager")
	tm.set("active_traffic_count", 0)
	for c in (tm.get("active_cars") as Array).duplicate():
		tm.call("recycle", c)
	var what := OS.get_cmdline_user_args()
	if what.is_empty() or "borders" in what:
		_places()
		_flood()
	if what.is_empty() or "walk" in what:
		await _trails(["main", "cabin"])
		await _push()
	if what.is_empty() or "walk2" in what:
		await _trails(["river", "meadow_road", "west_loop", "shore", "tower_meadow", "tower_shore", "tower_middle"])
	print("RESULT %s (%d failed)" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(0 if _fails == 0 else 1)


# --------------------------------------------------------------------- places

func _places() -> void:
	var lv := _s.get_node("LevelDesign")
	var ids := {}
	for n in lv.find_children("*", "", true, false):
		var id := StringName(n.get_meta(&"id")) if n.has_meta(&"id") else &""
		if n.get("id") is StringName:
			id = n.get("id")
		if id != &"":
			_check("unique id", not ids.has(id), String(id)) if ids.has(id) else null
			ids[id] = n
	_check("ids", ids.size() >= 35, "%d marked places" % ids.size())
	# cabin: level ground, basement fully inside the hill and above the water
	var lo := INF
	var hi := -INF
	for x in range(-7, 8):
		for z in range(-7, 8):
			var y := _h(Plan.CABIN + Vector2(x, z))
			lo = minf(lo, y)
			hi = maxf(hi, y)
	_check("cabin ground", hi - lo < 0.1, "%.2f .. %.2f m" % [lo, hi])
	var cover := INF
	for x in range(-8, 9):
		for z in range(-7, 8):
			cover = minf(cover, _h(Plan.CABIN + Vector2(x, z)) - float(Plan.BASEMENT_Y[1]))
	_check("basement", cover > 0.4 and float(Plan.BASEMENT_Y[0]) > Plan.WATER, "%.2f m of ground over it, floor %.1f m above the water" % [cover, float(Plan.BASEMENT_Y[0]) - Plan.WATER])
	for t: Array in Plan.TOWERS:
		var d := 0.0
		for a in 8:
			d = maxf(d, absf(_h(t[0] + Vector2.from_angle(a * TAU / 8.0) * 3.0) - float(t[1])))
		_check("tower ground", d < 0.1, "%s: %.2f m uneven" % [t[2], d])
	# trees where they must not be
	var kinds: Dictionary = (_s.get_node("Environment/Forest").get("data") as Resource).get("kinds")
	var shore := 0
	var yard := 0
	var trail := 0
	var lines: Array[PackedVector2Array] = []
	for t: String in Plan.TRAILS:
		lines.append(Plan.smooth(Plan.TRAILS[t], 1.0))
	for k: String in kinds:
		if not (k.begins_with("Pine") or k.begins_with("Tree")):
			continue
		var b: PackedFloat32Array = kinds[k].buf
		for i in range(0, b.size(), 12):
			var p := Vector2(b[i + 3], b[i + 11])
			if p.distance_to(Plan.CABIN) < Plan.YARD_R:
				yard += 1
			if p.x < -190.0 or p.x > 420.0 or p.y > -1240.0:
				if not Rect2(Plan.RECT).has_point(p):
					continue
			for l in lines:
				for q in l:
					if q.distance_squared_to(p) < 3.2:
						trail += 1
			if p.x > -190.0 and p.x < 420.0 and p.y < -1560.0 and p.y > -1790.0 and _under_cliff(p):
				shore += 1
	_feet(kinds)
	_check("cliff shore", shore == 0, "%d trees" % shore)
	_check("cabin yard", yard == 0, "%d trees" % yard)
	_check("trails", trail == 0, "%d trees on a trail" % trail)


## No tree stands with its foot in the air, no fence begins on the gravel.
func _feet(kinds: Dictionary) -> void:
	var up := 0
	var worst := 0.0
	for k: String in kinds:
		if not (k.begins_with("Pine") or k.begins_with("Tree")):
			continue
		var b: PackedFloat32Array = kinds[k].buf
		for i in range(0, b.size(), 12):
			var p := Vector2(b[i + 3], b[i + 11])
			if not Rect2(Plan.RECT).grow(-2.0).has_point(p) or p.y < -1660.0:
				continue
			var s := Vector3(b[i], b[i + 4], b[i + 8]).length()
			for a in 6:
				var gap := b[i + 7] - _h(p + Vector2.from_angle(a * TAU / 6.0) * 0.38 * s)
				worst = maxf(worst, gap)
				if gap > 0.02:
					up += 1
					break
	_check("tree feet", up == 0, "%d trees in the air, highest %.2f m" % [up, worst])


func _under_cliff(p: Vector2) -> bool:
	var water := false
	var cliff := false
	for a in 16:
		for r: float in [6.0, 12.0, 20.0, 28.0]:
			var q := p + Vector2.from_angle(a * TAU / 16.0) * r
			var y := _h(q)
			water = water or (y < Plan.WATER and r < 25.0)
			cliff = cliff or (y > Plan.WATER + 2.0 and (_data.get_normal(Vector3(q.x, 0, q.y)) as Vector3).y < 0.7)
	return water and cliff


# --------------------------------------------------------------------- borders

## Spreads from the parking place metre by metre through everything that no invisible wall stops.
func _flood() -> void:
	_seen.resize(W * H)
	var space := _p.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = LAYER
	q.hit_from_inside = true
	var queue: Array[Vector2i] = [Vector2i(-201, -1530)]
	_seen[(-1530 - Z0) * W + (-201 - X0)] = 1
	var i := 0
	while i < queue.size():
		var c := queue[i]
		i += 1
		var a := Vector3(c.x, maxf(_h(c), Plan.WATER - 0.5) + 1.0, c.y)
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := c + d
			if n.x < X0 or n.y < Z0 or n.x >= X0 + W or n.y >= Z0 + H:
				continue
			var k := (n.y - Z0) * W + n.x - X0
			if _seen[k]:
				continue
			q.from = a
			q.to = Vector3(n.x, maxf(_h(n), Plan.WATER - 0.5) + 1.0, n.y)
			if space.intersect_ray(q).is_empty():
				_seen[k] = 1
				queue.append(n)
	var must := {"station": Vector2(413, -985), "highway": Vector2(430, -890)}
	for l: Array in [Plan.POIS, Plan.TRIGGERS, Plan.CHECKPOINTS]:
		for e: Array in l:
			must[e[0]] = e[1]
	for t: Array in Plan.TOWERS:
		must["tower " + String(t[2])] = t[0]
	for id: String in must:
		if not _in(must[id]):
			_check("reach", false, id + " is cut off")
	_check("reach", true, "%d places looked at" % must.size())
	var no := {"cliffs behind the cabin": Vector2(-345, -1660), "north of the creek, west": Vector2(-450, -1625),
		"north of the creek, east": Vector2(-220, -1615), "shore under the cliff": Vector2(-100, -1655), "far shore": Vector2(200, -1722),
		"forest west": Vector2(-610, -1450), "forest south": Vector2(-300, -1250), "forest by the station": Vector2(300, -930),
		"behind the station": Vector2(480, -1050), "middle of the lake": Vector2(100, -1500), "forest by the lake": Vector2(250, -1150),
		"creek": Vector2(-400, -1582)}
	for id: String in no:
		_check("closed", not _in(no[id]), id)
	var high := -INF
	for c in queue:
		if c.x < 330:
			high = maxf(high, _h(c))
	print("open area %d m2, highest ground %.1f m" % [queue.size(), high])
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("map="):
			_picture(a.trim_prefix("map="))


func _in(p: Vector2) -> bool:
	return _seen[(roundi(p.y) - Z0) * W + roundi(p.x) - X0] == 1


func _picture(path: String) -> void:
	var img := Image.create(W, H, false, Image.FORMAT_RGB8)
	for z in H:
		for x in W:
			var p := Vector2(X0 + x, Z0 + z)
			var y := _h(p)
			var n: Vector3 = _data.get_normal(Vector3(p.x, 0, p.y))
			var c := Color(0.12, 0.27, 0.4) if y < Plan.WATER else Color(0.36, 0.42, 0.27).lerp(Color(0.6, 0.55, 0.45), clampf((y - 21.0) / 40.0, 0, 1))
			c *= clampf(0.75 - n.x * 0.9 - n.z * 0.9, 0.35, 1.4)
			if _seen[z * W + x] == 0:
				c = c.lerp(Color(0.25, 0.05, 0.05), 0.55)
			img.set_pixel(x, z, c)
	var kinds: Dictionary = (_s.get_node("Environment/Forest").get("data") as Resource).get("kinds")
	for k: String in kinds:
		var col := Color(0.03, 0.2, 0.05) if k.begins_with("Pine") or k.begins_with("Tree") else (Color(0.45, 0.6, 0.15) if k.begins_with("Bush") else (Color(0.75, 0.75, 0.75) if k.begins_with("Rock_01") else Color.BLACK))
		if col == Color.BLACK:
			continue
		var b: PackedFloat32Array = kinds[k].buf
		for i in range(0, b.size(), 12):
			var x := roundi(b[i + 3]) - X0
			var z := roundi(b[i + 11]) - Z0
			for a in (2 if k.begins_with("Pine") or k.begins_with("Tree") else 1):
				for d in (2 if k.begins_with("Pine") or k.begins_with("Tree") else 1):
					if x + a >= 0 and z + d >= 0 and x + a < W and z + d < H:
						img.set_pixel(x + a, z + d, col)
	for t: String in Plan.TRAILS:
		for p in Plan.smooth(Plan.TRAILS[t], 0.7):
			img.set_pixel(roundi(p.x) - X0, roundi(p.y) - Z0, Color(0.95, 0.8, 0.5))
	img.save_png(path)


# --------------------------------------------------------------------- walking

func _go(to: Vector2, limit: float) -> bool:
	var ticks := int(limit * 60.0)
	for i in ticks:
		var d := to - Vector2(_p.global_position.x, _p.global_position.z)
		if d.length() < 0.9:
			return true
		_p.rotation.y = atan2(-d.x, -d.y)
		await physics_frame
	return false


func _stand(p: Vector2) -> void:
	_p.set_physics_process(true)
	_p.global_position = Vector3(p.x, _h(p) + 0.3, p.y)
	_p.velocity = Vector3.ZERO


func _trails(list: Array) -> void:
	_s.get_node("Player").set("stunned", false)
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	for t: String in list:
		var line := Plan.smooth(Plan.TRAILS[t], 3.0)
		_stand(line[0])
		await _wait(20)
		var stuck := Vector2.INF
		var low := INF
		for p in line.slice(1):
			if not await _go(p, 3.0):
				stuck = p
				break
			low = minf(low, _p.global_position.y)
		_check("walk " + t, stuck == Vector2.INF, "%d points, lowest %.1f m" % [line.size(), low] if stuck == Vector2.INF else "stuck before %s, at %s" % [stuck, _p.global_position])
	# over the bridge, from the main trail to the cabin
	if "cabin" in list:
		_stand(Vector2(-296, -1574))
		await _wait(20)
		var ok := await _go(Vector2(-296, -1586), 6.0)
		var y := _p.global_position.y
		ok = ok and await _go(Vector2(-296, -1596), 6.0)
		_check("bridge", ok and absf(y - Plan.BRIDGE_Y) < 0.1, "middle of the bridge at %.2f m, then %s" % [y, _p.global_position])
		var gate := _s.get_node("LevelDesign/CabinGate")
		gate.set("closed", true)
		_stand(Vector2(-296, -1593))
		await _wait(10)
		_check("gate closed", not await _go(Vector2(-301, -1607), 5.0), "stops at %s" % _p.global_position)
		gate.set("closed", false)
	Input.action_release(&"move_forward")
	Input.action_release(&"sprint")


## Metres from the nearest strand of barbed wire, in plan view.
func _to_wire(at: Vector3) -> float:
	var best := INF
	for mi: MeshInstance3D in _s.get_node("LevelDesign/Props/BarbedWire").get_children():
		if mi.position.distance_to(at) > 40.0:
			continue
		for v: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			best = minf(best, Vector2(v.x + mi.position.x - at.x, v.z + mi.position.z - at.z).length())
	return best


## The real player runs at the borders from inside.
func _push() -> void:
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	for e: Array in [["wire west", Vector2(-560, -1470), Vector2(-600, -1470)], ["wire south", Vector2(-310, -1310), Vector2(-310, -1270)],
			["creek", Vector2(-450, -1580), Vector2(-450, -1610)], ["yard to the cliff", Vector2(-345, -1634), Vector2(-345, -1660)],
			["creek mouth", Vector2(-180, -1572), Vector2(-188, -1610)], ["corridor", Vector2(26, -1172), Vector2(40, -1140)]]:
		_stand(e[1])
		await _wait(10)
		var out := await _go(e[2], 12.0)
		_check("push " + String(e[0]), not out, "ends at %s" % _p.global_position)
		if String(e[0]).begins_with("wire"):
			var gap := _to_wire(_p.global_position)
			_check("stopped by the " + String(e[0]), gap < 0.45, "%.2f m from the wire" % gap)
	Input.action_release(&"move_forward")
	Input.action_release(&"sprint")
