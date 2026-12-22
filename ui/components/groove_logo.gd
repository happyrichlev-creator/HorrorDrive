@tool
extends VBoxContainer
## GROOVE 96 wordmark: worn ivory "GROOVE" + amber "96", with the double rule underneath.

@export var font_size := 118:
	set(v):
		font_size = v
		if is_node_ready():
			_apply()


func _ready() -> void:
	_apply()


func _apply() -> void:
	for l in [$Word/Groove, $Word/Num]:
		(l as Label).add_theme_font_size_override("font_size", font_size)
	$Rule.custom_minimum_size.y = maxf(6.0, font_size * 0.07)
	$Rule.queue_redraw()
