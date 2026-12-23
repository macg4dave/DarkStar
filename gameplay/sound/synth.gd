class_name Synth
extends RefCounted
## Sounds that are worked out instead of recorded, and pooled 3D speakers that play them.

const RATE := 22050
const MAX_POOL_VOICES := 24

static var _pools: Dictionary[int, Array] = {}
static var _pool_cursors: Dictionary[int, int] = {}
static var _scrape_loops: Dictionary[String, AudioStreamWAV] = {}
static var _roll_loops: Dictionary[String, AudioStreamWAV] = {}
static var _switches: Dictionary[String, AudioStreamWAV] = {}
static var _rng := RandomNumberGenerator.new()
static var _rng_seeded := false
static var play_count := 0


static func _rand() -> RandomNumberGenerator:
	if not _rng_seeded:
		_rng.randomize()
		_rng_seeded = true
	return _rng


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


## Physical mechanical rocker/wall light switch click (dry spring snap + plastic housing stop,
## zero tonal sci-fi beep). Generates distinct subtle takes per variant index.
static func mechanical_switch(turned_on: bool, variant := 0) -> AudioStreamWAV:
	var key := "%s_%d" % ["on" if turned_on else "off", variant]
	if _switches.has(key):
		return _switches[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = (key + "_mech_switch_v1").hash()
	var dur := 0.062
	var samples := silence(dur)
	var gap_ms := (12.0 if turned_on else 16.0) + rng.randf_range(-2.0, 2.5)
	var clack_at := roundi(gap_ms * 0.001 * RATE)
	var body_hz := (1150.0 if turned_on else 860.0) * rng.randf_range(0.92, 1.09)
	var housing_hz := (410.0 if turned_on else 340.0) * rng.randf_range(0.92, 1.08)
	var lp1 := 0.0
	var lp2 := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		# Stage 1: tiny dry spring detent tick at 0 ms.
		var env1 := exp(-t * 420.0)
		lp1 = lerpf(lp1, w, 0.55)
		var snap := (w - lp1) * env1 * 0.52
		# Stage 2: plastic rocker housing stop clack 12-18 ms later.
		var clack := 0.0
		if i >= clack_at:
			var tc := float(i - clack_at) / RATE
			var env_click := exp(-tc * 340.0)
			var env_body := exp(-tc * 115.0)
			lp2 = lerpf(lp2, w, 0.34)
			var plastic := sin(TAU * body_hz * tc) * 0.24 + sin(TAU * housing_hz * tc) * 0.22
			clack = (lp2 * env_click * 0.78) + (plastic * env_body * 0.55)
		samples[i] = clampf((snap + clack) * 0.95, -1.0, 1.0)
	var stream := wave(samples, false)
	_switches[key] = stream
	return stream


## Seamless looping friction sound shaped for continuous sliding of a material class.
## Pass variant 0..2 for distinct surface grain takes so repeated drags never sound identical.
static func scrape_loop(kind: StringName, variant := 0) -> AudioStreamWAV:
	var key := "%s_%d" % [String(kind), variant]
	if _scrape_loops.has(key):
		return _scrape_loops[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = (key + "_scrape_v3").hash()
	var hp := 0.12
	var lp := 0.35
	var grit := 0.18
	var tone_hz := 0.0
	var tone_mix := 0.0
	match kind:
		&"paper", &"cardboard":
			hp = 0.22; lp = 0.52; grit = 0.16
		&"wood":
			hp = 0.07; lp = 0.26; grit = 0.30; tone_hz = 230.0; tone_mix = 0.10
		&"ceramic", &"glass":
			hp = 0.28; lp = 0.65; grit = 0.12; tone_hz = 1750.0; tone_mix = 0.07
		&"metal":
			hp = 0.24; lp = 0.62; grit = 0.22; tone_hz = 1220.0; tone_mix = 0.11
		&"rubber", &"fabric", &"carpet":
			hp = 0.04; lp = 0.16; grit = 0.10
		_:
			hp = 0.14; lp = 0.38; grit = 0.18
	var pitch_shift := 0.92 + float(variant) * 0.08
	var stream := _friction_loop(1.45, hp, lp, grit, tone_hz * pitch_shift, tone_mix, 0.0, rng)
	_scrape_loops[key] = stream
	return stream


## Seamless looping contact sound shaped for rolling bodies (adds low-frequency cadence).
static func roll_loop(kind: StringName, variant := 0) -> AudioStreamWAV:
	var key := "%s_%d" % [String(kind), variant]
	if _roll_loops.has(key):
		return _roll_loops[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = (key + "_roll_v3").hash()
	var hp := 0.05
	var lp := 0.24
	var tone_hz := 175.0
	var tone_mix := 0.10
	match kind:
		&"ceramic", &"glass":
			hp = 0.14; lp = 0.44; tone_hz = 860.0; tone_mix = 0.11
		&"metal":
			hp = 0.12; lp = 0.42; tone_hz = 610.0; tone_mix = 0.13
		&"rubber", &"fabric", &"carpet":
			hp = 0.02; lp = 0.14; tone_hz = 95.0; tone_mix = 0.08
		_:
			hp = 0.06; lp = 0.28; tone_hz = 200.0; tone_mix = 0.10
	var pitch_shift := 0.92 + float(variant) * 0.08
	var stream := _friction_loop(1.45, hp, lp, 0.22, tone_hz * pitch_shift, tone_mix, 5.2, rng)
	_roll_loops[key] = stream
	return stream


static func _friction_loop(seconds: float, hp: float, lp: float, grit: float, tone_hz: float,
		tone_mix: float, roll_hz: float, rng: RandomNumberGenerator) -> AudioStreamWAV:
	var n := roundi(seconds * RATE)
	var raw := PackedFloat32Array()
	raw.resize(n)
	var low := 0.0
	var dc := 0.0
	var env := 0.6
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, w, lp)
		dc = lerpf(dc, low, hp)
		var band := low - dc
		env = lerpf(env, 0.55 + rng.randf_range(0.0, grit), 0.015)
		var cadence := 1.0 + (0.28 * sin(TAU * roll_hz * t) if roll_hz > 0.0 else 0.0)
		var body := sin(TAU * tone_hz * t) * tone_mix if tone_hz > 0.0 else 0.0
		raw[i] = clampf((band * env + body * absf(band)) * cadence * 1.15, -1.0, 1.0)
	# Crossfade tail into head so the loop boundary is click-free.
	var fade := mini(1200, n / 6)
	for i in fade:
		var k := float(i) / float(fade)
		raw[i] = lerpf(raw[n - fade + i], raw[i], k)
	var trimmed := raw.slice(0, n - fade)
	return wave(trimmed, true)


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


## Play something once using a bounded voice pool on the host's scene tree so burst collisions
## never clip or churn nodes, and sounds finish even if the source prop is stowed.
## Applies automatic organic pitch and volume variation by default so no two plays sound identical.
static func once(to: Node3D, stream: AudioStream, at: Vector3, db: float, pitch := 1.0,
		size := 10.0, vary := true) -> void:
	if not to or not stream or not to.is_inside_tree():
		return
	var player := _acquire_voice(to)
	if not player:
		return
	var final_db := db
	var final_pitch := pitch
	if vary:
		var r := _rand()
		final_db += r.randf_range(-1.6, 1.2)
		final_pitch *= r.randf_range(0.93, 1.07)
	player.stop()
	player.stream = stream
	player.volume_db = final_db
	player.max_db = final_db + 4.0
	player.unit_size = size
	player.pitch_scale = clampf(final_pitch, 0.4, 2.5)
	player.global_position = at
	player.play()
	play_count += 1


## Release pooled speakers and cached procedural streams (called during test teardown).
static func clear_cache() -> void:
	for pool: Array in _pools.values():
		for item in pool:
			if is_instance_valid(item):
				var p := item as AudioStreamPlayer3D
				p.stop()
				p.stream = null
				p.free()
	_pools.clear()
	_pool_cursors.clear()
	_scrape_loops.clear()
	_roll_loops.clear()
	_switches.clear()


## Number of live pooled voices on the given node's tree (for diagnostics/tests).
static func pool_size(for_node: Node) -> int:
	if not for_node or not for_node.is_inside_tree():
		return 0
	var key := for_node.get_tree().get_instance_id()
	return (_pools.get(key, []) as Array).size()


static func _acquire_voice(to: Node3D) -> AudioStreamPlayer3D:
	var tree := to.get_tree()
	if not tree or not tree.root:
		return null
	var key := tree.get_instance_id()
	var pool: Array = _pools.get(key, [])
	# Prune freed voices if a test tore down its root.
	var alive: Array = []
	for item in pool:
		if is_instance_valid(item) and (item as Node).is_inside_tree():
			alive.append(item)
	pool = alive
	_pools[key] = pool
	for item in pool:
		var p := item as AudioStreamPlayer3D
		if not p.playing:
			return p
	if pool.size() < MAX_POOL_VOICES:
		var created := AudioStreamPlayer3D.new()
		created.name = "SynthPoolVoice%d" % pool.size()
		tree.root.add_child(created)
		pool.append(created)
		return created
	# Voice stealing: reuse round-robin cursor so bursts stay bounded.
	var cursor := int(_pool_cursors.get(key, 0)) % pool.size()
	_pool_cursors[key] = (cursor + 1) % pool.size()
	return pool[cursor] as AudioStreamPlayer3D
