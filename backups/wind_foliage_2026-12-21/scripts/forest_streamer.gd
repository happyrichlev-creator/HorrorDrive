@tool
extends Node3D
## Draws the trees, plants and rocks of ForestHighway around the camera. Blocks of plants are created and freed as
## the camera moves, always well beyond the distance where the shaders fade them, so nothing pops.
## The far forest is a separate, always visible set of impostors (node "FarForest").

const CELL := 32.0
const LOAD_MARGIN := 30.0
const KEEP_MARGIN := 62.0
const TIERS_PER_FRAME := 8
const HERO_MAX := 48

@export var data: Resource      ## forest_data.gd

var _blocks: Array = []           # per tier: Vector2i -> [first, count]
var _live: Array = []             # per tier: Vector2i -> [instance RID, multimesh RID]
var _cells := {}                  # hero kinds: kind -> Vector2i -> [first, count]
var _hero := {}                   # kind -> [instance, multimesh]
var _next := 0
var _last := Vector3.INF
var _hero_at := Vector3.INF


func _ready() -> void:
	if data == null:
		return
	for t in data.tiers:
		var map := {}
		var cells: PackedInt32Array = data.kinds[t.kind].cells
		for i in range(0, cells.size(), 4):
			var key := Vector2i(cells[i], cells[i + 1])
			if t.block > CELL:
				key = Vector2i(floori(key.x / 2.0), floori(key.y / 2.0))
			if map.has(key):
				map[key][1] += cells[i + 3]        # cells of one block are stored next to each other
			else:
				map[key] = [cells[i + 2], cells[i + 3]]
		_blocks.append(map)
		_live.append({})
	for kind in data.hero:
		var map := {}
		var cells: PackedInt32Array = data.kinds[kind].cells
		for i in range(0, cells.size(), 4):
			map[Vector2i(cells[i], cells[i + 1])] = [cells[i + 2], cells[i + 3]]
		_cells[kind] = map
		var mm := RenderingServer.multimesh_create()
		RenderingServer.multimesh_allocate_data(mm, HERO_MAX, RenderingServer.MULTIMESH_TRANSFORM_3D)
		RenderingServer.multimesh_set_mesh(mm, data.hero[kind].get_rid())
		RenderingServer.multimesh_set_visible_instances(mm, 0)
		_hero[kind] = [_instance(mm, 0), mm]


func _instance(mm: RID, shadow: int) -> RID:
	var rs := RenderingServer
	var inst := rs.instance_create2(mm, get_world_3d().scenario)
	rs.instance_geometry_set_cast_shadows_setting(inst, [rs.SHADOW_CASTING_SETTING_OFF,
		rs.SHADOW_CASTING_SETTING_ON, rs.SHADOW_CASTING_SETTING_SHADOWS_ONLY][shadow])
	rs.instance_set_visible(inst, is_visible_in_tree())
	return inst


func _camera() -> Camera3D:
	if Engine.is_editor_hint():
		return Engine.get_singleton("EditorInterface").get_editor_viewport_3d(0).get_camera_3d()
	return get_viewport().get_camera_3d()


func _process(_delta: float) -> void:
	if data == null or _blocks.is_empty():
		return
	var cam := _camera()
	if cam == null:
		return
	var p := cam.global_position
	var jumped := _last.distance_to(p) > 25.0 or _last == Vector3.INF
	_last = p
	for i in (_blocks.size() if jumped else mini(TIERS_PER_FRAME, _blocks.size())):
		_update_tier(_next, Vector2(p.x, p.z))
		_next = (_next + 1) % _blocks.size()
	if _hero_at.distance_squared_to(p) > 2.25:
		_hero_at = p
		_update_hero(p)


func _update_tier(i: int, p: Vector2) -> void:
	var t: Dictionary = data.tiers[i]
	var size: float = t.block
	var live: Dictionary = _live[i]
	var blocks: Dictionary = _blocks[i]
	var reach: float = t.out + size * 0.71
	var far := (reach + KEEP_MARGIN) * (reach + KEEP_MARGIN)
	for key in live.keys():
		if ((Vector2(key) + Vector2(0.5, 0.5)) * size).distance_squared_to(p) > far:
			RenderingServer.free_rid(live[key][0])
			RenderingServer.free_rid(live[key][1])
			live.erase(key)
	var r := reach + LOAD_MARGIN
	var buf: PackedFloat32Array
	for x in range(floori((p.x - r) / size), floori((p.x + r) / size) + 1):
		for z in range(floori((p.y - r) / size), floori((p.y + r) / size) + 1):
			var key := Vector2i(x, z)
			if live.has(key) or not blocks.has(key):
				continue
			if ((Vector2(key) + Vector2(0.5, 0.5)) * size).distance_squared_to(p) > r * r:
				continue
			if buf.is_empty():
				buf = data.kinds[t.kind].buf
			var b: Array = blocks[key]
			var mm := RenderingServer.multimesh_create()
			RenderingServer.multimesh_allocate_data(mm, b[1], RenderingServer.MULTIMESH_TRANSFORM_3D)
			RenderingServer.multimesh_set_mesh(mm, t.mesh.get_rid())
			RenderingServer.multimesh_set_buffer(mm, buf.slice(b[0] * 12, (b[0] + b[1]) * 12))
			live[key] = [_instance(mm, t.shadow), mm]


## Full-detail models for the few trees right next to the camera.
func _update_hero(p: Vector3) -> void:
	var r: float = data.hero_distance * 1.06 + 2.0
	for kind in _hero:
		var buf: PackedFloat32Array = data.kinds[kind].buf
		var out := PackedFloat32Array()
		for x in range(floori((p.x - r) / CELL), floori((p.x + r) / CELL) + 1):
			for z in range(floori((p.z - r) / CELL), floori((p.z + r) / CELL) + 1):
				var c = _cells[kind].get(Vector2i(x, z))
				if c == null:
					continue
				for i in range(c[0] * 12, (c[0] + c[1]) * 12, 12):
					var dx := buf[i + 3] - p.x
					var dz := buf[i + 11] - p.z
					if dx * dx + dz * dz < r * r and out.size() < HERO_MAX * 12:
						out.append_array(buf.slice(i, i + 12))
		var n := out.size() / 12
		var mm: RID = _hero[kind][1]
		if n > 0:
			var one := out.slice(0, 12)
			while out.size() < HERO_MAX * 12:
				out.append_array(one)
			RenderingServer.multimesh_set_buffer(mm, out)
		RenderingServer.multimesh_set_visible_instances(mm, n)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree():
		for live in _live:
			for key in live:
				RenderingServer.instance_set_visible(live[key][0], is_visible_in_tree())
		for kind in _hero:
			RenderingServer.instance_set_visible(_hero[kind][0], is_visible_in_tree())


func _exit_tree() -> void:
	for live in _live:
		for key in live:
			RenderingServer.free_rid(live[key][0])
			RenderingServer.free_rid(live[key][1])
		live.clear()
	for kind in _hero:
		RenderingServer.free_rid(_hero[kind][0])
		RenderingServer.free_rid(_hero[kind][1])
	_hero.clear()
	_blocks.clear()
	_live.clear()