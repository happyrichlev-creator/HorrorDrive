extends SceneTree
## Photographs the norwood_env trees (LOD2, the model the impostor replaces) from 8 sides with flat light into one
## atlas: column = tree, row = side. Saves the far-forest quad with its material. Needs a window (no --headless).

const TREES := ["Pine_01_ScotsTall", "Pine_02_SpruceDense", "Pine_03_FirSparse", "Pine_04_SpruceCompact",
	"Pine_05_FirSpire", "Tree_01_Birch", "Tree_02_BroadGreen", "Tree_03_AutumnSmall"]
const DIR := "res://assets/norwood_env/impostors/"
const CW := 256
const CH := 512

var _vp: SubViewport
var _cam: Camera3D
var _mi: MeshInstance3D
var _i := 0
var _f := 0
var _sizes := PackedVector2Array()
var _atlas := Image.create(CW * 8, CH * 8, false, Image.FORMAT_RGBA8)


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	_vp = SubViewport.new()
	_vp.size = Vector2i(CW * 2, CH * 2)
	_vp.transparent_bg = true
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	_cam.environment = env
	_vp.add_child(_cam)
	_mi = MeshInstance3D.new()
	_vp.add_child(_mi)
	for n in TREES:
		var b: AABB = load("res://assets/norwood_env/mesh/%s_LOD2.res" % n).get_aabb()
		var half := maxf(maxf(-b.position.x, b.end.x), maxf(-b.position.z, b.end.z))
		var h := maxf(b.end.y * 1.01, half * 4.0)         # the picture is 1:2
		_sizes.append(Vector2(h * 0.5, h))
	_next()


func _next() -> void:
	var k := _i / 8
	_mi.mesh = load("res://assets/norwood_env/mesh/%s_LOD2.res" % TREES[k])
	var h := _sizes[k].y
	var a := (_i % 8) * TAU / 8.0
	_cam.size = h
	_cam.look_at_from_position(Vector3(sin(a) * 40.0, h * 0.5, cos(a) * 40.0), Vector3(0, h * 0.5, 0))
	_f = 0


func _process(_d: float) -> bool:
	_f += 1
	if _f < 4:
		return false
	var img := _vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.fix_alpha_edges()
	img.resize(CW, CH, Image.INTERPOLATE_BILINEAR)
	_atlas.blit_rect(img, Rect2i(0, 0, CW, CH), Vector2i((_i / 8) * CW, (_i % 8) * CH))
	_i += 1
	if _i < TREES.size() * 8:
		_next()
		return false
	_atlas.fix_alpha_edges()
	_atlas.save_png("user://impostor_atlas.png")
	_atlas.generate_mipmaps()
	_atlas.compress(Image.COMPRESS_S3TC)
	ResourceSaver.save(ImageTexture.create_from_image(_atlas), DIR + "tree_atlas.res")
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/tree_impostor.gdshader")
	mat.set_shader_parameter("atlas", load(DIR + "tree_atlas.res"))
	mat.set_shader_parameter("sizes", _sizes)
	ResourceSaver.save(mat, DIR + "tree_atlas_mat.tres")
	var q := QuadMesh.new()
	q.size = Vector2(8, 16)
	q.center_offset = Vector3(0, 8, 0)
	q.custom_aabb = AABB(Vector3(-7, 0, -7), Vector3(14, 26, 14))
	q.material = load(DIR + "tree_atlas_mat.tres")
	ResourceSaver.save(q, DIR + "tree_quad.res")
	print("atlas saved, sizes ", _sizes)
	quit()
	return true