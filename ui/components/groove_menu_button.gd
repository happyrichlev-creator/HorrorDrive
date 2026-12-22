@tool
class_name GrooveMenuButton
extends Button
## Main-menu style entry: ivory caps, thin rule underneath, amber bar + slight slide
## when hovered or focused. Mouse hover moves keyboard focus so both stay in sync.

@export var show_rule := true
@export var slide := 6.0
## Amber ▶ to the left (pause menu) instead of the vertical bar (main menu).
@export var triangle_marker := false

var _hl := 0.0
var _tw: Tween
static var _muted_until_ms := 0


## Suppress hover ticks briefly (e.g. when a menu grabs initial focus).
static func mute_hover(ms := 150) -> void:
	_muted_until_ms = Time.get_ticks_msec() + ms


func _ready() -> void:
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if Engine.is_editor_hint():
		return
	mouse_entered.connect(func(): if not disabled: grab_focus())
	focus_entered.connect(_on_focus.bind(true))
	focus_exited.connect(_on_focus.bind(false))
	pressed.connect(func(): UiAudio.play("confirm"))


func _on_focus(on: bool) -> void:
	if on and Time.get_ticks_msec() > _muted_until_ms:
		UiAudio.play("hover", -4.0)
	if _tw:
		_tw.kill()
	_tw = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tw.tween_method(_set_hl, _hl, 1.0 if on else 0.0, 0.18)


func _set_hl(v: float) -> void:
	_hl = v
	var s := slide * v
	add_theme_constant_override("h_separation", 0)
	add_theme_stylebox_override("normal", _pad(s))
	add_theme_stylebox_override("hover", _pad(s))
	add_theme_stylebox_override("focus", _pad(s))
	add_theme_stylebox_override("pressed", _pad(s))
	queue_redraw()


func _pad(left: float) -> StyleBoxEmpty:
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = left
	return sb


func _draw() -> void:
	var amber := get_theme_color("amber", "Groove")
	var line := get_theme_color("line", "Groove")
	if show_rule:
		var y := size.y - 1.0
		draw_line(Vector2(slide, y), Vector2(size.x, y), line, 1.0)
		if _hl > 0.0:
			draw_line(Vector2(slide, y), Vector2(slide + (size.x - slide) * _hl * 0.35, y), Color(amber, 0.5 * _hl), 1.0)
	if _hl > 0.0:
		var h := size.y * 0.62
		var cy := size.y * 0.5 - 1.0
		if triangle_marker:
			var s := h * 0.5
			var x := -22.0 + 4.0 * _hl
			draw_colored_polygon(PackedVector2Array([Vector2(x, cy - s * 0.5), Vector2(x + s * 0.85, cy), Vector2(x, cy + s * 0.5)]), Color(amber, _hl))
		else:
			draw_rect(Rect2(-8.0, cy - h * 0.5, 3.0, h), Color(amber, _hl))
