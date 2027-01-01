extends SkeletonModifier3D
## On top of Jeffrey's animations: turns neck and head towards a point, and moves the jaw while he speaks.

const YAW_LIMIT := 65.0
const PITCH_LIMIT := 30.0
const TURN_SPEED := 2.6          ## How fast the gaze follows, per second.

var look_at_point := Vector3.ZERO
var look_wanted := 0.0           ## 0 = the head does what the animation says, 1 = looks at the point.
var speaking := false

var _look := 0.0
var _gaze := Quaternion.IDENTITY
var _bones: Array[int] = []
var _jaw := -1
var _shut := Quaternion.IDENTITY
var _open := Quaternion.IDENTITY
var _face := Vector3.BACK        ## Where the face points, in the head bone's space.
var _time := 0.0
var _mouth := 0.0


## `talking` shows how far the jaw opens; `front` is the way the body faces, in the skeleton's space.
func setup(talking: Animation, front: Vector3) -> void:
	var sk := get_skeleton()
	_bones = [sk.find_bone("mixamorig_Neck"), sk.find_bone("mixamorig_Head")]
	_face = (sk.get_bone_global_rest(_bones[1]).basis.orthonormalized().inverse() * front).normalized()
	_jaw = sk.find_bone("Jaw")
	_shut = sk.get_bone_rest(_jaw).basis.get_rotation_quaternion()
	_open = _shut
	for t in talking.get_track_count():
		if talking.track_get_type(t) == Animation.TYPE_ROTATION_3D and String(talking.track_get_path(t)).ends_with(":Jaw"):
			for k in 80:
				var q := talking.rotation_track_interpolate(t, talking.length * k / 80.0)
				if q.angle_to(_shut) > _open.angle_to(_shut):
					_open = q
	if _open.dot(_shut) < 0.0:           # The same turn, written the long way round.
		_open = -_open


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or _bones.is_empty():
		return
	_look = lerpf(_look, look_wanted, 1.0 - exp(-TURN_SPEED * delta))
	if _look > 0.005:
		_turn_head(sk, delta)
	# The jaw belongs to this script alone, so that it rests when the text does.
	_time += delta
	var open := 0.0
	if speaking:
		open = clampf(0.5 + 0.45 * sin(_time * 17.0) + 0.35 * sin(_time * 10.7 + 1.3), 0.0, 1.0) * 1.3
	_mouth = lerpf(_mouth, open, 1.0 - exp(-22.0 * delta))
	sk.set_bone_pose_rotation(_jaw, _shut.slerpni(_open, _mouth))


func _turn_head(sk: Skeleton3D, delta: float) -> void:
	var head := sk.get_bone_global_pose(_bones[1])
	var now := (head.basis.orthonormalized() * _face).normalized()
	var to := (sk.global_transform.affine_inverse() * look_at_point - head.origin).normalized()
	var body := sk.get_bone_global_rest(_bones[1]).basis.orthonormalized() * _face
	# No further round than a neck goes.
	var up := (sk.global_basis.inverse() * Vector3.UP).normalized()
	var yaw := clampf(body.slide(up).signed_angle_to(to.slide(up), up), -deg_to_rad(YAW_LIMIT), deg_to_rad(YAW_LIMIT))
	var pitch := clampf(asin(clampf(to.dot(up), -1.0, 1.0)), -deg_to_rad(PITCH_LIMIT), deg_to_rad(PITCH_LIMIT))
	var flat := body.slide(up).normalized().rotated(up, yaw)
	to = (flat * cos(pitch) + up * sin(pitch)).normalized()
	_gaze = _gaze.slerp(Quaternion(now, to), 1.0 - exp(-7.0 * delta)).normalized()
	for i in 2:
		var bone := _bones[i]
		var part := Quaternion.IDENTITY.slerp(_gaze, _look * (0.35 if i == 0 else 0.65))
		var pose := sk.get_bone_global_pose(bone)
		pose.basis = Basis(part) * pose.basis
		sk.set_bone_global_pose(bone, pose)
