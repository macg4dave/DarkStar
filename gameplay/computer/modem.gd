class_name Modem
extends AudioStreamPlayer3D
## Connects a virtual machine to the made-up Internet. The guest asks to dial, the modem makes its
## noises, then the service starts the hidden server and joins the line at the speed of a modem.


## Seconds of each part of a call. The call is answered when the last one ends.
const TONE := 1.2
const DIGIT := 0.11
const DIGITS := 11
const RING := 2.6
const ANSWER := 2.2
const TRAIN := 5.5
## Pairs of notes for the keys 1 to 9 and 0.
const LOW: Array[float] = [697, 697, 697, 770, 770, 770, 852, 852, 852, 941]
const HIGH: Array[float] = [1209, 1336, 1477, 1209, 1336, 1477, 1209, 1336, 1477, 1336]
## The lamps on the front from left to right: power, carrier, receive, send, off hook and auto
## answer, which is never set.
const LAMPS: Array[String] = ["PWR", "CD", "RX", "TX", "OH", "AA"]
## Milliseconds a data lamp stays lit after packets pass. The service counts every 200.
const FLASH := 120

## The modem has begun to dial.
signal dialling

@export var machine: VirtualMachine
## Which set of sites the call reaches, as in tools/vm/media/web1. Change it as the story moves on.
@export var web := 1

## Whether the modem has the line, from the first tone until it hangs up.
var in_use := false
## Whether the guest is online.
var connected := false
## Whether a telephone on the same line is off the hook. That ends a call and prevents the next.
var taken := false:
	set(value):
		if value and not taken:
			hang_up()
		taken = value
## Whether the modem has power, and whether the phone line is plugged in. Without either it cannot
## call, and a call ends.
var powered := true:
	set(value):
		if not value and powered:
			hang_up()
		powered = value
var plugged := true:
	set(value):
		if not value and plugged:
			hang_up()
		plugged = value
## Seconds until the server is asked, while the modem dials.
var _left := 0.0
## Packets counted so far, and until when each data lamp stays lit, in milliseconds.
var _carried: Array[int] = [0, 0]
var _flash: Array[int] = [0, 0]
var _random := RandomNumberGenerator.new()


func _ready() -> void:
	_random.seed = 56000
	stream = _call()
	volume_db = -20
	max_db = -12
	unit_size = 1.5
	machine.reported.connect(_reported)
	machine.changed.connect(_power)
	machine.restarted.connect(hang_up)


## A clock ends the call, because not every sound driver plays at the right speed.
func _process(delta: float) -> void:
	if _left > 0.0:
		_left -= delta
		if _left <= 0.0:
			machine.dial(web)
	var now := Time.get_ticks_msec()
	for i in 2:
		var count: int = [machine.received, machine.sent][i]
		if count != _carried[i]:
			_carried[i] = count
			_flash[i] = now + FLASH


## Which lamps on the front are lit, as LAMPS names them, while the modem has power.
func lamps() -> Array[bool]:
	var now := Time.get_ticks_msec()
	return [true, connected, now < _flash[0], now < _flash[1], in_use, false]


func hang_up() -> void:
	in_use = false
	stop()
	_left = 0.0
	connected = false
	machine.dial(0)


func _reported(words: PackedStringArray) -> void:
	var free := not in_use and not taken and powered and plugged
	if words == PackedStringArray(["modem", "dial"]) and free:
		in_use = true
		_left = stream.get_length()
		play()
		dialling.emit()
	elif words == PackedStringArray(["modem", "hang_up"]):
		hang_up()
	elif words == PackedStringArray(["modem", "connected"]):
		connected = in_use
	elif words == PackedStringArray(["modem", "disconnected"]):
		connected = false


func _power() -> void:
	if not machine.is_on():
		hang_up()


## Dialling tone, keys, ringing, the answering tone and the two modems agreeing on a speed.
func _call() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	_add(samples, TONE, func(t: float) -> float: return _pair(350, 440, t))
	for i in DIGITS:
		var key := _random.randi_range(0, LOW.size() - 1)
		_add(samples, DIGIT, func(t: float) -> float: return _pair(LOW[key], HIGH[key], t))
		_add(samples, 0.07, func(_t: float) -> float: return 0.0)
	_add(samples, RING, func(t: float) -> float:
		var on := t > 0.9 and t < 1.3 or t > 1.5 and t < 1.9
		return _pair(400, 450, t) * float(on))
	# The answering tone turns over now and then to quieten the echo of the line.
	_add(samples, ANSWER, func(t: float) -> float:
		return 0.3 * sin(TAU * 2100 * t + PI * floorf(t / 0.45)))
	_add(samples, TRAIN, _train)
	return Synth.wave(samples)


func _train(t: float) -> float:
	var noise := _random.randf_range(-1, 1)
	if t < 1.2:
		# Short messages, sent by jumping between two notes.
		var bit := int(t * 300) * 7919 % 13 > 5
		return 0.28 * sin(TAU * (1650.0 if bit else 1850.0) * t)
	if t < 1.6:
		return 0.3 * sin(TAU * 1200 * t) + 0.12 * sin(TAU * 2400 * t)
	if t < 2.4:
		return 0.16 * (sin(TAU * 600 * t) + sin(TAU * 1500 * t) + sin(TAU * 2700 * t))
	# Data at full speed is noise around a carrier.
	var level := 0.34 if t < 3.4 else 0.26
	return level * noise * (0.6 + 0.4 * sin(TAU * 1800 * t))


func _pair(low: float, high: float, t: float) -> float:
	return 0.2 * (sin(TAU * low * t) + sin(TAU * high * t))


func _add(samples: PackedFloat32Array, seconds: float, sound: Callable) -> void:
	var start := samples.size()
	var count := int(seconds * Synth.RATE)
	samples.resize(start + count)
	for i in count:
		var edge := minf(1.0, minf(i, count - i) / 60.0)
		samples[start + i] = edge * (sound.call(float(i) / Synth.RATE) as float)
