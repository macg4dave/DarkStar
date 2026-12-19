class_name NpcAppearance
extends ContentDefinition

# Presentation only. Nothing here affects identity or behaviour.
@export var scene: PackedScene
@export var proportions := Vector3.ONE
# Mesh node name to tint colour.
@export var tints: Dictionary = {}
@export var hidden: PackedStringArray
# Common animation interface: idle, walk, sit and use map to clips in the scene.
@export var clips: Dictionary = {}


func validate() -> PackedStringArray:
	var errors := super.validate()
	if not scene:
		errors.append("Missing scene")
	if proportions[proportions.min_axis_index()] <= 0:
		errors.append("Invalid proportions")
	if not clips.has_all(["idle", "walk", "sit", "use"]):
		errors.append("Expected idle, walk, sit and use clips")
	return errors
