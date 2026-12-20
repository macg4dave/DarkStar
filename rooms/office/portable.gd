extends RigidBody3D
## Solid equipment with separate pick targets for its controls.

signal shifted

var item: Interactable
var parts: Dictionary[Node3D, Transform3D] = {}
var initial: Transform3D
var mounted := false


func setup(id: String, source: Node3D, weight: float) -> void:
	name = id
	mass = weight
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
	add_child(grip)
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
	for control: StaticBody3D in part.find_children("*", "StaticBody3D", true, false):
		add_collision_exception_with(control)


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
