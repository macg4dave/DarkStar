class_name DialogueTrigger
extends Node
## Put beside an Interactable to start a conversation when one of its actions completes.

@export var popup: DialoguePopup
@export var dialogue: DialogueScript
## Id of the action that starts it.
@export var action: StringName = &"talk"


func _ready() -> void:
	(get_node("../Interactable") as Interactable).changed.connect(_used)


func _used(used: InteractionAction, _decision: Dictionary) -> void:
	if used.id == action:
		popup.play(dialogue)
