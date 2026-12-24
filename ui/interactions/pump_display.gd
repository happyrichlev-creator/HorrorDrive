extends Node3D
## The running figures on a fuel dispenser: dollars in the TOTAL row, gallons
## below. They lie over the zeros printed on the panel and glow while the pump
## runs. Sits at the dispenser's origin.

const PRINTS := preload("res://pine_ridge/patina/surfaces/prints.tres")
const FONT := preload("res://ui/fonts/groove_sans.tres")
const INK := Color(0.93, 0.83, 0.65)
const GLOW := Color(1.25, 0.86, 0.4)
const VISIBLE_TO := 35.0                    ## Metres; the printed zeros take over beyond.

## The printed strips are 800 x 200 px pictures on 0.622 x 0.074 m of panel.
const STRIP := Vector2(0.622, 0.074)
const STRIP_Z := 0.257
const DIGITS_PX := Vector2(494.0, 780.0)    ## The part with the zeros, covered by a blank plate.
const PLATE := 0.0125                       ## Its thickness: the trim across the zeros stands 11.5 mm proud.
const BLANK_PX := Vector2(345.0, 480.0)     ## A clean stretch of the TOTAL picture.
const TOTAL_UV := Rect2(0.001953, 0.67513, 0.175781, 0.058594)

var _total: Array[Label3D] = []
var _gallons: Array[Label3D] = []
var _light: OmniLight3D
var _tween: Tween
var _glow := 0.0


func _ready() -> void:
	_total = _row(0.837, [524.0, 592.0, 660.0, 728.0], 626.0)      # 00.00
	_gallons = _row(0.719, [535.0, 600.0, 665.0, 729.0], 697.0)    # 000.0
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.78, 0.45)
	_light.omni_range = 0.8
	_light.light_specular = 0.0          # No bright dot in the glass above.
	_light.position = Vector3(_x(626.0), 0.78, STRIP_Z + 0.16)
	add_child(_light)
	_set_glow(0.0)
	show_figures(0.0, 0.0)


func show_figures(dollars: float, gallons: float) -> void:
	_write(_total, roundi(dollars * 100.0))
	_write(_gallons, roundi(gallons * 10.0))


func total_text() -> String:
	return "%s%s.%s%s" % _total.map(func(l: Label3D) -> String: return l.text)


func gallons_text() -> String:
	return "%s%s%s.%s" % _gallons.map(func(l: Label3D) -> String: return l.text)


func glow(on: bool, seconds: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_glow, _glow, 1.0 if on else 0.0, seconds)


func _set_glow(k: float) -> void:
	_glow = k
	_light.light_energy = 0.35 * k
	_light.visible = k > 0.01
	for c in get_children():
		if c is Label3D:
			c.shaded = k <= 0.01
			c.modulate = INK.lerp(GLOW, k)


func _write(row: Array[Label3D], value: int) -> void:
	var text := "%04d" % clampi(value, 0, 9999)
	for i in 4:
		if row[i].text != text[i]:
			row[i].text = text[i]


func _x(px: float) -> float:
	return (px / 800.0 - 0.5) * STRIP.x


func _row(y: float, cells: Array, dot: float) -> Array[Label3D]:
	var quad := QuadMesh.new()
	quad.size = Vector2(_x(DIGITS_PX.y) - _x(DIGITS_PX.x), STRIP.y)
	var blank := PRINTS.duplicate() as StandardMaterial3D
	blank.uv1_scale = Vector3((BLANK_PX.y - BLANK_PX.x) / 800.0 * TOTAL_UV.size.x, TOTAL_UV.size.y, 1.0)
	blank.uv1_offset = Vector3(TOTAL_UV.position.x + BLANK_PX.x / 800.0 * TOTAL_UV.size.x, TOTAL_UV.position.y, 0.0)
	var cover := MeshInstance3D.new()
	cover.mesh = quad
	cover.material_override = blank
	cover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cover.visibility_range_end = VISIBLE_TO
	cover.position = Vector3((_x(DIGITS_PX.x) + _x(DIGITS_PX.y)) * 0.5, y, STRIP_Z + PLATE)
	add_child(cover)
	var edge := StandardMaterial3D.new()
	edge.albedo_color = Color(0.03, 0.03, 0.028)
	edge.roughness = 0.6
	var box := BoxMesh.new()
	box.size = Vector3(quad.size.x, quad.size.y, PLATE)
	var body := MeshInstance3D.new()
	body.mesh = box
	body.material_override = edge
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.visibility_range_end = VISIBLE_TO
	body.position = Vector3(cover.position.x, y, STRIP_Z + PLATE * 0.5 - 0.0005)
	add_child(body)
	var row: Array[Label3D] = []
	for px: float in cells:
		row.append(_glyph("0", px, y))
	_glyph(".", dot, y)
	return row


func _glyph(text: String, px: float, y: float) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = FONT
	l.font_size = 96
	l.outline_size = 0
	l.pixel_size = 0.00078
	l.double_sided = false
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.visibility_range_end = VISIBLE_TO
	l.position = Vector3(_x(px), y, STRIP_Z + PLATE + 0.001)
	add_child(l)
	return l
