@tool
class_name CarModel
extends Resource
## One kind of traffic car: its look, size, physics and sounds.
## Every traffic car is the same base scene (TrafficCar.tscn, a VehicleBody3D);
## TrafficAI.apply_model() reads one of these and configures the body, wheels,
## collision box, visuals and audio from it.
##
## Car space follows the player's car: +Z is forward, +X is left, +Y is up and
## the origin sits on the ground halfway between the axles.
## The measured fields (model transform, wheel positions, dimensions) are written
## by scripts/tools/build_traffic_car_models.gd and can be tuned by hand.

@export var display_name: String = "Car"
## Relative chance of this model being picked when a car spawns.
@export_range(0.0, 100.0, 0.1) var spawn_weight: float = 1.0

@export_group("Visual")
## The imported model (.glb). It is placed under the car with the transform below.
@export var model_scene: PackedScene
## Rotation (degrees) that turns the model so it faces +Z.
@export var model_rotation_deg: Vector3 = Vector3.ZERO
## Position of the model root in car space (after the rotation).
@export var model_offset: Vector3 = Vector3.ZERO
@export var model_scale: float = 1.0
## Optional wheel scene (a mesh facing the left side, centred on the axle).
## When empty, the wheel meshes inside model_scene are used: any MeshInstance3D
## whose name contains wheel_mesh_filter is attached to the nearest wheel.
@export var wheel_scene: PackedScene
@export var wheel_mesh_filter: String = "WheelStock"
## Meshes whose names contain one of these are only drawn up close (interior, badges...).
@export var detail_mesh_filters: PackedStringArray = PackedStringArray(["Interior", "Steering", "Badge", "Numberplate", "Plate_Badges", "doorcard", "Trunk_door_inner", "_inner"])
@export var detail_draw_distance: float = 35.0

@export_group("Body")
@export var mass: float = 1200.0
## Collision box size: width (X), height (Y), length (Z), in metres.
@export var dimensions: Vector3 = Vector3(1.75, 1.1, 4.4)
## Centre of the collision box in car space.
@export var collision_center: Vector3 = Vector3(0.0, 0.85, 0.0)
@export var center_of_mass: Vector3 = Vector3(0.0, 0.45, 0.1)

@export_group("Wheels")
@export var wheel_radius: float = 0.303
## Wheel centres at rest, in car space: front-left, front-right, rear-left, rear-right.
@export var wheel_positions: PackedVector3Array = PackedVector3Array([
	Vector3(0.75, 0.303, 1.3), Vector3(-0.75, 0.303, 1.3),
	Vector3(0.75, 0.303, -1.3), Vector3(-0.75, 0.303, -1.3)])
@export var suspension_rest_length: float = 0.25
@export var suspension_travel: float = 0.2
## Spring force per metre of compression divided by the car's mass (VehicleWheel3D units).
## 31.7 = the player's 38000 N/m on a 1200 kg car.
@export var suspension_stiffness: float = 31.7
@export var damping_compression: float = 2.6
@export var damping_relaxation: float = 2.9
## Tyre grip, like a friction coefficient (the player's car uses 1.15 front / 1.05 rear).
@export var friction_front: float = 1.15
@export var friction_rear: float = 1.05
@export_range(0.0, 1.0) var roll_influence: float = 0.12

@export_group("Engine")
## Total drive force at low speed in newtons (the player's car: 6500), split over the rear wheels.
@export var engine_force: float = 6500.0
## Total braking force in newtons (the player's car: 13000).
@export var brake_force: float = 13000.0
## Top speed in m/s (the player's car: 36).
@export var max_speed: float = 36.0
@export var max_steer_deg: float = 32.0
@export var steer_speed: float = 2.2       ## rad/s, like the player's car.
@export var high_speed_steer: float = 0.35 ## Steering left at top speed.
@export var air_drag: float = 0.42
@export var idle_rpm: float = 850.0
@export var redline_rpm: float = 6200.0
## Road speed (m/s) each gear reaches at the redline.
@export var gear_top_speeds: PackedFloat32Array = PackedFloat32Array([9.0, 16.0, 24.0, 31.0, 38.0])

@export_group("Driving style")
## Cruise speed as a fraction of the lane's speed limit (each car adds some random spread).
@export_range(0.3, 1.5) var cruise_factor: float = 1.0
## Lateral acceleration (m/s²) the driver accepts in corners.
@export var corner_lateral_accel: float = 3.2

@export_group("Sound")
@export var engine_stream: AudioStream
@export var tire_stream: AudioStream
@export var road_stream: AudioStream
@export var impact_stream: AudioStream
## Engine loop pitch at idle and at the redline.
@export var engine_pitch: Vector2 = Vector2(0.8, 1.8)
@export var engine_volume_db: float = -4.0
@export var tire_volume_db: float = 0.0
@export var road_volume_db: float = -6.0
@export var impact_volume_db: float = 2.0


## Picks a model with probability proportional to spawn_weight.
static func pick_weighted(models: Array[CarModel], rng: RandomNumberGenerator) -> CarModel:
	var total: float = 0.0
	for m in models:
		if m != null:
			total += maxf(m.spawn_weight, 0.0)
	if total <= 0.0:
		return null
	var r: float = rng.randf() * total
	for m in models:
		if m == null:
			continue
		r -= maxf(m.spawn_weight, 0.0)
		if r <= 0.0:
			return m
	return models.back()


## Front-to-rear axle distance.
func wheel_base() -> float:
	if wheel_positions.size() < 4:
		return 2.6
	return absf((wheel_positions[0].z + wheel_positions[1].z) - (wheel_positions[2].z + wheel_positions[3].z)) * 0.5


func model_transform() -> Transform3D:
	var r: Vector3 = model_rotation_deg * (PI / 180.0)
	var b := Basis.from_euler(r).scaled(Vector3.ONE * model_scale)
	return Transform3D(b, model_offset)
