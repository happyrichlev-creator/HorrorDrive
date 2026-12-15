extends SceneTree
## Builds res://vehicles/car/Car.tscn from the imported Fairheaven LT 80 model.

const SRC := "res://Car Assets/fairheaven_lt_80_-_low_poly_model.glb"
const OUT := "res://vehicles/car/"
const P := "Fairheaven_LT80_"

var F: Transform3D            # model space -> car space (front +Z, origin on ground, centred)
var mat_cache := {}
var parts := {}               # short name -> {mesh, xf}
var owner_node: Node3D
const NAMES := {
	"body": "BodyShell", "Bottom": "Underbody", "Suspension": "Suspension", "Grand_Trim": "Trim",
	"Bumper_Front": "BumperFront", "bumper_rear": "BumperRear", "Front_Plate": "FrontPanel",
	"Front_Plate_Inner": "FrontPanelInner", "Numberplate_Front": "NumberPlateFront",
	"Numberplate_Rear": "NumberPlateRear", "Front_Plate_Badges": "BadgesFront",
	"trunk_door_Badges": "BadgesRear", "Hood": "HoodPanel", "trunk_door": "TrunkLidOuter",
	"Trunk_door_inner": "TrunkLidInner", "Windshield": "Windshield", "Glass_Rear": "RearWindow",
	"Glass_Body": "CabinGlass", "Glass_Driver001": "DriverWindow", "Glass_Passanger001": "PassengerWindow",
	"Interior": "Cabin", "Interior_Trim": "InteriorTrim", "Steering": "SteeringWheelMesh",
	"WheelHubcaps_FL": "Wheel", "WheelHubcaps_FR": "Wheel", "WheelHubcaps_RL": "Wheel", "WheelHubcaps_RR": "Wheel",
	"Headlights": "HeadlightLamps", "Headlights_Glass": "HeadlightGlass", "Taillights_Glass": "TaillightGlass",
	"Brakelights": "BrakeLamps", "Reverse": "ReverseLamps",
}

func xf(n: Node3D, top: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c: Node = n
	while c != top:
		t = (c as Node3D).transform * t
		c = c.get_parent()
	return t

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(OUT + "meshes")
	DirAccess.make_dir_recursive_absolute(OUT + "materials")
	var src := (load(SRC) as PackedScene).instantiate()
	for mi in src.find_children("*", "MeshInstance3D", true, false):
		var n := String(mi.get_parent().get_parent().name).trim_prefix(P)
		parts[n] = {"mesh": mi.mesh, "xf": xf(mi, src)}
	# Whole-model bounds, to centre the car.
	var box := AABB()
	var first := true
	for k in parts:
		var b: AABB = parts[k].xf * parts[k].mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var c := box.get_center()
	var rot := Basis(Vector3.UP, -PI / 2.0)          # model front (+X) -> +Z
	F = Transform3D(rot, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -Vector3(c.x, box.position.y, c.z))
	print("model bounds ", box)

	var car := StaticBody3D.new()
	car.name = "Car"
	owner_node = car
	car.set_script(load(OUT + "car.gd"))

	# ---------------- Body ----------------
	var body := add_node(car, Node3D.new(), "Body")
	for k in ["body", "Bottom", "Suspension", "Grand_Trim", "Bumper_Front", "bumper_rear",
			"Front_Plate", "Front_Plate_Inner", "Numberplate_Front", "Numberplate_Rear",
			"Front_Plate_Badges", "trunk_door_Badges"]:
		add_part(body, k, Transform3D.IDENTITY)
	# Hood hinged at its rear edge, trunk lid hinged at its front edge.
	var hb := car_aabb("Hood")
	var hood := add_node(body, Node3D.new(), "Hood", Transform3D(Basis.IDENTITY, Vector3(0, hb.end.y, hb.position.z)))
	add_part(hood, "Hood", hood.transform)
	var tb := car_aabb("trunk_door")
	var trunk := add_node(body, Node3D.new(), "TrunkLid", Transform3D(Basis.IDENTITY, Vector3(0, tb.end.y, tb.end.z)))
	add_part(trunk, "trunk_door", trunk.transform)
	add_part(trunk, "Trunk_door_inner", trunk.transform)
	var glass := add_node(body, Node3D.new(), "Glass")
	for k in ["Windshield", "Glass_Rear", "Glass_Body", "Glass_Driver001", "Glass_Passanger001"]:
		add_part(glass, k, Transform3D.IDENTITY)

	# ---------------- Interior ----------------
	var interior := add_node(car, Node3D.new(), "Interior")
	add_part(interior, "Interior", Transform3D.IDENTITY)
	add_part(interior, "Interior_Trim", Transform3D.IDENTITY)
	# Steering wheel: pivot at the hub, local -Z points down the column towards the dash,
	# so rotating around local Z turns the wheel.
	var sb := car_aabb("Steering")
	var col := (F.basis * Vector3(0.879431, -0.476025, -0.00027)).normalized()   # column axis (PCA of the rim)
	var zb := -col
	var xb := Vector3.UP.cross(zb).normalized()
	var yb := zb.cross(xb).normalized()
	var sw := add_node(interior, Node3D.new(), "SteeringWheel", Transform3D(Basis(xb, yb, zb), sb.get_center()))
	add_part(sw, "Steering", sw.transform)
	var seat := add_node(interior, Marker3D.new(), "DriverCamera",
		Transform3D(Basis(Vector3.UP, PI), sb.get_center() + Vector3(0, 0.33, -0.58)))

	# ---------------- Wheels ----------------
	var wheels := add_node(car, Node3D.new(), "Wheels")
	for k in ["WheelHubcaps_FL", "WheelHubcaps_FR", "WheelHubcaps_RL", "WheelHubcaps_RR"]:
		var wb := car_aabb(k)
		var ctr := wb.get_center()
		# Name by real position (the source file swaps RL/RR). Car faces +Z, so left is +X.
		var nm := "Wheel" + ("F" if ctr.z > 0 else "R") + ("L" if ctr.x > 0 else "R")
		var w := add_node(wheels, Node3D.new(), nm, Transform3D(Basis.IDENTITY, ctr))
		add_part(w, k, w.transform, "WheelMesh", "wheel_" + nm.substr(5).to_lower())
		print(nm, " centre ", ctr, " radius ", wb.size.y / 2.0, " width ", wb.size.x)

	# ---------------- Lights ----------------
	var lights := add_node(car, Node3D.new(), "Lights")
	add_part(lights, "Headlights", Transform3D.IDENTITY)
	add_part(lights, "Headlights_Glass", Transform3D.IDENTITY)
	add_part(lights, "Taillights_Glass", Transform3D.IDENTITY)
	add_part(lights, "Brakelights", Transform3D.IDENTITY)
	add_part(lights, "Reverse", Transform3D.IDENTITY)
	var hl := car_aabb("Headlights")
	var tl := car_aabb("Brakelights")
	var rv := car_aabb("Reverse")
	for side in [1, -1]:
		var sname := "L" if side > 0 else "R"
		var s := SpotLight3D.new()
		s.light_color = Color(1.0, 0.92, 0.78)
		s.light_energy = 3.0
		s.spot_range = 40.0
		s.spot_angle = 28.0
		s.spot_attenuation = 0.8
		s.shadow_enabled = true
		# SpotLight shines along its -Z; turn it to face forward (+Z), tilted slightly down.
		var b := Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, deg_to_rad(4.0))
		add_node(lights, s, "Headlight" + sname,
			Transform3D(b, Vector3(side * hl.size.x * 0.38, hl.get_center().y, hl.end.z + 0.05)))
		var o := OmniLight3D.new()
		o.light_color = Color(1.0, 0.05, 0.03)
		o.light_energy = 0.6
		o.omni_range = 1.5
		add_node(lights, o, "TailLight" + sname,
			Transform3D(Basis.IDENTITY, Vector3(side * tl.size.x * 0.38, tl.get_center().y, tl.position.z - 0.08)))
		var r := OmniLight3D.new()
		r.light_color = Color(1, 1, 1)
		r.light_energy = 1.0
		r.omni_range = 3.0
		r.visible = false
		add_node(lights, r, "ReverseLight" + sname,
			Transform3D(Basis.IDENTITY, Vector3(side * rv.size.x * 0.38, rv.get_center().y, rv.position.z - 0.08)))

	# ---------------- Collision ----------------
	var pts := PackedVector3Array()
	for k in ["body", "Bottom", "Bumper_Front", "bumper_rear", "Front_Plate", "Hood", "trunk_door"]:
		pts.append_array(baked_points(k))
	var am := ArrayMesh.new()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	while pts.size() % 3 != 0:
		pts.append(pts[0])
	arr[Mesh.ARRAY_VERTEX] = pts
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var hull: ConvexPolygonShape3D = am.create_convex_shape(true, false)
	print("hull points ", hull.points.size())
	var cs := CollisionShape3D.new()
	cs.shape = hull
	add_node(car, cs, "BodyCollision")
	for k in ["WheelHubcaps_FL", "WheelHubcaps_FR", "WheelHubcaps_RL", "WheelHubcaps_RR"]:
		var wb := car_aabb(k)
		var cyl := CylinderShape3D.new()
		cyl.radius = wb.size.y / 2.0
		cyl.height = wb.size.x
		var wc := CollisionShape3D.new()
		wc.shape = cyl
		var nm := "Wheel" + ("F" if wb.get_center().z > 0 else "R") + ("L" if wb.get_center().x > 0 else "R") + "Collision"
		add_node(car, wc, nm, Transform3D(Basis(Vector3.BACK, PI / 2.0), wb.get_center()))

	var ps := PackedScene.new()
	var err := ps.pack(car)
	print("pack ", err)
	err = ResourceSaver.save(ps, OUT + "Car.tscn")
	print("save ", err)
	quit()

func add_node(parent: Node, n: Node3D, nm: String, t := Transform3D.IDENTITY) -> Node3D:
	n.name = nm
	n.transform = to_local(parent, t)
	parent.add_child(n)
	n.owner = owner_node
	return n

# Converts a transform given in car space into the parent's local space.
func to_local(parent: Node, t: Transform3D) -> Transform3D:
	var p := Transform3D.IDENTITY
	var c: Node = parent
	while c != owner_node and c != null:
		p = (c as Node3D).transform * p
		c = c.get_parent()
	return p.affine_inverse() * t

func car_aabb(k: String) -> AABB:
	return (F * parts[k].xf) * parts[k].mesh.get_aabb()

func baked_points(k: String) -> PackedVector3Array:
	var t: Transform3D = F * parts[k].xf
	var out := PackedVector3Array()
	var m: Mesh = parts[k].mesh
	for s in m.get_surface_count():
		for v in m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			out.append(t * v)
	return out

func material_for(m: Material) -> Material:
	if mat_cache.has(m):
		return mat_cache[m]
	var path := OUT + "materials/" + m.resource_name + ".tres"
	var copy: Material = m.duplicate()
	copy.resource_name = m.resource_name
	ResourceSaver.save(copy, path)
	var saved: Material = load(path)
	mat_cache[m] = saved
	return saved

# Bakes a part's full source transform into its vertices, relative to `pivot` (car space),
# so every node ends up with a clean, unscaled transform.
func add_part(parent: Node3D, k: String, pivot: Transform3D, nm := "", file := "") -> MeshInstance3D:
	var src: Mesh = parts[k].mesh
	var t: Transform3D = pivot.affine_inverse() * F * parts[k].xf
	var nbasis := t.basis.inverse().transposed()
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var a: Array = src.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		for i in v.size():
			v[i] = t * v[i]
		a[Mesh.ARRAY_VERTEX] = v
		if a[Mesh.ARRAY_NORMAL] != null:
			var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			for i in n.size():
				n[i] = (nbasis * n[i]).normalized()
			a[Mesh.ARRAY_NORMAL] = n
		if a[Mesh.ARRAY_TANGENT] != null:
			var tg: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
			for i in range(0, tg.size(), 4):
				var tv := (t.basis * Vector3(tg[i], tg[i + 1], tg[i + 2])).normalized()
				tg[i] = tv.x; tg[i + 1] = tv.y; tg[i + 2] = tv.z
			a[Mesh.ARRAY_TANGENT] = tg
		var fmt: int = src.surface_get_format(s)
		var flags := 0
		for ci in 4:
			flags |= fmt & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << (Mesh.ARRAY_FORMAT_CUSTOM_BASE + ci * Mesh.ARRAY_FORMAT_CUSTOM_BITS))
		out.add_surface_from_arrays(src.surface_get_primitive_type(s), a, [], {}, flags)
		out.surface_set_material(s, material_for(src.surface_get_material(s)))
		out.surface_set_name(s, src.surface_get_name(s))
	if nm == "":
		nm = NAMES[k]
	if file == "":
		file = nm.to_snake_case()
	var mpath := OUT + "meshes/" + file + ".res"
	ResourceSaver.save(out, mpath)
	var mi := MeshInstance3D.new()
	mi.mesh = load(mpath)
	add_node(parent, mi, nm, pivot)
	return mi
