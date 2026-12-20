class_name Synth
extends RefCounted
## Sounds that are worked out instead of recorded, and the speakers that play them in the room.

const RATE := 22050


## Room for a sound of this length.
static func silence(seconds: float, rate := RATE) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(roundi(seconds * rate))
	return samples


## Turn samples between -1 and 1 into a sound.
static func wave(samples: PackedFloat32Array, loops := false, rate := RATE) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, roundi(clampf(samples[i], -1, 1) * 32000))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = rate
	sound.data = data
	if loops:
		sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
		sound.loop_end = samples.size()
	return sound


## Something that turns, speeding up or slowing down between two parts of its full speed. A steady
## one loops. Turns is the full speed in turns a second. Hiss gives the sharpness of its air noise
## at rest and how much speed adds. The voice mixes turn, air and speed into one sample.
static func spin(seconds: float, from: float, to: float, turns: float, hiss: Vector2,
		random: RandomNumberGenerator, voice: Callable) -> AudioStreamWAV:
	var samples := silence(seconds)
	var turn := 0.0
	var air := 0.0
	for i in samples.size():
		var part := float(i) / samples.size()
		var speed := lerpf(from, to, 1.0 - (1.0 - part) ** 2)
		turn += turns * speed / RATE
		air = lerpf(air, random.randf_range(-1, 1), hiss.x + hiss.y * speed)
		var edge := minf(1.0, minf(i, samples.size() - i) / 200.0) if from == to else 1.0
		samples[i] = speed * edge * (voice.call(turn, air, speed) as float)
	return wave(samples, from == to)


## Let one speaker play many short sounds at once. Returns what plays them.
static func voices(on: AudioStreamPlayer3D, most: int, db: float) -> AudioStreamPlaybackPolyphonic:
	var many := AudioStreamPolyphonic.new()
	many.polyphony = most
	on.stream = many
	on.volume_db = db
	on.max_db = -8
	on.unit_size = 1.5
	on.play()
	return on.get_stream_playback()


## A speaker in the room that never gets much louder than it is set, however near the player is.
static func speaker(to: Node3D, stream: AudioStream, at: Vector3, db: float,
		size := 10.0) -> AudioStreamPlayer3D:
	var made := AudioStreamPlayer3D.new()
	made.stream = stream
	made.volume_db = db
	made.max_db = db + 4
	made.unit_size = size
	to.add_child(made)
	made.global_position = at
	return made


## Play something once and clear it away.
static func once(to: Node3D, stream: AudioStream, at: Vector3, db: float, pitch := 1.0,
		size := 10.0) -> void:
	var made := speaker(to, stream, at, db, size)
	made.pitch_scale = pitch
	made.finished.connect(made.queue_free)
	made.play()
