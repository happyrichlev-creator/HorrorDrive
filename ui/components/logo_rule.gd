@tool
extends Control
## Double rule under the logo: thin ivory line with a short amber run on the right.


func _draw() -> void:
	var ivory := Color(0.87, 0.83, 0.74, 0.75)
	var amber := Color(0.83, 0.60, 0.27, 0.9)
	var w := size.x
	draw_line(Vector2(0, 1), Vector2(w * 0.72, 1), ivory, 1.5)
	draw_line(Vector2(w * 0.72, 1), Vector2(w, 1), amber, 1.5)
	draw_line(Vector2(w * 0.04, 5), Vector2(w * 0.96, 5), Color(ivory, 0.35), 1.0)
