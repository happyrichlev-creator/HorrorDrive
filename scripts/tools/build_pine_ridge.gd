extends SceneTree
## Builds the Pine Ridge station from the data exported out of Pine_Ridge_Patina.blend:
##   res://pine_ridge/patina/{meshes,surfaces,textures}, Model.tscn, Solids.tscn, Merchandise.tscn
## ForestHighway.tscn instances those scenes under its PineRidge node.
## Run: godot --headless -s res://scripts/tools/build_pine_ridge.gd -- --data=<folder>

const D := "res://pine_ridge/patina/"

var _data := ""
var _geo := PackedByteArray()
var _tex := {}
var _mats := {}
var _noise: ImageTexture3D
var _spec: Dictionary


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--data="):
			_data = a.get_slice("=", 1).trim_suffix("/") + "/"
	for d in ["meshes", "surfaces", "textures"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(D + d))
	for i in 100:
		var f := _data + "geo.part%02d" % i
		if not FileAccess.file_exists(f):
			break
		_geo.append_array(FileAccess.get_file_as_bytes(f))
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_data + "station.json"))
	_spec = j.materials
	_noise = _build_noise()
	var meshes: Array[ArrayMesh] = []
	for i in j.meshes.size():
		meshes.append(_build_mesh(j.meshes[i], i))
	print("meshes ", meshes.size(), " materials ", _mats.size(), " textures ", _tex.size())
	_build_model(j.nodes, meshes)
	_build_goods(j.goods, meshes)
	_build_solids(j.solids)
	print("BUILD OK")
	quit()


func _save(r: Resource, path: String, compress := true) -> void:
	var err := ResourceSaver.save(r, D + path, ResourceSaver.FLAG_COMPRESS if compress else 0)
	assert(err == OK)
	r.take_over_path(D + path)


# ---------------------------------------------------------------- textures and materials
func _build_noise() -> ImageTexture3D:
	var raw := FileAccess.get_file_as_bytes(_data + "noise.bin")
	var images: Array[Image] = []
	var n := 128
	var at := 0
	while n >= 1:
		for z in n:
			images.append(Image.create_from_data(n, n, false, Image.FORMAT_R8, raw.slice(at, at + n * n)))
			at += n * n
		n >>= 1
	var t := ImageTexture3D.new()
	assert(t.create(Image.FORMAT_R8, 128, 128, 128, true, images) == OK)
	_save(t, "textures/noise_volume.res")
	return t


func _texture(key: String) -> Texture2D:
	if _tex.has(key):
		return _tex[key]
	var file := _data + ("raw/Goods_jpg_001.jpg" if key == "goods" else "tex/" + key + ".png")
	var im := Image.load_from_file(file)
	assert(im != null)
	im.convert(Image.FORMAT_RGB8)
	var is_normal := key.ends_with("_n")
	im.generate_mipmaps(is_normal)
	im.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_NORMAL if is_normal else Image.COMPRESS_SOURCE_GENERIC)
	var t := ImageTexture.create_from_image(im)
	_save(t, "textures/" + key + ".res")
	_tex[key] = t
	return t


func _v3(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _linear(a: Array) -> Color:
	return Color(a[0], a[1], a[2]).linear_to_srgb()


func _material(name: String) -> Material:
	if _mats.has(name):
		return _mats[name]
	var s: Dictionary = _spec[name]
	var file := name.to_lower().replace("pine ridge | ", "").replace("pr96_", "").replace("pr_", "")
	file = file.get_slice(" |", 0).strip_edges().replace(" ", "_")
	var m: Material
	if s.kind == "std":
		var b := StandardMaterial3D.new()
		b.albedo_color = _linear(s.color)
		b.roughness = s.rough
		b.metallic = s.metal
		b.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if s.has("alpha"):
			b.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			b.albedo_color.a = s.alpha
			b.cull_mode = BaseMaterial3D.CULL_DISABLED
			file += "_clear"
		if s.has("tex"):
			b.albedo_color = Color.WHITE
			b.albedo_texture = _texture("prints" if s.tex == "atlas" else s.tex)
		if s.has("rtex"):
			b.roughness = 1.0
			b.roughness_texture = _texture(s.rtex)
			b.normal_enabled = true
			b.normal_texture = _texture(s.ntex)
			b.normal_scale = s.nscale
		if s.emit > 0.0:
			b.emission_enabled = true
			b.emission = b.albedo_color
			b.emission_energy_multiplier = s.emit
		m = b
	else:
		var h := ShaderMaterial.new()
		h.shader = load(D + "station_%s.gdshader" % s.kind)
		h.set_shader_parameter("noise_volume", _noise)
		if s.has("sw"):
			h.set_shader_parameter("swatch_texture", _texture("sw_" + s.sw))
		match s.kind:
			"enamel":
				for k in ["base_color", "shade_color", "win_lo", "win_hi"]:
					h.set_shader_parameter(k, _v3(s[k]))
				for k in ["swatch_mix", "wear", "edge_width", "foot", "streak", "stone", "bolts"]:
					h.set_shader_parameter(k, float(s[k]))
			"surface":
				for k in ["dark_color", "light_color", "win_lo", "win_hi", "swatch_scale"]:
					h.set_shader_parameter(k, _v3(s[k]))
				h.set_shader_parameter("swatch_mix", float(s.swatch_mix))
				h.set_shader_parameter("metal", float(s.metal))
				h.set_shader_parameter("tone", Vector4(s.k[0], s.k[1], s.k[2], s.k[3]))
				h.set_shader_parameter("rough", Vector2(s.rough[0], s.rough[1]))
				h.set_shader_parameter("relief", _v3(s.bump))
			"wood":
				h.set_shader_parameter("horizontal", float(s.horizontal))
				h.set_shader_parameter("white", float(s.white))
			"apron":
				h.set_shader_parameter("apron_texture", _texture("apron"))
		m = h
	m.resource_name = file
	_save(m, "surfaces/" + file + ".tres", false)
	_mats[name] = m
	return m


# ---------------------------------------------------------------- meshes
func _floats(r: Array) -> PackedByteArray:
	return _geo.slice(int(r[0]), int(r[0]) + int(r[1]))


func _build_mesh(d: Dictionary, index: int) -> ArrayMesh:
	var im := ImporterMesh.new()
	for s in d.surfaces:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = _floats(s.p).to_vector3_array()
		a[Mesh.ARRAY_NORMAL] = _floats(s.n).to_vector3_array()
		a[Mesh.ARRAY_TEX_UV] = _floats(s.uv).to_vector2_array()
		a[Mesh.ARRAY_INDEX] = _floats(s.i).to_int32_array()
		var mat := _material(s.mat)
		var flags := 0
		if s.has("c0"):
			a[Mesh.ARRAY_CUSTOM0] = _floats(s.c0).to_float32_array()
			a[Mesh.ARRAY_CUSTOM1] = _floats(s.c1).to_float32_array()
			a[Mesh.ARRAY_COLOR] = _floats(s.col).to_color_array()
			a[Mesh.ARRAY_TEX_UV] = null
			flags = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		elif mat is StandardMaterial3D and (mat as StandardMaterial3D).normal_enabled:
			var st := SurfaceTool.new()
			st.create_from_arrays(a)
			st.generate_tangents()
			a = st.commit_to_arrays()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, mat, s.mat, flags)
	im.generate_lods(60.0, 25.0, [])
	var mesh := im.get_mesh()
	_save(mesh, "meshes/%03d_%s.res" % [index, d.name])
	return mesh


# ---------------------------------------------------------------- scenes
func _pack(n: Node, file: String) -> void:
	for c in n.find_children("*", "", true, false):
		c.owner = n
	var p := PackedScene.new()
	assert(p.pack(n) == OK)
	assert(ResourceSaver.save(p, D + file) == OK)
	n.free()


func _build_model(nodes: Array, meshes: Array[ArrayMesh]) -> void:
	var model := Node3D.new()
	model.name = "Model"
	for d in nodes:
		var parent: Node = model
		if d.parent != "Model":
			parent = model.get_node(String(d.parent).trim_prefix("Model/"))
		var n: Node3D
		if int(d.mesh) < 0:
			n = Node3D.new()
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = meshes[int(d.mesh)]
			var span := mi.mesh.get_aabb().size.length()
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if span < 2.8:
				mi.visibility_range_end = clampf(35.0 + span * 41.0, 40.0, 150.0)
				mi.visibility_range_end_margin = 6.0
			else:
				mi.visibility_range_end = 500.0
				mi.visibility_range_end_margin = 24.0
			var p: Vector3 = _v3(d.pos)
			var indoor: bool = d.parent == "Model" and p.z < -0.3 and p.z > -7.75 and p.x > -4.8 and p.x < 8.75 and p.y < 2.85
			if span < 0.52 or indoor or String(d.parent).contains("Chiller"):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n = mi
		n.name = d.name
		parent.add_child(n)
		n.transform = Transform3D(Basis(Vector3.UP, float(d.rot)), _v3(d.pos))
	_pack(model, "Model.tscn")


func _build_goods(goods: Array, meshes: Array[ArrayMesh]) -> void:
	var root_node := Node3D.new()
	root_node.name = "Merchandise"
	var total := 0
	for g in goods:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[int(g.mesh)]
		mm.instance_count = g.xf.size()
		for i in g.xf.size():
			var x: Array = g.xf[i]
			mm.set_instance_transform(i, Transform3D(Vector3(x[0], x[1], x[2]), Vector3(x[3], x[4], x[5]), Vector3(x[6], x[7], x[8]), Vector3(x[9], x[10], x[11])))
		total += mm.instance_count
		var n := MultiMeshInstance3D.new()
		n.name = g.name
		n.multimesh = mm
		n.lod_bias = 0.12
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.visibility_range_end = 46.0
		n.visibility_range_end_margin = 8.0
		n.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root_node.add_child(n)
	print("goods ", total, " in ", goods.size(), " batches")
	_pack(root_node, "Merchandise.tscn")


func _build_solids(solids: Array) -> void:
	var body := StaticBody3D.new()
	body.name = "Solids"
	for s in solids:
		var c := CollisionShape3D.new()
		var b := BoxShape3D.new()
		b.size = _v3(s.size)
		c.shape = b
		c.name = s.name
		body.add_child(c)
		c.transform = Transform3D(Basis(Vector3.UP, float(s.rot)) * Basis(Vector3.RIGHT, float(s.get("pitch", 0.0))), _v3(s.pos))
	print("solids ", solids.size())
	_pack(body, "Solids.tscn")
