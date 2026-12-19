class_name NpcOrganisation
extends ContentDefinition

@export var title: String
@export var workplaces: PackedStringArray
# Role to department, reports_to (role), permissions and responsibilities.
@export var roles: Dictionary = {}


func validate() -> PackedStringArray:
	var errors := super.validate()
	if title.strip_edges().is_empty():
		errors.append("Missing title")
	for role: Variant in roles:
		var row: Dictionary = roles[role]
		if String(row.get("department", "")).is_empty():
			errors.append("Role %s needs a department" % role)
		var cursor: String = row.get("reports_to", "")
		var seen := {role: true}
		while cursor != "":
			if seen.has(cursor) or not roles.has(cursor):
				errors.append("Role %s has an invalid management chain" % role)
				break
			seen[cursor] = true
			cursor = roles[cursor].get("reports_to", "")
	return errors


func grants(role: StringName, field: String) -> Array:
	return Array(roles.get(String(role), {}).get(field, []))


func manages(senior: StringName, junior: StringName) -> bool:
	var cursor: String = roles.get(String(junior), {}).get("reports_to", "")
	while cursor != "":
		if cursor == String(senior):
			return true
		cursor = roles[cursor].get("reports_to", "")
	return false
