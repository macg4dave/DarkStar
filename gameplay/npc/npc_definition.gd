class_name NpcDefinition
extends ContentDefinition

# One individual. Runtime changes live in NpcState, never here.
@export var display_name: String
@export var age := 30
@export var archetype: StringName
@export var appearance: StringName
@export var organisation: StringName
@export var role: StringName
@export var home: StringName
@export var workplace: StringName
@export var traits: Dictionary = {}
@export var skills: Dictionary = {}
@export var responsibilities: PackedStringArray
@export var permissions: PackedStringArray
# NPC ID to kinds (array), familiarity and trust in 0..1.
@export var relationships: Dictionary = {}
# Permanent item ID to item definition ID.
@export var possessions: Dictionary = {}
# Rows with subject, property and value.
@export var knowledge: Array[Dictionary] = []
# user, mail and workstation.
@export var account: Dictionary = {}
@export var spots: PackedStringArray
@export var schedule: Array[Dictionary] = []


func validate() -> PackedStringArray:
	var errors := super.validate()
	if display_name.strip_edges().is_empty() or age < 18 or age > 120:
		errors.append("Invalid name or age")
	if home.is_empty():
		errors.append("Missing home place")
	for required: StringName in [archetype, appearance]:
		if not String(required) in dependencies:
			errors.append("Archetype and appearance must be dependencies")
	if not organisation.is_empty() and not String(organisation) in dependencies:
		errors.append("Organisation must be a dependency")
	for other: Variant in relationships:
		if not NpcState.valid_relation(relationships[other]):
			errors.append("Invalid relationship %s" % other)
	for item: Variant in possessions:
		if not String(possessions[item]) in dependencies:
			errors.append("Possession definitions must be dependencies")
	for row in knowledge:
		if not row.has_all(["subject", "property", "value"]):
			errors.append("Knowledge requires subject, property and value")
	errors.append_array(NpcSchedule.problems(schedule))
	return errors
