@tool
extends Node3D
## Fills the scene with a foggy forest road made of the Norwood kits (also visible in the editor).

const ENV := "res://assets/norwood_env/glb/"
const ROAD := "res://assets/norwood_road_kit/glb/Road_Straight_14m.glb"
@export var length := 210.0
@export var forest_depth := 42.0
@export var tree_count := 420
@export var seed_value := 7

var _cache := {}

func _ready() -> void:
	var old := get_node_or_null("Generated")
	if old:
		old.free()
	var root := Node3D.new()
	root.name = "Generated"
	add_child(root)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var half := _road(root)
	_trees(root, rng, half)
	_plants(root, rng, half)
	_props(root, rng, half)

func _road(root: Node3D) -> float:
	var ps: PackedScene = load(ROAD)
	var half := 4.0
	for i in int(length / 14.0) + 2:
		var n: Node3D = ps.instantiate()
		root.add_child(n)
		n.position.z = 14.0 - i * 14.0
		_dry_asphalt(n)
		if i == 0:
			for m in n.find_children("*", "MeshInstance3D", true, false):
				half = maxf(half, m.get_aabb().size.x * 0.5)
	return half

# The kit's road material is fully metallic (black at dusk): override it here, the kit stays untouched.
func _dry_asphalt(n: Node) -> void:
	for m in n.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			var mat: Material = m.mesh.surface_get_material(i)
			if mat is BaseMaterial3D and mat.metallic > 0.5:
				if not _cache.has(mat):
					var d: BaseMaterial3D = mat.duplicate()
					d.metallic = 0.0
					_cache[mat] = d
				m.set_surface_override_material(i, _cache[mat])

func _mesh(path: String) -> Mesh:
	if not _cache.has(path):
		var n: Node = load(ENV + path + ".glb").instantiate()
		_cache[path] = n.find_children("*", "MeshInstance3D", true, false)[0].mesh
		n.free()
	return _cache[path]

func _lod(root: Node3D, folder: String, asset: String, xf: Transform3D, r: Array) -> void:
	for l in 3:
		var m := MeshInstance3D.new()
		m.mesh = _mesh(folder + "/" + asset if l == 0 else folder + "/LOD/%s_LOD%d" % [asset, l])
		m.transform = xf
		m.visibility_range_begin = 0.0 if l == 0 else r[l - 1]
		m.visibility_range_end = r[l]
		if l != 1:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(m)
	# near objects cast the shadow of the cheaper LOD1
	var s := MeshInstance3D.new()
	s.mesh = _mesh(folder + "/LOD/%s_LOD1" % asset)
	s.transform = xf
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	s.visibility_range_end = r[0]
	root.add_child(s)

func _xf(rng: RandomNumberGenerator, x: float, z: float, s0: float, s1: float) -> Transform3D:
	var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(s0, s1))
	return Transform3D(b, Vector3(x, -0.05, z))

func _trees(root: Node3D, rng: RandomNumberGenerator, half: float) -> void:
	var pick := ["Pine_01_ScotsTall", "Pine_02_SpruceDense", "Pine_02_SpruceDense", "Pine_03_FirSparse", "Pine_04_SpruceCompact",
		"Pine_05_FirSpire", "Pine_05_FirSpire", "Tree_01_Birch", "Tree_02_BroadGreen", "Tree_03_AutumnSmall"]
	var placed: Array[Vector2] = []
	var tries := 0
	while placed.size() < tree_count and tries < 9000:
		tries += 1
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var p := Vector2(side * (half + 3.2 + forest_depth * pow(rng.randf(), 1.3)), 12.0 - rng.randf() * (length + 10.0))
		var ok := true
		for q in placed:
			if q.distance_squared_to(p) < 8.0:
				ok = false
				break
		if ok:
			placed.append(p)
			_lod(root, "Trees", pick[rng.randi() % pick.size()], _xf(rng, p.x, p.y, 0.8, 1.2), [18.0, 55.0, 400.0])

func _plants(root: Node3D, rng: RandomNumberGenerator, half: float) -> void:
	# grass in chunks: one MultiMesh per asset and 14 m of road
	for asset in [["Grass_01_TallClump", 60], ["Grass_02_SeedHeads", 55], ["Grass_03_Tuft", 150], ["Fern_01", 22], ["Weed_01_Leafy", 14]]:
		for c in int(length / 14.0) + 1:
			for l in 3:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = _mesh("Plants/" + asset[0] if l == 0 else "Plants/LOD/%s_LOD%d" % [asset[0], l])
				mm.instance_count = asset[1]
				var r2 := RandomNumberGenerator.new()
				r2.seed = hash([asset[0], c, seed_value])
				for i in mm.instance_count:
					var side := -1.0 if r2.randf() < 0.5 else 1.0
					var off := (3.0 if asset[0] == "Fern_01" else 0.1) + 13.0 * pow(r2.randf(), 1.35)
					mm.set_instance_transform(i, _xf(r2, side * (half + off), 7.0 - r2.randf() * 14.0, 0.7, 1.3))
				var mi := MultiMeshInstance3D.new()
				mi.multimesh = mm
				mi.position.z = -c * 14.0
				mi.visibility_range_begin = [0.0, 12.0, 32.0][l]
				mi.visibility_range_end = [12.0, 32.0, 90.0][l]
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if l == 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(mi)
	for i in 90:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var a: String = ["Bush_01_Leafy", "Bush_02_Bare", "Bush_03_Round", "Bush_04_Berry"][rng.randi() % 4]
		_lod(root, "Plants", a, _xf(rng, side * (half + rng.randf_range(2.0, 14.0)), 8.0 - rng.randf() * length, 0.8, 1.5), [10.0, 28.0, 110.0])

func _put(root: Node3D, path: String, pos: Vector3, yaw := 0.0) -> void:
	var n: Node3D = load(ENV + path + ".glb").instantiate()
	n.position = pos
	n.rotation_degrees.y = yaw
	root.add_child(n)

func _props(root: Node3D, rng: RandomNumberGenerator, half: float) -> void:
	for i in int(length / 40.0) + 1:
		_put(root, "Utility/" + ("Pole_01_Transformer" if i == 1 else "Pole_02_Standard"), Vector3(-half - 2.6, 0, -8.0 - i * 40.0))
		_put(root, "Utility/PowerLine_Span_40m", Vector3(-half - 2.6, 0, -8.0 - i * 40.0))
	for i in 7:
		_put(root, "Barriers/Guardrail_01_Section", Vector3(half + 0.7, 0, -19.81 - i * 3.81), -90.0)
	_put(root, "Signs/Sign_01_WarningCurve", Vector3(half + 1.3, 0, -11.0))
	_put(root, "Signs/Sign_03_Guide", Vector3(half + 2.2, 0, -58.0))
	for i in 22:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var r: String = ["Rock_01_BoulderLarge", "Rock_02_BoulderFlat", "Rock_03_Angular", "Rock_05_StoneScatter"][rng.randi() % 4]
		_put(root, "Rocks/" + r, Vector3(side * (half + rng.randf_range(1.8, 11.0)), 0, -rng.randf() * length), rng.randf() * 360.0)
