extends Node
## Autoload "SaveManager": one checkpoint save in user://savegame.cfg (ConfigFile).
## A save is valid only if it has the current format, a level that still exists,
## and a player transform. New Game writes the starting checkpoint; later checkpoints
## (pause menu "Restart Checkpoint", triggers) call save_checkpoint() too.

const SAVE_PATH := "user://savegame.cfg"
const FORMAT := 1
const DEFAULT_LEVEL := "res://scenes/ForestHighway.tscn"

signal saved(checkpoint_name: String)

## What has already happened in this playthrough (key -> value), e.g. FuelStop.DONE.
## Saved with the checkpoint and restored with it; a new game starts empty.
var story := {}


func has_valid_save() -> bool:
	var cfg := _read()
	return cfg != null


func _read() -> ConfigFile:
	if not FileAccess.file_exists(SAVE_PATH):
		return null
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return null
	if int(cfg.get_value("meta", "format", 0)) != FORMAT:
		return null
	var level := String(cfg.get_value("meta", "level", ""))
	if level.is_empty() or not ResourceLoader.exists(level):
		return null
	if not (cfg.get_value("player", "transform", null) is Transform3D):
		return null
	return cfg


## Records where the player (and the car) stand in `level_root`.
func save_checkpoint(level_root: Node, checkpoint_name := "start") -> void:
	if level_root == null or level_root.scene_file_path.is_empty():
		return
	var player := level_root.get_node_or_null("Player") as Node3D
	if player == null:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "format", FORMAT)
	cfg.set_value("meta", "level", level_root.scene_file_path)
	cfg.set_value("meta", "checkpoint", checkpoint_name)
	cfg.set_value("meta", "time", Time.get_datetime_string_from_system())
	cfg.set_value("player", "transform", player.global_transform)
	var car := level_root.get_node_or_null("Car") as Node3D
	if car:
		cfg.set_value("car", "transform", car.global_transform)
		var dash := car.get_node_or_null("DashboardController")
		if dash and "fuel_level" in dash:
			cfg.set_value("car", "fuel", float(dash.get("fuel_level")))
	cfg.set_value("story", "flags", story)
	if cfg.save(SAVE_PATH) == OK:
		saved.emit(checkpoint_name)
		if checkpoint_name != "start":
			_show_indicator()


# ---------------------------------------------------------------- indicator
## A faint "CHECKPOINT" in the bottom-right corner after an automatic save.
var _layer: CanvasLayer
var _label: Label
var _tween: Tween


func _show_indicator() -> void:
	if _layer == null:
		_layer = CanvasLayer.new()
		_layer.layer = 36
		add_child(_layer)
		_label = Label.new()
		_label.theme = preload("res://ui/themes/groove_theme.tres")
		_label.theme_type_variation = &"HintLabel"
		_label.add_theme_font_size_override("font_size", 11)
		_label.add_theme_color_override("font_color", Color(0.87, 0.83, 0.74, 0.6))
		_label.text = "CHECKPOINT"
		_label.anchor_left = 1.0
		_label.anchor_right = 1.0
		_label.anchor_top = 1.0
		_label.anchor_bottom = 1.0
		_label.offset_left = -240
		_label.offset_right = -44
		_label.offset_top = -170
		_label.offset_bottom = -150
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.modulate.a = 0.0
		_layer.add_child(_label)
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_label, "modulate:a", 1.0, 0.5)
	_tween.tween_interval(1.6)
	_tween.tween_property(_label, "modulate:a", 0.0, 0.9)


func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func start_new_game() -> void:
	delete_save()
	story = {}
	SceneTransition.scene_ready.connect(_on_new_game_ready, CONNECT_ONE_SHOT)
	SceneTransition.change_scene(DEFAULT_LEVEL)


func _on_new_game_ready(scene: Node) -> void:
	# Starting checkpoint, written once the level has settled into its spawn pose.
	await get_tree().create_timer(0.3).timeout
	save_checkpoint(scene, "start")


func continue_game() -> void:
	var cfg := _read()
	if cfg == null:
		return
	var level := String(cfg.get_value("meta", "level"))
	SceneTransition.change_scene(level, _apply_save.bind(cfg))


## Pause menu "Restart Checkpoint": reload the last checkpoint, or restart the current
## level from its spawn if no checkpoint has been written yet.
func restart_checkpoint() -> void:
	if has_valid_save():
		continue_game()
		return
	story = {}
	var scene := get_tree().current_scene
	var path := scene.scene_file_path if scene else DEFAULT_LEVEL
	SceneTransition.change_scene(path if not path.is_empty() else DEFAULT_LEVEL)


## Runs on the fresh instance before it enters the tree.
func _apply_save(scene: Node, cfg: ConfigFile) -> void:
	var flags: Variant = cfg.get_value("story", "flags", {})   # Older saves have none.
	story = (flags as Dictionary).duplicate() if flags is Dictionary else {}
	var player := scene.get_node_or_null("Player") as Node3D
	if player:
		player.transform = cfg.get_value("player", "transform")
	var car := scene.get_node_or_null("Car") as Node3D
	if car and cfg.has_section_key("car", "transform"):
		car.transform = cfg.get_value("car", "transform")
	var dash: Node = car.get_node_or_null("DashboardController") if car else null
	if dash and cfg.has_section_key("car", "fuel"):
		dash.set("fuel_level", float(cfg.get_value("car", "fuel")))
