extends CanvasLayer
## Autoload "PauseMenu": ESC pauses any gameplay scene (not the main menu).
## Freezes the tree (player, NPCs, car physics and audio), frees the mouse, blurs and
## darkens the frozen frame, and restores the previous mouse mode on resume.

const MAIN_MENU := "res://ui/main_menu/MainMenu.tscn"

@onready var backdrop: ColorRect = $Backdrop
@onready var root: Control = $Root
@onready var menu: VBoxContainer = %Menu
@onready var btn_resume: Button = %Resume
@onready var btn_restart: Button = %Restart
@onready var btn_settings: Button = %Settings
@onready var btn_main: Button = %MainMenu
@onready var btn_exit: Button = %ExitGame
@onready var dialog: GrooveConfirmDialog = %ConfirmDialog
@onready var settings: Control = %SettingsMenu

var is_open := false
var _prev_mouse := Input.MOUSE_MODE_CAPTURED
var _pending := ""
var _tw: Tween


func _ready() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	btn_resume.pressed.connect(close)
	btn_restart.pressed.connect(_ask.bind("restart", "RESTART CHECKPOINT",
		"Return to the last checkpoint? Progress since then will be lost.", "RESTART"))
	btn_main.pressed.connect(_ask.bind("menu", "MAIN MENU",
		"Quit to the main menu? Progress since the last checkpoint will be lost.", "QUIT"))
	btn_exit.pressed.connect(_ask.bind("exit", "EXIT GAME",
		"Quit GROOVE 96? Progress since the last checkpoint will be lost.", "EXIT"))
	dialog.confirmed.connect(_on_confirmed)
	dialog.cancelled.connect(func(): _pending = "")
	btn_settings.pressed.connect(_open_settings)
	settings.closed.connect(_on_settings_closed)


## Pausing is allowed only in a gameplay scene that is fully on screen.
func can_pause() -> bool:
	var scene := get_tree().current_scene
	if scene == null or SceneTransition.busy:
		return false
	return scene.scene_file_path != MAIN_MENU and not scene.is_in_group(&"no_pause")


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or event.is_echo():
		return
	if is_open:
		if dialog.visible or settings.visible:
			return   # the dialog / settings screen handle their own ESC
		get_viewport().set_input_as_handled()
		close()
	elif can_pause():
		get_viewport().set_input_as_handled()
		open()


func _notification(what: int) -> void:
	# Alt-tab / focus loss pauses the game so nothing happens unseen.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and not is_open and can_pause():
		open()


func open() -> void:
	if is_open:
		return
	is_open = true
	_prev_mouse = Input.mouse_mode
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	visible = true
	UiAudio.play("open", -6.0)
	UiAudio.ambience(true, 1.2)
	_fade(true)
	GrooveMenuButton.mute_hover(250)
	btn_resume.grab_focus()


func close() -> void:
	if not is_open or dialog.visible or settings.visible:
		return
	is_open = false
	UiAudio.play("close", -6.0)
	UiAudio.ambience(false, 0.5)
	var f := get_viewport().gui_get_focus_owner()
	if f:
		f.release_focus()
	await _fade(false)
	if is_open:
		return   # reopened during the fade-out
	visible = false
	# Drop anything typed while paused so it doesn't leak into driving/walking.
	Input.flush_buffered_events()
	get_tree().paused = false
	Input.mouse_mode = _prev_mouse


func _fade(on: bool) -> void:
	if _tw:
		_tw.kill()
	var mat := backdrop.material as ShaderMaterial
	_tw = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tw.tween_property(mat, "shader_parameter/amount", 1.0 if on else 0.0, 0.25 if on else 0.18)
	_tw.tween_property(root, "modulate:a", 1.0 if on else 0.0, 0.25 if on else 0.15)
	await _tw.finished


func _ask(action: String, title: String, message: String, ok: String) -> void:
	_pending = action
	dialog.open(title, message, ok, "CANCEL")


func _on_confirmed() -> void:
	var action := _pending
	_pending = ""
	match action:
		"restart":
			_leave()
			SaveManager.restart_checkpoint()
		"menu":
			_leave(true)
			SceneTransition.change_scene(MAIN_MENU)
		"exit":
			await SceneTransition.fade_out(0.5)
			get_tree().quit()


## Hand over to a scene change: the transition fades over us and unpauses the tree.
## Game audio fades out with the picture so the cut to black is soft.
func _leave(keep_ambience := false) -> void:
	is_open = false
	if not keep_ambience:
		UiAudio.ambience(false, SceneTransition.FADE_TIME)
	# Fade the game's own sound buses with the picture, then put their levels back.
	var saved := {}
	var tw := create_tween().set_parallel()
	for b in [&"SFX", &"Radio", &"Dialogue"]:
		var i := AudioServer.get_bus_index(b)
		if i == -1:
			continue
		saved[i] = AudioServer.get_bus_volume_db(i)
		tw.tween_method(func(v: float): AudioServer.set_bus_volume_db(i, v), saved[i], -50.0, SceneTransition.FADE_TIME)
	await SceneTransition.fade_out()
	for i in saved:
		AudioServer.set_bus_volume_db(i, saved[i])
	visible = false
	(backdrop.material as ShaderMaterial).set_shader_parameter("amount", 0.0)
	root.modulate.a = 0.0


const _PAUSE_PARTS := ["Logo", "Title", "TitleRule", "Menu", "Hint"]


func _open_settings() -> void:
	for n in _PAUSE_PARTS:
		root.get_node(n).hide()
	settings.open()


func _on_settings_closed() -> void:
	for n in _PAUSE_PARTS:
		root.get_node(n).show()
	GrooveMenuButton.mute_hover(200)
	btn_settings.grab_focus()
