class_name FuelHose
extends MeshInstance3D
## A fuel hose with physics: a chain of points (Verlet) of a fixed length between the
## pump and the nozzle. It hangs, swings, drags over the ground, the island's kerb,
## the pump and the car, and does not stretch. Drawn as one smooth tube.

const POINTS := 26
const RADIUS := 0.0165
const SIDES := 8
const RINGS_PER_LINK := 2
const PASSES := 24                 ## Solver passes per tick: more = less stretch.
const DAMPING := 0.985
const GRIP := 0.55                 ## Part of the sideways slip lost while touching something.
const STIFF := 0.35                ## Resistance to sharp kinks.
const FITTING := 0.45              ## How firmly the fittings hold the hose's direction.
const STILL := 0.0004              ## Slower than this (m per tick) counts as lying still.
const SLIPS_AFTER := 0.6           ## Caught around a post and stretched this long (s), it slides off over the top.
const SLIPS_CLEAR := 0.12          ## The same with nothing between the two fittings: it only has to come round a corner.
const SLIP_TIME := 0.45            ## At least this long.
const FREE_ENDS := 2               ## Points next to either end that ignore obstacles (they sit in the fittings).

var length := 1.5
var exclude: Array[RID] = []

var _p := PackedVector3Array()     # Where the points are, world space.
var _q := PackedVector3Array()     # Where they were a tick ago.
var _start := Transform3D()        # Fittings: the hose leaves both along their -Y.
var _end := Transform3D()
var _solved_end := Vector3.ZERO
var _rest := 0
var _dirty := false
var _tight := 0.0                  # Seconds the hose has been overstretched, caught on something.
var _slip_left := 0.0
var _slipping := false             # Sliding off whatever it was caught on; only the ground counts meanwhile.


func _ready() -> void:
	top_level = true
	mesh = ArrayMesh.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.028, 0.027, 0.027)
	m.roughness = 0.6
	material_override = m
	visible = false
	set_physics_process(false)
	set_process(false)


## Hangs the hose in a loop between the two fittings and lets it settle.
func attach(from: Transform3D, to: Transform3D) -> void:
	_start = from.orthonormalized()
	_end = to.orthonormalized()
	global_transform = Transform3D(Basis.IDENTITY, _start.origin)
	var a := _start.origin
	var b := _end.origin
	var drop := maxf((length - a.distance_to(b)) * 0.5, 0.0)
	_p.resize(POINTS)
	for i in POINTS:
		var k := float(i) / (POINTS - 1)
		_p[i] = a.lerp(b, smoothstep(0.35, 0.65, k)) + Vector3.DOWN * drop * minf(minf(k, 1.0 - k) / 0.35, 1.0)
	_q = _p.duplicate()
	_solved_end = b
	_wake()
	visible = true
	set_physics_process(true)
	set_process(true)
	for i in 12:
		_solve(false)
	_q = _p.duplicate()


func detach() -> void:
	visible = false
	set_physics_process(false)
	set_process(false)


func move_end(to: Transform3D) -> void:
	var t := to.orthonormalized()
	if not t.is_equal_approx(_end):
		_end = t
		_wake()


## Length of the chain as it lies now.
func current_length() -> float:
	var sum := 0.0
	for i in POINTS - 1:
		sum += _p[i].distance_to(_p[i + 1])
	return sum


## Nothing solid on the straight line between the two fittings.
func is_way_clear() -> bool:
	var way := _end.origin - _start.origin
	var ray := PhysicsRayQueryParameters3D.create(_start.origin + way * 0.12, _end.origin - way * 0.05, 0xFFFFFFFF, exclude)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


## Lets go of whatever it is caught on.
func slip_off() -> void:
	_slipping = true
	_slip_left = SLIP_TIME
	_tight = 0.0
	_wake()


func points() -> PackedVector3Array:
	return _p


func _wake() -> void:
	_rest = 0
	_dirty = true


func _physics_process(delta: float) -> void:
	if _rest > 40:
		return
	var fall := Vector3.DOWN * 9.8 * delta * delta
	for i in range(1, POINTS - 1):
		var now := _p[i]
		_p[i] = now + (now - _q[i]) * DAMPING + fall
		_q[i] = now
	_solve(true)
	var over := current_length() / length - 1.0
	_tight = _tight + delta if over > 0.035 else 0.0
	_slip_left -= delta
	if _tight > SLIPS_AFTER or (_tight > SLIPS_CLEAR and is_way_clear()):
		slip_off()
	elif over < 0.015 and _slip_left <= 0.0:
		_slipping = false
	var fastest := 0.0
	for i in range(1, POINTS - 1):
		fastest = maxf(fastest, _p[i].distance_squared_to(_q[i]))
	_rest = _rest + 1 if fastest < STILL * STILL else 0
	_dirty = true


func _solve(collide: bool) -> void:
	var link := length / (POINTS - 1)
	var last := POINTS - 1
	_solved_end = _end.origin
	for pass_no in PASSES:
		_p[0] = _start.origin
		_p[last] = _end.origin
		if pass_no % 4 == 0:      # The fittings steer the first link; a taut hose bends it straight.
			_p[1] = _p[1].lerp(_start.origin - _start.basis.y * link, FITTING)
			_p[last - 1] = _p[last - 1].lerp(_end.origin - _end.basis.y * link, FITTING)
		# There and back again, so the pull reaches the whole chain evenly.
		var forward := pass_no % 2 == 0
		for n in last:
			var i := n if forward else last - 1 - n
			var d := _p[i + 1] - _p[i]
			var gap := d.length()
			if gap < 0.00001:
				continue
			var fix := d * ((gap - link) / gap)
			var wa := 0.0 if i == 0 else 1.0
			var wb := 0.0 if i + 1 == last else 1.0
			if wa + wb == 0.0:
				continue
			_p[i] += fix * (wa / (wa + wb))
			_p[i + 1] -= fix * (wb / (wa + wb))
		if pass_no % 4 == 0:
			for i in range(1, last - 2):
				var d := _p[i + 2] - _p[i]
				var gap := d.length()
				var least := link * 1.8
				if gap < least and gap > 0.00001:
					var push := d * ((gap - least) / gap * 0.5 * STIFF)
					if i > 1:
						_p[i] += push
					if i + 2 < last - 1:
						_p[i + 2] -= push
		if collide and (pass_no == PASSES / 2 or pass_no == PASSES - 1):
			_collide()


## Points are stopped on their way into anything solid and kept on top of the ground.
func _collide() -> void:
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	ray.exclude = exclude
	for i in range(1 + FREE_ENDS, POINTS - 1 - FREE_ENDS):
		var way := _p[i] - _q[i]
		var far := way.length()
		if far > 0.00001 and not _slipping:
			ray.from = _q[i]
			ray.to = _p[i] + way * (RADIUS / far)
			var hit := space.intersect_ray(ray)
			if not hit.is_empty() and hit.normal != Vector3.ZERO:
				var n: Vector3 = hit.normal
				var depth := RADIUS - (_p[i] - (hit.position as Vector3)).dot(n)
				if depth > 0.0:
					_p[i] += n * depth
					_drag(i, n)
		ray.from = _p[i] + Vector3.UP * 0.1
		ray.to = _p[i] + Vector3.DOWN * RADIUS
		var under := space.intersect_ray(ray)
		if not under.is_empty() and (under.normal as Vector3).y > 0.5:
			_p[i].y = (under.position as Vector3).y + RADIUS
			_drag(i, Vector3.UP)


func _drag(i: int, normal: Vector3) -> void:
	var slip := (_p[i] - _q[i]).slide(normal)
	_q[i] = _p[i] - slip * (1.0 - GRIP)


# ---------------------------------------------------------------- tube
func _process(_delta: float) -> void:
	if _dirty:
		_dirty = false
		_draw_tube()


func _draw_tube() -> void:
	# The nozzle moves every frame, the chain every tick: ease the last few points onto it.
	var c := PackedVector3Array()
	c.resize(POINTS)
	var late := _end.origin - _solved_end
	for i in POINTS:
		var k := clampf((i - (POINTS - 9)) / 7.0, 0.0, 1.0)
		c[i] = _p[i] + late * k - _start.origin
	c[POINTS - 1] = _end.origin - _start.origin
	var rings := (POINTS - 1) * RINGS_PER_LINK + 1
	var line := PackedVector3Array()
	line.resize(rings)
	for r in rings:
		var i := mini(r / RINGS_PER_LINK, POINTS - 2)
		var k := float(r - i * RINGS_PER_LINK) / RINGS_PER_LINK
		line[r] = c[i].cubic_interpolate(c[i + 1], c[maxi(i - 1, 0)], c[mini(i + 2, POINTS - 1)], k)
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var ix := PackedInt32Array()
	v.resize(rings * SIDES)
	nrm.resize(rings * SIDES)
	ix.resize((rings - 1) * SIDES * 6)
	var side := _start.basis.x
	var w := 0
	for r in rings:
		var f := (line[mini(r + 1, rings - 1)] - line[maxi(r - 1, 0)]).normalized()
		side = (side - f * side.dot(f)).normalized()       # Carried along the hose: no twists.
		var up := side.cross(f)
		for s in SIDES:
			var a := TAU * s / SIDES
			var out := side * cos(a) + up * sin(a)
			v[r * SIDES + s] = line[r] + out * RADIUS
			nrm[r * SIDES + s] = out
			if r < rings - 1:
				var here := r * SIDES + s
				var next := r * SIDES + (s + 1) % SIDES
				ix[w] = here
				ix[w + 1] = next
				ix[w + 2] = here + SIDES
				ix[w + 3] = next
				ix[w + 4] = next + SIDES
				ix[w + 5] = here + SIDES
				w += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_INDEX] = ix
	var am := mesh as ArrayMesh
	am.clear_surfaces()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)