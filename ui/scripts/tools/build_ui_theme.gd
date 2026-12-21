extends SceneTree
## Regenerates the shared GROOVE 96 UI theme, font resources and UI sounds.
## Run: godot --headless --path <project> -s res://ui/scripts/tools/build_ui_theme.gd

const IVORY := Color(0.87, 0.83, 0.74)
const IVORY_DIM := Color(0.87, 0.83, 0.74, 0.72)
const AMBER := Color(0.83, 0.60, 0.27)
const DISABLED := Color(0.87, 0.83, 0.74, 0.3)
const PANEL_BG := Color(0.035, 0.032, 0.03, 0.94)
const LINE := Color(0.87, 0.83, 0.74, 0.22)


func _initialize() -> void:
	var fonts := _build_fonts()
	_save(_build_theme(fonts), "res://ui/themes/groove_theme.tres")
	_build_sounds()
	print("UI theme built")
	quit()


func _tag(s: String) -> int:
	return TextServerManager.get_primary_interface().name_to_tag(s)


func _sys(names: PackedStringArray, weight: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = names
	f.font_weight = weight
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.hinting = TextServer.HINTING_LIGHT
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	f.oversampling = 0.0
	return f


func _var(base: Font, width: int, weight: int, spacing: int, skew := 0.0) -> FontVariation:
	var v := FontVariation.new()
	v.base_font = base
	v.variation_opentype = {_tag("wdth"): width, _tag("wght"): weight}
	v.spacing_glyph = spacing
	if skew != 0.0:
		v.variation_transform = Transform2D(Vector2(1, 0), Vector2(skew, 1), Vector2.ZERO)
	return v


func _build_fonts() -> Dictionary:
	# Bahnschrift is a variable DIN-style face that ships with Windows 10/11; it gives the
	# condensed, letter-spaced look of the reference. Fallbacks keep other systems readable.
	var sans := _sys(PackedStringArray(["Bahnschrift", "DIN Condensed", "Arial Narrow", "sans-serif"]), 400)
	var serif := _sys(PackedStringArray(["Georgia", "Cambria", "serif"]), 400)
	var out := {
		"sans": _var(sans, 85, 350, 1),
		"menu": _var(sans, 78, 400, 4),
		"logo": _var(sans, 75, 700, 2, -0.16),
		"caps": _var(sans, 80, 350, 6),
		"serif": _var(serif, 100, 400, 1),
		"serif_caps": _var(serif, 100, 400, 5),
	}
	for k in out:
		_save(out[k], "res://ui/fonts/groove_%s.tres" % k)
		out[k] = load("res://ui/fonts/groove_%s.tres" % k)
	return out


func _flat(bg: Color, border := Color(0, 0, 0, 0), bw := 0, pad := Vector4(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(0)
	s.anti_aliasing = false
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	return s


func _build_theme(f: Dictionary) -> Theme:
	var t := Theme.new()
	t.default_font = f.sans
	t.default_font_size = 16
	var empty := StyleBoxEmpty.new()

	# Base Button: rectangular, transparent, ivory text, amber on hover/focus.
	for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		t.set_stylebox(st, "Button", empty)
	t.set_color("font_color", "Button", IVORY)
	t.set_color("font_hover_color", "Button", AMBER)
	t.set_color("font_focus_color", "Button", AMBER)
	t.set_color("font_pressed_color", "Button", AMBER.lightened(0.15))
	t.set_color("font_hover_pressed_color", "Button", AMBER.lightened(0.15))
	t.set_color("font_disabled_color", "Button", DISABLED)
	t.set_font("font", "Button", f.caps)
	t.set_font_size("font_size", "Button", 14)

	# Main menu entries (big, condensed, letter-spaced).
	t.set_type_variation("MainMenuButton", "Button")
	t.set_font("font", "MainMenuButton", f.menu)
	t.set_font_size("font_size", "MainMenuButton", 20)

	# Pause menu entries (typewriter-like serif caps, as in the pause reference).
	t.set_type_variation("PauseButton", "Button")
	t.set_font("font", "PauseButton", f.serif_caps)
	t.set_font_size("font_size", "PauseButton", 18)
	t.set_type_variation("SerifTitleLabel", "Label")
	t.set_font("font", "SerifTitleLabel", f.serif_caps)
	t.set_font_size("font_size", "SerifTitleLabel", 20)

	# Boxed buttons for dialogs (Apply / Confirm / Cancel).
	t.set_type_variation("BoxButton", "Button")
	t.set_stylebox("normal", "BoxButton", _flat(Color(0, 0, 0, 0.25), LINE, 1, Vector4(22, 7, 22, 7)))
	t.set_stylebox("hover", "BoxButton", _flat(Color(AMBER, 0.08), AMBER, 1, Vector4(22, 7, 22, 7)))
	t.set_stylebox("focus", "BoxButton", _flat(Color(AMBER, 0.08), AMBER, 1, Vector4(22, 7, 22, 7)))
	t.set_stylebox("pressed", "BoxButton", _flat(Color(AMBER, 0.16), AMBER, 1, Vector4(22, 7, 22, 7)))
	t.set_stylebox("disabled", "BoxButton", _flat(Color(0, 0, 0, 0.2), Color(LINE, 0.1), 1, Vector4(22, 7, 22, 7)))
	t.set_font_size("font_size", "BoxButton", 13)

	# Labels.
	t.set_color("font_color", "Label", IVORY)
	t.set_font("font", "Label", f.sans)
	t.set_font_size("font_size", "Label", 15)
	t.set_type_variation("TitleLabel", "Label")
	t.set_font("font", "TitleLabel", f.caps)
	t.set_font_size("font_size", "TitleLabel", 20)
	t.set_type_variation("HintLabel", "Label")
	t.set_font("font", "HintLabel", f.caps)
	t.set_font_size("font_size", "HintLabel", 11)
	t.set_color("font_color", "HintLabel", IVORY_DIM)
	t.set_type_variation("BodyLabel", "Label")
	t.set_font("font", "BodyLabel", f.serif)
	t.set_font_size("font_size", "BodyLabel", 14)
	t.set_color("font_color", "BodyLabel", Color(IVORY, 0.85))
	t.set_type_variation("AccentLabel", "Label")
	t.set_font("font", "AccentLabel", f.caps)
	t.set_font_size("font_size", "AccentLabel", 11)
	t.set_color("font_color", "AccentLabel", AMBER)
	t.set_type_variation("KeyLabel", "Label")
	t.set_font("font", "KeyLabel", f.caps)
	t.set_font_size("font_size", "KeyLabel", 11)
	t.set_color("font_color", "KeyLabel", IVORY)
	t.set_stylebox("normal", "KeyLabel", _flat(Color(0, 0, 0, 0.3), Color(IVORY, 0.6), 1, Vector4(5, 1, 3, 1)))

	# Panels.
	t.set_stylebox("panel", "PanelContainer", _flat(PANEL_BG, LINE, 1, Vector4(28, 24, 28, 24)))
	t.set_stylebox("panel", "Panel", _flat(PANEL_BG, LINE, 1))
	t.set_type_variation("ClearPanel", "PanelContainer")
	t.set_stylebox("panel", "ClearPanel", empty)

	# Separators.
	var sep := StyleBoxLine.new()
	sep.color = LINE
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 1)

	# Scroll / text.
	t.set_color("default_color", "RichTextLabel", Color(IVORY, 0.85))
	t.set_font("normal_font", "RichTextLabel", f.serif)
	t.set_font("bold_font", "RichTextLabel", f.caps)
	t.set_font_size("normal_font_size", "RichTextLabel", 14)
	t.set_font_size("bold_font_size", "RichTextLabel", 12)
	var grab := _flat(Color(IVORY, 0.25))
	t.set_stylebox("scroll", "VScrollBar", _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, Vector4(2, 0, 2, 0)))
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", _flat(Color(AMBER, 0.6)))
	t.set_stylebox("grabber_pressed", "VScrollBar", _flat(AMBER))
	t.set_stylebox("focus", "ScrollContainer", empty)
	t.set_stylebox("panel", "ScrollContainer", empty)

	# Sliders: hairline track, amber fill, small rectangular grabber.
	var track := _flat(Color(IVORY, 0.25))
	track.content_margin_top = 1
	track.content_margin_bottom = 1
	t.set_stylebox("slider", "HSlider", track)
	var fill := _flat(Color(AMBER, 0.85))
	fill.content_margin_top = 1
	fill.content_margin_bottom = 1
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _rect_icon(6, 14, AMBER))
	t.set_icon("grabber_highlight", "HSlider", _rect_icon(6, 14, AMBER.lightened(0.2)))
	t.set_icon("grabber_disabled", "HSlider", _rect_icon(6, 14, DISABLED))
	t.set_constant("center_grabber", "HSlider", 1)

	# Shared colours for scripts (read with get_theme_color(name, "Groove")).
	t.set_color("ivory", "Groove", IVORY)
	t.set_color("amber", "Groove", AMBER)
	t.set_color("line", "Groove", LINE)
	t.set_color("disabled", "Groove", DISABLED)
	return t


func _rect_icon(w: int, h: int, c: Color) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- sounds
const RATE := 44100


func _build_sounds() -> void:
	_wav("ui_hover", _tick(0.045, 2400.0, 0.16))
	_wav("ui_confirm", _thunk(0.22, 0.42))
	_wav("ui_back", _thunk(0.16, 0.28, 0.75))
	_wav("ui_open", _swell(0.55, 0.2, true))
	_wav("ui_close", _swell(0.45, 0.17, false))


func _wav(name: String, samples: PackedFloat32Array) -> void:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	w.save_to_wav("res://ui/audio/%s.wav" % name)


# Soft, filtered mechanical tick (like a worn switch).
func _tick(len_s: float, freq: float, amp: float) -> PackedFloat32Array:
	var n := int(len_s * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in n:
		var t := float(i) / RATE
		var env := exp(-t * 90.0)
		var noise := rng.randf_range(-1, 1)
		lp = lerpf(lp, noise, 0.25)
		out[i] = (lp * 0.6 + sin(TAU * freq * t) * 0.4) * env * amp
	return out


# Low muted thunk with a little tape-noise tail.
func _thunk(len_s: float, amp: float, pitch := 1.0) -> PackedFloat32Array:
	var n := int(len_s * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(150.0, 70.0, minf(t * 12.0, 1.0)) * pitch
		var body := sin(TAU * f * t) * exp(-t * 22.0)
		var click := sin(TAU * 1300.0 * pitch * t) * exp(-t * 160.0) * 0.35
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.08)
		out[i] = (body + click + lp * 0.25 * exp(-t * 14.0)) * amp
	return out


# Filtered-noise swell (menu open rises, close falls), with a faint low drone.
func _swell(len_s: float, amp: float, rising: bool) -> PackedFloat32Array:
	var n := int(len_s * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23 if rising else 29
	var lp := 0.0
	for i in n:
		var x := float(i) / n
		var t := float(i) / RATE
		var env := sin(PI * x) * (x if rising else 1.0 - x) * 2.0
		var cutoff := lerpf(0.02, 0.12, x if rising else 1.0 - x)
		lp = lerpf(lp, rng.randf_range(-1, 1), cutoff)
		out[i] = (lp * 1.6 + sin(TAU * 55.0 * t) * 0.25) * env * amp
	return out


func _save(res: Resource, path: String) -> void:
	var err := ResourceSaver.save(res, path)
	if err != OK:
		push_error("Could not save %s (%d)" % [path, err])
