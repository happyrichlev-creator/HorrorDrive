class_name HintMemory
extends RefCounted
## Remembers which control tutorials the player has already seen, so they are
## shown only the first time (Settings > Gameplay > Control Hints = "First Time").
## Kept in its own file, apart from settings and the save game.

const PATH := "user://hints.cfg"

static var _cfg: ConfigFile


static func _file() -> ConfigFile:
	if _cfg == null:
		_cfg = ConfigFile.new()
		_cfg.load(PATH)   # Missing file = nothing seen yet.
	return _cfg


## "first" (default), "always" or "off".
static func mode() -> String:
	var loop := Engine.get_main_loop() as SceneTree
	var settings: Node = loop.root.get_node_or_null("Settings") if loop else null
	if settings == null:
		return "first"
	return str(settings.call("get_value", "gameplay", "hints"))


static func seen(id: String) -> bool:
	return bool(_file().get_value("seen", id, false))


static func mark_seen(id: String) -> void:
	if seen(id):
		return
	_file().set_value("seen", id, true)
	_file().save(PATH)


static func reset() -> void:
	_cfg = ConfigFile.new()
	_cfg.save(PATH)


## Should the full tutorial `id` be shown now?
static func want_tutorial(id: String) -> bool:
	match mode():
		"always":
			return true
		"off":
			return false
	return not seen(id)


## Should short contextual hints be shown at all?
static func contextual_enabled() -> bool:
	return mode() != "off"
