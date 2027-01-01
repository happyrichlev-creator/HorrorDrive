extends "res://ui/scripts/tools/build_interaction_sounds.gd"
## Generates the dialogue's sounds (no outside recordings) into dialogue/audio:
##   letter_jeffrey.wav, letter_hero.wav   one dull, short tick of a letter, each with its own pitch
##   next.wav                              going on to the next line
##   fridge_hum.wav (loop)                 the shop's old refrigerators
## Run: godot --headless --path <project> -s res://dialogue/tools/build_dialogue_sounds.gd


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://dialogue/audio"))
	_wav("../../dialogue/audio/letter_jeffrey", _letter(118.0, 61), false)
	_wav("../../dialogue/audio/letter_hero", _letter(176.0, 67), false)
	_wav("../../dialogue/audio/next", _next(), false)
	_wav("../../dialogue/audio/fridge_hum", _fridge(6.0), true)
	print("dialogue sounds written")
	quit()


## A low square tone with its edges rounded off and a little key click in front.
func _letter(pitch: float, seed_: int) -> PackedFloat32Array:
	var n := int(0.07 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var tone := signf(sin(TAU * pitch * t)) * 0.7 + sin(TAU * pitch * 2.0 * t) * 0.3
		lp = lerpf(lp, tone, 0.16)
		lp2 = lerpf(lp2, lp, 0.16)
		var shape := minf(t / 0.004, 1.0) * exp(-t * 34.0) * minf((n - i) / (0.012 * RATE), 1.0)
		var click := rng.randf_range(-1, 1) * exp(-t * 900.0) * 0.22
		out[i] = lp2 * shape * 0.95 + click
	return out


func _next() -> PackedFloat32Array:
	var n := int(0.09 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (_latch(t, 0.5) * 0.55 + sin(TAU * 210.0 * t) * exp(-t * 60.0) * 0.5) * minf((n - i) / (0.01 * RATE), 1.0)
	return out


## Compressor hum with whole cycles in the loop, a slow beat and a breath of the fan.
func _fridge(len_s: float) -> PackedFloat32Array:
	var n := int(len_s * RATE)
	var fade := int(0.4 * RATE)
	var out := PackedFloat32Array()
	out.resize(n + fade)
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	var lp := 0.0
	var lp2 := 0.0
	for i in n + fade:
		var t := float(i) / RATE
		var hum := sin(TAU * 60.0 * t) * 0.5 + sin(TAU * 120.0 * t) * 0.42 + sin(TAU * 180.0 * t) * 0.14 + sin(TAU * 240.0 * t) * 0.1 + sin(TAU * 359.5 * t) * 0.03
		hum *= 0.86 + 0.1 * sin(TAU * 0.5 * t) + 0.04 * sin(TAU * 7.0 * t)
		lp = lerpf(lp, rng.randf_range(-1, 1), 0.07)
		lp2 = lerpf(lp2, lp, 0.2)
		out[i] = hum * 0.42 + lp2 * 0.9
	for i in fade:
		out[i] = lerpf(out[n + i], out[i], float(i) / fade)
	out.resize(n)
	return out
