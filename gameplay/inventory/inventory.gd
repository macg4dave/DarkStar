extends Node
## Opt-in loose items retain their identity and pose in the room snapshot.

signal changed

var kinds: Dictionary[Interactable, String] = {}


func register(item: Interactable, kind: String) -> void:
	kinds[item] = kind
	item.state.location = "world"
	var store := InteractionAction.new()
	store.id = &"store"
	store.category = &"interaction"
	store.label = "Add to inventory"
	store.feedback = item.title + " added to inventory"
	store.tags = PackedStringArray(["inventory"])
	item.drag_action = item.actions[0]
	item.actions.push_front(store)
	item.changed.connect(func(action: InteractionAction, _decision: Dictionary) -> void:
		if action == store and item.state.location == "world":
			move(item, "inventory"))
	item.restored.connect(_sync.bind(item))


func matching(kind := "", location := "inventory") -> Array[Interactable]:
	var result: Array[Interactable] = []
	for item: Interactable in kinds:
		if (kind.is_empty() or kinds[item] == kind) and item.state.location == location:
			result.append(item)
	return result


func move(item: Interactable, location: String) -> void:
	item.state.location = location
	_sync(item)


func _sync(item: Interactable) -> void:
	var body := item.get_parent() as RigidBody3D
	var loose: bool = item.state.location == "world"
	body.visible = loose
	body.freeze = not loose
	body.collision_layer = PropHandle.LOOSE if loose else 0
	body.collision_mask = (PropHandle.FIXED | PropHandle.LOOSE) if loose else 0
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	changed.emit()
