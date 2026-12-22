extends ColorRect
## Analog overlay (grain, flicker, tape band, vignette). Intensity follows
## Settings > Gameplay > VHS Effect through the "vhs_overlay" group.

@export var vignette := 0.85
@export var base_grain := 0.045
@export var base_flicker := 0.018


func _ready() -> void:
	add_to_group(&"vhs_overlay")
	if has_node("/root/Settings"):
		set_intensity(Settings.get_value("gameplay", "vhs"))


func set_intensity(v: float) -> void:
	var m := material as ShaderMaterial
	if m == null:
		return
	var k := v * 2.0   # 0.5 is the designed look
	m.set_shader_parameter("intensity", v)
	m.set_shader_parameter("grain_amount", base_grain * k)
	m.set_shader_parameter("flicker", base_flicker * k)
	m.set_shader_parameter("vignette", vignette)
