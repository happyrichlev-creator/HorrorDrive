class_name GrooveConfirmDialog
extends Control
## Reusable modal confirmation. Call open(); listen to `confirmed` / `cancelled`.
## ESC (ui_cancel) cancels; focus starts on the safe choice (Cancel).

signal confirmed
signal cancelled

@onready var _title: Label = %Title
@onready var _message: Label = %Message
@onready var _ok: Button = %Confirm
@onready var _cancel: Button = %Cancel
@onready var _panel: Control = %Panel

var _return_focus: Control


func _ready() -> void:
	hide()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ok.pressed.connect(_close.bind(true))
	_cancel.pressed.connect(_close.bind(false))
	for b in [_ok, _cancel]:
		b.mouse_entered.connect(b.grab_focus)
		b.focus_entered.connect(func(): if visible and modulate.a > 0.5: UiAudio.play("hover", -4.0))


func open(title: String, message: String, confirm_text := "CONFIRM", cancel_text := "CANCEL") -> void:
	_title.text = title
	_message.text = message
	_ok.text = confirm_text
	_cancel.text = cancel_text
	_return_focus = get_viewport().gui_get_focus_owner()
	show()
	modulate.a = 0.0
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.985, 0.985)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.18)
	tw.tween_property(_panel, "scale", Vector2.ONE, 0.22)
	UiAudio.play("open", -6.0)
	_cancel.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close(false)


func _close(ok: bool) -> void:
	if not visible:
		return
	UiAudio.play("confirm" if ok else "back")
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.12)
	await tw.finished
	hide()
	if is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	if ok:
		confirmed.emit()
	else:
		cancelled.emit()
