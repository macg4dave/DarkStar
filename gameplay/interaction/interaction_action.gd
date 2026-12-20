class_name InteractionAction
extends ContentDefinition

enum Mode {
	INSTANT,
	HOLD,
	TIMED,
	MOVE,
	FOCUS,
	MODAL,
}
@export var label: String
@export var mode: Mode
@export var seconds := 0.0
@export var when: Dictionary = {}
@export var requirements: Dictionary = {}
@export var changes: Dictionary = {}
@export var feedback: String
@export var point: StringName


func matches(state: Dictionary) -> bool:
	for key: String in when:
		if state.get(key) != when[key]:
			return false
	return true


func validate() -> PackedStringArray:
	var errors := super.validate()
	if label.strip_edges().is_empty() or mode < 0 or mode >= Mode.size():
		errors.append("Invalid action")
	if not is_finite(seconds) or seconds < 0 or (mode == Mode.TIMED and seconds == 0):
		errors.append("Invalid duration")
	return errors


## An action made by code. Set the mode, tags or changes afterwards where it has any.
static func make(name_id: StringName, words: String, needs := {}, part := &"") -> InteractionAction:
	var action := InteractionAction.new()
	action.id = name_id
	action.category = &"interaction"
	action.label = words
	action.when = needs
	action.point = part
	return action
