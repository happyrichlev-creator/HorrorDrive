extends SceneTree
## Generates the interaction sound effects (no external assets):
##   ui/audio/sfx_door_open.wav, sfx_door_close.wav, sfx_fuel_pump.wav (loop),
##   sfx_fuel_done.wav, sfx_door_locked.wav, sfx_cash_register.wav
## Run: godot --headless -s res://ui/scripts/tools/build_interaction_sounds.gd

const RATE := 44100


func _initialize() -> void:
	_wav("sfx_door_open", _door(true), false)
	_wav("sfx_door_close", _door(false), false)
	_wav("sfx_fuel_pump", _pump(2.0), true)
	_wav("sfx_fuel_done", _clunk(), false)
	_wav("sfx_door_locked", _locked(), false)
	_wav("sfx_cash_register", _register(), false)
	print("interaction sounds written")
	quit()


func _wav(name: String, samples: PackedFloat32Array, loop: bool) -> void:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	w.save_to_wav("res://ui/audio/%s.wav" % name)


func _latch(t: float, pitch: float) -> float:
	if t < 0.0:
		return 0.0
	return (sin(TAU * 2100.0 * pitch * t) * 0.6 + sin(TAU * 3400.0 * pitch * t) * 0.4) * exp(-t * 120.0)


# Latch click, a dry wooden creak, and (closing) a dull thud against the frame.
func _door(opening: bool) -> PackedFloat32Array:
	var len_s := 1.0 if opening else 0.85
	var n := int(len_s * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41 if opening else 43
	var lp := 0.0
	var phase := 0.0
	var creak_start := 0.06 if opening else 0.0
	var creak_len := 0.55 if opening else 0.32
	var thud_at := 0.36
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		# Creak: a slow stick-slip buzz, pitch wandering, through a soft filter.
		var ct := t - creak_start
		if ct > 0.0 and ct < creak_len:
			var x := ct / creak_len
			var f := lerpf(210.0, 330.0, x) + sin(ct * 23.0) * 40.0 + sin(ct * 7.0) * 25.0
			phase += f / RATE
			var pulse := pow(fmod(phase, 1.0), 6.0)
			lp = lerpf(lp, pulse + rng.randf_range(-0.15, 0.15), 0.18)
			s += lp * sin(PI * x) * 0.55
		if opening:
			s += _latch(t, 1.0) * 0.35
		else:
			var tt := t - thud_at
			if tt > 0.0:
				var body := sin(TAU * lerpf(120.0, 60.0, minf(tt * 10.0, 1.0)) * tt) * exp(-tt * 18.0)
				s += body * 0.75 + _latch(tt - 0.015, 0.9) * 0.3
				s += rng.randf_range(-1, 1) * exp(-tt * 40.0) * 0.12
		out[i] = s * 0.8
	return out


# Electric pump hum and fuel flow. Whole cycles in `len_s`, so it loops cleanly.
func _pump(len_s: float) -> PackedFloat32Array:
	var n := int(len_s * RATE)
	var fade := int(0.05 * RATE)
	var out := PackedFloat32Array()
	out.resize(n + fade)
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var lp := 0.0
	var lp2 := 0.0
	for i in n + fade:
		var t := float(i) / RATE
		var hum := sin(TAU * 100.0 * t) * 0.5 + sin(TAU * 200.0 * t) * 0.22 + sin(TAU * 300.0 * t) * 0.1
		hum *= 0.85 + 0.15 * sin(TAU * 4.0 * t)
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.12)
		lp2 = lerpf(lp2, lp, 0.3)
		var flow := lp2 * (0.8 + 0.2 * sin(TAU * 1.5 * t))
		out[i] = (hum * 0.32 + flow * 0.9) * 0.55
	# The start continues the tail past the loop point, then cross-fades back to
	# itself, so the wrap from the last sample to the first is seamless.
	for i in fade:
		var a := float(i) / fade
		out[i] = lerpf(out[n + i], out[i], a)
	out.resize(n)
	return out


# Nozzle trigger released / pump stops.
func _clunk() -> PackedFloat32Array:
	var n := int(0.35 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (sin(TAU * 140.0 * t) * exp(-t * 25.0) * 0.6 + _latch(t, 0.7) * 0.5) * 0.8
	return out


# "Ka-ching": keys and drawer clack, then the bell.
func _register() -> PackedFloat32Array:
	var n := int(1.7 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 59
	var partials := [[1.0, 1.0, 3.2], [1.004, 0.5, 3.4], [2.76, 0.45, 6.0], [5.4, 0.22, 11.0]]
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for h in [[0.0, 0.6], [0.09, 0.9]]:
			var ht: float = t - h[0]
			if ht >= 0.0:
				s += h[1] * (_latch(ht, 0.6) * 0.45 + sin(TAU * 170.0 * ht) * exp(-ht * 45.0) * 0.4 + rng.randf_range(-1, 1) * exp(-ht * 90.0) * 0.3)
		var bt := t - 0.13
		if bt >= 0.0:
			for p in partials:
				s += sin(TAU * 1860.0 * p[0] * bt) * exp(-bt * p[2]) * p[1] * 0.36 * minf(bt * 900.0, 1.0)
		out[i] = s * 0.75 * minf((n - i) / (0.1 * RATE), 1.0)
	return out


# Handle pulled twice against a dead bolt: latch clicks, the slab knocking in its
# frame and a loose rattle of the lever.
func _locked() -> PackedFloat32Array:
	var n := int(0.85 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 47
	var hits := [[0.0, 0.25, 1.0], [0.07, 0.8, 0.95], [0.155, 0.45, 1.08], [0.30, 0.65, 0.9], [0.385, 0.35, 1.04], [0.47, 0.16, 1.15]]
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.35)
		for h in hits:
			var ht: float = t - h[0]
			if ht < 0.0:
				continue
			var amp: float = h[1]
			var pitch: float = h[2]
			var body := sin(TAU * 96.0 * pitch * ht) * exp(-ht * 34.0) + sin(TAU * 171.0 * pitch * ht) * exp(-ht * 48.0) * 0.5
			s += amp * (body * 0.6 + _latch(ht, 0.62 * pitch) * 0.5 + _latch(ht - 0.012, 0.95 * pitch) * 0.28 + lp * exp(-ht * 70.0) * 0.5)
		out[i] = s * 0.75
	return out
