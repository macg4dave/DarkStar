class_name ContactAudio
extends Node
## State-driven acoustic emitter for rigid bodies: two-surface energy-tiered impacts, continuous
## modulated scrape and roll loops, and handling states (pickup, gentle place, rustle).

const MIN_SPEED := 0.24
const MAX_SPEED := 3.5
const MEDIUM_ENERGY := 1.10
const HEAVY_ENERGY := 2.40
const LIGHT_MAX_MASS := 0.09
const MEDIUM_MAX_MASS := 0.45
const COOLDOWN := 0.08
const RUSTLE_COOLDOWN := 0.18
const SLIDE_MIN := 0.08
const ROLL_MIN := 0.9
const LOOP_SILENT_DB := -62.0

var _body: RigidBody3D
var _spec: MaterialSpec
var _acoustic: StringName = &"plastic"
var _cooldown := 0.0
var _rustle_cooldown := 0.0
var _prev_vel := Vector3.ZERO
var _loop: AudioStreamPlayer3D
var _loop_mode: StringName = &""
var _loop_variant := 0
var _drift_phase := 0.0
var _surface: MaterialSpec
var _rng := RandomNumberGenerator.new()

## Last emitted acoustic telemetry (for automated verification).
var last_state: StringName = &""
var last_class: StringName = &""
var last_surface: StringName = &""
var last_tier: StringName = &""
var last_speed := 0.0
var last_db := -60.0
var last_slide_speed := 0.0
var last_roll_speed := 0.0
var event_count := 0


static func attach(body: RigidBody3D, acoustic: StringName) -> ContactAudio:
	var node := ContactAudio.new()
	node.name = "ContactAudio"
	node._body = body
	node._spec = MaterialSpec.of(body, acoustic)
	node._acoustic = acoustic
	body.contact_monitor = true
	body.max_contacts_reported = maxi(body.max_contacts_reported, 6)
	body.add_child(node)
	return node


## Trigger a subtle rustle on a body that carries ContactAudio (e.g. bending paper or fabric).
static func rustle_on(body: Node, intensity := 0.45) -> void:
	if not body:
		return
	var audio := body.get_node_or_null("ContactAudio") as ContactAudio
	if audio:
		audio.play_rustle(intensity)


func _ready() -> void:
	_rng.randomize()
	_drift_phase = _rng.randf_range(0.0, TAU)
	if not _body:
		_body = get_parent() as RigidBody3D
	if not _spec and _body:
		_spec = MaterialSpec.of(_body, _acoustic)
	if _body:
		_body.body_entered.connect(_on_hit)
		var handle := _body.get_node_or_null("Handle") as PropHandle
		if handle:
			if not handle.taken.is_connected(_on_taken):
				handle.taken.connect(_on_taken)
			if not handle.dropped.is_connected(_on_dropped):
				handle.dropped.connect(_on_dropped)


func _exit_tree() -> void:
	_stop_loop()


func _physics_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta
	if _rustle_cooldown > 0.0:
		_rustle_cooldown -= delta
	if not _body or _body.sleeping:
		_stop_loop()
		return
	_prev_vel = _body.linear_velocity
	_update_continuous(delta)


func play_pickup() -> void:
	_play_handling(&"pickup", -24.0, 0.55, 1.03)


func play_place() -> void:
	_play_handling(&"place", -25.0, 0.65, 0.96)


func _play_handling(state: StringName, base_db: float, mass_weight: float,
		pitch_mul: float) -> void:
	if not _body:
		return
	var host := _body.get_parent_node_3d()
	if not host:
		return
	var db := clampf(base_db + _mass_db() * mass_weight, -39.0, -18.0)
	var stream := SoundLibrary.material_stream(_acoustic, state)
	Synth.once(host, stream, _body.global_position, db, _mass_pitch() * pitch_mul, _reach_size())
	_record(state, &"", &"", 0.0, db)


func play_rustle(intensity := 0.45) -> void:
	if not _body or _rustle_cooldown > 0.0:
		return
	var host := _body.get_parent_node_3d()
	if not host:
		return
	_rustle_cooldown = RUSTLE_COOLDOWN
	var clamped := clampf(intensity, 0.1, 1.0)
	var db := lerpf(-34.0, -22.0, clamped)
	var stream := SoundLibrary.material_stream(_acoustic, &"rustle")
	Synth.once(host, stream, _body.global_position, db, 0.95 + 0.14 * clamped, 1.4)
	_record(&"rustle", &"", &"", clamped, db)


func _on_taken(_at: Vector3) -> void:
	_stop_loop()
	play_pickup()


func _on_dropped() -> void:
	# Gentle set-down near zero speed plays a soft placement cue; faster drops use impact audio.
	if _body and _body.linear_velocity.length() < 0.35 and _body.get_contact_count() > 0:
		play_place()


func _on_hit(other: Node) -> void:
	if not _body or _cooldown > 0.0:
		return
	var other_vel := (other as RigidBody3D).linear_velocity if other is RigidBody3D \
			else Vector3.ZERO
	var impact := (_prev_vel - other_vel).length()
	if impact < MIN_SPEED:
		return
	var host := _body.get_parent_node_3d()
	if not host:
		return
	_cooldown = COOLDOWN
	var surface := MaterialSpec.of(other, &"wood")
	_surface = surface
	var mass := maxf(_body.mass, 0.005)
	var tier := impact_tier_for(mass, impact)
	var speed_frac := clampf((impact - MIN_SPEED) / (MAX_SPEED - MIN_SPEED), 0.05, 1.0)
	var damping := surface.acoustic_damping
	# Weight-linked loudness: a 16 g CD or 60 g notepad stays delicate; heavy props hit hard.
	var body_db := clampf(lerpf(-27.0, -10.0, sqrt(speed_frac)) + _mass_db() - damping * 7.5,
			-44.0, -7.0)
	var pitch := _mass_pitch() * (_spec.base_pitch if _spec else 1.0)
	var reach := _reach_size()
	Synth.once(host, SoundLibrary.material_stream(_acoustic, tier),
			_body.global_position, body_db, pitch, reach)
	# Secondary surface coupling layer: scaled by object weight so light items never boom the desk.
	if surface.acoustic_class != _acoustic and speed_frac > 0.14 and mass >= 0.04:
		var surf_tier: StringName = &"impact_medium" if tier == &"impact_heavy" \
				else &"impact_light"
		var surf_db := clampf(lerpf(-33.0, -16.0, sqrt(speed_frac)) + _mass_db() * 0.85 \
				- (1.0 - damping) * 4.5, -46.0, -13.0)
		Synth.once(host, SoundLibrary.material_stream(surface.acoustic_class, surf_tier),
				_body.global_position, surf_db, surface.base_pitch, reach)
	_record(&"impact", surface.acoustic_class, tier, impact, body_db)


## Weight-gated impact tier: featherweight props (< 90 g) never play medium/heavy slams.
static func impact_tier_for(mass: float, impact_speed: float) -> StringName:
	var mass_scale := clampf(pow(maxf(mass, 0.005) / 0.40, 0.55), 0.18, 2.2)
	var energy := impact_speed * mass_scale
	if mass < LIGHT_MAX_MASS:
		return &"impact_light"
	if mass < MEDIUM_MAX_MASS:
		return &"impact_medium" if energy >= MEDIUM_ENERGY else &"impact_light"
	if energy >= HEAVY_ENERGY:
		return &"impact_heavy"
	return &"impact_medium" if energy >= MEDIUM_ENERGY else &"impact_light"


func _update_continuous(delta: float) -> void:
	if _body.get_contact_count() <= 0:
		_fade_or_stop_loop(delta)
		return
	var horiz := Vector2(_prev_vel.x, _prev_vel.z).length()
	var spin := _body.angular_velocity.length()
	var rolling := spin >= ROLL_MIN and horiz >= SLIDE_MIN * 0.6
	var sliding := horiz >= SLIDE_MIN and absf(_prev_vel.y) < 0.22
	if not rolling and not sliding:
		_fade_or_stop_loop(delta)
		return
	var mode: StringName = &"roll" if rolling else &"scrape"
	var speed := minf(spin * 0.08 + horiz * 0.5, 2.0) if rolling else horiz
	if rolling:
		last_roll_speed = spin
	else:
		last_slide_speed = horiz
	var intensity := clampf((speed - SLIDE_MIN) / 1.15, 0.04, 1.0)
	var damp := _surface.acoustic_damping if _surface else 0.2
	_drift_phase = fmod(_drift_phase + delta * (1.8 + 2.4 * intensity), TAU)
	var organic_db := sin(_drift_phase) * 1.8
	var organic_pitch := 1.0 + cos(_drift_phase * 0.73) * 0.07
	var target_db := clampf(lerpf(-48.0, -29.0, sqrt(intensity)) + _mass_db() * 0.75 \
			- damp * 6.0 + organic_db, LOOP_SILENT_DB, -24.0)
	var target_pitch := clampf((0.84 + 0.34 * intensity) * _mass_pitch() * organic_pitch,
			0.65, 1.65)
	_drive_loop(mode, target_db, target_pitch, delta)
	last_state = mode
	last_db = target_db


func _drive_loop(mode: StringName, target_db: float, target_pitch: float, delta: float) -> void:
	if not _loop:
		_loop = AudioStreamPlayer3D.new()
		_loop.name = "ContactLoop"
		_loop.unit_size = 1.0
		_loop.max_db = -22.0
		_loop.volume_db = LOOP_SILENT_DB
		_body.add_child(_loop)
	if _loop_mode != mode or not _loop.playing:
		_loop_mode = mode
		_loop_variant = (_loop_variant + _rng.randi_range(1, 2)) % 3
		var stream := SoundLibrary.material_stream(_acoustic, mode, _loop_variant)
		_loop.stream = stream
		var length := stream.get_length() if stream else 0.0
		_loop.play(_rng.randf_range(0.0, maxf(0.0, length - 0.1)))
	var rate := minf(1.0, delta * 14.0)
	_loop.volume_db = lerpf(_loop.volume_db, target_db, rate)
	_loop.pitch_scale = lerpf(_loop.pitch_scale, target_pitch, rate)


func _fade_or_stop_loop(delta: float) -> void:
	if not _loop or not _loop.playing:
		return
	_loop.volume_db = lerpf(_loop.volume_db, LOOP_SILENT_DB, minf(1.0, delta * 14.0))
	if _loop.volume_db <= LOOP_SILENT_DB + 1.5:
		_loop.stop()


func _stop_loop() -> void:
	if _loop and _loop.playing:
		_loop.stop()
		_loop.volume_db = LOOP_SILENT_DB


func _mass_db() -> float:
	if not _body:
		return 0.0
	return clampf(10.0 * log(maxf(_body.mass, 0.005) / 0.40) / log(10.0), -16.0, 3.5)


func _mass_pitch() -> float:
	if not _body:
		return 1.0
	return clampf(pow(0.35 / maxf(_body.mass, 0.01), 0.16), 0.76, 1.36)


func _reach_size() -> float:
	if not _body:
		return 1.8
	return lerpf(1.1, 3.2, clampf(_body.mass, 0.0, 1.0))


func _record(state: StringName, surface: StringName, tier: StringName, speed: float,
		db := -30.0) -> void:
	last_state = state
	last_class = _acoustic
	last_surface = surface
	last_tier = tier
	last_speed = speed
	last_db = db
	event_count += 1
