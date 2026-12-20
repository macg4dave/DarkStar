extends RigidBody3D
## Solid equipment with separate pick targets for its controls.

signal shifted

## How near its hook a wall item must be let go to hang again.
const HOOK := 0.35

var item: Interactable
var parts: Dictionary[Node3D, Transform3D] = {}
var initial: Transform3D
var mounted := false
## Leads that hold it back: fixed end, end on this body and length.
var _anchors := PackedVector3Array()
var _ends := PackedVector3Array()
var _lengths := PackedFloat32Array()


func setup(id: String, source: Node3D, weight: float) -> void:
	name = id
	mass = weight
	if mounted:
		add_to_group(HeldUse.GROUP)
	continuous_cd = true
	angular_damp = 3
	collision_layer = PropHandle.FIXED
	collision_mask = PropHandle.FIXED | PropHandle.LOOSE
	transform = source.global_transform
	initial = transform
	item = Interactable.new()
	item.name = "Interactable"
	item.entity_id = "office_equipment_" + id.to_snake_case()
	item.definition_id = "office_equipment"
	item.title = id.capitalize()
	item.reach = 2.0
	item.actions = [preload("res://gameplay/interaction/pick_up.tres")]
	item.restored.connect(_restore)
	if mounted:
		item.state.released = false
		var hang := InteractionAction.new()
		hang.id = &"hang_up"
		hang.category = &"interaction"
		hang.label = "Hang up"
		hang.when = {"released": true}
		item.actions.append(hang)
		item.changed.connect(_changed.bind(hang))
	add_child(item)


func box(size: Vector3, centre: Vector3) -> void:
	var hit := CollisionShape3D.new()
	var form := BoxShape3D.new()
	form.size = size
	hit.shape = form
	hit.position = centre
	add_child(hit)


func _ready() -> void:
	freeze = mounted
	var grip := PropHandle.new()
	grip.name = "Handle"
	grip.upright = true
	grip.taken.connect(_take)
	grip.dropped.connect(_dropped)
	add_child(grip)
	if mounted:
		collectable()
	sleeping_state_changed.connect(_sleep_changed)
	set_physics_process(false)
	# Placing a body wakes it, so it can only be put to rest once it is in place.
	get_tree().physics_frame.connect(_rest, CONNECT_ONE_SHOT)


func _rest() -> void:
	sleeping = true


func bind_part(part: Node3D) -> void:
	parts[part] = global_transform.affine_inverse() * part.global_transform
	if part is StaticBody3D:
		add_collision_exception_with(part)
	if not part.has_node("Interactable"):
		item.models.append(part)
	for control: StaticBody3D in part.find_children("*", "StaticBody3D", true, false):
		add_collision_exception_with(control)


## Let a lead from a fixed point limit how far this can be moved. Spare is the slack it has now.
func tether(anchor: Vector3, end: Vector3, spare: float) -> void:
	_anchors.append(anchor)
	_ends.append(global_transform.affine_inverse() * end)
	_lengths.append(anchor.distance_to(end) + spare)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	for i in _anchors.size():
		var taut := state.transform * _ends[i] - _anchors[i]
		var over := taut.length() - _lengths[i]
		if over <= 0:
			continue
		var out := taut.normalized()
		var pose := state.transform
		pose.origin -= out * over
		state.transform = pose
		state.linear_velocity -= out * maxf(0.0, state.linear_velocity.dot(out))


## Its empty hook, while this is in the hand.
func held_uses(held: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	if held == item and mounted:
		found.append(HeldUse.make("Hang up", initial, HeldUse.boxes_of(self),
				hang_up).named("Its hook"))
	return found


func _dropped() -> void:
	if mounted and position.distance_to(initial.origin) < HOOK:
		hang_up()


func _changed(action: InteractionAction, _decision: Dictionary, hang: InteractionAction) -> void:
	if action == hang:
		hang_up()
	elif action.id == &"store":
		item.state.released = true


## Let the inventory take it. Not for equipment on a lead.
func collectable() -> void:
	visibility_changed.connect(_show_parts)
	item.add_to_group(&"storable")
	item.set_meta(&"kind", "")
	Inventory.offer(item)


## On its hook, where the inventory must leave it still.
func hung() -> bool:
	return mounted and not item.state.get("released", false)


func _show_parts() -> void:
	for part in parts:
		part.visible = visible


func hang_up() -> void:
	item.state.released = false
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	transform = initial
	set_physics_process(false)
	_sync()


func _take(_at: Vector3) -> void:
	if mounted:
		item.state.released = true
	freeze = false
	set_physics_process(true)


func _restore() -> void:
	freeze = mounted and not item.state.get("released", false)
	set_physics_process(false)
	_sync()


func _sleep_changed() -> void:
	set_physics_process(not sleeping)
	_sync()


func _physics_process(_delta: float) -> void:
	_sync()


func _sync() -> void:
	for part in parts:
		part.global_transform = global_transform * parts[part]
	shifted.emit()
