extends SceneTree
## Paints the terrain beside the highway so the road grows into the landscape: the wide grey gravel band of
## build_forest_highway_road.gd becomes dry grass with thin gravel patches that fade into the ground texture
## that is there further out. Heights stay. Also writes the highway material (highway_blend.gdshader).
## Safe to run again: only the band beside the road is painted, from the ground texture 10 m out.
##   godot --headless --path <project> -s res://scripts/tools/repaint_highway_verge.gd

const Route = preload("res://scripts/tools/forest_highway_route.gd")
const Roads = preload("res://scripts/tools/build_forest_highway_road.gd")
const SCENE := "res://scenes/ForestHighway.tscn"
const DATA_DIR := "res://terrain/forest_highway"
const MATERIAL := "res://assets/norwood_road_kit/materials/M_Highway_Blend.tres"
const KIT := "res://assets/norwood_road_kit/"
const TEX := "res://textures/terrain/"
const FOREST := 1
const GRAVEL := 3
const DRY_GRASS := 7
const REACH := 10.0          # the old gravel band ended 9.4 m from the centre line
const GRAVEL_CLEAR := 11.0   # keep the junction and the gravel road as they are

var _f := 0
var _s: Node


func _initialize() -> void:
	_s = load(SCENE).instantiate()
	root.add_child(_s)


func _process(_d: float) -> bool:
	_f += 1
	if _f < 5:
		return false
	var terrain: Node = _s.get_node("Terrain3D")
	var data: Terrain3DData = terrain.data
	var hw := Roads.highway_curve(_s.get_node("RoadManager/Highway"))
	var gr := Roads.highway_curve(_s.get_node("RoadManager/GravelRoad"))
	_material(hw.get_closest_point(gr.sample_baked(0.0)))
	var big := FastNoiseLite.new()
	big.seed = 21
	big.frequency = 0.055
	var small := FastNoiseLite.new()
	small.seed = 22
	small.frequency = 0.3
	var len_ := hw.get_baked_length()
	var done := {}
	var regions := {}
	var o := 0.0
	while o <= len_:
		var p := hw.sample_baked(o)
		var t := hw.sample_baked(minf(o + 1.0, len_)) - hw.sample_baked(maxf(o - 1.0, 0.0))
		var n := Vector3(t.z, 0.0, -t.x).normalized()
		for side in [1.0, -1.0]:
			var lat := 3.0
			while lat <= REACH:
				var q: Vector3 = p + n * float(side) * lat
				var v := Vector2i(roundi(q.x), roundi(q.z))
				lat += 0.5
				if done.has(v):
					continue
				done[v] = true
				_paint(data, hw, gr, len_, Vector3(v.x, 0.0, v.y), big, small, regions)
		o += 0.5
	for loc in regions:
		data.set_region_modified(loc, true)
	data.update_maps()
	data.save_directory(DATA_DIR)
	print("painted %d vertices in %d regions" % [done.size(), regions.size()])
	quit()
	return true


func _paint(data: Terrain3DData, hw: Curve3D, gr: Curve3D, len_: float, v: Vector3, big: FastNoiseLite,
		small: FastNoiseLite, regions: Dictionary) -> void:
	if Route.in_pad(Vector2(v.x, v.z), 1.0):
		return
	var o := hw.get_closest_offset(Vector3(v.x, hw.sample_baked(0.0).y, v.z))
	o = _closest(hw, v, o)
	if o < 1.0 or o > len_ - 6.0:
		return           # turnarounds
	var c := hw.sample_baked(o)
	var out := Vector2(v.x - c.x, v.z - c.z)
	var d := out.length()
	if d > REACH:
		return
	var g := gr.get_closest_point(Vector3(v.x, 20.5, v.z))
	if Vector2(g.x - v.x, g.z - v.z).length() < GRAVEL_CLEAR and gr.get_closest_offset(g) > 0.5:
		return
	if Vector2(g.x - v.x, g.z - v.z).length() < 14.0 and g.distance_to(gr.sample_baked(0.0)) < 14.0:
		return
	# the ground texture beyond the old gravel band
	var ground := FOREST
	var dir := out / maxf(d, 0.01)
	for far: float in [10.5, 12.0, 14.0]:
		var id := data.get_control_base_id(Vector3(c.x + dir.x * far, 0.0, c.z + dir.y * far))
		if id != GRAVEL and id != DRY_GRASS:
			ground = id
			break
	var nb := big.get_noise_2d(v.x, v.z)          # about -0.6..0.6
	var ns := small.get_noise_2d(v.x, v.z)
	if d < 6.6 + nb * 1.4:
		data.set_control_base_id(v, DRY_GRASS)
		data.set_control_overlay_id(v, GRAVEL)
		data.set_control_blend(v, clampf(0.36 - (d - 5.0) * 0.16 + nb * 0.45 + ns * 0.3, 0.0, 0.62))
	else:
		data.set_control_base_id(v, ground)
		data.set_control_overlay_id(v, DRY_GRASS)
		data.set_control_blend(v, clampf(1.0 - (d - 5.8) / 3.8 + nb * 0.5 + ns * 0.35, 0.0, 0.92))
	regions[data.get_region_location(v)] = true


## Curve3D.get_closest_offset is 3D; the terrain vertex has no road height, so refine in plan view.
func _closest(c: Curve3D, v: Vector3, start: float) -> float:
	var l := c.get_baked_length()
	var p := c.sample_baked(start)
	var o := c.get_closest_offset(Vector3(v.x, p.y, v.z))
	p = c.sample_baked(o)
	return clampf(c.get_closest_offset(Vector3(v.x, p.y, v.z)), 0.0, l)


func _material(mouth: Vector3) -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/norwood_road_kit/materials/highway_blend.gdshader")
	for e in [["atlas_albedo", KIT + "textures/T_RoadTrim_BaseColor.png"], ["atlas_orm", KIT + "textures/T_RoadTrim_ORM.png"],
			["atlas_normal", KIT + "textures/T_RoadTrim_Normal.png"], ["gravel_albedo", TEX + "Gravel_albedo_height.png"],
			["gravel_normal_rough", TEX + "Gravel_normal_rough.png"], ["grass_albedo", TEX + "DryGrass_albedo_height.png"],
			["grass_normal_rough", TEX + "DryGrass_normal_rough.png"]]:
		m.set_shader_parameter(e[0], load(e[1]))
	m.set_shader_parameter("mouth", mouth)
	print("material err=", ResourceSaver.save(m, MATERIAL))
