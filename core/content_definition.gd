class_name ContentDefinition
extends Resource

@export var id: StringName
@export var category: StringName
@export var tags: PackedStringArray
@export var dependencies: PackedStringArray


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if id.is_empty() or not String(id).is_valid_ascii_identifier():
		errors.append("Expected ASCII identifier")
	if String(category).strip_edges().is_empty():
		errors.append("Missing category")
	for tag in tags:
		if tag.strip_edges().is_empty():
			errors.append("Empty tag")
	return errors
