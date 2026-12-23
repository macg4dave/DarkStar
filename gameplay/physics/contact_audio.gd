class_name ContactAudio
extends Node
## State-driven acoustic emitter for rigid bodies: two-surface energy-tiered impacts, continuous
## modulated scrape and roll loops, and handling states (pickup, gentle place, rustle).

const MIN_SPEED := 0.14
const MAX_SPEED := 3.5
const MEDIUM_ENERGY := 1.10
const HEAVY_ENERGY := 2.40
const LIGHT_MAX_MASS := 0.09
const MEDIUM_MAX_MASS := 0.45
const COOLDOWN := 0.07
const RUSTLE_COOLDOWN := 0.18
const SLIDE_MIN := 0.08
const ROLL_MIN := 1.5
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
var last_impact_state: StringName = &""
var last_impact_surface: StringName = &""
var last_impact_db := -60.0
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
	if not _body or not _body.is_inside_tree():
		return
	var db := clampf(base_db + _mass_db() * mass_weight, -39.0, -18.0)
	var stream := SoundLibrary.material_stream(_acoustic, state)
	Synth.once(_body, stream, _body.global_position, db, _mass_pitch() * pitch_mul, _reach_size())
	_record(state, &"", &"", 0.0, db)


func play_rustle(intensity := 0.45) -> void:
	if not _body or not _body.is_inside_tree() or _rustle_cooldown > 0.0:
		return
	_rustle_cooldown = RUSTLE_COOLDOWN
	var clamped := clampf(intensity, 0.1, 1.0)
	var db := lerpf(-34.0, -22.0, clamped)
	var stream := SoundLibrary.material_stream(_acoustic, &"rustle")
	Synth.once(_body, stream, _body.global_position, db, 0.95 + 0.14 * clamped, 1.4)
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
	if not _body.is_inside_tree():
		return
	var other_audio := other.get_node_or_null("ContactAudio") as ContactAudio
	if other_audio:
		# Pair tie-breaker: let the faster body (or lower instance id) emit both voices once.
		var my_speed := _prev_vel.length()
		var their_speed := other_vel.length()
		if their_speed > my_speed + 0.05 \
				or (absf(their_speed - my_speed) <= 0.05
				and _body.get_instance_id() > other.get_instance_id()):
			return
		_emit_object_pair(_body, other as RigidBody3D, other_audio, impact)
		return
	_emit_surface_hit(_body, other, impact)


## Emit both objects' acoustic voices when two loose props collide (e.g. eraser on floppy disk).
func _emit_object_pair(host: Node3D, other: RigidBody3D, other_audio: ContactAudio,
		impact: float) -> void:
	_cooldown = COOLDOWN
	other_audio._cooldown = COOLDOWN
	var my_spec := _spec if _spec else MaterialSpec.of(_body, _acoustic)
	var other_spec := other_audio._spec if other_audio._spec \
			else MaterialSpec.of(other, other_audio._acoustic)
	_surface = other_spec
	other_audio._surface = my_spec
	var speed_frac := clampf((impact - MIN_SPEED) / (MAX_SPEED - MIN_SPEED), 0.06, 1.0)
	var my_mass := maxf(_body.mass, 0.005)
	var other_mass := maxf(other.mass, 0.005)
	var my_tier := impact_tier_for(my_mass, impact)
	var other_tier := impact_tier_for(other_mass, impact)
	var at := (_body.global_position + other.global_position) * 0.5
	# Primary voice (impactor), damped by the struck object's softness.
	var my_db := clampf(lerpf(-21.0, -8.0, sqrt(speed_frac)) + _mass_db_for(my_mass)
			- other_spec.acoustic_damping * 4.5, -27.0, -6.0)
	var my_pitch := _mass_pitch_for(my_mass) * my_spec.base_pitch
	var reach := maxf(_reach_size_for(my_mass), _reach_size_for(other_mass))
	Synth.once(host, SoundLibrary.material_stream(_acoustic, my_tier), at, my_db, my_pitch, reach)
	# Secondary voice (struck object), damped by impactor's softness and slightly pitch-offset
	# when both share a material so two plastics or two ceramics clatter distinctly.
	var same_bias := 0.93 if other_spec.acoustic_class == _acoustic else 1.0
	var other_db := clampf(lerpf(-19.5, -8.5, sqrt(speed_frac)) + _mass_db_for(other_mass)
			- my_spec.acoustic_damping * 2.5, -26.0, -7.0)
	var other_pitch := _mass_pitch_for(other_mass) * other_spec.base_pitch * same_bias
	Synth.once(host, SoundLibrary.material_stream(other_spec.acoustic_class, other_tier),
			at, other_db, other_pitch, reach)
	_record(&"object_impact", other_spec.acoustic_class, my_tier, impact, my_db)
	other_audio._record(&"object_impact", _acoustic, other_tier, impact, other_db)


## Emit primary body voice + damped static surface response (desk, carpet, shelf, wall).
func _emit_surface_hit(host: Node3D, other: Node, impact: float) -> void:
	_cooldown = COOLDOWN
	var surface := MaterialSpec.of(other, &"wood")
	_surface = surface
	var mass := maxf(_body.mass, 0.005)
	var tier := impact_tier_for(mass, impact)
	var speed_frac := clampf((impact - MIN_SPEED) / (MAX_SPEED - MIN_SPEED), 0.06, 1.0)
	var damping := surface.acoustic_damping
	# Crisp, clearly audible even for 5-30 g small props, while heavier props sound fuller/deeper.
	var body_db := clampf(lerpf(-21.0, -8.0, sqrt(speed_frac)) + _mass_db_for(mass)
			- damping * 5.5, -28.0, -6.0)
	var pitch := _mass_pitch_for(mass) * (_spec.base_pitch if _spec else 1.0)
	var reach := _reach_size_for(mass)
	Synth.once(host, SoundLibrary.material_stream(_acoustic, tier),
			_body.global_position, body_db, pitch, reach)
	# Secondary surface layer: subtle desk tap for light props, fuller resonance for heavy props.
	if surface.acoustic_class != _acoustic and speed_frac > 0.10:
		var surf_tier: StringName = &"impact_medium" if tier == &"impact_heavy" \
				else &"impact_light"
		var surf_db := clampf(lerpf(-28.0, -14.0, sqrt(speed_frac)) + _mass_db_for(mass) * 1.1
				- (1.0 - damping) * 3.5, -34.0, -11.0)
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
	return _mass_db_for(_body.mass if _body else 0.35)


static func _mass_db_for(mass: float) -> float:
	return clampf(5.5 * log(maxf(mass, 0.005) / 0.35) / log(10.0), -6.5, 3.0)


func _mass_pitch() -> float:
	return _mass_pitch_for(_body.mass if _body else 0.35)


static func _mass_pitch_for(mass: float) -> float:
	return clampf(pow(0.35 / maxf(mass, 0.01), 0.16), 0.76, 1.36)


func _reach_size() -> float:
	return _reach_size_for(_body.mass if _body else 0.35)


static func _reach_size_for(mass: float) -> float:
	return lerpf(1.6, 3.4, clampf(mass, 0.0, 1.0))


func _record(state: StringName, surface: StringName, tier: StringName, speed: float,
		db := -30.0) -> void:
	last_state = state
	last_class = _acoustic
	last_surface = surface
	last_tier = tier
	last_speed = speed
	last_db = db
	if state == &"impact" or state == &"object_impact":
		last_impact_state = state
		last_impact_surface = surface
		last_impact_db = db
	event_count += 1
