class_name ContactAudio
extends Node
## State-driven acoustic emitter for rigid bodies: two-surface energy-tiered impacts, continuous
## modulated scrape and roll loops, and handling states (pickup, gentle place, rustle).

const MIN_SPEED := 0.22
const MAX_SPEED := 3.5
const MEDIUM_ENERGY := 0.85
const HEAVY_ENERGY := 1.95
const COOLDOWN := 0.08
const RUSTLE_COOLDOWN := 0.18
const SLIDE_MIN := 0.07
const ROLL_MIN := 0.9
const LOOP_SILENT_DB := -55.0

var _body: RigidBody3D
var _spec: MaterialSpec
var _acoustic: StringName = &"plastic"
var _cooldown := 0.0
var _rustle_cooldown := 0.0
var _prev_vel := Vector3.ZERO
var _loop: AudioStreamPlayer3D
var _loop_mode: StringName = &""
var _surface: MaterialSpec

## Last emitted acoustic telemetry (for automated verification).
var last_state: StringName = &""
var last_class: StringName = &""
var last_surface: StringName = &""
var last_tier: StringName = &""
var last_speed := 0.0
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
	if not _body:
		return
	var host := _body.get_parent_node_3d()
	if not host:
		return
	var stream := SoundLibrary.material_stream(_acoustic, &"pickup")
	var pitch := _mass_pitch() * 1.04
	Synth.once(host, stream, _body.global_position, -22.0, pitch, 2.2)
	_record(&"pickup", &"", &"", 0.0)


func play_place() -> void:
	if not _body:
		return
	var host := _body.get_parent_node_3d()
	if not host:
		return
	var stream := SoundLibrary.material_stream(_acoustic, &"place")
	Synth.once(host, stream, _body.global_position, -23.0, _mass_pitch() * 0.96, 2.2)
	_record(&"place", &"", &"", 0.0)


func play_rustle(intensity := 0.45) -> void:
	if not _body or _rustle_cooldown > 0.0:
		return
	var host := _body.get_parent_node_3d()
	if not host:
		return
	_rustle_cooldown = RUSTLE_COOLDOWN
	var clamped := clampf(intensity, 0.1, 1.0)
	var db := lerpf(-30.0, -17.0, clamped)
	var stream := SoundLibrary.material_stream(_acoustic, &"rustle")
	Synth.once(host, stream, _body.global_position, db, 0.95 + 0.14 * clamped, 2.0)
	_record(&"rustle", &"", &"", clamped)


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
	var energy := impact * clampf(pow(maxf(_body.mass, 0.02) / 0.25, 0.22), 0.65, 1.65)
	var tier: StringName = &"impact_heavy" if energy >= HEAVY_ENERGY \
			else (&"impact_medium" if energy >= MEDIUM_ENERGY else &"impact_light")
	var intensity := clampf((energy - MIN_SPEED) / (MAX_SPEED - MIN_SPEED), 0.05, 1.0)
	var damping := surface.acoustic_damping
	# Primary body sound: damped when striking soft surfaces like carpet or fabric.
	var body_db := lerpf(-26.0, -7.0, sqrt(intensity)) - damping * 8.0
	var pitch := _mass_pitch() * (_spec.base_pitch if _spec else 1.0)
	Synth.once(host, SoundLibrary.material_stream(_acoustic, tier),
			_body.global_position, body_db, pitch, 3.0)
	# Secondary surface coupling layer: soft surface thump or rigid desk resonance.
	if surface.acoustic_class != _acoustic and intensity > 0.12:
		var surf_tier: StringName = &"impact_medium" if tier == &"impact_heavy" \
				else &"impact_light"
		var surf_db := lerpf(-30.0, -13.0, sqrt(intensity)) - (1.0 - damping) * 4.5
		Synth.once(host, SoundLibrary.material_stream(surface.acoustic_class, surf_tier),
				_body.global_position, surf_db, surface.base_pitch, 3.0)
	_record(&"impact", surface.acoustic_class, tier, impact)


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
	var intensity := clampf((speed - SLIDE_MIN) / 1.1, 0.04, 1.0)
	var damp := _surface.acoustic_damping if _surface else 0.2
	var target_db := lerpf(-34.0, -14.0, sqrt(intensity)) - damp * 5.0
	var target_pitch := clampf((0.82 + 0.38 * intensity) * _mass_pitch(), 0.65, 1.65)
	_drive_loop(mode, target_db, target_pitch, delta)
	last_state = mode


func _drive_loop(mode: StringName, target_db: float, target_pitch: float, delta: float) -> void:
	if not _loop:
		_loop = AudioStreamPlayer3D.new()
		_loop.name = "ContactLoop"
		_loop.unit_size = 2.5
		_loop.max_db = -8.0
		_loop.volume_db = LOOP_SILENT_DB
		_body.add_child(_loop)
	if _loop_mode != mode:
		_loop_mode = mode
		_loop.stream = SoundLibrary.material_stream(_acoustic, mode)
		_loop.play()
	elif not _loop.playing:
		_loop.play()
	var rate := minf(1.0, delta * 18.0)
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


func _mass_pitch() -> float:
	if not _body:
		return 1.0
	return clampf(pow(0.25 / maxf(_body.mass, 0.02), 0.09), 0.82, 1.18)


func _record(state: StringName, surface: StringName, tier: StringName, speed: float) -> void:
	last_state = state
	last_class = _acoustic
	last_surface = surface
	last_tier = tier
	last_speed = speed
	event_count += 1
