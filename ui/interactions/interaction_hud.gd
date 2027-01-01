extends CanvasLayer
## Autoload "InteractionHUD": the on-foot crosshair and contextual prompts.
## Every physics frame it casts a short ray from the player's camera. If the first
## thing hit is an available Interactable within its range, a "[KEY] ACTION"
## prompt fades in near the bottom centre, with the key currently bound to the
## action in the InputMap. Pressing it calls Interactable.interact().
## Hidden in menus, while paused, during scene transitions and while driving.

const MAX_RAY := 4.0
const FADE_IN := 0.14
const FADE_OUT := 0.22
const DOT_IDLE := Color(1, 1, 1, 0.55)
const DOT_TARGET := Color(1, 1, 1, 0.95)

var target: Interactable

var _root: Control
var _dot: Control
var _prompt: HBoxContainer
var _key: Label
var _label: Label
var _prompt_tween: Tween
var _shown_text := ""
var _scene: Node
var _player: CharacterBody3D
var _active := false
var _dot_alpha := 0.0
var _dot_focus := 0.0

# First-time walking hints (bottom-left), see Settings > Gameplay > Control Hints.
const FOOT_TUTORIAL := "foot_controls"
const FOOT_DELAY := 1.5      ## On foot this long before the hints appear.
const FOOT_LEARN := 4.0      ## ...and they leave after this much walking,
const FOOT_MAX := 14.0       ## or after this long in any case.
var _foot_box: VBoxContainer
var _side: HBoxContainer          ## A key that works without aiming at anything (restroom.gd).
var _side_owner: Object
var _side_action: StringName
var _foot_keys: Array[Label] = []
var _foot_tutorial := false
var _foot_time := 0.0
var _foot_walked := 0.0
var _foot_alpha := 0.0


func _ready() -> void:
	layer = 35
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.theme = preload("res://ui/themes/groove_theme.tres")
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_dot = Control.new()
	_dot.name = "Crosshair"
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot.anchor_left = 0.5
	_dot.anchor_right = 0.5
	_dot.anchor_top = 0.5
	_dot.anchor_bottom = 0.5
	_dot.offset_left = -4
	_dot.offset_top = -4
	_dot.offset_right = 4
	_dot.offset_bottom = 4
	_dot.draw.connect(_draw_dot)
	_root.add_child(_dot)

	_prompt = HBoxContainer.new()
	_prompt.name = "Prompt"
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.alignment = BoxContainer.ALIGNMENT_CENTER
	_prompt.add_theme_constant_override("separation", 10)
	_prompt.anchor_left = 0.0
	_prompt.anchor_right = 1.0
	_prompt.anchor_top = 0.78
	_prompt.anchor_bottom = 0.78
	_prompt.offset_top = -14
	_prompt.offset_bottom = 14
	_prompt.modulate.a = 0.0
	_root.add_child(_prompt)

	_key = Label.new()
	_key.theme_type_variation = &"KeyLabel"
	_key.add_theme_font_size_override("font_size", 12)
	_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_key.custom_minimum_size = Vector2(22, 22)
	_prompt.add_child(_key)

	_label = Label.new()
	_label.theme_type_variation = &"HintLabel"
	_label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", Color(0.87, 0.83, 0.74, 0.8))
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt.add_child(_label)

	_foot_box = VBoxContainer.new()
	_foot_box.name = "FootHints"
	_foot_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_foot_box.add_theme_constant_override("separation", 4)
	_foot_box.anchor_top = 1.0
	_foot_box.anchor_bottom = 1.0
	_foot_box.offset_left = 44
	_foot_box.offset_right = 420
	_foot_box.offset_top = -44
	_foot_box.offset_bottom = -44
	_foot_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_foot_box.modulate.a = 0.0
	_foot_box.visible = false
	_root.add_child(_foot_box)
	_foot_row([&"move_forward", &"move_left", &"move_back", &"move_right"], "MOVE")
	_foot_row([&"sprint"], "RUN")
	_foot_row([&"interact"], "INTERACT")
	_foot_row([&""], "PAUSE")   # ESC is fixed, not in the remappable list.


## Shows "[KEY] TEXT" under the prompt for a key that needs no target; an empty text takes it away.
func set_side_hint(who: Object, action: StringName, text: String) -> void:
	if text.is_empty():
		if who == _side_owner:
			_side_owner = null
		return
	if _side == null:
		_side = HBoxContainer.new()
		_side.name = "SideHint"
		_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_side.alignment = BoxContainer.ALIGNMENT_CENTER
		_side.add_theme_constant_override("separation", 10)
		_side.anchor_right = 1.0
		_side.anchor_top = 0.84
		_side.anchor_bottom = 0.84
		_side.offset_top = -14
		_side.offset_bottom = 14
		_side.modulate.a = 0.0
		_side.add_child(_key.duplicate())
		_side.add_child(_label.duplicate())
		(_side.get_child(0) as Label).visible = true
		(_side.get_child(1) as Label).add_theme_color_override("font_color", Color(0.87, 0.83, 0.74, 0.8))
		_root.add_child(_side)
	_side_owner = who
	_side_action = action
	(_side.get_child(1) as Label).text = text


func _update_side_hint(delta: float) -> void:
	if _side == null:
		return
	var on := _active and is_instance_valid(_side_owner)
	if on:
		(_side.get_child(0) as Label).text = KeyGlyphs.for_action(_side_action)
	_side.modulate.a = move_toward(_side.modulate.a, 1.0 if on else 0.0, delta / 0.2)


func _foot_row(actions: Array[StringName], text: String) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 5)
	for a in actions:
		var k := Label.new()
		k.theme_type_variation = &"KeyLabel"
		k.add_theme_font_size_override("font_size", 11)
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		k.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		k.custom_minimum_size = Vector2(20, 20)
		k.set_meta(&"action", a)
		row.add_child(k)
		_foot_keys.append(k)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(5, 0)
	row.add_child(gap)
	var l := Label.new()
	l.theme_type_variation = &"HintLabel"
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color(0.87, 0.83, 0.74, 0.7))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.text = text
	row.add_child(l)
	_foot_box.add_child(row)


func _update_foot_hints(delta: float) -> void:
	if _active and not get_tree().paused:
		_foot_time += delta
		if _player and Vector2(_player.velocity.x, _player.velocity.z).length() > 0.5:
			_foot_walked += delta
	var want := _foot_tutorial and _active and _foot_time > FOOT_DELAY
	if _foot_tutorial and (_foot_walked > FOOT_LEARN or _foot_time > FOOT_MAX):
		_foot_tutorial = false
		want = false
		HintMemory.mark_seen(FOOT_TUTORIAL)
	if want:
		for k in _foot_keys:
			var a: StringName = k.get_meta(&"action")
			k.text = "ESC" if a == &"" else KeyGlyphs.for_action(a)
	_foot_alpha = move_toward(_foot_alpha, 1.0 if want else 0.0, delta / 0.6)
	_foot_box.modulate.a = _foot_alpha
	_foot_box.visible = _foot_alpha > 0.001


func _draw_dot() -> void:
	var c := DOT_IDLE.lerp(DOT_TARGET, _dot_focus)
	c.a *= _dot_alpha
	if c.a <= 0.002:
		return
	var r := lerpf(1.4, 2.0, _dot_focus)
	_dot.draw_circle(Vector2(4, 4), r + 0.8, Color(0, 0, 0, c.a * 0.35))
	_dot.draw_circle(Vector2(4, 4), r, c)


# ---------------------------------------------------------------- per frame
func _physics_process(_delta: float) -> void:
	var tree := get_tree()
	if tree.current_scene != _scene:
		_scene = tree.current_scene
		_player = null
		_set_target(null)
		_foot_tutorial = false
		if _scene and _scene.get_node_or_null("Player") is CharacterBody3D:
			_setup_level.call_deferred(_scene)
			_foot_tutorial = HintMemory.want_tutorial(FOOT_TUTORIAL)
			_foot_time = 0.0
			_foot_walked = 0.0

	_active = _is_on_foot()
	if not _active:
		_set_target(null)
		return
	_set_target(_find_target())


func _process(delta: float) -> void:
	var want := 1.0 if _active else 0.0
	var focus := 1.0 if target != null else 0.0
	var a := move_toward(_dot_alpha, want, delta / FADE_IN)
	var f := move_toward(_dot_focus, focus, delta / 0.12)
	if a != _dot_alpha or f != _dot_focus:
		_dot_alpha = a
		_dot_focus = f
		_dot.queue_redraw()
	_update_foot_hints(delta)
	_update_side_hint(delta)
	_place_prompt()
	# Prompt text can change while looking at the same thing (open -> close door,
	# refuelling) and the key can be rebound in Settings.
	if target != null and _prompt_text(target) != _shown_text:
		_show_prompt(target)


func _setup_level(scene: Node) -> void:
	# Wait for the physics server to know the level's shapes.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if is_instance_valid(scene) and scene == get_tree().current_scene:
		LevelInteractions.setup(scene)


func _is_on_foot() -> bool:
	var tree := get_tree()
	if tree.paused or _scene == null or DialogueRunner.active:
		return false
	var trans := get_node_or_null("/root/SceneTransition")
	if trans and bool(trans.get("busy")):
		return false
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	# The player's own camera (Player/Head/Camera3D) is current only on foot.
	var body: Node = cam.get_parent().get_parent() if cam.get_parent() else null
	if body is CharacterBody3D and body.get_parent() == _scene:
		_player = body
		return true
	return false


func _find_target() -> Interactable:
	var cam := get_viewport().get_camera_3d()
	var space := cam.get_world_3d().direct_space_state
	var from := cam.global_position
	var to := from - cam.global_basis.z * MAX_RAY
	var exclude: Array[RID] = [_player.get_rid()]

	var q_area := PhysicsRayQueryParameters3D.create(from, to, Interactable.LAYER, exclude)
	q_area.collide_with_areas = true
	q_area.collide_with_bodies = false
	var hit_area := space.intersect_ray(q_area)
	if hit_area.is_empty():
		return null
	var it := hit_area.get("collider") as Interactable
	if it == null:
		return null
	var d_area := from.distance_to(hit_area.get("position") as Vector3)
	if d_area > it.max_distance or not it.is_available():
		return null

	# Blocked by a wall (or anything solid) in front of it?
	var q_body := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF & ~(Interactable.LAYER | PeeStream.DETAIL), exclude)
	q_body.collide_with_areas = false
	var hit_body := space.intersect_ray(q_body)
	if not hit_body.is_empty():
		var d_body := from.distance_to(hit_body.get("position") as Vector3)
		if d_body + 0.15 < d_area:
			return null
	return it


func _unhandled_input(event: InputEvent) -> void:
	if target == null or not _active:
		return
	if event.is_action_pressed(target.action) and not event.is_echo():
		var it := target
		get_viewport().set_input_as_handled()
		it.interact(_player)


# ---------------------------------------------------------------- prompt
func _prompt_text(it: Interactable) -> String:
	return it.prompt_text() + "|" + str(it.is_busy()) + "|" + _key_text(it)


func _key_text(it: Interactable) -> String:
	return KeyGlyphs.for_action(it.action)


func _set_target(it: Interactable) -> void:
	if it == target:
		return
	target = it
	if it:
		_show_prompt(it)
	else:
		_hide_prompt()


func _show_prompt(it: Interactable) -> void:
	_shown_text = _prompt_text(it)
	_key.text = _key_text(it)
	_key.visible = not it.is_busy()
	_label.text = it.prompt_text()
	_label.add_theme_color_override("font_color", Color(0.83, 0.60, 0.27, 0.9) if it.is_busy() else Color(0.87, 0.83, 0.74, 0.8))
	_fade_prompt(1.0, FADE_IN)


## On the object itself if it asks for that (people), otherwise low in the middle of the screen.
func _place_prompt() -> void:
	if target == null:
		return                       # Fades out where it was.
	var at := Vector2(0.5, 0.78)
	var cam := get_viewport().get_camera_3d()
	if target.prompt_offset.is_finite() and cam:
		var p := target.to_global(target.prompt_offset)
		if not cam.is_position_behind(p):
			at = (cam.unproject_position(p) / _root.size).clamp(Vector2(0.08, 0.08), Vector2(0.92, 0.92))
	_prompt.anchor_left = at.x - 0.5
	_prompt.anchor_right = at.x + 0.5
	_prompt.anchor_top = at.y
	_prompt.anchor_bottom = at.y


func _hide_prompt() -> void:
	_shown_text = ""
	_fade_prompt(0.0, FADE_OUT)


func _fade_prompt(to: float, time: float) -> void:
	if _prompt_tween:
		_prompt_tween.kill()
	_prompt_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_prompt_tween.tween_property(_prompt, "modulate:a", to, time)
