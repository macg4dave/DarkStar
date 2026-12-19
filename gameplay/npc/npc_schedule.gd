class_name NpcSchedule
extends RefCounted

# Blocks state intended activities by time. Authored rows use "HH:MM" and compile to milliseconds.
const MINUTE := 60000
const DAY := 86400000


static func clock(text: Variant) -> int:
	if not text is String:
		return -1
	var parts: PackedStringArray = text.split(":")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return -1
	var hour := parts[0].to_int()
	var minute := parts[1].to_int()
	if hour < 0 or hour > 24 or minute < 0 or minute > 59 or (hour == 24 and minute > 0):
		return -1
	return (hour * 60 + minute) * MINUTE


static func stamp(tick: int) -> String:
	@warning_ignore("integer_division") # Whole days and minutes are meant.
	var minute := (tick % DAY) / MINUTE
	@warning_ignore("integer_division") # Whole days and minutes are meant.
	return "%d %02d:%02d" % [tick / DAY, minute / 60, minute % 60]


static func problems(blocks: Array) -> PackedStringArray:
	var errors := PackedStringArray()
	var seen := {}
	for row: Variant in blocks:
		if not row is Dictionary or not row.get("id") is String or seen.has(row.id):
			errors.append("Schedule blocks need unique IDs")
			continue
		seen[row.id] = true
		if (
				clock(row.get("from")) < 0 or clock(row.get("to")) < 0
				or row.get("from") == row.get("to")
		):
			errors.append("Block %s has invalid times" % row.id)
		if not (row.get("activity") is String or row.get("activity") is StringName):
			errors.append("Block %s needs an activity" % row.id)
		for day: Variant in row.get("days", []):
			if not (day is int or day is float) or day < 0 or day > 6:
				errors.append("Block %s has an invalid weekday" % row.id)
	return errors


# Splits blocks that cross midnight so lookups stay within one day.
static func compile(blocks: Array) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for source: Dictionary in blocks:
		var row := {"id": source.id, "activity": String(source.activity),
			"from": clock(source.from), "to": clock(source.to),
			"days": source.get("days", [0, 1, 2, 3, 4, 5, 6]).map(
					func(d: Variant) -> int: return int(d)),
			"priority": float(source.get("priority", 0.5)), "group": source.get("group", ""),
			"place": source.get("place", ""), "day": int(source.get("day", -1))}
		if row.from < row.to:
			rows.append(row)
			continue
		var late := row.duplicate()
		late.to = DAY
		rows.append(late)
		if row.to > 0:
			row.from = 0
			row.days = row.days.map(func(d: int) -> int: return (d + 1) % 7)
			row.day += int(row.day >= 0)
			rows.append(row)
	return rows


static func applies(row: Dictionary, day: int, cancelled: Dictionary) -> bool:
	return (
			(row.day == day if row.day >= 0 else day % 7 in row.days)
			and not cancelled.has("%s@%d" % [row.id, day])
	)


static func current(blocks: Array, tick: int, cancelled := {}) -> Dictionary:
	@warning_ignore("integer_division") # Whole days and minutes are meant.
	var day := tick / DAY
	var time := tick % DAY
	var best := {}
	for row: Dictionary in blocks:
		if time < row.from or time >= row.to or not applies(row, day, cancelled):
			continue
		if (
				best.is_empty() or row.priority > best.priority
				or (row.priority == best.priority and row.from > best.from)
		):
			best = row
	return best


# Absolute tick of the next block start or end, or midnight.
static func boundary(blocks: Array, tick: int, cancelled := {}) -> int:
	@warning_ignore("integer_division") # Whole days and minutes are meant.
	var day := tick / DAY
	var time := tick % DAY
	var next := DAY
	for row: Dictionary in blocks:
		if applies(row, day, cancelled):
			for edge: int in [row.from, row.to]:
				if edge > time and edge < next:
					next = edge
	return day * DAY + next
