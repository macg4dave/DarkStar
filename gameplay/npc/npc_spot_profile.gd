class_name NpcSpotProfile
extends Resource

# Makes every instance of a prefab advertise its marker as an activity location.
@export_file("*.tscn") var prefab: String
@export var marker: String
@export var capabilities: PackedStringArray
@export var capacity := 1
# Offsets from the prefab root. Approach must be walkable. Pose is where the body is shown in use.
@export var approach := Vector3.ZERO
@export var pose := Vector3.ZERO
@export_range(-360, 360) var facing_degrees := 0.0
@export var slots: PackedVector3Array
# State required of the Interactable inside the prefab before use.
@export var needs: Dictionary = {}


func problems() -> PackedStringArray:
	var errors := PackedStringArray()
	if prefab.is_empty() or marker.is_empty() or capabilities.is_empty() or capacity < 1:
		errors.append("Incomplete spot profile %s" % prefab)
	return errors
