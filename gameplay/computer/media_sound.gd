class_name MediaSound
extends AudioStreamPlayer3D
## The CD and floppy drives of a tower: the tray, the disks going in and out, and reading.
## Reading follows the CD requests of the guest and its control of the floppy motor.

const INSERT := preload("res://assets/office/office_floppy_insert.ogg")
const EJECT := preload("res://assets/office/office_floppy_eject.ogg")
const ACCESS: Array[AudioStream] = [
	preload("res://assets/office/office_floppy_access1.ogg"),
	preload("res://assets/office/office_floppy_access2.ogg"),
	preload("res://assets/office/office_floppy_access3.ogg"),
	preload("res://assets/office/office_floppy_access4.ogg"),
	preload("res://assets/office/office_floppy_access5.ogg"),
	preload("res://assets/office/office_floppy_access6.ogg"),
]
const RATE := DiskSound.RATE
const SPIN_UP := 1.8
const SPIN_DOWN := 1.6
## An idle disc stops after this many seconds.
const REST := 12.0
const DISC_DB := -15.0
const SLED_DB := -9.0
const TRAY_DB := -8.0
const FLOPPY_DB := -2.0

var drives: MediaDrives
## Recordings and laser movements played for reads since the start, for checks.
var floppy_reads := 0
var cd_reads := 0
## Whether the disc turns.
var turning := false
var _seen := 0
var _clock := 0.0
var _loaded := false
var _rest_at := 0.0
## When the spin-up recording gives way to the steady one. Infinite while nothing is due.
var _steady_at := INF
var _sled_at := 0.0
var _floppy_at := 0.0
var _disc := -1
var _random := RandomNumberGenerator.new()
var _voices: AudioStreamPlaybackPolyphonic
var _up: AudioStreamWAV
var _run: AudioStreamWAV
var _down: AudioStreamWAV
var _opening: AudioStreamWAV
var _closing: AudioStreamWAV
var _sled: Array[AudioStreamWAV] = []


func _ready() -> void:
	_random.seed = 1440
	_up = _whirl(SPIN_UP, 0.0, 1.0)
	_run = _whirl(2.0, 1.0, 1.0)
	_run.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_run.loop_end = int(2.0 * RATE)
	_down = _whirl(SPIN_DOWN, 1.0, 0.0)
	_opening = _tray(1.0)
	_closing = _tray(0.9)
	for length: float in [0.03, 0.05, 0.09]:
		_sled.append(_slide(length))
	var voices := AudioStreamPolyphonic.new()
	voices.polyphony = 12
	stream = voices
	volume_db = -12
	max_db = -8
	unit_size = 1.5
	global_position = drives.eject.global_position
	play()
	_voices = get_stream_playback()
	drives.tray_moved.connect(_tray_moved)
	drives.floppy_moved.connect(_floppy_moved)


func _process(delta: float) -> void:
	_clock += delta
	var machine := drives.machine
	# The count starts again with the computer.
	var requests := maxi(0, machine.cd_reads - _seen)
	_seen = machine.cd_reads
	_follow_disc(requests)
	if machine.floppy_motor and machine.is_on() and _clock >= _floppy_at:
		var take := ACCESS[_random.randi() % ACCESS.size()]
		floppy_reads += 1
		_floppy_at = _clock + take.get_length()
		_voices.play_stream(take, 0, FLOPPY_DB)


func _follow_disc(requests: int) -> void:
	var machine := drives.machine
	var loaded := machine.is_on() and machine.media_number("cd") != 0
	# A drive turns a new disc to find out what it is.
	if loaded and (requests or not _loaded):
		_rest_at = _clock + REST
		_turn(true)
	elif not loaded or _clock >= _rest_at:
		_turn(false)
	_loaded = loaded
	if not turning:
		return
	if _clock >= _steady_at:
		_steady_at = INF
		_voices.stop_stream(_disc)
		_disc = _voices.play_stream(_run, 0, DISC_DB)
	if requests and _clock >= _sled_at:
		cd_reads += 1
		_sled_at = _clock + _random.randf_range(0.25, 0.6)
		_voices.play_stream(_sled[_random.randi() % _sled.size()], 0, SLED_DB,
				_random.randf_range(0.92, 1.08))


func _turn(on: bool) -> void:
	if turning == on:
		return
	turning = on
	if _disc >= 0:
		_voices.stop_stream(_disc)
	_disc = _voices.play_stream(_up if on else _down, 0, DISC_DB)
	_steady_at = _clock + SPIN_UP - 0.03 if on else INF


func _tray_moved(opening: bool) -> void:
	_voices.play_stream(_opening if opening else _closing, 0, TRAY_DB)


func _floppy_moved(inserting: bool) -> void:
	_voices.play_stream(INSERT if inserting else EJECT, 0, FLOPPY_DB - 6.0)


## The disc at 8000 turns a minute is mostly moving air, with a little motor whine.
func _whirl(seconds: float, from: float, to: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(int(seconds * RATE))
	var turn := 0.0
	var air := 0.0
	for i in samples.size():
		var part := float(i) / samples.size()
		var speed := lerpf(from, to, 1.0 - (1.0 - part) ** 2)
		turn += 133.0 * speed / RATE
		air = lerpf(air, _random.randf_range(-1, 1), 0.08 + 0.25 * speed)
		var edge := minf(1.0, minf(i, samples.size() - i) / 200.0) if from == to else 1.0
		samples[i] = speed * edge * (0.7 * air * speed + 0.16 * sin(TAU * turn)
				+ 0.05 * sin(TAU * turn * 6))
	return DiskSound.wave(samples)


## A small geared motor for as long as the tray travels, then the stop.
func _tray(pitch: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(int((MediaDrives.TRAY_TIME + 0.12) * RATE))
	var turn := 0.0
	var air := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		var part := minf(1.0, t / MediaDrives.TRAY_TIME)
		var speed := 0.45 + 0.55 * sin(PI * part)
		turn += 310.0 * pitch * speed / RATE
		air = lerpf(air, _random.randf_range(-1, 1), 0.4)
		var motor := 0.22 * sin(TAU * turn) + 0.14 * sin(TAU * turn * 3) \
				+ 0.08 * sin(TAU * turn * 7) + 0.2 * air
		var sound := motor * minf(1.0, t / 0.02) if part < 1.0 else 0.0
		var after := t - MediaDrives.TRAY_TIME
		if after >= 0.0:
			sound += 0.8 * sin(TAU * 240 * after) * exp(-after * 60)
			sound += 0.4 * _random.randf_range(-1, 1) * exp(-after * 250)
		samples[i] = sound
	return DiskSound.wave(samples)


## The laser sled stepping along its rail.
func _slide(seconds: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(int((seconds + 0.03) * RATE))
	for i in samples.size():
		var t := float(i) / RATE
		var fade := minf(1.0, t / 0.004) * (1.0 if t < seconds else exp((seconds - t) * 200))
		samples[i] = fade * (0.3 * sin(TAU * 620 * t) + 0.15 * sin(TAU * 1900 * t)
				+ 0.15 * _random.randf_range(-1, 1))
	return DiskSound.wave(samples)
