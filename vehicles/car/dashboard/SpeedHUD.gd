extends Control
## Small on-screen speedometer in the bottom-right corner, shown only while the
## player sits in the car. Styled like the Fairheaven dashboard cluster: a dark
## glass panel, glowing green 7-segment digits with faint "ghost" segments,
## "km/h" label and an LED-dot tachometer curve that turns red near the limit.
## Near a fuel station an amber pump symbol blinks in a small panel beside it,
## until the car pulls up at a pump. It stays away while the tank is full.
## Drawn entirely in code, no textures.

@export var car: RigidBody3D
@export var radio: Node                       ## Optional: shows the radio station (FM) when on.
@export var use_mph: bool = false             ## false = km/h like the dashboard, true = MPH.
@export var tach_max_rpm: float = 8000.0
@export var hud_size: Vector2 = Vector2(180, 110)
@export var margin: Vector2 = Vector2(24, 20)
@export var fade_time: float = 0.35
@export var station_range: float = 50.0       ## Metres to the nearest pump where the fuel symbol appears.
@export var blink_time: float = 1.0           ## Seconds for one on-off blink.

@export_group("Colours")
@export var green := Color(0.15, 1.0, 0.35)
@export var red := Color(1.0, 0.13, 0.0)
@export var amber := Color(1.0, 0.75, 0.05)
@export var rim := Color(0.35, 0.6, 0.85, 0.45)
@export var panel := Color(0.01, 0.025, 0.02, 0.78)
@export_range(0.0, 1.0) var ghost_level: float = 0.07

const DIGITS := ["abcdef", "bc", "abdeg", "abcdg", "bcfg", "acdfg", "acdefg", "abc", "abcdefg", "abcdfg"]
const SEGS := "abcdefg"
const TACH_COUNT := 24
const TACH_RED_FROM := 18
const SLANT := 0.12
const BADGE := Rect2(-62.0, 58.0, 52.0, 52.0)   ## The fuel symbol's panel, left of the speedometer.

var _alpha := 0.0
var _shown_rpm := 0.0
var _font: Font
var _box: StyleBoxFlat
var _badge_box: StyleBoxFlat
var near_station := false
var _served := false     # Has been at a pump since coming near.
var _badge := 0.0        # Fade of the fuel symbol, 0..1.
var _blink := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	anchor_left = 1.0
	anchor_top = 1.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_left = -hud_size.x - margin.x
	offset_top = -hud_size.y - margin.y
	offset_right = -margin.x
	offset_bottom = -margin.y
	_box = StyleBoxFlat.new()
	_box.bg_color = panel
	_box.border_color = rim
	_box.set_border_width_all(1)
	_box.border_width_top = 2
	_box.set_corner_radius_all(14)
	_box.corner_radius_top_left = 40
	_box.corner_radius_top_right = 40
	_box.anti_aliasing = true
	_badge_box = _box.duplicate()
	_badge_box.border_width_top = 1
	_badge_box.set_corner_radius_all(12)
	modulate.a = 0.0
	visible = false


func _process(delta: float) -> void:
	if car == null or not ("driving" in car):
		visible = false
		return
	var inside: bool = car.driving
	_alpha = move_toward(_alpha, 1.0 if inside else 0.0, delta / fade_time)
	modulate.a = _alpha
	visible = _alpha > 0.001
	if not visible:
		return
	_shown_rpm = lerpf(_shown_rpm, car.engine_rpm, clampf(delta * 12.0, 0.0, 1.0))
	_update_station(delta)
	queue_redraw()


## The fuel door knows every pump of the level.
func _update_station(delta: float) -> void:
	var nearest := INF
	var full := false
	var door := car.get_node_or_null("FuelDoor") as FuelDoor
	if door:
		for p in door.pumps:
			if is_instance_valid(p):
				nearest = minf(nearest, p.distance_to_car())
				full = p.tank_level() > FuelPump.FULL
	# A few metres of slack, so it does not flicker right on the line.
	near_station = nearest <= station_range + (4.0 if near_station else 0.0)
	_served = near_station and (_served or bool(car.get("fuel_locked")))
	var want := near_station and not _served and not full
	_badge = move_toward(_badge, 1.0 if want else 0.0, delta / fade_time)
	_blink = fmod(_blink + delta / blink_time, 1.0) if _badge > 0.0 else 0.0


func _draw() -> void:
	if car == null or not ("ignition_on" in car):
		return
	var on: bool = car.ignition_on
	var lit := 1.0 if on else 0.3   # Dimmed backlight while the ignition is off.
	draw_style_box(_box, Rect2(Vector2.ZERO, hud_size))
	if _badge > 0.0:
		_draw_fuel_symbol()

	# LED-dot tachometer curve over the digits.
	var lit_dots := roundi(clampf(_shown_rpm / tach_max_rpm, 0.0, 1.0) * TACH_COUNT)
	var tc := Vector2(hud_size.x * 0.5, 96.0)
	for i in TACH_COUNT:
		var t := float(i) / float(TACH_COUNT - 1)
		var a := deg_to_rad(lerpf(205.0, 335.0, t))
		var p := tc + Vector2(cos(a) * 78.0, sin(a) * 74.0)
		var col := red if i >= TACH_RED_FROM else green
		if i < lit_dots and on:
			draw_circle(p, 3.6, Color(col, 0.25 * lit))
			draw_circle(p, 2.0, Color(col, lit))
		else:
			draw_circle(p, 2.0, Color(col, ghost_level))

	# Speed: three 7-segment digits.
	var speed: float = absf(car.forward_speed()) * (2.23694 if use_mph else 3.6)
	var text := str(clampi(roundi(speed), 0, 999)).lpad(3, " ")
	var dw := 22.0
	var dh := 40.0
	var x0 := 38.0
	for i in 3:
		_draw_digit(Vector2(x0 + i * (dw + 7.0), 44.0), dw, dh, text[i], green, lit)

	# Unit label next to the digits, like on the cluster.
	_draw_label("mph" if use_mph else "km/h", Vector2(x0 + 3 * (dw + 7.0) + 2.0, 84.0), 12, Color(green, 0.85 * lit))

	# Gear, small, bottom-left.
	var gear: int = car.gear
	var gear_text := "N" if not on else ("R" if gear < 0 else str(gear))
	_draw_label(gear_text, Vector2(14.0, 100.0), 14, Color(red if gear < 0 and on else green, 0.9 * lit))

	# Radio station, small, bottom-right.
	if radio and radio.is_playing():
		var fm := "FM %.1f" % radio.frequency()
		var w := _font.get_string_size(fm, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		_draw_label(fm, Vector2(hud_size.x - 14.0 - w, 100.0), 11, Color(green, 0.85))


## The pump symbol of a dashboard's fuel light: cabinet with a window, hose and nozzle.
func _draw_fuel_symbol() -> void:
	_badge_box.bg_color = Color(panel, panel.a * _badge)
	_badge_box.border_color = Color(rim, rim.a * _badge)
	draw_style_box(_badge_box, BADGE)
	var bright := smoothstep(-0.25, 0.25, sin(TAU * _blink))
	var col := Color(amber, lerpf(ghost_level * 1.5, 1.0, bright) * _badge)
	var o := BADGE.position + Vector2(11.0, 10.0)
	# Cabinet around its window, in pieces that do not overlap, then the foot.
	for r: Rect2 in [Rect2(3, 0, 17, 3), Rect2(3, 3, 3, 9), Rect2(17, 3, 3, 9), Rect2(3, 12, 17, 16), Rect2(0, 28, 23, 4)]:
		draw_rect(Rect2(o + r.position, r.size), col)
	var hose := PackedVector2Array()
	for p: Vector2 in [Vector2(20, 13), Vector2(22.5, 13.5), Vector2(23.5, 15.5), Vector2(23.5, 24), Vector2(24.5, 27), Vector2(27, 28), Vector2(29.5, 27), Vector2(30.3, 24), Vector2(28.5, 13), Vector2(30, 9.5), Vector2(28.5, 7), Vector2(23, 2.5)]:
		hose.append(o + p)
	draw_polyline(hose, col, 2.2, true)


## One 7-segment digit with its top-left at `o`. Unlit segments stay as faint ghosts.
func _draw_digit(o: Vector2, w: float, h: float, ch: String, col: Color, lit: float) -> void:
	var on_segs := ""
	if ch.is_valid_int():
		on_segs = DIGITS[int(ch)]
	var th := 4.0         # Segment thickness.
	var g := 1.0          # Gap at the joints.
	var hh := h * 0.5
	# Each segment: start, end, horizontal?
	var segs := {
		"a": [Vector2(0, 0), Vector2(w, 0)],
		"g": [Vector2(0, hh), Vector2(w, hh)],
		"d": [Vector2(0, h), Vector2(w, h)],
		"f": [Vector2(0, 0), Vector2(0, hh)],
		"b": [Vector2(w, 0), Vector2(w, hh)],
		"e": [Vector2(0, hh), Vector2(0, h)],
		"c": [Vector2(w, hh), Vector2(w, h)],
	}
	for s in SEGS:
		var p0: Vector2 = segs[s][0]
		var p1: Vector2 = segs[s][1]
		var along := (p1 - p0).normalized()
		var across := Vector2(-along.y, along.x) * th * 0.5
		var a := p0 + along * (g + th * 0.5)
		var b := p1 - along * (g + th * 0.5)
		var pts := PackedVector2Array([
			a - along * th * 0.5, a + across, b + across,
			b + along * th * 0.5, b - across, a - across,
		])
		for k in pts.size():
			var q := pts[k]
			pts[k] = o + Vector2(q.x + (h - q.y) * SLANT, q.y)
		if on_segs.contains(s):
			var glow := pts.duplicate()
			glow.append(pts[0])
			draw_polyline(glow, Color(col, 0.22 * lit), 4.0, true)
			draw_colored_polygon(pts, Color(col, lit))
		else:
			draw_colored_polygon(pts, Color(col, ghost_level))


func _draw_label(text: String, pos: Vector2, size: int, col: Color) -> void:
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
