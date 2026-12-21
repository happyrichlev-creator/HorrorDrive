extends CanvasLayer
## Autoload "SceneTransition": fades to black, loads a scene on a background thread,
## swaps it in and fades back. Shows a quiet "LOADING" line while waiting.

signal scene_ready(scene: Node)

const FADE_TIME := 0.6

var busy := false
var _rect: ColorRect
var _label: Label


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rect = ColorRect.new()
	_rect.color = Color.BLACK
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.modulate.a = 0.0
	add_child(_rect)
	_label = Label.new()
	_label.theme = preload("res://ui/themes/groove_theme.tres")
	_label.theme_type_variation = &"HintLabel"
	_label.text = "LOADING"
	_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.position -= Vector2(40, 32)
	_label.modulate.a = 0.0
	_rect.add_child(_label)


## Instantly black (used by screens that fade themselves in once ready).
func cover() -> void:
	_rect.modulate.a = 1.0
	_rect.mouse_filter = Control.MOUSE_FILTER_STOP


func fade_out(time := FADE_TIME) -> void:
	_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.tween_property(_rect, "modulate:a", 1.0, time)
	await tw.finished


func fade_in(time := FADE_TIME) -> void:
	var tw := create_tween()
	tw.tween_property(_rect, "modulate:a", 0.0, time)
	await tw.finished
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Fade out, load `path` (threaded), replace the current scene, optionally run
## `setup` on the new scene before it enters the tree, then fade in.
func change_scene(path: String, setup := Callable()) -> void:
	if busy:
		return
	busy = true
	await fade_out()
	get_tree().paused = false
	var tw := create_tween().set_loops()
	tw.tween_property(_label, "modulate:a", 0.8, 0.8)
	tw.tween_property(_label, "modulate:a", 0.25, 0.8)
	ResourceLoader.load_threaded_request(path)
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	if packed == null:
		push_error("SceneTransition: failed to load %s" % path)
		tw.kill()
		_label.modulate.a = 0.0
		busy = false
		await fade_in()
		return
	var tree := get_tree()
	var old := tree.current_scene
	var node := packed.instantiate()
	if setup.is_valid():
		setup.call(node)
	if old:
		old.queue_free()
		await tree.process_frame
	tree.root.add_child(node)
	tree.current_scene = node
	scene_ready.emit(node)
	# Let streaming terrain / foliage settle a moment before revealing.
	await tree.create_timer(0.4).timeout
	tw.kill()
	_label.modulate.a = 0.0
	# Scenes that reveal themselves (main menu waits for its 3D backdrop) stay black here.
	if not node.has_method(&"reveals_itself"):
		await fade_in()
	busy = false
