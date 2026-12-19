class_name NpcBody
extends CharacterBody3D

# Temporary body of a fully simulated NPC. Holds nothing that must survive despawning.
signal arrived(success: bool)

const LAYER := 2
const PATIENCE := 1.0
var entity_id: String
var agent := NavigationAgent3D.new()
var model: Node3D
var animator: AnimationPlayer
var clips := {}
var speed := 1.3
var goal := Vector3.ZERO
var moving := false
var seated := false
var retries := 0
var cost_us := 0
var _checked := 0.0
var _last := Vector3.ZERO


func setup(id: String, look: NpcAppearance, pace: float) -> void:
	entity_id = id
	name = id
	speed = pace
	set_meta("entity_id", id)
	add_to_group("npc")
	collision_layer = LAYER
	collision_mask = 1
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.22
	capsule.height = 1.6
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	shape.position.y = 0.85
	add_child(shape)
	agent.radius = 0.28
	agent.height = 1.7
	agent.path_desired_distance = 0.3
	agent.target_desired_distance = 0.2
	agent.avoidance_enabled = true
	agent.max_speed = pace
	agent.neighbor_distance = 3.0
	agent.max_neighbors = 6
	agent.velocity_computed.connect(_move)
	add_child(agent)
	dress(look)
	set_physics_process(false)


# Safe to call again when an NPC changes clothes.
func dress(look: NpcAppearance) -> void:
	if model:
		model.free()
	model = look.scene.instantiate() as Node3D
	model.scale *= look.proportions
	add_child(model)
	for part in look.hidden:
		var node := model.find_child(part, true, false) as Node3D
		if node:
			node.hide()
	for part: String in look.tints:
		var mesh := model.find_child(part, true, false) as MeshInstance3D
		if mesh:
			var material := mesh.get_active_material(0).duplicate() as BaseMaterial3D
			material.albedo_color = look.tints[part]
			mesh.material_override = material
	clips = look.clips
	var players := model.find_children("*", "AnimationPlayer", true, false)
	animator = players[0] if players else null
	if animator:
		for clip: String in clips.values():
			if animator.has_animation(clip):
				animator.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	play("idle")


func play(key: String) -> void:
	if (
			animator and animator.has_animation(clips.get(key, ""))
			and animator.current_animation != clips[key]
	):
		animator.play(clips[key], 0.2)


func walk(point: Vector3) -> void:
	goal = point
	retries = 0
	moving = true
	seated = false
	_checked = 0.0
	_last = global_position
	agent.target_position = point
	play("walk")
	set_physics_process(true)


func halt() -> void:
	moving = false
	agent.avoidance_enabled = true
	agent.velocity = Vector3.ZERO
	set_physics_process(false)
	play("idle")


func settle(point: Vector3, facing: float, posture: String) -> void:
	halt()
	seated = posture == "sit"
	if seated:
		agent.avoidance_enabled = false
		global_position = point
	rotation.y = facing
	play({"sit": "sit", "use": "use"}.get(posture, "idle"))


func _physics_process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	_step(delta)
	cost_us += Time.get_ticks_usec() - start


func _step(delta: float) -> void:
	var gap := Vector2(goal.x - global_position.x, goal.z - global_position.z).length()
	if gap < 0.25:
		_finish(true)
		return
	_checked += delta
	if _checked >= PATIENCE:
		if global_position.distance_to(_last) < 0.15 * speed * PATIENCE:
			retries += 1
			agent.target_position = goal
		_checked = 0.0
		_last = global_position
	if retries >= 4 or (agent.is_navigation_finished() and gap > 0.5):
		_finish(false)
		return
	var direction := agent.get_next_path_position() - global_position
	direction.y = 0
	agent.velocity = direction.normalized() * speed


func _move(safe: Vector3) -> void:
	if not moving:
		return
	var start := Time.get_ticks_usec()
	var fall := (
			0.0 if is_on_floor() else velocity.y
			+ get_gravity().y * get_physics_process_delta_time()
	)
	velocity = Vector3(safe.x, fall, safe.z)
	move_and_slide()
	if Vector2(safe.x, safe.z).length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(safe.x, safe.z), 0.2)
	cost_us += Time.get_ticks_usec() - start


func _finish(success: bool) -> void:
	halt()
	arrived.emit(success)


func inspect() -> Dictionary:
	return {"moving": moving, "seated": seated, "goal": goal, "retries": retries,
		"speed": velocity.length(),
		"reachable": agent.is_target_reachable() if moving else true,
		"clip": String(animator.current_animation) if animator else ""}
