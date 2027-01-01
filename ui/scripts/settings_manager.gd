extends Node
## Autoload "Settings": every player-facing option, stored in user://settings.cfg (ConfigFile)
## and applied to the engine and to the live gameplay nodes (player, car, forest, lights).
## Also owns the audio buses and the remappable InputMap actions.

signal applied

const PATH := "user://settings.cfg"
const BUSES := ["Music", "Ambient", "SFX", "Dialogue", "Radio", "UI"]

## Remappable actions: [action, label, context, default physical key]
## context: "foot", "car" or "both" (both conflicts with everything).
const ACTIONS := [
	["move_forward", "Move Forward", "foot", KEY_W],
	["move_back", "Move Back", "foot", KEY_S],
	["move_left", "Move Left", "foot", KEY_A],
	["move_right", "Move Right", "foot", KEY_D],
	["sprint", "Run", "foot", KEY_SHIFT],
	["interact", "Interact / Enter / Exit Vehicle", "both", KEY_E],
	["pee", "Use the Toilet", "foot", KEY_P],
	["dialogue_next", "Next Line of Dialogue", "foot", KEY_SPACE],
	["car_accelerate", "Accelerate", "car", KEY_W],
	["car_brake", "Brake / Reverse", "car", KEY_S],
	["car_steer_left", "Steer Left", "car", KEY_A],
	["car_steer_right", "Steer Right", "car", KEY_D],
	["car_ignition", "Start / Stop Engine", "car", KEY_G],
	["car_headlights", "Headlights", "car", KEY_L],
	["car_horn", "Horn", "car", KEY_H],
	["radio_toggle", "Radio On / Off", "car", KEY_R],
	["radio_prev", "Previous Station", "car", KEY_LEFT],
	["radio_next", "Next Station", "car", KEY_RIGHT],
	["radio_volume_up", "Radio Volume Up", "car", KEY_UP],
	["radio_volume_down", "Radio Volume Down", "car", KEY_DOWN],
	["car_camera", "Outside Camera", "car", KEY_V],
]
## Shown in Controls but not remappable.
const FIXED := [["Look Around", "MOUSE"], ["Pause / Back", "ESC"]]

const DEFAULTS := {
	"gameplay": {"fov": 90.0, "mouse_sensitivity": 1.0, "head_bob": 1.0, "subtitles": true, "vhs": 0.5, "hints": "first"},
	"graphics": {"display_mode": "windowed", "resolution": "1600x900", "vsync": true, "fps_limit": 0,
		"preset": "high", "render_scale": 1.0, "shadows": "medium", "textures": "high",
		"vegetation_quality": "high", "vegetation_distance": 1.0, "lod": "high", "ssao": true, "aa": "fxaa"},
	"audio": {"master": 1.0, "music": 0.8, "ambient": 0.8, "sfx": 1.0, "dialogue": 1.0, "radio": 0.8},
}
const PRESETS := {
	"low": {"render_scale": 0.75, "shadows": "low", "textures": "low", "vegetation_quality": "low",
		"vegetation_distance": 0.6, "lod": "low", "ssao": false, "aa": "off"},
	"medium": {"render_scale": 0.9, "shadows": "medium", "textures": "medium", "vegetation_quality": "medium",
		"vegetation_distance": 0.8, "lod": "medium", "ssao": false, "aa": "fxaa"},
	"high": {"render_scale": 1.0, "shadows": "medium", "textures": "high", "vegetation_quality": "high",
		"vegetation_distance": 1.0, "lod": "high", "ssao": true, "aa": "fxaa"},
	"ultra": {"render_scale": 1.0, "shadows": "high", "textures": "high", "vegetation_quality": "high",
		"vegetation_distance": 1.3, "lod": "ultra", "ssao": true, "aa": "taa"},
}
const PRESET_KEYS := ["render_scale", "shadows", "textures", "vegetation_quality", "vegetation_distance", "lod", "ssao", "aa"]

var values := {}          # section -> key -> value (applied state)
var bindings := {}        # action -> physical keycode (applied state)
var _scene_dirty := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_make_buses()
	values = defaults()
	bindings = default_bindings()
	_load()
	_apply_bindings()
	apply_all()
	get_tree().node_added.connect(_on_node_added)


# ------------------------------------------------------------------ data
func defaults() -> Dictionary:
	return DEFAULTS.duplicate(true)


func default_bindings() -> Dictionary:
	var b := {}
	for a in ACTIONS:
		b[a[0]] = a[3]
	return b


func get_value(section: String, key: String):
	return values[section][key]


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for s in values:
		for k in values[s]:
			var v = cfg.get_value(s, k, values[s][k])
			if typeof(v) == typeof(values[s][k]) or (v is float and values[s][k] is int) or (v is int and values[s][k] is float):
				values[s][k] = v
	for a in bindings:
		var k = cfg.get_value("controls", a, bindings[a])
		if k is int and k > 0:
			bindings[a] = k


func save() -> void:
	var cfg := ConfigFile.new()
	for s in values:
		for k in values[s]:
			cfg.set_value(s, k, values[s][k])
	for a in bindings:
		cfg.set_value("controls", a, bindings[a])
	cfg.save(PATH)


## Commit a full copy edited by the settings screen.
func commit(new_values: Dictionary, new_bindings: Dictionary) -> void:
	values = new_values.duplicate(true)
	bindings = new_bindings.duplicate()
	save()
	_apply_bindings()
	apply_all()


## Pairs of actions that share a key and can be active at the same time.
static func find_conflicts(b: Dictionary) -> Array:
	var out := []
	for i in ACTIONS.size():
		for j in range(i + 1, ACTIONS.size()):
			var a: Array = ACTIONS[i]
			var c: Array = ACTIONS[j]
			if b[a[0]] != b[c[0]]:
				continue
			if a[2] == c[2] or a[2] == "both" or c[2] == "both":
				out.append([a[0], c[0]])
	return out


static func key_name(code: int) -> String:
	if code <= 0:
		return "—"
	return OS.get_keycode_string(code).to_upper()


static func _res_str(v: Vector2i) -> String:
	return "%dx%d" % [v.x, v.y]


static func parse_res(s: String) -> Vector2i:
	var p := s.split("x")
	return Vector2i(int(p[0]), int(p[1])) if p.size() == 2 else Vector2i(1920, 1080)


# ------------------------------------------------------------------ input map
func _apply_bindings() -> void:
	for a in ACTIONS:
		var name: StringName = a[0]
		if not InputMap.has_action(name):
			InputMap.add_action(name)
		InputMap.action_erase_events(name)
		var ev := InputEventKey.new()
		ev.physical_keycode = bindings[a[0]]
		InputMap.action_add_event(name, ev)
	_scene_dirty = true
	_apply_scene.call_deferred()


## Physical key currently bound to an action (for HUD prompts).
func key_for(action: String) -> int:
	return bindings.get(action, 0)


# ------------------------------------------------------------------ audio
func _make_buses() -> void:
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, &"Master")


func _set_bus(bus: String, linear: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i == -1:
		return
	AudioServer.set_bus_mute(i, linear <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.0001)))


func _apply_audio() -> void:
	var a: Dictionary = values.audio
	_set_bus("Master", a.master)
	_set_bus("Music", a.music)
	_set_bus("Ambient", a.ambient)
	_set_bus("SFX", a.sfx)
	_set_bus("Dialogue", a.dialogue)
	_set_bus("Radio", a.radio)


## New audio players that still play on Master get routed to the right bus.
func _route_player(n: Node) -> void:
	var bus: StringName = n.get("bus")
	if bus != &"Master":
		return
	var path: String = String(n.get_path()) if n.is_inside_tree() else String(n.name)
	if path.contains("Radio"):
		n.set("bus", &"Radio")
	elif path.contains("Ambien") or path.contains("Wind"):
		n.set("bus", &"Ambient")
	else:
		n.set("bus", &"SFX")


# ------------------------------------------------------------------ apply
func apply_all() -> void:
	_apply_audio()
	_apply_display()
	_apply_render()
	_scene_dirty = true
	_apply_scene()
	applied.emit()


func _apply_display() -> void:
	var g: Dictionary = values.graphics
	var win := get_window()
	match g.display_mode:
		"fullscreen":
			win.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		"borderless":
			win.mode = Window.MODE_FULLSCREEN
		_:
			if win.mode != Window.MODE_WINDOWED:
				win.mode = Window.MODE_WINDOWED
			var size := parse_res(g.resolution)
			var screen := DisplayServer.screen_get_usable_rect(win.current_screen)
			size = size.min(screen.size)
			win.size = size
			win.position = screen.position + (screen.size - size) / 2
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if g.vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(g.fps_limit)


func _apply_render() -> void:
	var g: Dictionary = values.graphics
	var vp := get_viewport()
	# In the fullscreen modes the chosen resolution sets the 3D render size.
	var scale: float = g.render_scale
	if g.display_mode != "windowed":
		var screen := DisplayServer.screen_get_size(get_window().current_screen)
		scale *= clampf(float(parse_res(g.resolution).y) / maxf(screen.y, 1.0), 0.25, 1.0)
	vp.scaling_3d_scale = scale
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if scale >= 0.999 else Viewport.SCALING_3D_MODE_FSR
	var shadow_size: int = {"off": 1024, "low": 1024, "medium": 2048, "high": 4096}[g.shadows]
	RenderingServer.directional_shadow_atlas_set_size(shadow_size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		{"off": 0, "low": 0, "medium": 1, "high": 3}[g.shadows])
	RenderingServer.positional_soft_shadow_filter_set_quality({"off": 0, "low": 0, "medium": 1, "high": 2}[g.shadows])
	vp.positional_shadow_atlas_size = {"off": 1024, "low": 1024, "medium": 2048, "high": 4096}[g.shadows]
	vp.texture_mipmap_bias = {"low": 1.0, "medium": 0.4, "high": 0.0}[g.textures]
	if "anisotropic_filtering_level" in vp:
		vp.set("anisotropic_filtering_level", {"low": 1, "medium": 2, "high": 4}[g.textures])
	vp.mesh_lod_threshold = {"low": 4.0, "medium": 2.0, "high": 1.0, "ultra": 0.5}[g.lod]
	vp.msaa_3d = {"msaa2": Viewport.MSAA_2X, "msaa4": Viewport.MSAA_4X}.get(g.aa, Viewport.MSAA_DISABLED)
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if g.aa == "fxaa" else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = g.aa == "taa"


func _on_node_added(n: Node) -> void:
	if n is AudioStreamPlayer or n is AudioStreamPlayer3D or n is AudioStreamPlayer2D:
		_route_player.call_deferred(n)
	if not _scene_dirty:
		_scene_dirty = true
		_apply_scene.call_deferred()


## Per-scene options: player camera / look / head bob, car keys and camera, forest,
## shadows, SSAO and the VHS overlay. Cheap enough to rerun whenever nodes appear.
func _apply_scene() -> void:
	if not _scene_dirty:
		return
	_scene_dirty = false
	var scene := get_tree().current_scene
	if scene == null:
		return
	var gp: Dictionary = values.gameplay
	var g: Dictionary = values.graphics
	for n in _walk(scene):
		var s: Script = n.get_script()
		var path := s.resource_path if s else ""
		match path:
			"res://player/player.gd":
				_base(n, "mouse_sensitivity")
				_base(n, "bob_amplitude")
				_base(n, "bob_side_amplitude")
				n.fov = gp.fov
				n.mouse_sensitivity = n.get_meta("base_mouse_sensitivity") * gp.mouse_sensitivity
				n.bob_amplitude = n.get_meta("base_bob_amplitude") * gp.head_bob
				n.bob_side_amplitude = n.get_meta("base_bob_side_amplitude") * gp.head_bob
				var cam = n.get("camera")
				if cam:
					cam.fov = gp.fov
			"res://vehicles/car/scripts/car_controller.gd":
				_base(n, "camera_fov")
				# Keep the dashboard framing: the driver view scales with the on-foot FOV.
				n.camera_fov = n.get_meta("base_camera_fov") * gp.fov / 90.0
				var dc = n.get("_camera")
				if dc:
					dc.fov = n.camera_fov
				n.ignition_key = bindings.car_ignition
			"res://vehicles/car/radio/RadioController.gd":
				n.radio_key = bindings.radio_toggle
				n.prev_key = bindings.radio_prev
				n.next_key = bindings.radio_next
				n.volume_up_key = bindings.radio_volume_up
				n.volume_down_key = bindings.radio_volume_down
			"res://vehicles/car/scripts/CarLights.gd":
				n.headlight_key = bindings.car_headlights
			"res://vehicles/car/scripts/CarAudio.gd":
				n.horn_key = bindings.car_horn
			"res://vehicles/car/scripts/chase_camera.gd":
				n.toggle_key = bindings.car_camera
			"res://scripts/forest_streamer.gd":
				_apply_forest(n, g)
			"res://scripts/falling_leaves.gd":
				n.apply_quality(g.vegetation_quality)
			"res://pine_ridge/junction.gd":
				for e in [n.get("original"), n.get("local")]:
					if e is Environment:
						e.ssao_enabled = g.ssao
		if n is DirectionalLight3D:
			if not n.has_meta("base_shadow"):
				n.set_meta("base_shadow", n.shadow_enabled)
			n.shadow_enabled = n.get_meta("base_shadow") and g.shadows != "off"
		elif n is WorldEnvironment and n.environment:
			n.environment.ssao_enabled = g.ssao
	get_tree().call_group(&"vhs_overlay", "set_intensity", gp.vhs)


func _base(n: Object, prop: String) -> void:
	if not n.has_meta("base_" + prop):
		n.set_meta("base_" + prop, n.get(prop))


func _walk(root: Node) -> Array[Node]:
	var out: Array[Node] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		out.append(n)
		stack.append_array(n.get_children())
	return out


## Draw distance also moves the per-plant fade bands (shader "lod_range") of every LOD material and of the
## far-forest impostors, so plants fade into the next LOD instead of being cut off at the shorter reach.
## Full-detail trees next to the camera (tree0 / tree1 near bands) keep their bands.
func _scale_fades(streamer: Node, data: Resource, f: float, q: float) -> void:
	var mats := {}
	for t in data.tiers:
		for s in t.mesh.get_surface_count():
			mats[t.mesh.surface_get_material(s)] = true
	for k in data.hero:
		for s in data.hero[k].get_surface_count():
			mats[data.hero[k].surface_get_material(s)] = true
	var far := streamer.get_node_or_null("../FarForest")
	if far and far.get_child_count() > 0:
		var mi := far.get_child(0) as MultiMeshInstance3D
		if mi and mi.multimesh and mi.multimesh.mesh:
			mats[mi.multimesh.mesh.surface_get_material(0)] = true
	for m in mats:
		if not (m is ShaderMaterial):
			continue
		if not m.has_meta("base_lod_range"):
			m.set_meta("base_lod_range", m.get_shader_parameter("lod_range"))
		var r: Vector4 = m.get_meta("base_lod_range")
		var path: String = m.resource_path
		var fi := f * q if path.ends_with("_tree1.tres") else f      # fade-in of the first tier after the hero trees
		var fo := f * q if path.ends_with("_tree0.tres") else f      # fade-out of the hero trees
		# bands that start at the camera (fade-in < 0) keep their start; NEVER stays out of reach
		m.set_shader_parameter("lod_range", Vector4(r.x * fi if r.x > 0.0 else r.x, r.y * fi if r.y > 0.0 else r.y,
			r.z * fo if r.z < 1.0e5 else r.z, r.w * fo if r.w < 1.0e5 else r.w))


## Vegetation: draw distance scales each tier's reach, quality trims foliage shadows and
## the full-detail tree radius. Rebuilds the streamed blocks when something changed.
func _apply_forest(streamer: Node, g: Dictionary) -> void:
	var data: Resource = streamer.get("data")
	if data == null:
		return
	if not data.has_meta("base_out"):
		var outs := []
		var shadows := []
		for t in data.tiers:
			outs.append(t.out)
			shadows.append(t.shadow)
		data.set_meta("base_out", outs)
		data.set_meta("base_shadow", shadows)
		data.set_meta("base_hero", data.hero_distance)
	var key := "%s|%s" % [g.vegetation_quality, g.vegetation_distance]
	if streamer.get_meta("veg_key", "") == key:
		return
	streamer.set_meta("veg_key", key)
	var outs: Array = data.get_meta("base_out")
	var shadows: Array = data.get_meta("base_shadow")
	for i in data.tiers.size():
		data.tiers[i].out = outs[i] * float(g.vegetation_distance)
		var sh: int = shadows[i]
		if g.vegetation_quality == "low" and sh == 1:
			sh = 0
		elif g.vegetation_quality == "medium" and sh == 1 and outs[i] < 60.0:
			sh = 0   # small plants stop casting shadows
		data.tiers[i].shadow = sh
	# full-detail trees: quality shrinks their radius; the tree0 -> tree1 hand-over moves with it
	var q: float = {"low": 0.6, "medium": 0.8, "high": 1.0}[g.vegetation_quality]
	data.hero_distance = data.get_meta("base_hero") * q * float(g.vegetation_distance)
	_scale_fades(streamer, data, float(g.vegetation_distance), q)
	# Drop streamed blocks so they come back with the new reach / shadow settings.
	var live: Array = streamer.get("_live")
	if live:
		for tier in live:
			for k in tier:
				RenderingServer.free_rid(tier[k][0])
				RenderingServer.free_rid(tier[k][1])
			tier.clear()
		streamer.set("_last", Vector3.INF)
		streamer.set("_hero_at", Vector3.INF)
