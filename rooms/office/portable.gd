extends RigidBody3D
## Solid equipment with separate pick targets for its controls. Big and useful things stay where they
## are. Only small things on a hook can be taken down.

## How near its hook a wall item must be let go to hang again.
const HOOK := 0.35

var item: Interactable
var parts: Dictionary[Node3D, Transform3D] = {}
var initial: Transform3D
## Hangs on a hook and can be taken. Everything else is fixed.
var mounted := false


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
	item = Interactable.make("office_equipment_" + id.to_snake_case(), "office_equipment",
			id.capitalize())
	item.reach = 2.0
	item.restored.connect(_restore)
	if mounted:
		item.state.released = false
		item.actions.append(preload("res://gameplay/interaction/pick_up.tres"))
		var hang := InteractionAction.make(&"hang_up", "Hang up", {"released": true})
		item.actions.append(hang)
		item.changed.connect(_changed.bind(hang))
	add_child(item)


func _ready() -> void:
	freeze = true
	set_physics_process(false)
	if not mounted:
		return
	var grip := PropHandle.new()
	grip.name = "Handle"
	grip.upright = true
	grip.taken.connect(_take)
	grip.dropped.connect(_dropped)
	add_child(grip)
	collectable()
	sleeping_state_changed.connect(_sleep_changed)
	# Placing a body wakes it, so it can only be put to rest once it is in place.
	get_tree().physics_frame.connect(set_sleeping.bind(true), CONNECT_ONE_SHOT)


func bind_part(part: Node3D) -> void:
	parts[part] = global_transform.affine_inverse() * part.global_transform
	if part is StaticBody3D:
		add_collision_exception_with(part)
	if not part.has_node("Interactable"):
		item.models.append(part)
	for control: StaticBody3D in part.find_children("*", "StaticBody3D", true, false):
		add_collision_exception_with(control)


## Its empty hook, while this is in the hand.
func held_uses(held: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	if held == item and mounted:
		found.append(HeldUse.make("Hang up", initial, ItemShape.boxes(self),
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
	if not mounted:
		# A save from when it could still be moved.
		for key: String in ["released", "location", "origin", "spot", "place"]:
			item.state.erase(key)
		transform = initial
		_sync()
		return
	freeze = not item.state.get("released", false)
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
