class_name SampleDefinition
extends ContentDefinition

@export_range(0, 100) var initial: int = 0
@export var scene: PackedScene


func validate() -> PackedStringArray:
	var errors := super.validate()
	if initial < 0 or initial > 100:
		errors.append("initial outside 0..100")
	if not scene or not scene.can_instantiate():
		errors.append("Missing scene")
	return errors
