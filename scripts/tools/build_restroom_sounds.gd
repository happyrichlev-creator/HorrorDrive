extends SceneTree
## Synthesizes the restroom's sounds (no recordings): a running tap, the flush, a trickle into water and onto a
## hard surface, and the knock of a plastic or metal lid. Saved as AudioStreamWAV resources, loops included.
##   godot --headless --path <project> -s res://scripts/tools/build_restroom_sounds.gd

const RATE := 44100
const OUT := "res://ui/audio/restroom/"

var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	_rng.seed = 5
	_save("tap", _looped(_water(3.4, 1400.0, 0.75, 26.0, 700.0, 2400.0, 0.35), 0.4), 0.5, true)
	_save("trickle_water", _looped(_water(3.4, 2600.0, 0.16, 85.0, 420.0, 1700.0, 1.0), 0.4), 0.55, true)
	_save("trickle_hard", _looped(_water(3.4, 3600.0, 0.55, 60.0, 1500.0, 4200.0, 0.22), 0.4), 0.4, true)
	_save("flush", _flush(), 0.8, false)
	_save("lid_plastic", _knock(0.28, [410.0, 905.0, 1630.0, 2480.0], 0.03), 0.6, false)
	_save("lid_metal", _knock(0.9, [148.0, 233.0, 391.0, 640.0, 1120.0], 0.14), 0.8, false)
	quit()


## Band-passed noise for the stream plus short falling-water bubbles (rising sine chirps).
func _water(secs: float, centre: float, hiss: float, bubbles: float, lo: float, hi: float, bubble_amp: float) -> PackedFloat32Array:
	var n := int(secs * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var low := 0.0
	var band := 0.0
	var f := 2.0 * sin(PI * centre / RATE)
	var wob := 0.0
	for i in n:
		wob += (_rng.randf_range(-1.0, 1.0) - wob) * 0.0006
		low += f * band
		var high := _rng.randf_range(-1.0, 1.0) - low - 0.9 * band
		band += f * high
		out[i] = band * hiss * (0.8 + wob * 12.0)
	for b in int(secs * bubbles):
		_bubble(out, _rng.randi_range(0, n - 1), _rng.randf_range(lo, hi), _rng.randf_range(0.01, 0.045), bubble_amp * _rng.randf_range(0.15, 1.0))
	return out


func _bubble(out: PackedFloat32Array, at: int, freq: float, secs: float, amp: float) -> void:
	var n := int(secs * RATE)
	var ph := 0.0
	for i in n:
		if at + i >= out.size():
			return
		var t := float(i) / n
		ph += TAU * freq * (1.0 + 0.5 * t) / RATE
		out[at + i] += sin(ph) * amp * minf(t * 14.0, 1.0) * exp(-4.5 * t)


## Cross-fades the tail into the head so the loop has no seam.
func _looped(x: PackedFloat32Array, fade: float) -> PackedFloat32Array:
	var k := int(fade * RATE)
	var n := x.size() - k
	var out := x.slice(0, n)
	for i in k:
		var t := float(i) / k
		out[i] = x[i] * sqrt(t) + x[n + i] * sqrt(1.0 - t)
	return out


func _flush() -> PackedFloat32Array:
	var secs := 7.5
	var rush := _water(secs, 620.0, 1.0, 55.0, 130.0, 520.0, 0.7)
	var fill := _water(secs, 3100.0, 0.5, 8.0, 900.0, 2000.0, 0.12)
	var out := PackedFloat32Array()
	out.resize(rush.size())
	for i in out.size():
		var t := float(i) / RATE
		var a := smoothstep(0.1, 0.55, t) * (1.0 - smoothstep(2.3, 4.0, t))
		var gulp := exp(-pow((t - 3.7) / 0.35, 2.0)) * (0.5 + 0.5 * sin(TAU * 9.0 * t))
		var b := smoothstep(0.9, 1.8, t) * (1.0 - smoothstep(5.4, 7.4, t))
		out[i] = rush[i] * (a + gulp * 0.8) + fill[i] * b * 0.45
	for i in int(0.07 * RATE):                # The lever's clunk.
		out[i] += sin(TAU * 190.0 * i / RATE) * exp(-60.0 * i / RATE) * 0.6 + _rng.randf_range(-0.3, 0.3) * exp(-160.0 * i / RATE)
	return out


func _knock(secs: float, modes: Array, decay: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(secs * RATE))
	for i in out.size():
		var t := float(i) / RATE
		var v := _rng.randf_range(-0.6, 0.6) * exp(-t / 0.006)
		for m in modes.size():
			v += sin(TAU * modes[m] * t + m) * exp(-t * (1.0 + m * 0.6) / decay) / (1.0 + m * 0.7)
		out[i] = v
	return out


func _save(name: String, x: PackedFloat32Array, peak: float, loop: bool) -> void:
	var top := 0.0001
	for v in x:
		top = maxf(top, absf(v))
	var fade := mini(int(0.01 * RATE), x.size())
	var data := PackedByteArray()
	data.resize(x.size() * 2)
	for i in x.size():
		var v := x[i] / top * peak
		if not loop:
			v *= minf(float(x.size() - 1 - i) / fade, 1.0)
		data.encode_s16(i * 2, int(v * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = x.size()
	print(name, "  ", error_string(ResourceSaver.save(w, OUT + name + ".res", ResourceSaver.FLAG_COMPRESS)), "  %.1f s" % w.get_length())
