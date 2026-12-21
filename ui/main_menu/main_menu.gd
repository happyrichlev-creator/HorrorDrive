extends Node
## GROOVE 96 main menu: live ForestHighway backdrop, Continue / New Game / Settings /
## Credits / Exit, confirmation dialogs and fades.

@onready var background: Node3D = $Background
@onready var menu: VBoxContainer = %Menu
@onready var btn_continue: Button = %Continue
@onready var btn_new: Button = %NewGame
@onready var btn_settings: Button = %Settings
@onready var btn_credits: Button = %Credits
@onready var btn_exit: Button = %Exit
@onready var credits: Control = %CreditsPanel
@onready var credits_back: Button = %CreditsBack
@onready var dialog: GrooveConfirmDialog = %ConfirmDialog
@onready var logo: Control = %Logo
@onready var build_label: Label = %Build
@onready var settings: Control = %SettingsMenu

var _pending := ""   # action waiting on the confirm dialog
var _busy := false


func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	SceneTransition.cover()
	UiAudio.ambience(true, 2.5)
	build_label.text = "BUILD %s" % ProjectSettings.get_setting("application/config/version", "0.1.0")

	btn_continue.pressed.connect(_on_continue)
	btn_new.pressed.connect(_on_new_game)
	btn_credits.pressed.connect(_show_credits.bind(true))
	btn_exit.pressed.connect(_on_exit)
	credits_back.pressed.connect(_show_credits.bind(false))
	dialog.confirmed.connect(_on_dialog_confirmed)
	dialog.cancelled.connect(func(): _pending = "")
	credits_back.mouse_entered.connect(credits_back.grab_focus)

	btn_settings.pressed.connect(_open_settings)
	settings.closed.connect(_on_settings_closed)
	_refresh_continue()

	credits.hide()
	menu.modulate.a = 0.0
	logo.modulate.a = 0.0
	background.ready_to_show.connect(_reveal, CONNECT_ONE_SHOT)


## Tells SceneTransition not to fade in: _reveal() does it once the backdrop is ready.
func reveals_itself() -> bool:
	return true


func _refresh_continue() -> void:
	_set_enabled(btn_continue, SaveManager.has_valid_save())


func _set_enabled(b: Button, on: bool) -> void:
	b.disabled = not on
	b.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if on else Control.CURSOR_ARROW


func _first_enabled() -> Button:
	for b in [btn_continue, btn_new, btn_settings, btn_credits, btn_exit]:
		if not b.disabled:
			return b
	return btn_exit


func _reveal() -> void:
	await SceneTransition.fade_in(1.4)
	UiAudio.play("open", -8.0)
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(logo, "modulate:a", 1.0, 1.2)
	tw.parallel().tween_property(menu, "modulate:a", 1.0, 0.9).set_delay(0.35)
	var i := 0
	for b in menu.get_children():
		var c := b as Control
		var x := c.position.x
		c.position.x += 16.0
		tw.parallel().tween_property(c, "position:x", x, 0.6).set_delay(0.35 + i * 0.07)
		i += 1
	GrooveMenuButton.mute_hover(400)
	_first_enabled().grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if _busy or dialog.visible or settings.visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if credits.visible:
			_show_credits(false)
		else:
			_on_exit()


# ------------------------------------------------------------------ actions
func _on_continue() -> void:
	if _busy or not SaveManager.has_valid_save():
		_refresh_continue()
		return
	_busy = true
	UiAudio.ambience(false, 0.6)
	SaveManager.continue_game()


func _on_new_game() -> void:
	if _busy:
		return
	if SaveManager.has_valid_save():
		_pending = "new"
		dialog.open("NEW GAME", "Start over from the beginning? Your current progress will be lost.", "START", "CANCEL")
	else:
		_start_new_game()


func _start_new_game() -> void:
	_busy = true
	UiAudio.ambience(false, 0.6)
	SaveManager.start_new_game()


func _on_exit() -> void:
	if _busy:
		return
	_pending = "exit"
	dialog.open("EXIT", "Leave GROOVE 96 and return to the desktop?", "EXIT", "CANCEL")


func _on_dialog_confirmed() -> void:
	match _pending:
		"new":
			_start_new_game()
		"exit":
			_busy = true
			UiAudio.ambience(false, 0.5)
			await SceneTransition.fade_out(0.5)
			get_tree().quit()
	_pending = ""


func _show_credits(on: bool) -> void:
	if credits.visible == on:
		return
	var from: Control = menu if on else credits
	var to: Control = credits if on else menu
	if not on:
		UiAudio.play("back")
	var tw := create_tween().set_trans(Tween.TRANS_SINE)
	tw.tween_property(from, "modulate:a", 0.0, 0.2)
	await tw.finished
	from.hide()
	to.modulate.a = 0.0
	to.show()
	var tw2 := create_tween().set_trans(Tween.TRANS_SINE)
	tw2.tween_property(to, "modulate:a", 1.0, 0.3)
	GrooveMenuButton.mute_hover(200)
	if on:
		credits_back.grab_focus()
	else:
		btn_credits.grab_focus()


func _open_settings() -> void:
	if _busy:
		return
	for n in [menu, logo, build_label, $UI/Root/Hint]:
		n.hide()
	settings.open()


func _on_settings_closed() -> void:
	for n in [menu, logo, build_label, $UI/Root/Hint]:
		n.show()
	GrooveMenuButton.mute_hover(200)
	btn_settings.grab_focus()
