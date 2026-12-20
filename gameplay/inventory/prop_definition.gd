class_name PropDefinition
extends ContentDefinition
## What one kind of loose object is. The scene that uses it supplies the model and the place.

@export var title: String
## Kilograms.
@export var mass := 0.1
## Which storage takes it, such as CD, Floppy or small. Empty for things too big to pocket.
@export var kind: StringName


func validate() -> PackedStringArray:
	var errors := super.validate()
	if title.strip_edges().is_empty():
		errors.append("Missing title")
	if not is_finite(mass) or mass <= 0:
		errors.append("Invalid mass")
	return errors
