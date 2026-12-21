extends SceneTree
## Paints the falling-leaf atlas (2 x 2 cells): 0 birch, 1 broadleaf, 2 autumn maple, 3 dry pine needles.
## Stem at the bottom of each cell, leaf pointing up. Writes OUT (texture with mipmaps) and a PNG preview.
##   godot --headless --path <project> -s res://scripts/tools/build_leaf_atlas.gd

const OUT := "res://textures/leaves/leaf_atlas.res"
const PREVIEW := "res://textures/leaves/leaf_atlas_preview.png"
const CELL := 128
const SS := 3            # supersampling per axis


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://textures/leaves"))
	var img := Image.create(CELL * 2, CELL * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for k in 4:
		_paint(img, k, Vector2i((k % 2) * CELL, (k / 2) * CELL))
	_bleed(img)
	img.save_png(PREVIEW)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	print("leaf atlas save err=", ResourceSaver.save(tex, OUT))
	quit()


## Leaf outline radius at polar angle a (0 = tip, up), for a leaf of unit length centred at the origin.
func _radius(k: int, a: float) -> float:
	var c := cos(a)
	match k:
		0:   # birch: ovate, pointed tip, fine teeth
			return (0.36 + 0.14 * c) * (1.0 - 0.06 * absf(sin(a * 22.0))) * (1.0 + 0.25 * pow(maxf(c, 0.0), 6.0))
		1:   # broadleaf: long ellipse with a drip tip
			return (0.28 + 0.06 * c) * (1.0 + 0.6 * pow(maxf(c, 0.0), 10.0)) / sqrt(0.35 + 0.65 * c * c + 0.25)
		2:   # maple: five pointed lobes
			var lobes := pow(absf(cos(a * 2.5)), 0.6)
			return 0.2 + 0.26 * lobes * (0.75 + 0.25 * c)
	return 0.0


func _inside(k: int, p: Vector2) -> float:
	# returns shade (0 outside, else 0..1 brightness); p in leaf space, y up, leaf length 1 around the origin
	if k == 3:     # pine: brown bundle of needles fanning from the stem
		var base := Vector2(0.0, -0.42)
		var best := 0.0
		for n in 5:
			var ang: float = (n - 2) * 0.22 + 0.04 * sin(n * 7.0)
			var dir := Vector2(sin(ang), cos(ang))
			var q := p - base
			var along := q.dot(dir)
			var across := absf(q.dot(Vector2(dir.y, -dir.x)))
			if along > 0.0 and along < 0.82 and across < 0.022 * (1.0 - along * 0.6):
				best = maxf(best, 0.75 + 0.25 * (1.0 - across / 0.022))
		return best
	var r := p.length()
	var a := atan2(p.x, p.y)
	if r > _radius(k, a):
		# stem
		if p.y < 0.0 and p.y > -0.5 and absf(p.x) < 0.012:
			return 0.55
		return 0.0
	var vein := 1.0 - 0.22 * exp(-pow(p.x / 0.012, 2.0)) * float(p.y > -0.4)
	var side := 1.0 - 0.1 * exp(-pow(fmod(absf(p.y - absf(p.x) * 0.8) * 9.0, 1.0) - 0.5, 2.0) * 80.0)
	return clampf(vein * side * (0.9 + 0.1 * p.y), 0.0, 1.0)


func _paint(img: Image, k: int, at: Vector2i) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + k
	var col: Color = [Color(0.86, 0.68, 0.18), Color(0.5, 0.56, 0.17), Color(0.82, 0.3, 0.08), Color(0.48, 0.32, 0.16)][k]
	var tip: Color = [Color(0.72, 0.5, 0.12), Color(0.72, 0.6, 0.18), Color(0.62, 0.12, 0.05), Color(0.36, 0.22, 0.1)][k]
	for y in CELL:
		for x in CELL:
			var cov := 0.0
			var shade := 0.0
			for sy in SS:
				for sx in SS:
					# leaf space: cell spans -0.5..0.5, stem at the bottom
					var p := Vector2((x + (sx + 0.5) / SS) / CELL - 0.5, 0.5 - (y + (sy + 0.5) / SS) / CELL) * 1.08
					p.y += 0.06
					var s := _inside(k, p)
					if s > 0.0:
						cov += 1.0
						shade += s
			if cov <= 0.0:
				continue
			var t := clampf(0.5 + 0.5 * ((float(y) / CELL) * -1.0 + 0.5) + rng.randf_range(-0.08, 0.08), 0.0, 1.0)
			var c: Color = col.lerp(tip, t * 0.7) * (shade / cov)
			c.a = cov / (SS * SS)
			img.set_pixel(at.x + x, at.y + y, c)


## Colour into the transparent pixels next to the leaf, so mipmaps do not darken the edges.
func _bleed(img: Image) -> void:
	for pass_i in 4:
		var src := img.duplicate()
		for y in img.get_height():
			for x in img.get_width():
				if src.get_pixel(x, y).a > 0.0:
					continue
				var sum := Color(0, 0, 0, 0)
				var n := 0
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + d
					if q.x < 0 or q.y < 0 or q.x >= img.get_width() or q.y >= img.get_height():
						continue
					if q.x / CELL != x / CELL or q.y / CELL != y / CELL:
						continue
					var c: Color = src.get_pixel(q.x, q.y)
					if c.a > 0.0:
						sum += Color(c.r, c.g, c.b, 0.0)
						n += 1
				if n > 0:
					img.set_pixel(x, y, Color(sum.r / n, sum.g / n, sum.b / n, 0.0))
