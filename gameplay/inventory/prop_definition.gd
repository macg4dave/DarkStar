class_name PropDefinition
extends ContentDefinition
## What one kind of loose object is. The scene that uses it supplies the model and the place.

@export var title: String
## Kilograms.
@export var mass := 0.1
## Which storage takes it, such as CD, Floppy or small. Empty goes only into the inventory.
@export var kind: StringName
## What it writes with or wipes, if anything.
@export var tool: WritingTool
## What a cassette plays.
@export var recording: TapeRecording


func validate() -> PackedStringArray:
	var errors := super.validate()
	if title.strip_edges().is_empty():
		errors.append("Missing title")
	if not is_finite(mass) or mass <= 0:
		errors.append("Invalid mass")
	return errors
