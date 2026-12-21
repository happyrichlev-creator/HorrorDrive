extends SceneTree
## Applies the fade bands of build_forest_highway_environment.gd (BANDS) to the existing LOD materials, the streamed
## tiers' reach and the far-forest impostor material, without rebuilding the environment. Safe to run again.
##   godot --headless --path <project> -s res://scripts/tools/tune_vegetation_lod.gd

const Env = preload("res://scripts/tools/build_forest_highway_environment.gd")
const DATA := "res://terrain/forest_highway_plants.res"
const IMPOSTOR_MAT := "res://assets/norwood_env/impostors/tree_atlas_mat.tres"


func _initialize() -> void:
	var data: Resource = load(DATA)
	var mats := {}
	for t in data.tiers:
		var band: String = t.mesh.resource_path.get_file().get_basename().rsplit("_", true, 1)[1]
		var r: Array = Env.BANDS[band]
		t.out = r[3] * 1.06
		for s in t.mesh.get_surface_count():
			mats[t.mesh.surface_get_material(s)] = band
	for k in data.hero:
		for s in data.hero[k].get_surface_count():
			mats[data.hero[k].surface_get_material(s)] = "tree0"
	for m in mats:
		var r: Array = Env.BANDS[mats[m]]
		m.set_shader_parameter("lod_range", Vector4(r[0], r[1], r[2], r[3]))
		ResourceSaver.save(m)
	data.hero_distance = Env.BANDS.tree0[3]
	print("data save err=", ResourceSaver.save(data, DATA, ResourceSaver.FLAG_COMPRESS))
	var r: Array = Env.BANDS.treeI
	var band := Vector4(r[0], r[1], r[2], r[3])
	var im: Material = load(IMPOSTOR_MAT)
	im.set_shader_parameter("lod_range", band)
	print("impostor save err=", ResourceSaver.save(im))
	# the material the far forest really draws with (it may live inside the quad mesh)
	var env: Node = load("res://terrain/forest_highway_environment.scn").instantiate()
	var mesh: Mesh = env.get_node("FarForest").get_child(0).multimesh.mesh
	var used: Material = mesh.surface_get_material(0)
	used.set_shader_parameter("lod_range", band)
	var target: Resource = used if not used.resource_path.contains("::") else mesh
	print("far forest material %s (mesh %s) save err=%d" % [used.resource_path, mesh.resource_path, ResourceSaver.save(target)])
	env.free()
	for t in data.tiers:
		print("%-24s %-40s out %.1f" % [t.kind, t.mesh.resource_path.get_file(), t.out])
	quit()
