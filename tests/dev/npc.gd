extends RefCounted

# Console access to the NPC demonstration. Queries are npcs, npc and npc_stats. Changes go through
# npc_do.
var tree: SceneTree


func _init(bus: DevCommands, runtime: SceneTree) -> void:
	tree = runtime
	bus.register("npcs", "List NPCs by ID, name, place, activity or detail",
			[["term", "text", "*"], ["offset", "int", "0"]], "rows", "npc", false, list)
	bus.register("npc", "Inspect one NPC", [["id", "text"],
		["field", "goal|identity|schedule|options|knowledge|relations|travel|why|counts|dialogue",
			"goal"], ["other", "text", "*"]], "state", "npc", false, show)
	bus.register("npc_spots", "Activity spots, reservations and devices", [["term", "text", "*"]],
			"rows", "npc", false, spots)
	bus.register("npc_stats", "Population, detail levels, costs and adapter records", [],
			"measurements", "npc", false, stats)
	bus.register("npc_receipts", "Recent communication attempts and deliveries",
			[["term", "text", "*"]], "rows", "npc", false, receipts)
	var operations := ("skip|until|pause|resume|fault|fix|lock|unlock|shut|observe|noise|cancel"
			+ "|errand|offline|online|full|crowd|save|load|reset_costs")
	bus.register("npc_do", "Change the NPC demonstration",
			[["op", operations], ["target", "text", "*"], ["value", "text", "*"]],
			"result", "npc", true, change)


func office() -> Node:
	var scene := tree.current_scene
	return (
			scene if scene and scene.scene_file_path == "res://tests/npc/office.tscn"
			and scene.get("demo") else null
	)


func service() -> NpcService:
	return office().get("demo").service if office() else null


func list(term: String, offset: int) -> Variant:
	if not service():
		return _missing()
	return NpcInspect.list(service(), term, offset)


func show(id: String, field: String, other: String) -> Variant:
	var owner := service()
	if not owner or not owner.npcs.has(id):
		return _missing() if not owner else DevCommands.fail("Unknown NPC. Try npcs")
	var npc := owner.npcs[id]
	match field:
		"goal":
			return NpcInspect.goal(owner, npc)
		"identity":
			return NpcInspect.identity(owner, npc)
		"schedule":
			return NpcInspect.schedule(owner, npc)
		"options":
			return NpcInspect.options(owner, npc)
		"travel":
			return NpcInspect.travel(owner, npc)
		"why":
			return NpcInspect.why(owner, id)
		"counts":
			return npc.counts.duplicate()
		"dialogue":
			return NpcInspect.dialogue(owner, id, other)
		"relations":
			var rows := {}
			for key: String in npc.relations:
				rows[key] = NpcInspect.relation(owner, id, key)
			return rows
	return NpcInspect.knowledge(owner, npc)


func spots(term: String) -> Variant:
	if not service():
		return _missing()
	return NpcInspect.spots(service(), term)


func stats() -> Variant:
	if not service():
		return _missing()
	var data := service().summary()
	data.records = office().get("demo").digital.records.size()
	data.groups = service().groups.runs.duplicate(true)
	data.items = service().items.duplicate(true)
	data.walkable = office().get("stage").ready_to_walk
	data.bodies = office().get("stage").bodies.size()
	data.move_us = office().get("stage").move_us
	data.blocked = service().scope.blocked
	return data


func receipts(term: String) -> Variant:
	if not service():
		return _missing()
	return service().messages.receipts.filter(func(row: Dictionary) -> bool:
		return term == "*" or JSON.stringify(row.values()).containsn(term)).slice(-12)


func change(op: String, target: String, value: String) -> Variant:
	var owner := service()
	if not owner:
		return _missing()
	var demo: RefCounted = office().get("demo")
	var result: Variant = OK
	match op:
		"skip":
			if not target.is_valid_int() or target.to_int() < 1 or target.to_int() > 2880:
				return DevCommands.fail("Expected 1..2880 minutes")
			result = owner.skip(target.to_int() * NpcSchedule.MINUTE)
		"until":
			if NpcSchedule.clock(target) < 0:
				return DevCommands.fail("Expected HH:MM")
			var ahead := posmod(NpcSchedule.clock(target) - owner.now() % NpcSchedule.DAY,
					NpcSchedule.DAY)
			result = owner.skip(ahead)
		"pause", "resume":
			owner.scope.clock.paused = op == "pause"
		"fault", "fix":
			result = owner.set_device(target, {"faulty": op == "fault"})
		"lock":
			result = owner.set_device(target, {"open": false, "locked": true})
		"unlock":
			result = owner.set_device(target, {"locked": false})
		"shut":
			result = ERR_UNAVAILABLE if owner.devices.state(target).get("locked",
					true) else owner.devices.operate(target, "close", {})
		"observe":
			result = OK if owner.observe(target, value, true) else ERR_INVALID_PARAMETER
		"noise":
			result = OK if owner.disturb("noise", target, _centre(owner, target),
					12.0) else ERR_INVALID_PARAMETER
		"cancel":
			result = OK if owner.cancel_group(target) else ERR_DOES_NOT_EXIST
		"errand":
			# The current minute, so the errand applies at once.
			@warning_ignore("integer_division") # Whole days and minutes are meant.
			var start := owner.now() % NpcSchedule.DAY / NpcSchedule.MINUTE
			@warning_ignore("integer_division") # Whole days and minutes are meant.
			var block := {"id": "errand_%d" % owner.now(), "day": owner.now() / NpcSchedule.DAY,
				"activity": value, "from": "%02d:%02d" % [start / 60, start % 60],
				"to": "%02d:%02d" % [(start + 30) / 60, (start + 30) % 60], "priority": 1.0}
			result = OK if owner.assign(target, block) else ERR_INVALID_PARAMETER
		"offline", "online":
			demo.digital.offline = op == "offline"
		"full":
			if not target.is_valid_int():
				return DevCommands.fail("Expected a body budget")
			office().get("stage").budget = target.to_int()
		"crowd":
			if not target.is_valid_int() or target.to_int() < 1 or target.to_int() > 500:
				return DevCommands.fail("Expected 1..500")
			return {"population": office().crowd(target.to_int())}
		"save":
			var saved: Dictionary = office().save()
			return DevCommands.fail(saved.error) if saved.has("error") else saved
		"load":
			var error: String = office().load_latest()
			if error:
				return DevCommands.fail(error)
		"reset_costs":
			for key: String in owner.costs:
				owner.costs[key] = 0
				owner.calls[key] = 0
			office().get("stage").move_us = 0
	return (
			{"time": NpcSchedule.stamp(owner.now())} if result == OK
			else DevCommands.fail(error_string(result))
	)


func _centre(owner: NpcService, place: String) -> Vector3:
	var row: Dictionary = owner.routes.places.get(place, {})
	return (row.min + row.max) / 2 * Vector3(1, 0, 1) if row.has("min") else Vector3.ZERO


func _missing() -> Dictionary:
	return DevCommands.fail("Load scene npcs first")
