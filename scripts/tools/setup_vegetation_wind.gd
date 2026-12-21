extends SceneTree
## Writes the wind values (see shaders/veg_wind.gdshaderinc) into every vegetation LOD material of ForestHighway.
## Plant height comes from the meshes that use the material. Rocks get none. Safe to run again.
##   godot --headless --path <project> -s res://scripts/tools/setup_vegetation_wind.gd

const DATA := "res://terrain/forest_highway_plants.res"
const FAR_BANDS := ["tree2", "treeS", "bush2", "grass2"]

# material name part -> [sway (plant heights), branch (m), reach (m), flutter (m), speed]
const TREE_NEEDLE := [0.011, 0.10, 2.6, 0.012, 0.85]
const TREE_LEAF := [0.016, 0.16, 2.4, 0.035, 1.0]
const BUSH := [0.035, 0.05, 0.6, 0.02, 1.3]
const GRASS := [0.12, 0.0, 1.0, 0.015, 1.6]
const FERN := [0.06, 0.04, 0.5, 0.02, 1.4]
const WEED := [0.09, 0.0, 1.0, 0.02, 1.5]


func _initialize() -> void:
	var data: Resource = load(DATA)
	var meshes: Array[Mesh] = []
	for t in data.tiers:
		meshes.append(t.mesh)
	for k in data.hero:
		meshes.append(data.hero[k])
	var height := {}       # material -> tallest plant using it
	for m in meshes:
		var top := m.get_aabb().end.y
		for s in m.get_surface_count():
			var mat := m.surface_get_material(s)
			if mat is ShaderMaterial:
				height[mat] = maxf(height.get(mat, 0.0), top)
	var done := 0
	for mat in height:
		var name: String = mat.resource_path.get_file().get_basename()
		var band := name.get_slice("_", name.get_slice_count("_") - 1)
		var v := _values(name, band)
		if v.is_empty():
			continue
		var fol := name.begins_with("M_Fol_")
		mat.set_shader_parameter("wind_height", maxf(height[mat], 0.3))
		mat.set_shader_parameter("wind_sway", v[0])
		mat.set_shader_parameter("wind_branch", v[1])
		mat.set_shader_parameter("wind_reach", v[2])
		mat.set_shader_parameter("wind_flutter", v[3] if fol and band not in FAR_BANDS else 0.0)
		mat.set_shader_parameter("wind_speed", v[4])
		var err := ResourceSaver.save(mat)
		print("%-36s h %5.2f  %s  err %d" % [name, height[mat], v, err])
		done += 1
	print("wind set on %d materials" % done)
	quit()


func _values(name: String, band: String) -> Array:
	if name.contains("Rock"):
		return []
	if band.begins_with("tree"):
		return TREE_NEEDLE if name.contains("Spruce") or name.contains("Pine") else TREE_LEAF
	if band.begins_with("bush"):
		return BUSH
	if name.contains("Fern"):
		return FERN
	if name.contains("Weed") or name.contains("Bark"):
		return WEED
	return GRASS
