class_name DiskSound
extends AudioStreamPlayer3D
## The hard disk of a virtual machine: spinning up, running, moving its heads and parking them.
## The heads follow the real reads and writes of the guest, the same count that blinks the light.

const RATE := 22050
## The service counts reads and writes about this often. The seeks of one report are spread over it.
const REPORT := 0.2
const MOST := 11
## Lengths of a head movement in seconds, from the next track to right across the disk.
const REACH: Array[float] = [0.0025, 0.004, 0.006, 0.008, 0.011, 0.015]
const SPIN_UP := 3.2
const SEEK_DB := -5.0
const IDLE_DB := -19.0

var machine: VirtualMachine
## Head movements since the start, for checks.
var seeks := 0
var _seen := 0
var _due: Array[float] = []
var _busy := false
var _idle := -1
var _spinning := false
var _starts := 0
var _clock := 0.0
var _random := RandomNumberGenerator.new()
var _voices: AudioStreamPlaybackPolyphonic
var _short: Array[AudioStreamWAV] = []
var _up: AudioStreamWAV
var _run: AudioStreamWAV
var _park: AudioStreamWAV


func _ready() -> void:
	_random.seed = 5400
	for reach in REACH:
		for take in 2:
			_short.append(_seek(reach))
	_up = _spin(SPIN_UP, 0.0, 1.0)
	_run = _spin(2.0, 1.0, 1.0)
	_run.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_run.loop_end = int(2.0 * RATE)
	_park = _spin(2.4, 1.0, 0.0)
	var voices := AudioStreamPolyphonic.new()
	voices.polyphony = 24
	stream = voices
	volume_db = -14
	max_db = -8
	unit_size = 1.5
	play()
	_voices = get_stream_playback()
	machine.changed.connect(_power)
	_power()


## How many head movements stand for this many reads and writes. Most in a burst are neighbours,
## which a real disk reads without moving.
static func movements(operations: int) -> int:
	return clampi(ceili(sqrt(operations) * 0.8), 0, MOST)


func _process(delta: float) -> void:
	_clock += delta
	if machine.disk < _seen:
		_seen = machine.disk
	var fresh := machine.disk - _seen
	_seen = machine.disk
	if fresh and _spinning:
		var count := movements(fresh)
		_busy = count > 4
		for i in count:
			_due.append(_clock + REPORT * (i + _random.randf_range(0.0, 0.7)) / count)
	while _due and _due[0] <= _clock:
		_due.pop_front()
		_move()


func _move() -> void:
	seeks += 1
	# A busy disk chatters between near tracks. A lone request often crosses the disk.
	var far := _random.randf() ** (2.2 if _busy else 0.8)
	var pick := mini(int(far * _short.size()), _short.size() - 1)
	var loud := SEEK_DB + 5.0 * far + _random.randf_range(-2.0, 1.0)
	_voices.play_stream(_short[pick], 0, loud, _random.randf_range(0.94, 1.07))


func _power() -> void:
	var on := machine.is_on()
	if on == _spinning:
		return
	_spinning = on
	_due.clear()
	_seen = machine.disk
	if _idle >= 0:
		_voices.stop_stream(_idle)
	_idle = _voices.play_stream(_up if on else _park, 0, IDLE_DB)
	if on:
		_starts += 1
		# The spin-up sound stops while the game is paused, so this has to wait as well.
		var timer := get_tree().create_timer(SPIN_UP - 0.03, false)
		timer.timeout.connect(_settle.bind(_starts))
	else:
		_voices.play_stream(_short[-1], 0, SEEK_DB + 4.0, 0.7)


func _settle(start: int) -> void:
	if _spinning and start == _starts:
		_idle = _voices.play_stream(_run, 0, IDLE_DB)


## The arm starts with one knock and stops with another. The gap between them is the distance.
func _seek(reach: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(int(0.07 * RATE))
	var ring := _random.randf_range(0.92, 1.08)
	for knock: Array in [[0.001, 0.75], [0.001 + reach, 1.0]]:
		var first := int(knock[0] * RATE)
		for i in range(first, samples.size()):
			var t := float(i - first) / RATE
			var body := sin(TAU * 210 * ring * t) * exp(-t * 95) * 0.5
			var arm := sin(TAU * 1150 * ring * t) * exp(-t * 320) * 0.55
			var tick := sin(TAU * 3400 * ring * t) * exp(-t * 900) * 0.4
			var grit := _random.randf_range(-1, 1) * exp(-t * 700) * 0.3
			samples[i] += (body + arm + tick + grit) * knock[1] * 0.55
	return wave(samples)


## The spindle at 5400 turns a minute, with its bearing whine, moving between two speeds.
func _spin(seconds: float, from: float, to: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(int(seconds * RATE))
	var turn := 0.0
	var air := 0.0
	for i in samples.size():
		var part := float(i) / samples.size()
		var speed := lerpf(from, to, 1.0 - (1.0 - part) ** 2)
		turn += 90.0 * speed / RATE
		air = lerpf(air, _random.randf_range(-1, 1), 0.2)
		var edge := minf(1.0, minf(i, samples.size() - i) / 200.0) if from == to else 1.0
		samples[i] = speed * edge * (0.3 * sin(TAU * turn) + 0.12 * sin(TAU * turn * 4) \
				+ 0.07 * sin(TAU * turn * 12) + 0.35 * air)
	return wave(samples)


static func wave(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, roundi(clampf(samples[i], -1, 1) * 32000))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = RATE
	sound.data = data
	return sound
