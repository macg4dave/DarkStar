class_name ContactAudio
extends Node
## Contact-driven material impact audio for LooseProp rigid bodies.
## Reads MaterialSpec.acoustic_class and impact speed, then plays a cached procedural
## Synth waveform scaled to impact energy with per-body cooldown.

const MIN_SPEED := 0.28
const MAX_SPEED := 3.5
const COOLDOWN := 0.09

static var _clips: Dictionary[StringName, AudioStreamWAV] = {}

var _body: RigidBody3D
var _acoustic: StringName = &"plastic"
var _cooldown := 0.0
var _prev_vel := Vector3.ZERO
## Last acoustic class played and its impact speed (for verification).
var last_class: StringName = &""
var last_speed := 0.0


static func attach(body: RigidBody3D, acoustic: StringName) -> ContactAudio:
	var node := ContactAudio.new()
	node.name = "ContactAudio"
	node._body = body
	node._acoustic = acoustic
	body.contact_monitor = true
	body.max_contacts_reported = maxi(body.max_contacts_reported, 4)
	body.add_child(node)
	return node


func _ready() -> void:
	if not _body:
		_body = get_parent() as RigidBody3D
	if _body:
		_body.body_entered.connect(_on_hit)


func _physics_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta
	if _body and not _body.sleeping:
		_prev_vel = _body.linear_velocity


func _on_hit(other: Node) -> void:
	if not _body or _cooldown > 0.0:
		return
	var other_vel := (other as RigidBody3D).linear_velocity if other is RigidBody3D \
			else Vector3.ZERO
	var impact := (_prev_vel - other_vel).length()
	if impact < MIN_SPEED:
		return
	_cooldown = COOLDOWN
	last_class = _acoustic
	last_speed = impact
	var intensity := clampf((impact - MIN_SPEED) / (MAX_SPEED - MIN_SPEED), 0.05, 1.0)
	var db := lerpf(-28.0, -8.0, sqrt(intensity))
	var pitch := 0.92 + 0.16 * fposmod(absf(sin(_body.global_position.x * 37.0 + impact * 13.0)),
			1.0)
	Synth.once(_body.get_parent_node_3d(), _clip(_acoustic), _body.global_position, db, pitch, 3.0)


static func _clip(kind: StringName) -> AudioStreamWAV:
	if _clips.has(kind):
		return _clips[kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = String(kind).hash()
	var wave: AudioStreamWAV
	match kind:
		&"ceramic":
			wave = _tone_hit(0.11, 1680.0, 2940.0, 38.0, 0.25, rng)
		&"metal":
			wave = _tone_hit(0.13, 2420.0, 4180.0, 32.0, 0.20, rng)
		&"wood":
			wave = _tone_hit(0.08, 290.0, 540.0, 55.0, 0.45, rng)
		&"paper", &"cardboard":
			wave = _noise_hit(0.07, 45.0, 0.25, rng)
		&"rubber", &"fabric":
			wave = _tone_hit(0.06, 145.0, 220.0, 65.0, 0.35, rng)
		_:
			wave = _tone_hit(0.07, 780.0, 1490.0, 60.0, 0.35, rng)
	_clips[kind] = wave
	return wave


static func _tone_hit(seconds: float, f1: float, f2: float, decay: float, noise_mix: float,
		rng: RandomNumberGenerator) -> AudioStreamWAV:
	var samples := Synth.silence(seconds)
	var lp := 0.0
	for i in samples.size():
		var t := float(i) / Synth.RATE
		var env := exp(-t * decay)
		var click := exp(-t * 260.0)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.35)
		var body_tone := 0.65 * sin(TAU * f1 * t) + 0.35 * sin(TAU * f2 * t)
		samples[i] = clampf(env * ((1.0 - noise_mix) * body_tone + noise_mix * lp) + click * lp * 0.4,
				-1.0, 1.0)
	return Synth.wave(samples)


static func _noise_hit(seconds: float, decay: float, cutoff: float,
		rng: RandomNumberGenerator) -> AudioStreamWAV:
	var samples := Synth.silence(seconds)
	var lp := 0.0
	for i in samples.size():
		var t := float(i) / Synth.RATE
		var env := exp(-t * decay) * minf(1.0, t * 250.0)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), cutoff)
		samples[i] = clampf(env * lp * 0.65, -1.0, 1.0)
	return Synth.wave(samples)
