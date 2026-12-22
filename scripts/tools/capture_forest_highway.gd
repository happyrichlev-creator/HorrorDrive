extends SceneTree
## Renders review shots of ForestHighway.tscn to the folder given after "--".
## Run: godot --path <project> --resolution 1600x900 --script res://scripts/tools/capture_forest_highway.gd -- <out_dir>

const SHOTS := [
	# name, camera position, look-at target, fov
	["01_road_start_fp", Vector3(-252, 0, 1800), Vector3(-170, -6, 1560), 70.0],
	["02_aerial_pad_lake", Vector3(-80, 260, 1050), Vector3(120, 30, -700), 60.0],
	["03_overview_south", Vector3(0, 900, 2600), Vector3(0, 0, -400), 55.0],
	["04_pad_close", Vector3(40, 0, 720), Vector3(130, -3, 560), 65.0],
	["05_lake_river", Vector3(-150, 70, -700), Vector3(350, 10, -1350), 65.0],
	["06_top_down", Vector3(0, 3600, 0.1), Vector3(0, 0, 0), 70.0],
	# lake / river close-ups at standing height above the water line (y >= 10: absolute)
	["07_lake_rocky_shore", Vector3(322, 19.6, -1198), Vector3(230, 16.0, -1470), 70.0],
	["08_lake_beach", Vector3(590, 19.8, -1600), Vector3(330, 16.5, -1440), 70.0],
	["09_river_bend", Vector3(660, 40.0, -700), Vector3(610, 17.0, -560), 65.0],
	["10_lake_from_meadow", Vector3(-80, 26.0, -1050), Vector3(260, 14.0, -1520), 65.0],
]

var _out := ""
var _cam: Camera3D
var _terrain: Node
var _env: Environment
var _i := -1
var _wait := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_out = " ".join(args) if args.size() > 0 else OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(_out)
	var scene: Node = load("res://scenes/ForestHighway.tscn").instantiate()
	root.add_child(scene)
	_terrain = scene.get_node("Terrain3D")
	_cam = scene.get_node("Camera3D")
	_env = (scene.get_node("WorldEnvironment") as WorldEnvironment).environment
	_cam.far = 8000.0
	_cam.make_current()


func _process(_d: float) -> bool:
	if _wait > 0:
		_wait -= 1
		return false
	if _i >= 0:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(_out.path_join(SHOTS[_i][0] + ".png"))
		print("saved ", SHOTS[_i][0])
	_i += 1
	if _i >= SHOTS.size():
		return true
	var s: Array = SHOTS[_i]
	var p: Vector3 = s[1]
	var t: Vector3 = s[2]
	var data = _terrain.get("data")
	if p.y < 5.0:      # ground-relative: eye height above terrain
		p.y = data.get_height(p) + 1.4
		t.y += data.get_height(t)
	_env.fog_enabled = p.y < 1000.0
	_cam.fov = s[3]
	_cam.position = p
	_cam.look_at(t, Vector3.UP if absf(p.x - t.x) + absf(p.z - t.z) > 1.0 else Vector3.FORWARD)
	_wait = 90
	return false
