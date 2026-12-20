class_name InkjetSound
extends AudioStreamPlayer3D
## An inkjet printer at work: the head crossing the paper both ways, and the rollers that move it.

## Seconds of one crossing and of one step of the rollers.
const CROSS := 0.95
const STEP := 0.14

var _voices: AudioStreamPlaybackPolyphonic
var _ways: Array[AudioStreamWAV] = []
var _rollers: AudioStreamWAV
var _random := RandomNumberGenerator.new()
var _back := false


func _ready() -> void:
	_random.seed = 2002
	for pitch: float in [1.0, 0.94]:
		_ways.append(_crossing(pitch))
	_rollers = _turn()
	_voices = Synth.voices(self, 3, -17)


## Play the head crossing once, each time the other way.
func cross() -> void:
	_back = not _back
	_voices.play_stream(_ways[int(_back)], 0, 0, _random.randf_range(0.985, 1.015))


func roll() -> void:
	_voices.play_stream(_rollers, 0, -5, _random.randf_range(0.96, 1.04))


## A belt motor that runs up, whines along and brakes, with the hiss of the sliding head.
func _crossing(pitch: float) -> AudioStreamWAV:
	var samples := Synth.silence(CROSS)
	var turn := 0.0
	var air := 0.0
	for i in samples.size():
		var part := float(i) / samples.size()
		var speed := smoothstep(0.0, 0.13, part) * (1.0 - smoothstep(0.87, 1.0, part))
		turn += (90.0 + 330.0 * speed) * pitch / Synth.RATE
		air = lerpf(air, _random.randf_range(-1, 1), 0.12 + 0.3 * speed)
		var whine := 0.16 * sin(TAU * turn) + 0.07 * sin(TAU * turn * 2.0) \
				+ 0.04 * sin(TAU * turn * 5.0)
		samples[i] = speed * (whine + 0.3 * air)
		# The head knocks lightly where it turns round.
		if part > 0.965:
			samples[i] += 0.3 * _random.randf_range(-1, 1) * (1.0 - part) / 0.035
	return Synth.wave(samples)


## Two quick steps of the paper motor.
func _turn() -> AudioStreamWAV:
	var samples := Synth.silence(STEP)
	for i in samples.size():
		var part := fmod(2.0 * i / samples.size(), 1.0)
		var at := float(i) / Synth.RATE
		samples[i] = 0.3 * exp(-5.0 * part) * (signf(sin(TAU * 210.0 * at))
				* 0.4 + _random.randf_range(-0.5, 0.5))
	return Synth.wave(samples)
