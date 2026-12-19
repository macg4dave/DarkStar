class_name NpcDevices
extends RefCounted

# One access path to interactable state. Loaded devices use the live Interactable, others its world
# record.
signal changed(id: String)

const World = preload("res://core/world_state.gd")
var rows := {}
var world: World
var registry: ContentRegistry
var _live := {}
var _places := {}


# Row: place, position, region, definition, actions (IDs), normal (expected observable values).
func add(id: String, row: Dictionary) -> bool:
	if rows.has(id) or not World.valid(id):
		return false
	rows[id] = row
	if not _places.has(row.place):
		_places[row.place] = []
	_places[row.place].append(id)
	return true


func at(place: String) -> Array:
	return _places.get(place, [])


func bind(item: Interactable, region: String) -> bool:
	if world.records.has(item.entity_id):
		if not world.restore(item):
			return false
	elif not world.capture(item, region):
		return false
	_live[item.entity_id] = item
	if not item.changed.is_connected(_notify):
		item.changed.connect(_notify.bind(item.entity_id))
	return true


func _notify(_action: InteractionAction, _decision: Dictionary, id: String) -> void:
	changed.emit(id)


func live(id: String) -> Interactable:
	var item: Variant = _live.get(id)
	return item if is_instance_valid(item) else null


func capture() -> String:
	for id: String in _live:
		var item := live(id)
		if item and not world.capture(item, rows[id].region):
			return "Device busy " + id
	return ""


func unbind_all() -> void:
	for id: String in _live:
		var item := live(id)
		if item and item.changed.is_connected(_notify):
			item.changed.disconnect(_notify)
	_live.clear()


# Reapply records to loaded devices after a world restore.
func rebind(source: World) -> bool:
	world = source
	for id: String in _live:
		var item := live(id)
		if item and not world.restore(item):
			return false
	return true


func state(id: String) -> Dictionary:
	var item := live(id)
	if item:
		return item.state
	var row: Dictionary = world.records.get(id, {})
	return row.get("parts", {}).get("interaction", {}).get("data", {})


func available(id: String) -> Array[InteractionAction]:
	var result: Array[InteractionAction] = []
	var values := state(id)
	if values.get("disabled", false):
		return result
	for key: Variant in rows.get(id, {}).get("actions", []):
		var action := registry.get_definition(key) as InteractionAction
		if action and action.matches(values):
			result.append(action)
	return result


# Shared by NPCs and any player policy. Unknown requirements fail closed.
static func permit(permissions: Dictionary, action: InteractionAction) -> String:
	for key: Variant in action.requirements:
		if key != "access" or not permissions.has(String(action.requirements[key])):
			return "Requirements unmet"
	return ""


func operate(id: String, action_id: String, permissions: Dictionary) -> Error:
	for action in available(id):
		if action.id != action_id:
			continue
		if permit(permissions, action):
			return ERR_UNAUTHORIZED
		var item := live(id)
		if item:
			if item.busy:
				return ERR_BUSY
			var decision := {"reason": "", "seconds": action.seconds}
			item.begin(action)
			item.end(action, true, decision, action.seconds)
		else:
			state(id).merge(action.changes.duplicate(true), true)
			changed.emit(id)
		return OK
	return ERR_UNAVAILABLE


# Scenario and event input such as equipment failure.
func set_state(id: String, values: Dictionary) -> Error:
	if not rows.has(id) or state(id).is_empty():
		return ERR_DOES_NOT_EXIST
	state(id).merge(values, true)
	var item := live(id)
	if item:
		item.restored.emit()
	changed.emit(id)
	return OK
