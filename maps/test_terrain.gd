@tool
extends StaticBody3D
## Vehicle test ground, generated from a height function.
## 240 x 240 m, 1 m grid. Car spawn is the flat pad at the centre.
##
##   Zone                 Area (x, z)                What it tests
##   Flat pad             |x| < 22, |z| < 18         spawn, steering circles
##   Straight             |x| < 10, z 18..115        acceleration, top speed, braking
##   Washboard bumps      x 28..78,  z -50..10       suspension, small bumps
##   Speed humps          x 28..78,  z 18..100       suspension, big single hits
##   Rough ground         x -78..-28, z -50..100     uneven surface, traction
##   Dips                 x -22..22, z -112..-30     compressions, dips
##   Hill                 x 30..110, z -114..-60     climbing, descending, braking on a slope
##   Ramp and plateau     x -112..-28, z -115..-58   steady ascent, plateau, steep descent
##   Border berm + walls  outer 10 m                 keeps the car on the map
##   Blocks               around the pad             collisions

const SIZE := 241          # vertices per side, 1 m apart
const HALF := 120.0

@export var regenerate: bool = false:
	set(value):
		regenerate = false
		if is_node_ready():
			_build()

var _noise := FastNoiseLite.new()
var _noise_fine := FastNoiseLite.new()


func _ready() -> void:
	_build()


func _build() -> void:
	for c in get_children():
		if c.has_meta("generated"):
			c.free()
	_noise.seed = 7
	_noise.frequency = 0.07
	_noise.fractal_octaves = 3
	_noise_fine.seed = 21
	_noise_fine.frequency = 0.35

	var heights := PackedFloat32Array()
	heights.resize(SIZE * SIZE)
	for j in SIZE:
		for i in SIZE:
			heights[j * SIZE + i] = height_at(i - HALF, j - HALF)

	var shape := HeightMapShape3D.new()
	shape.map_width = SIZE
	shape.map_depth = SIZE
	shape.map_data = heights
	var col := CollisionShape3D.new()
	col.shape = shape
	_add(col, "TerrainCollision")

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = _build_mesh(heights)
	_add(mesh_instance, "TerrainMesh")

	_add_blocks()
	_add_signs()


func _add(node: Node, node_name: String) -> void:
	node.name = node_name
	node.set_meta("generated", true)
	add_child(node)


# ---------------------------------------------------------------- height

func height_at(x: float, z: float) -> float:
	var h := 0.0

	# Washboard: small repeating bumps on both axes.
	var m := _box(x, z, 28, 78, -50, 10, 5.0)
	if m > 0.0:
		h += m * 0.07 * (sin(x * TAU / 3.0) + sin(z * TAU / 3.7))

	# Speed humps across the lane every 9 m, 0.16 m high, 1.6 m long.
	m = _box(x, z, 28, 78, 18, 100, 4.0)
	if m > 0.0:
		var d := fposmod(z - 22.0, 9.0) - 0.8
		if absf(d) < 0.8:
			h += m * 0.16 * (0.5 + 0.5 * cos(d / 0.8 * PI))

	# Rough ground: soft noise plus fine grit.
	m = _box(x, z, -78, -28, -50, 100, 6.0)
	if m > 0.0:
		h += m * (_noise.get_noise_2d(x, z) * 0.55 + _noise_fine.get_noise_2d(x, z) * 0.08)

	# Dips: round depressions of different sizes.
	m = _box(x, z, -22, 22, -112, -30, 4.0)
	if m > 0.0:
		for dip in [Vector4(-8, -42, 3.0, 0.5), Vector4(6, -52, 4.0, 0.9), Vector4(-4, -66, 6.0, 1.4),
				Vector4(8, -80, 3.5, 0.6), Vector4(-7, -92, 5.0, 1.1), Vector4(2, -104, 8.0, 1.8)]:
			var r2: float = (Vector2(x, z) - Vector2(dip.x, dip.y)).length_squared() / (dip.z * dip.z)
			h -= m * float(dip.w) * exp(-r2)

	# Hill: one long rounded hill, 5 m tall. About 20 % steep driving along x,
	# steeper (about 30 %) on its sides along z.
	var e := Vector2((x - 70.0) / 40.0, (z + 87.0) / 27.0).length()
	if e < 1.0:
		h += 5.0 * (0.5 + 0.5 * cos(e * PI))

	# Ramp: 12 % up to a 4 m plateau, then 25 % down, along -x.
	m = _box(x, z, -112, -28, -115, -58, 6.0)
	if m > 0.0:
		var t := -x  # 28 .. 112
		var ramp := 0.0
		if t < 40.0: ramp = 0.0
		elif t < 73.0: ramp = (t - 40.0) * 0.12
		elif t < 88.0: ramp = 3.96
		elif t < 104.0: ramp = 3.96 - (t - 88.0) * 0.25
		else: ramp = 0.0
		h += m * maxf(ramp, 0.0)

	# Border berm so the car can't drive off the edge.
	var edge := maxf(absf(x), absf(z))
	h += smoothstep(HALF - 12.0, HALF - 2.0, edge) * 4.0
	return h


## 1 inside the box, fading to 0 over `blend` metres outside it.
func _box(x: float, z: float, x0: float, x1: float, z0: float, z1: float, blend: float) -> float:
	var mx := smoothstep(x0 - blend, x0, x) * (1.0 - smoothstep(x1, x1 + blend, x))
	var mz := smoothstep(z0 - blend, z0, z) * (1.0 - smoothstep(z1, z1 + blend, z))
	return mx * mz


# ---------------------------------------------------------------- visuals

func _zone_color(x: float, z: float) -> Color:
	var c := Color(0.36, 0.36, 0.35)
	c = c.lerp(Color(0.30, 0.30, 0.32), _box(x, z, -10, 10, 18, 115, 1.0))
	c = c.lerp(Color(0.45, 0.40, 0.30), _box(x, z, 28, 78, -50, 10, 3.0))
	c = c.lerp(Color(0.48, 0.42, 0.28), _box(x, z, 28, 78, 18, 100, 3.0))
	c = c.lerp(Color(0.36, 0.30, 0.24), _box(x, z, -78, -28, -50, 100, 3.0))
	c = c.lerp(Color(0.28, 0.33, 0.38), _box(x, z, -22, 22, -112, -30, 3.0))
	c = c.lerp(Color(0.28, 0.36, 0.26), _box(x, z, 28, 112, -115, -58, 3.0))
	c = c.lerp(Color(0.34, 0.34, 0.26), _box(x, z, -112, -28, -115, -58, 3.0))
	return c


func _build_mesh(heights: PackedFloat32Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	verts.resize(SIZE * SIZE)
	normals.resize(SIZE * SIZE)
	colors.resize(SIZE * SIZE)
	uvs.resize(SIZE * SIZE)
	for j in SIZE:
		for i in SIZE:
			var k := j * SIZE + i
			var x := i - HALF
			var z := j - HALF
			verts[k] = Vector3(x, heights[k], z)
			var hl := heights[j * SIZE + maxi(i - 1, 0)]
			var hr := heights[j * SIZE + mini(i + 1, SIZE - 1)]
			var hd := heights[maxi(j - 1, 0) * SIZE + i]
			var hu := heights[mini(j + 1, SIZE - 1) * SIZE + i]
			normals[k] = Vector3(hl - hr, 2.0, hd - hu).normalized()
			colors[k] = _zone_color(x, z)
			uvs[k] = Vector2(x, z) * 0.25
	var indices := PackedInt32Array()
	for j in SIZE - 1:
		for i in SIZE - 1:
			var a := j * SIZE + i
			var b := a + 1
			var c := a + SIZE
			var d := c + 1
			indices.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _grid_texture()
	mat.roughness = 0.95
	mesh.surface_set_material(0, mat)
	return mesh


## 4 m grid lines so speed and slip are easy to read.
func _grid_texture() -> ImageTexture:
	var img := Image.create(64, 64, true, Image.FORMAT_RGB8)
	img.fill(Color(1, 1, 1))
	for p in 64:
		for q in 2:
			img.set_pixel(p, q, Color(0.7, 0.7, 0.7))
			img.set_pixel(q, p, Color(0.7, 0.7, 0.7))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _add_blocks() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.52, 0.48)
	# Concrete wall to drive into, a few blocks, and walls around the map edge.
	for b in [[Vector3(0, 4, HALF + 1), Vector3(2 * HALF + 4, 8, 2)],
			[Vector3(0, 4, -HALF - 1), Vector3(2 * HALF + 4, 8, 2)],
			[Vector3(HALF + 1, 4, 0), Vector3(2, 8, 2 * HALF + 4)],
			[Vector3(-HALF - 1, 4, 0), Vector3(2, 8, 2 * HALF + 4)],
			[Vector3(-16, 0.75, -8), Vector3(8, 1.5, 1)],
			[Vector3(16, 0.5, -10), Vector3(2, 1, 2)],
			[Vector3(19, 0.5, -6), Vector3(2, 1, 2)],
			[Vector3(16, 0.5, -2), Vector3(2, 1, 2)]]:
		var body := StaticBody3D.new()
		body.position = b[0]
		var shape := BoxShape3D.new()
		shape.size = b[1]
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = b[1]
		box.material = mat
		mi.mesh = box
		body.add_child(mi)
		_add(body, "Block")


func _add_signs() -> void:
	for s in [["STRAIGHT", Vector3(0, 2.5, 20)], ["WASHBOARD", Vector3(26, 2.5, -20)],
			["SPEED HUMPS", Vector3(26, 2.5, 30)], ["ROUGH GROUND", Vector3(-26, 2.5, 20)],
			["DIPS", Vector3(0, 2.5, -28)], ["HILL", Vector3(30, 2.5, -56)],
			["RAMP", Vector3(-30, 2.5, -56)]]:
		var label := Label3D.new()
		label.text = s[0]
		label.position = s[1]
		label.font_size = 96
		label.pixel_size = 0.01
		label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		label.modulate = Color(1, 0.9, 0.6)
		label.outline_size = 12
		_add(label, "Sign")
