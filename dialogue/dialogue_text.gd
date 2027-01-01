extends Control
## The words of a dialogue: a white pixel font on black strips in the lower middle of the screen,
## left-aligned, and under them a small white square with dots that waits for the key.

const FONT := preload("res://dialogue/font/dialogue_pixel.fnt")
const CELL := 9                  ## Height of the font's cell, font pixels. Capitals start in its 2nd row.
const LINE := 10                 ## From line to line.
const WIDTH := 212               ## Widest line, font pixels (about 30 letters).
const TOP := 0.712               ## Of the screen's height.
const PIXEL := 5.0 / 1080.0      ## One font pixel, of the screen's height.
const STRIP_LEAD := 2            ## The strip runs this many letters ahead of the text.
const INK := Color(0.96, 0.95, 0.92)
const STRIP := Color(0.01, 0.008, 0.012, 0.9)

var shown := 0:
	set(v):
		shown = v
		queue_redraw()

var _lines: Array[String] = []
var _starts: Array[int] = []     ## Index of each line's first letter in the whole text.
var _total := 0
var _time := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _width(s: String) -> float:
	return FONT.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, CELL).x


func set_line(text: String) -> void:
	_lines.clear()
	_starts.clear()
	_total = text.length()
	_time = 0.0
	var at := 0
	var row := ""
	for word in text.split(" "):
		if row != "" and _width(row + " " + word) > WIDTH:
			_lines.append(row)
			_starts.append(at)
			at += row.length() + 1
			row = word
		else:
			row = word if row == "" else row + " " + word
	_lines.append(row)
	_starts.append(at)
	shown = 0


func clear() -> void:
	_lines.clear()
	_starts.clear()
	_total = 0
	shown = 0


func _process(delta: float) -> void:
	if not _lines.is_empty():
		_time += delta
		queue_redraw()


func _draw() -> void:
	if _lines.is_empty() or shown == 0:
		return
	# A whole number of screen pixels to each font pixel, whatever the window's size.
	var stretch := get_viewport().get_screen_transform().get_scale().y
	var px := maxf(roundf(size.y * stretch * PIXEL), 1.0) / stretch
	var left := roundf((size.x - WIDTH * px) * 0.5 * stretch) / stretch
	var top := roundf(size.y * TOP * stretch) / stretch
	draw_set_transform(Vector2(left, top), 0.0, Vector2(px, px))
	var rows := 0
	for i in _lines.size():
		var n := clampi(shown - _starts[i], 0, _lines[i].length())
		if n == 0:
			break
		var y := i * LINE
		draw_rect(Rect2(-2, y, _width(_lines[i].left(n + STRIP_LEAD)) + 3, CELL), STRIP)
		draw_string(FONT, Vector2(0, y + FONT.get_ascent(CELL)), _lines[i].left(n), HORIZONTAL_ALIGNMENT_LEFT, -1, CELL, INK)
		rows = i + 1
	var mark := Vector2(0, rows * LINE + 2)
	draw_rect(Rect2(mark - Vector2(2, 1), Vector2(18, 6)), Color(STRIP, 0.45))
	# Steady while the letters come, blinking once it is the player's turn.
	if shown < _total or fmod(_time, 0.9) < 0.55:
		draw_rect(Rect2(mark, Vector2(4, 4)), INK)
	for d in 3:
		if fmod(_time * 2.2, 4.0) > d:
			draw_rect(Rect2(mark + Vector2(7 + d * 3, 3), Vector2(1, 1)), Color(INK, 0.6))
