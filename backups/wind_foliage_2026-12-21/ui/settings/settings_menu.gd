extends Control
## Settings screen (main menu and pause). Edits a pending copy of Settings; APPLY saves
## and applies it, RESET DEFAULTS restores the current tab, BACK asks before discarding.

signal closed

const TABS := ["GAMEPLAY", "GRAPHICS", "AUDIO", "CONTROLS"]
const ON_OFF := [[true, "On"], [false, "Off"]]
const LEVELS3 := [["low", "Low"], ["medium", "Medium"], ["high", "High"]]

@onready var tabs_box: VBoxContainer = %Tabs
@onready var rows_box: VBoxContainer = %Rows
@onready var scroll: ScrollContainer = %Scroll
@onready var status: Label = %Status
@onready var btn_apply: Button = %Apply
@onready var btn_reset: Button = %Reset
@onready var btn_back: Button = %Back
@onready var capture: Label = %Capture
@onready var dialog: GrooveConfirmDialog = %ConfirmDialog

var pending := {}
var pending_keys := {}
var tab := 0
var _tab_buttons: Array[Button] = []
var _rows: Array[SettingsRow] = []
var _capturing: SettingsRow
var _pending_action := ""


func _ready() -> void:
	hide()
	for i in TABS.size():
		var b := Button.new()
		b.text = TABS[i]
		b.theme_type_variation = &"PauseButton"
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 36)
		b.focus_entered.connect(_select_tab.bind(i))
		b.mouse_entered.connect(b.grab_focus)
		b.pressed.connect(_enter_rows)
		tabs_box.add_child(b)
		_tab_buttons.append(b)
	btn_apply.pressed.connect(_apply)
	btn_reset.pressed.connect(_ask_reset)
	btn_back.pressed.connect(back)
	for b in [btn_apply, btn_reset, btn_back]:
		b.mouse_entered.connect(b.grab_focus)
		b.focus_entered.connect(func(): UiAudio.play("hover", -6.0))
	dialog.confirmed.connect(_on_confirmed)
	dialog.cancelled.connect(func(): _pending_action = "")


func open() -> void:
	pending = Settings.values.duplicate(true)
	pending_keys = Settings.bindings.duplicate()
	status.text = ""
	show()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)
	UiAudio.play("open", -8.0)
	_build(tab)
	GrooveMenuButton.mute_hover(200)
	_tab_buttons[tab].grab_focus()


func is_dirty() -> bool:
	return pending != Settings.values or pending_keys != Settings.bindings


func back() -> void:
	if dialog.visible or _capturing:
		return
	if is_dirty():
		_pending_action = "discard"
		dialog.open("UNSAVED CHANGES", "Leave without applying your changes?", "DISCARD", "CANCEL")
		return
	_close()


func _close() -> void:
	UiAudio.play("back")
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.15)
	await tw.finished
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and not dialog.visible and _capturing == null and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back()


func _input(event: InputEvent) -> void:
	if _capturing == null or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()
	var row := _capturing
	_capturing = null
	capture.hide()
	if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
		UiAudio.play("back")
	else:
		var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		pending_keys[row.key] = code
		UiAudio.play("confirm", -4.0)
	_refresh_keys()
	row.grab_focus()


# ------------------------------------------------------------------ tabs / rows
func _select_tab(i: int) -> void:
	UiAudio.play("hover", -6.0)
	if i != tab or _rows.is_empty():
		tab = i
		_build(i)
	for j in _tab_buttons.size():
		var b := _tab_buttons[j]
		if j == i:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.83, 0.60, 0.27, 0.22)
			sb.border_color = Color(0.83, 0.60, 0.27, 0.9)
			sb.border_width_left = 3
			sb.content_margin_left = 16
			for st in ["normal", "hover", "focus", "pressed"]:
				b.add_theme_stylebox_override(st, sb)
			b.add_theme_color_override("font_color", Color(0.95, 0.88, 0.72))
		else:
			var e := StyleBoxEmpty.new()
			e.content_margin_left = 16
			for st in ["normal", "hover", "focus", "pressed"]:
				b.add_theme_stylebox_override(st, e)
			b.remove_theme_color_override("font_color")


func _enter_rows() -> void:
	for r in _rows:
		if r.focus_mode != Control.FOCUS_NONE:
			r.grab_focus()
			return


func _build(i: int) -> void:
	for c in rows_box.get_children():
		c.queue_free()
	_rows.clear()
	match TABS[i]:
		"GAMEPLAY": _build_gameplay()
		"GRAPHICS": _build_graphics()
		"AUDIO": _build_audio()
		"CONTROLS": _build_controls()
	_link_focus()
	scroll.scroll_vertical = 0


func _link_focus() -> void:
	var focusable: Array[SettingsRow] = []
	for r in _rows:
		if r.focus_mode != Control.FOCUS_NONE:
			focusable.append(r)
	var tb := _tab_buttons[tab]
	tb.focus_neighbor_right = tb.get_path_to(focusable[0]) if not focusable.is_empty() else NodePath()
	if focusable.is_empty():
		return
	focusable[0].focus_neighbor_top = focusable[0].get_path_to(tb)
	var last := focusable[-1]
	last.focus_neighbor_bottom = last.get_path_to(btn_apply)
	for b in [btn_apply, btn_reset, btn_back]:
		b.focus_neighbor_top = b.get_path_to(last)


func _header(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = &"AccentLabel"
	l.custom_minimum_size = Vector2(0, 30)
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	rows_box.add_child(l)


func _row(kind: String, label: String, section: String, key: String) -> SettingsRow:
	var r := SettingsRow.new()
	rows_box.add_child(r)
	r.setup(kind, label, key)
	r.set_meta("section", section)
	if section != "" and pending.has(section):
		r.show_value(pending[section][key])
	r.value_changed.connect(_on_row_changed)
	_rows.append(r)
	return r


func _option(label: String, section: String, key: String, opts: Array) -> SettingsRow:
	var r := SettingsRow.new()
	r.options = opts
	rows_box.add_child(r)
	r.setup("option", label, key)
	r.set_meta("section", section)
	r.show_value(pending[section][key])
	r.value_changed.connect(_on_row_changed)
	_rows.append(r)
	return r


func _slider(label: String, section: String, key: String, a: float, b: float, s: float, f: Callable) -> SettingsRow:
	var r := SettingsRow.new()
	rows_box.add_child(r)
	r.setup("slider", label, key)
	r.set_range(a, b, s, f)
	r.set_meta("section", section)
	r.show_value(float(pending[section][key]))
	r.value_changed.connect(_on_row_changed)
	_rows.append(r)
	return r


static func _pct(v) -> String:
	return "%d%%" % roundi(float(v) * 100.0)


func _build_gameplay() -> void:
	_slider("Field of View", "gameplay", "fov", 60, 110, 1, func(v): return "%d°" % roundi(v))
	_slider("Mouse Sensitivity", "gameplay", "mouse_sensitivity", 0.2, 3.0, 0.05, func(v): return "%.2f" % v)
	_slider("Head Bob", "gameplay", "head_bob", 0.0, 1.5, 0.05, _pct)
	_option("Subtitles", "gameplay", "subtitles", ON_OFF)
	_option("Control Hints", "gameplay", "hints", [["first", "First Time"], ["always", "Always"], ["off", "Off"]])
	_slider("VHS Effect", "gameplay", "vhs", 0.0, 1.0, 0.05, func(v): return "Off" if v <= 0.001 else _pct(v))


func _resolutions() -> Array:
	var screen := DisplayServer.screen_get_size()
	var list := []
	for r in [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
			Vector2i(2560, 1440), Vector2i(3840, 2160)]:
		if r.x <= screen.x and r.y <= screen.y:
			list.append(r)
	if not list.has(screen):
		list.append(screen)
	var cur := Settings.parse_res(pending.graphics.resolution)
	if not list.has(cur):
		list.append(cur)
	list.sort_custom(func(a, b): return a.x * a.y < b.x * b.y)
	var out := []
	for r in list:
		out.append(["%dx%d" % [r.x, r.y], "%d × %d" % [r.x, r.y]])
	return out


func _build_graphics() -> void:
	_header("DISPLAY")
	_option("Display Mode", "graphics", "display_mode",
		[["fullscreen", "Fullscreen"], ["borderless", "Borderless"], ["windowed", "Windowed"]])
	_option("Resolution", "graphics", "resolution", _resolutions())
	_option("VSync", "graphics", "vsync", ON_OFF)
	_option("Frame Limit", "graphics", "fps_limit",
		[[30, "30 FPS"], [60, "60 FPS"], [120, "120 FPS"], [144, "144 FPS"], [0, "Unlimited"]])
	_header("QUALITY")
	_option("Quality Preset", "graphics", "preset",
		[["low", "Low"], ["medium", "Medium"], ["high", "High"], ["ultra", "Ultra"], ["custom", "Custom"]])
	_slider("Render Scale", "graphics", "render_scale", 0.5, 1.0, 0.05, _pct)
	_option("Shadow Quality", "graphics", "shadows", [["off", "Off"]] + LEVELS3)
	_option("Texture Quality", "graphics", "textures", LEVELS3)
	_option("Vegetation Quality", "graphics", "vegetation_quality", LEVELS3)
	_slider("Vegetation Draw Distance", "graphics", "vegetation_distance", 0.5, 1.5, 0.05, _pct)
	_option("LOD Distance", "graphics", "lod",
		[["low", "Near"], ["medium", "Medium"], ["high", "Far"], ["ultra", "Very Far"]])
	_option("Ambient Occlusion", "graphics", "ssao", ON_OFF)
	_option("Anti-Aliasing", "graphics", "aa",
		[["off", "Off"], ["fxaa", "FXAA"], ["taa", "TAA"], ["msaa2", "MSAA 2x"], ["msaa4", "MSAA 4x"]])


func _build_audio() -> void:
	for k in [["Master Volume", "master"], ["Music", "music"], ["Ambience", "ambient"],
			["Sound Effects", "sfx"], ["Dialogue", "dialogue"], ["Car Radio", "radio"]]:
		_slider(k[0], "audio", k[1], 0.0, 1.0, 0.05, _pct)


func _build_controls() -> void:
	_header("GENERAL")
	for f in Settings.FIXED:
		var r := _row("info", f[0], "", "")
		r.show_value(f[1])
	var ctx_title := {"foot": "ON FOOT", "both": "ON FOOT", "car": "VEHICLE"}
	var last := ""
	for a in Settings.ACTIONS:
		var t: String = ctx_title[a[2]]
		if t != last:
			_header(t)
			last = t
		var r := _row("key", a[1], "", a[0])
		r.show_value(pending_keys[a[0]])
		r.capture_requested.connect(_start_capture)
	_refresh_keys()


func _start_capture(row: SettingsRow) -> void:
	_capturing = row
	capture.text = "PRESS A KEY FOR\n%s\n\nESC TO CANCEL" % row._name.text.to_upper()
	capture.show()


func _refresh_keys() -> void:
	var bad := {}
	for pair in Settings.find_conflicts(pending_keys):
		bad[pair[0]] = true
		bad[pair[1]] = true
	for r in _rows:
		if r.kind == "key":
			r.show_value(pending_keys[r.key])
			r.warn = bad.has(r.key)
	if not bad.is_empty():
		status.text = "CONFLICTING KEYS: EACH KEY CAN DO ONE THING AT A TIME"
	elif status.text.begins_with("CONFLICTING"):
		status.text = ""


# ------------------------------------------------------------------ changes
func _on_row_changed(row: SettingsRow, v) -> void:
	var section: String = row.get_meta("section")
	if section == "":
		return
	pending[section][row.key] = v
	status.text = ""
	if section == "graphics":
		if row.key == "preset" and v != "custom":
			for k in Settings.PRESET_KEYS:
				pending.graphics[k] = Settings.PRESETS[v][k]
			_refresh_values()
		elif row.key in Settings.PRESET_KEYS:
			var match_name := "custom"
			for p in Settings.PRESETS:
				var same := true
				for k in Settings.PRESET_KEYS:
					if not _same(pending.graphics[k], Settings.PRESETS[p][k]):
						same = false
				if same:
					match_name = p
			pending.graphics.preset = match_name
			_refresh_values()


static func _same(a, b) -> bool:
	if a is float or b is float:
		return (a is float or a is int) and (b is float or b is int) and is_equal_approx(float(a), float(b))
	return a == b


func _refresh_values() -> void:
	for r in _rows:
		var s: String = r.get_meta("section")
		if s != "" and pending.has(s) and pending[s].has(r.key):
			r.show_value(pending[s][r.key])


func _apply() -> void:
	if not Settings.find_conflicts(pending_keys).is_empty():
		UiAudio.play("back")
		status.text = "RESOLVE CONFLICTING KEYS BEFORE APPLYING"
		return
	Settings.commit(pending, pending_keys)
	pending = Settings.values.duplicate(true)
	pending_keys = Settings.bindings.duplicate()
	status.text = "SETTINGS APPLIED"


func _ask_reset() -> void:
	_pending_action = "reset"
	dialog.open("RESET DEFAULTS", "Restore the default %s settings? Press Apply afterwards to keep them." % TABS[tab].to_lower(),
		"RESET", "CANCEL")


func _on_confirmed() -> void:
	var a := _pending_action
	_pending_action = ""
	match a:
		"discard":
			_close()
		"reset":
			var d := Settings.defaults()
			match TABS[tab]:
				"GAMEPLAY": pending.gameplay = d.gameplay
				"GRAPHICS": pending.graphics = d.graphics
				"AUDIO": pending.audio = d.audio
				"CONTROLS": pending_keys = Settings.default_bindings()
			_build(tab)
			status.text = "DEFAULTS RESTORED. PRESS APPLY TO KEEP THEM"
