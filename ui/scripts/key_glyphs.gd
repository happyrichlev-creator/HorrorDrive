class_name KeyGlyphs
extends RefCounted
## Short on-screen names for keys, as the prompts show them ("E", "←", "SPACE").

const ARROWS := {
	KEY_LEFT: "←",
	KEY_RIGHT: "→",
	KEY_UP: "↑",
	KEY_DOWN: "↓",
}


static func of(code: int) -> String:
	if code <= 0:
		return "?"
	if ARROWS.has(code):
		return ARROWS[code]
	return OS.get_keycode_string(code).to_upper()


## The key bound to an InputMap action: the Settings binding first, else the
## first key event in the InputMap.
static func for_action(action: StringName) -> String:
	var code := 0
	var loop := Engine.get_main_loop() as SceneTree
	var settings: Node = loop.root.get_node_or_null("Settings") if loop else null
	if settings:
		code = int(settings.call("key_for", String(action)))
	if code <= 0 and InputMap.has_action(action):
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				var k := ev as InputEventKey
				code = k.physical_keycode if k.physical_keycode != 0 else k.keycode
				break
	return of(code)
