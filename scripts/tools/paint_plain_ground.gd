extends SceneTree
## Repaints the flat gas-station plain in ForestHighway from gravel to natural ground (texture only: heights are
## not touched). Forest ground base with patches of grass, dry grass and a little soil; the edge towards the
## highway verge is uneven. Safe to run again.
##   godot --headless --path <project> -s res://scripts/tools/paint_plain_ground.gd

const Route = preload("res://scripts/tools/forest_highway_route.gd")
const GRASS := 0
const FOREST := 1
const SOIL := 2
const GRAVEL := 3
const DRY := 7

var _f := 0
var _s: Node


func _initialize() -> void:
	_s = load("res://scenes/ForestHighway.tscn").instantiate()
	root.add_child(_s)


func _process(_d: float) -> bool:
	_f += 1
	if _f < 4:
		return false
	var data = _s.get_node("Terrain3D").data
	var a := FastNoiseLite.new()
	a.seed = 11
	a.frequency = 0.035
	var b := FastNoiseLite.new()
	b.seed = 23
	b.frequency = 0.16
	var regions := {}
	var n := 0
	for x in range(int(Route.PAD_C.x) - 90, int(Route.PAD_C.x) + 90):
		for z in range(int(Route.PAD_C.y) - 100, int(Route.PAD_C.y) + 100):
			var p := Vector2(x, z)
			var uv := Route.pad_uv(p)
			if absf(uv.y) > 77.0 or uv.x > 52.0:
				continue
			var pos := Vector3(x, 0, z)
			if data.get_control_base_id(pos) != GRAVEL:
				continue
			var big := a.get_noise_2d(x, z)
			var fine := b.get_noise_2d(x, z)
			# gravel verge of the highway stays, with an uneven edge
			var edge := uv.x - (Route.PAD_ROAD_U + 7.2 + 1.6 * fine + 1.2 * big)
			if edge < 0.0:
				continue
			var over := GRASS
			var blend := clampf(0.55 + big * 0.9 + fine * 0.35, 0.05, 0.95)
			if big < -0.22:
				over = DRY
				blend = clampf(0.45 - big * 0.6 + fine * 0.4, 0.1, 0.9)
			elif fine > 0.42 and big < 0.1:
				over = SOIL
				blend = 0.45
			if edge < 2.5:
				over = GRAVEL                  # gravel thins out into the grass
				blend = clampf(0.85 * (1.0 - edge / 2.5) + fine * 0.3, 0.0, 0.9)
			data.set_control_base_id(pos, FOREST)
			data.set_control_overlay_id(pos, over)
			data.set_control_blend(pos, blend)
			regions[data.get_region_location(pos)] = true
			n += 1
	for r in regions:
		data.set_region_modified(r, true)
	data.update_maps()
	if n > 0:
		data.save_directory("res://terrain/forest_highway")
	print("plain: %d m2 repainted, %d regions, height at centre %.3f" % [n, regions.size(), data.get_height(Vector3(Route.PAD_C.x, 0, Route.PAD_C.y))])
	quit()
	return true
