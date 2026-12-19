class_name NpcGroups
extends RefCounted

# One row per occurrence of a shared appointment. Participants only meet here, never per frame.
var runs := {}
var members := {}


static func key(group: String, tick: int) -> String:
	@warning_ignore("integer_division") # Whole days and minutes are meant.
	return "%s@%d" % [group, tick / NpcSchedule.DAY]


func enrol(npc: NpcState) -> void:
	withdraw(npc.id)
	for row in npc.blocks:
		if row.group:
			if not members.has(row.group):
				members[row.group] = {}
			members[row.group][npc.id] = true


func withdraw(npc: String) -> void:
	for group: String in members:
		members[group].erase(npc)


func fetch(group: String, now: int) -> Dictionary:
	var id := key(group, now)
	if not runs.has(id):
		for old: String in runs.keys():
			if now - runs[old].opened > 2 * NpcSchedule.DAY:
				runs.erase(old)
		runs[id] = {"group": group, "status": "gathering", "opened": now, "started": 0,
			"arrived": {}, "left": {}}
	return runs[id]


func status(group: String, now: int) -> String:
	return runs.get(key(group, now), {}).get("status", "planned")


static func present(run: Dictionary) -> Array:
	return run.arrived.keys().filter(func(id: String) -> bool: return not run.left.has(id))


static func valid(data: Variant) -> bool:
	return data is Dictionary and data.values().all(func(run: Variant) -> bool:
		return (run is Dictionary and run.has_all(
				["group", "status", "opened", "started", "arrived", "left"])
			and run.status in ["gathering", "running", "done", "cancelled"]
			and run.arrived is Dictionary and run.left is Dictionary))
