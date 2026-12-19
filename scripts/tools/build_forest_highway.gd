extends SceneTree
## Builds res://scenes/ForestHighway.tscn: WorldEnvironment, Terrain3D (2048 x 4096 m), sun, camera, lake water.
## Run: godot --headless --path <project> --script res://scripts/tools/build_forest_highway.gd -- <dir with raws>

const W := 2048
const H := 4096
const DATA_DIR := "res://terrain/forest_highway"
const ASSETS_PATH := "res://terrain/forest_highway_assets.tres"
const MATERIAL_PATH := "res://terrain/forest_highway_material.tres"
const SCENE_PATH := "res://scenes/ForestHighway.tscn"
const TEX := "res://textures/terrain/"

# id: [name, uv_scale, roughness mod, detiling rotation, tint]
const TEXTURES := [   # colour lives in the textures themselves (palette-matched); tints stay near white
	["Grass", 0.12, 0.45, 0.25, Color(0.85, 0.85, 0.85)],
	["ForestGround", 0.14, 0.2, 0.3, Color(1, 1, 1)],
	["Soil", 0.14, 0.25, 0.3, Color(1, 1, 1)],
	["Gravel", 0.22, 0.15, 0.2, Color(1, 1, 1)],
	["Rock", 0.045, 0.15, 0.15, Color(0.5, 0.5, 0.5)],
	["Sand", 0.16, 0.1, 0.3, Color(0.75, 0.75, 0.75)],
	["Pebbles", 0.25, 0.1, 0.25, Color(0.8, 0.8, 0.8)],
	["DryGrass", 0.1, 0.5, 0.3, Color(0.62, 0.62, 0.62)],
]
const SKY_HDRI := "res://textures/sky/kloofendal_48d_partly_cloudy_puresky_4k.hdr"
const SUN_AZIMUTH := -135.0      # degrees, atan(x, -z): sun in the south-west
const SUN_ELEVATION := 47.9      # matches the sun in the HDRI
const HDRI_SUN_U := 0.595        # column of the sun in the HDRI
const WATER_H := 17.8
const ROCKS := ["", "Rock_01_BoulderLarge", "Rock_02_BoulderFlat", "Rock_03_Angular", "Rock_04_Small",
	"Rock_05_StoneScatter"]

var _step := 0
var _root: Node3D
var _terrain: Terrain3D
var _src := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_src = args[0] if args.size() > 0 else ""
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DATA_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scenes"))

	_root = Node3D.new()
	_root.name = "ForestHighway"
	root.add_child(_root)

	var env := WorldEnvironment.new()
	env.name = "WorldEnvironment"
	env.environment = _make_environment()
	_add(env)

	_terrain = Terrain3D.new()
	_terrain.name = "Terrain3D"
	_terrain.region_size = 1024
	_terrain.vertex_spacing = 1.0
	_terrain.data_directory = DATA_DIR
	_terrain.assets = _make_assets()
	_terrain.material = _make_material()
	_add(_terrain)

	var sun := DirectionalLight3D.new()
	sun.name = "DirectionalLight3D"
	_add(sun)
	sun.look_at_from_position(Vector3.ZERO, -_sun_dir(), Vector3.UP)
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_energy = 2.2
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 1200.0
	sun.directional_shadow_fade_start = 0.85

	var water := MeshInstance3D.new()
	water.name = "LakeWater"
	var plane := PlaneMesh.new()
	plane.size = Vector2(2048, 2100)          # lake + the whole river down to the eastern gorge
	water.mesh = plane
	water.position = Vector3(0, WATER_H, -1000)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.material_override = _make_water()
	_add(water)

	var rocks := Node3D.new()
	rocks.name = "ShoreRocks"
	_add(rocks)
	_place_rocks(rocks)
	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.far = 6000.0
	_add(cam)


func _process(_delta: float) -> bool:
	_step += 1
	if _step == 2:
		_import_maps()
	elif _step == 4:
		_save()
		return true
	return false


func _add(n: Node) -> void:
	_root.add_child(n)
	n.owner = _root


func _sun_dir() -> Vector3:
	var az := deg_to_rad(SUN_AZIMUTH)
	var el := deg_to_rad(SUN_ELEVATION)
	return Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))


func _make_environment() -> Environment:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky_hdri.gdshader")
	sky_mat.set_shader_parameter("panorama", load(SKY_HDRI))
	sky_mat.set_shader_parameter("rotation", HDRI_SUN_U - (SUN_AZIMUTH / 360.0 + 0.5))
	sky_mat.set_shader_parameter("exposure", 1.0)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.0
	e.tonemap_white = 6.0
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 1.0
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.ssao_enabled = true
	e.ssao_intensity = 1.2
	e.fog_enabled = true
	e.fog_light_color = Color(0.62, 0.72, 0.84)
	e.fog_density = 0.00022
	e.fog_aerial_perspective = 0.5
	e.fog_sky_affect = 0.0
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.0
	return e


func _ripple(seed: int, freq: float) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_octaves = 4
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.as_normal_map = true
	t.bump_strength = 6.0
	t.noise = n
	return t


func _make_water() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/water.gdshader")
	m.set_shader_parameter("ripple_a", _ripple(11, 0.012))
	m.set_shader_parameter("ripple_b", _ripple(29, 0.03))
	ResourceSaver.save(m, "res://terrain/forest_highway_water.tres")
	return load("res://terrain/forest_highway_water.tres")


func _place_rocks(parent: Node3D) -> void:
	var layout = JSON.parse_string(FileAccess.get_file_as_string(_src.path_join("layout.json")))
	if layout == null:
		push_warning("layout.json missing: no shore rocks")
		return
	var scenes := {}
	var i := 0
	for r in layout["shore_rocks_godot"]:
		var kind := int(r[3])
		if not scenes.has(kind):
			scenes[kind] = load("res://assets/norwood_env/glb/Rocks/%s.glb" % ROCKS[kind])
		var inst: Node3D = scenes[kind].instantiate()
		inst.name = "%s_%03d" % [ROCKS[kind], i]
		var s := float(r[4])
		inst.scale = Vector3.ONE * s
		inst.rotation_degrees = Vector3(randf_range(-6, 6), float(r[5]), randf_range(-6, 6))
		inst.position = Vector3(float(r[0]), float(r[1]) - 0.25 * s, float(r[2]))
		parent.add_child(inst)
		inst.owner = _root
		i += 1
	print("shore rocks: ", i)

func _make_assets() -> Terrain3DAssets:
	var a := Terrain3DAssets.new()
	for i in TEXTURES.size():
		var t: Array = TEXTURES[i]
		var ta := Terrain3DTextureAsset.new()
		ta.name = t[0]
		ta.albedo_texture = load(TEX + t[0] + "_albedo_height.png")
		ta.normal_texture = load(TEX + t[0] + "_normal_rough.png")
		ta.uv_scale = t[1]
		ta.roughness = t[2]
		ta.detiling_rotation = t[3]
		ta.albedo_color = t[4]
		a.set_texture_asset(i, ta)
	ResourceSaver.save(a, ASSETS_PATH)
	return load(ASSETS_PATH)


func _make_material() -> Terrain3DMaterial:
	var m := Terrain3DMaterial.new()
	m.auto_shader_enabled = false
	m.world_background = 0          # nothing outside the 8 regions
	m.dual_scaling_enabled = true    # breaks rock tiling on the far mountains
	m.macro_variation_enabled = true
	m.set_shader_param("blend_sharpness", 0.6)    # softer height-blended transitions (default 0.87)
	m.set_shader_param("macro_variation1", Color(0.94, 0.95, 0.9))
	m.set_shader_param("macro_variation2", Color(0.9, 0.9, 0.92))
	ResourceSaver.save(m, MATERIAL_PATH)
	return load(MATERIAL_PATH)


func _import_maps() -> void:
	var hb := FileAccess.get_file_as_bytes(_src.path_join("height_f32.raw"))
	var cb := FileAccess.get_file_as_bytes(_src.path_join("control_u32.raw"))
	assert(hb.size() == W * H * 4 and cb.size() == W * H * 4, "raw size mismatch")
	var himg := Image.create_from_data(W, H, false, Image.FORMAT_RF, hb)
	var cimg := Image.create_from_data(W, H, false, Image.FORMAT_RF, cb)
	_terrain.data.import_images([himg, cimg, null], Vector3(-1024, 0, -2048), 0.0, 1.0)
	_terrain.data.calc_height_range(true)
	var px := Terrain3DUtil.as_uint(cimg.get_pixel(1024, 2048).r)
	print("regions: ", _terrain.data.get_region_count(), "  height range: ", _terrain.data.get_height_range())
	print("control check @centre base=", Terrain3DUtil.get_base(px), " overlay=", Terrain3DUtil.get_overlay(px),
		" blend=", Terrain3DUtil.get_blend(px))
	print("height @pad: ", _terrain.data.get_height(Vector3(122, 0, 600)), "  @road start: ",
		_terrain.data.get_height(Vector3(-250, 0, 1800)))


func _save() -> void:
	_terrain.data.save_directory(DATA_DIR)
	var cam := _root.get_node("Camera3D") as Camera3D
	var h := _terrain.data.get_height(Vector3(-250, 0, 1800))
	cam.position = Vector3(330, WATER_H + 3.0, -1180)
	cam.look_at(Vector3(200, WATER_H + 2.0, -1470))
	var ps := PackedScene.new()
	var err := ps.pack(_root)
	if err == OK:
		err = ResourceSaver.save(ps, SCENE_PATH)
	print("saved scene: ", SCENE_PATH, " err=", err)
