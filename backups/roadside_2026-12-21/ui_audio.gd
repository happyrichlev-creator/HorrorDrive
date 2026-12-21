extends Node
## Autoload "UiAudio": short interface sounds shared by every menu.
## Plays on the "UI" bus when it exists (added with the audio settings), else Master.

const SOUNDS := {
	"hover": preload("res://ui/audio/ui_hover.wav"),
	"confirm": preload("res://ui/audio/ui_confirm.wav"),
	"back": preload("res://ui/audio/ui_back.wav"),
	"open": preload("res://ui/audio/ui_open.wav"),
	"close": preload("res://ui/audio/ui_close.wav"),
}
const VOICES := 6

var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last_hover_ms := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = &"UI" if AudioServer.get_bus_index(&"UI") != -1 else &"Master"
		add_child(p)
		_players.append(p)


## ---------------------------------------------------------------- menu ambience
## Quiet looping horror bed + wind under the main menu and the pause menu.
## Levels are the "full" volume; the Ambient bus slider scales them further.
const AMBIENCE := [
	["res://ui/audio/ambience/horror_ambience.mp3", -19.0],
	["res://ui/audio/ambience/wind_ambience.wav", -23.0],
]
var _amb: Array[AudioStreamPlayer] = []
var _amb_tw: Tween


func _make_ambience() -> void:
	for a in AMBIENCE:
		var stream: AudioStream = load(a[0])
		if stream is AudioStreamMP3:
			stream.loop = true
		elif stream is AudioStreamWAV:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_begin = 0
			stream.loop_end = int(stream.get_length() * stream.mix_rate)
		var p := AudioStreamPlayer.new()
		p.stream = stream
		p.bus = &"Ambient" if AudioServer.get_bus_index(&"Ambient") != -1 else &"Master"
		p.volume_db = -80.0
		p.set_meta("level", a[1])
		add_child(p)
		_amb.append(p)


## Fade the menu ambience in or out. Safe to call repeatedly.
func ambience(on: bool, fade := 1.5) -> void:
	if _amb.is_empty():
		_make_ambience()
	if _amb_tw:
		_amb_tw.kill()
	_amb_tw = create_tween().set_parallel()
	for i in _amb.size():
		var p := _amb[i]
		if on and not p.playing:
			p.volume_db = -60.0
			# Start the two loops at different points so they never line up the same way.
			p.play(randf() * maxf(p.stream.get_length() - 1.0, 0.0))
		var target: float = p.get_meta("level") if on else -60.0
		_amb_tw.tween_property(p, "volume_db", target, fade).set_trans(Tween.TRANS_SINE)
	if not on:
		_amb_tw.chain().tween_callback(func():
			for p in _amb:
				p.stop())


func play(id: String, volume_db := 0.0) -> void:
	if not SOUNDS.has(id):
		return
	if id == "hover":
		# Sweeping the mouse across a list shouldn't machine-gun ticks.
		var now := Time.get_ticks_msec()
		if now - _last_hover_ms < 45:
			return
		_last_hover_ms = now
	var p := _players[_next]
	_next = (_next + 1) % VOICES
	p.stream = SOUNDS[id]
	p.volume_db = volume_db
	p.pitch_scale = randf_range(0.97, 1.03) if id == "hover" else 1.0
	p.play()
