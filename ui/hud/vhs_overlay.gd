extends CanvasLayer
## Autoload "VhsOverlay": the analog film/VHS layer over gameplay (strength from
## Settings > Gameplay > VHS Effect; 0 hides it). Menus draw their own copy.

const MAIN_MENU := "res://ui/main_menu/MainMenu.tscn"

var _grain: ColorRect


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_grain = preload("res://ui/components/FilmGrain.tscn").instantiate()
	_grain.vignette = 0.45
	add_child(_grain)


func _process(_d: float) -> void:
	var scene := get_tree().current_scene
	var vhs: float = Settings.get_value("gameplay", "vhs")
	visible = scene != null and scene.scene_file_path != MAIN_MENU and vhs > 0.001
