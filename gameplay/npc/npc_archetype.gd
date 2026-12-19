class_name NpcArchetype
extends ContentDefinition

# Shared professional template. Individuals add or override through NpcDefinition.
@export var activities: PackedStringArray
@export var schedule: Array[Dictionary] = []
@export var traits: Dictionary = {}
@export var responsibilities: PackedStringArray
@export var permissions: PackedStringArray
@export var walk_speed := 1.3
@export var sight_metres := 10.0
@export_range(10, 360) var sight_degrees := 140.0
@export var hearing := 1.0


func validate() -> PackedStringArray:
	var errors := super.validate()
	if activities.is_empty():
		errors.append("Missing activities")
	if walk_speed <= 0 or sight_metres < 0 or hearing < 0:
		errors.append("Invalid movement or perception")
	for activity in activities:
		if not activity in dependencies:
			errors.append("Activity %s must be a dependency" % activity)
	errors.append_array(NpcSchedule.problems(schedule))
	return errors
