class_name NpcActivity
extends ContentDefinition

# A goal an NPC can choose, with the ordered steps that satisfy it.
@export var label: String
@export var goal: StringName
@export var priority := 0.2
@export var scheduled := false
@export var capability: StringName
@export_enum("anywhere", "nearby", "home", "workplace") var where := "anywhere"
@export var at_subject := false
@export var steps: PackedStringArray = ["travel", "perform"]
@export var minutes := Vector2(5, 10)
@export var hours := Vector2(0, 1440)
@export var traits: Dictionary = {}
# Keys: permission, responsibility, without (responsibility), item, lacks (item).
@export var needs: Dictionary = {}
# A remembered fact: property and value, for example faulty and true.
@export var trigger: Dictionary = {}
@export var item: StringName
@export var operates: PackedStringArray
@export var digital: PackedStringArray
@export var contact: StringName
@export var quorum := 2
@export var grace_minutes := 10.0
@export var cooldown_minutes := 0.0
@export var failure_minutes := 10.0
@export var commitment_minutes := 5.0
@export var urgent := false
@export var resumable := true
@export_range(0, 1) var attention := 0.3
@export_enum("stand", "sit", "use") var posture := "stand"

const NEEDS: Array[String] = ["permission", "responsibility", "without", "item", "lacks"]


func validate() -> PackedStringArray:
	var errors := super.validate()
	if label.strip_edges().is_empty() or goal.is_empty():
		errors.append("Missing label or goal")
	if steps.is_empty():
		errors.append("Missing steps")
	if (
			minutes.x <= 0 or minutes.y < minutes.x or hours.x < 0 or hours.y > 1440
			or hours.x >= hours.y
	):
		errors.append("Invalid minutes or hours")
	if not is_finite(priority) or attention < 0 or attention > 1 or quorum < 1:
		errors.append("Invalid priority, attention or quorum")
	if cooldown_minutes < 0 or failure_minutes <= 0 or commitment_minutes < 0 or grace_minutes < 0:
		errors.append("Invalid durations")
	for key: Variant in needs:
		if not key in NEEDS:
			errors.append("Unknown need %s" % key)
	if not trigger.is_empty() and not trigger.has_all(["property", "value"]):
		errors.append("Trigger requires property and value")
	if at_subject and trigger.is_empty():
		errors.append("at_subject requires a trigger")
	if "take" in steps and item.is_empty():
		errors.append("take requires an item")
	if "report" in steps and (contact.is_empty() or trigger.is_empty()):
		errors.append("report requires a contact and trigger")
	return errors
