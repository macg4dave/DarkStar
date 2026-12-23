class_name Interactable
extends Node3D

signal changed(action: InteractionAction, decision: Dictionary)
@warning_ignore("unused_signal") # The Interactor sends the events of a captured screen.
signal routed(event: InputEvent)
signal restored
signal activity(action: InteractionAction, phase: String, elapsed: float)

@export var entity_id: String
@export var definition_id: String
@export var title: String
@export var reach := 2.5
@export var actions: Array[InteractionAction]
@export var state: Dictionary = {}
@export var points: Array[Marker3D]
@export var surface_size := Vector2(640, 360)
## Used where it stands, such as a screen in the room. The prompt leaves the view clear, the
## window pointer is hidden and the owner moves the camera.
@export var in_place := false
## What to highlight when the visible model stands outside the body. Empty uses the body's own
## meshes, or else frames its collision boxes.
@export var models: Array[Node3D]
## Optional alternative to the default click when the pointer moves with the button down.
var drag_action: InteractionAction
var busy := false


## An item made by code. Add it to its body, which gives it its place.
static func make(entity: String, definition: String, words: String) -> Interactable:
	var item := Interactable.new()
	item.name = "Interactable"
	item.entity_id = entity
	item.definition_id = definition
	item.title = words
	return item


func _ready() -> void:
	state = state.duplicate(true)
	set_meta("entity_id", entity_id)
	add_to_group("interactable")


func available(point: StringName) -> Array[InteractionAction]:
	var result: Array[InteractionAction] = []
	# What one part does comes before what the whole thing does.
	var whole: Array[InteractionAction] = []
	if state.get("disabled", false):
		return result
	for action in actions:
		if action.point and action.point != point:
			continue
		if action.matches(state):
			(result if action.point else whole).append(action)
	result.append_array(whole)
	return result


# Every user wraps an action in begin and end.
func begin(action: InteractionAction) -> void:
	busy = true
	activity.emit(action, "started", 0.0)


func end(action: InteractionAction, success: bool, decision: Dictionary, elapsed: float) -> void:
	busy = false
	if success:
		commit(action, decision)
	activity.emit(action, "completed" if success else "cancelled", elapsed)


func commit(action: InteractionAction, decision: Dictionary) -> void:
	state.merge(action.changes.duplicate(true), true)
	changed.emit(action, decision)


func snapshot() -> Dictionary:
	var pose := get_parent_node_3d().transform
	var angles := pose.basis.get_euler()
	return {"version": 1, "entity": entity_id, "definition": definition_id,
		"state": state.duplicate(true), "position": [pose.origin.x, pose.origin.y, pose.origin.z],
		"rotation": [angles.x, angles.y, angles.z]}


func restore(data: Dictionary) -> bool:
	if (
			busy or data.get("version") != 1 or data.get("entity") != entity_id
			or data.get("definition") != definition_id
	):
		return false
	if not data.get("state") is Dictionary:
		return false
	for key: String in ["position", "rotation"]:
		if not data.get(key) is Array or data[key].size() != 3:
			return false
		for value: Variant in data[key]:
			if not (value is float or value is int) or not is_finite(value):
				return false
	state = data.state.duplicate(true)
	get_parent_node_3d().position = Vector3(data.position[0], data.position[1], data.position[2])
	get_parent_node_3d().rotation = Vector3(data.rotation[0], data.rotation[1], data.rotation[2])
	restored.emit()
	return true
