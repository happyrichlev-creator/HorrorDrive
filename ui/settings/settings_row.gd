class_name SettingsRow
extends Button
## One line of the settings list: name on the left, a value control on the right.
## The whole row takes keyboard focus; Left/Right change the value, Enter activates
## (toggles, starts key capture). Kinds: "option", "slider", "key", "info".

signal value_changed(row: SettingsRow, value)
signal capture_requested(row: SettingsRow)

var kind := "option"
var key := ""             # setting key or action name
var options: Array = []   # [[value, label], ...] for "option"
var value
var min_v := 0.0
var max_v := 1.0
var step := 0.05
var fmt := Callable()     # slider value -> text
var warn := false:
	set(v):
		warn = v
		_refresh()

var _name: Label
var _val: Label
var _slider: HSlider
var _left: Button
var _right: Button
var _hl := 0.0


func setup(p_kind: String, label: String, p_key: String) -> SettingsRow:
	kind = p_kind
	key = p_key
	text = ""
	flat = true
	focus_mode = Control.FOCUS_ALL if kind != "info" else Control.FOCUS_NONE
	custom_minimum_size = Vector2(0, 32)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := HBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 2
	box.offset_right = -2
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	_name = Label.new()
	_name.text = label
	_name.theme_type_variation = &"BodyLabel"
	_name.add_theme_font_size_override("font_size", 15)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(_name)
	if kind == "option":
		_left = _arrow("‹", -1)
		box.add_child(_left)
	if kind == "slider":
		_slider = HSlider.new()
		_slider.custom_minimum_size = Vector2(170, 0)
		_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_slider.focus_mode = Control.FOCUS_NONE
		_slider.min_value = min_v
		_slider.max_value = max_v
		_slider.step = 0.0
		_slider.value_changed.connect(func(v): _set_value(snappedf(v, step), true))
		box.add_child(_slider)
	_val = Label.new()
	_val.custom_minimum_size = Vector2(150 if kind != "slider" else 56, 0)
	_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if kind != "slider" else HORIZONTAL_ALIGNMENT_RIGHT
	_val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_val.theme_type_variation = &"BodyLabel"
	_val.add_theme_font_size_override("font_size", 15)
	box.add_child(_val)
	if kind == "option":
		_right = _arrow("›", 1)
		box.add_child(_right)
	if kind == "key":
		_val.theme_type_variation = &"KeyLabel"
		_val.add_theme_font_size_override("font_size", 13)
		_val.custom_minimum_size = Vector2(110, 22)
	mouse_entered.connect(func(): if focus_mode != Control.FOCUS_NONE: grab_focus())
	focus_entered.connect(func(): _focus(true))
	focus_exited.connect(func(): _focus(false))
	pressed.connect(_on_pressed)
	return self


func set_range(a: float, b: float, s: float, f: Callable) -> SettingsRow:
	min_v = a
	max_v = b
	step = s
	fmt = f
	if _slider:
		_slider.min_value = a
		_slider.max_value = b
	return self


func _arrow(t: String, dir: int) -> Button:
	var b := Button.new()
	b.text = t
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(22, 0)
	b.add_theme_font_override("font", preload("res://ui/fonts/groove_serif.tres"))
	b.add_theme_font_size_override("font_size", 22)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.pressed.connect(func():
		grab_focus()
		step_value(dir))
	return b


## Show a value without emitting (used when (re)loading the screen).
func show_value(v) -> void:
	value = v
	if _slider:
		_slider.set_value_no_signal(float(v))
	_refresh()


func _set_value(v, emit := true) -> void:
	if v == value:
		return
	value = v
	if _slider:
		_slider.set_value_no_signal(float(v))
	_refresh()
	if emit:
		value_changed.emit(self, v)


func step_value(dir: int) -> void:
	match kind:
		"option":
			if options.is_empty():
				return
			var i := 0
			for j in options.size():
				if options[j][0] == value:
					i = j
			i = clampi(i + dir, 0, options.size() - 1)
			if options[i][0] != value:
				UiAudio.play("hover", -6.0)
			_set_value(options[i][0])
		"slider":
			var nv := clampf(snappedf(float(value) + step * dir, step), min_v, max_v)
			if nv != value:
				UiAudio.play("hover", -10.0)
			_set_value(nv)


func _on_pressed() -> void:
	match kind:
		"option":
			if not options.is_empty():
				UiAudio.play("hover", -6.0)
				_set_value(options[(_index() + 1) % options.size()][0])
		"key":
			UiAudio.play("confirm", -4.0)
			capture_requested.emit(self)


func _index() -> int:
	for j in options.size():
		if options[j][0] == value:
			return j
	return 0


func _gui_input(event: InputEvent) -> void:
	if kind in ["option", "slider"]:
		if event.is_action_pressed("ui_left", true):
			step_value(-1)
			accept_event()
		elif event.is_action_pressed("ui_right", true):
			step_value(1)
			accept_event()


func _refresh() -> void:
	if _val == null:
		return
	match kind:
		"option":
			_val.text = "—"
			for o in options:
				if o[0] == value:
					_val.text = o[1]
			if _left:
				_left.modulate.a = 0.25 if _index() == 0 and options.size() > 2 else 1.0
				_right.modulate.a = 0.25 if _index() == options.size() - 1 and options.size() > 2 else 1.0
		"slider":
			_val.text = fmt.call(value) if fmt.is_valid() else str(value)
		"key":
			_val.text = Settings.key_name(int(value)) if value is int else str(value)
		"info":
			_val.text = str(value)
	var amber := Color(0.83, 0.60, 0.27)
	var ivory := Color(0.87, 0.83, 0.74)
	_name.add_theme_color_override("font_color", amber if _hl > 0.5 else Color(ivory, 0.9))
	_val.add_theme_color_override("font_color", Color(0.85, 0.35, 0.25) if warn else (amber if _hl > 0.5 else ivory))
	queue_redraw()


func _focus(on: bool) -> void:
	_hl = 1.0 if on else 0.0
	if on:
		UiAudio.play("hover", -8.0)
	_refresh()


func _draw() -> void:
	var line := Color(0.87, 0.83, 0.74, 0.16)
	draw_line(Vector2(0, size.y - 1), Vector2(size.x, size.y - 1), line, 1.0)
	if _hl > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.83, 0.60, 0.27, 0.06))
		draw_rect(Rect2(-6, 6, 2, size.y - 12), Color(0.83, 0.60, 0.27, 0.9))
