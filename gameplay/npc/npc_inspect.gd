class_name NpcInspect
extends RefCounted


# Read-only views for tools and for a future dialogue system. Nothing here changes state.
static func list(service: NpcService, term := "*", offset := 0) -> Array:
	var rows := []
	for id: String in service.npcs:
		var npc := service.npcs[id]
		var row := {"id": id, "name": npc.definition.display_name,
			"archetype": npc.definition.archetype, "place": npc.place,
			"activity": npc.plan.get("activity", ""), "spot": npc.plan.get("spot", ""),
			"detail": NpcState.Detail.keys()[npc.detail].to_lower()}
		if term == "*" or JSON.stringify(row.values()).containsn(term):
			rows.append(row)
	return rows.slice(offset, offset + 16)


static func identity(service: NpcService, npc: NpcState) -> Dictionary:
	var source := npc.definition
	return {"id": npc.id, "definition": source.id, "name": source.display_name, "age": source.age,
		"archetype": source.archetype,
		"organisation": source.organisation, "role": source.role, "home": source.home,
		"workplace": source.workplace,
		"appearance": npc.appearance, "traits": npc.traits, "skills": source.skills,
		"account": npc.account.get("user", ""),
		"permissions": npc.permissions.keys(),
		"responsibilities": npc.responsibilities.keys() + npc.duties,
		"items": service.items.keys().filter(
				func(item: String) -> bool: return service.items[item].npc == npc.id)}


static func goal(service: NpcService, npc: NpcState) -> Dictionary:
	if not npc.plan:
		return {"activity": "", "goal": "", "step": "", "place": npc.place}
	return {"activity": npc.plan.activity, "goal": service.activity(npc.plan.activity).goal,
		"step": service.step_of(npc),
		"subject": npc.plan.subject, "spot": npc.plan.spot,
		"since": NpcSchedule.stamp(npc.plan.since),
		"step_ends": NpcSchedule.stamp(npc.step_at) if npc.step_at else "",
		"suspended": npc.suspended.duplicate(), "place": npc.place}


static func schedule(service: NpcService, npc: NpcState) -> Dictionary:
	@warning_ignore("integer_division") # Whole days and minutes are meant.
	var day := service.now() / NpcSchedule.DAY
	var rows := []
	for row in npc.blocks:
		if NpcSchedule.applies(row, day, npc.cancelled):
			rows.append([NpcSchedule.stamp(row.from).get_slice(" ", 1),
				NpcSchedule.stamp(row.to).get_slice(" ", 1), row.activity, row.id])
	rows.sort()
	return {"now": NpcSchedule.stamp(service.now()),
		"current": NpcSchedule.current(npc.blocks, service.now(), npc.cancelled).get("id", ""),
		"today": rows, "changes": npc.changes.size(), "cancelled": npc.cancelled.keys()}


# Live scores and rejections, the answer to "why not something else".
static func options(service: NpcService, npc: NpcState) -> Array:
	return NpcMind.rank(service, npc).map(func(row: Dictionary) -> Dictionary:
		return {"activity": row.activity, "score": snappedf(row.score, 0.01), "reason": row.reason,
			"spot": row.spot, "subject": row.subject})


static func knowledge(service: NpcService, npc: NpcState) -> Dictionary:
	var rows := {}
	for entry: String in npc.facts:
		var fact: Dictionary = npc.facts[entry]
		rows[entry] = {"value": fact.v, "from": fact.from, "confidence": snappedf(fact.c, 0.01),
			"minutes_old": (service.now() - fact.at) / NpcSchedule.MINUTE,
			"told": fact.told.duplicate()}
	return rows


static func relation(service: NpcService, from: String, to: String) -> Dictionary:
	var npc: NpcState = service.npcs.get(from)
	var other: NpcState = service.npcs.get(to)
	if not npc or not other:
		return {}
	var row: Dictionary = npc.relations.get(to,
			{"kinds": [], "familiarity": 0.0, "trust": 0.0}).duplicate(true)
	var employer := service.registry.get_definition(npc.definition.organisation) as NpcOrganisation
	row.colleague = (
			employer != null and npc.definition.organisation == other.definition.organisation
	)
	row.reports_to = row.colleague and employer.manages(other.definition.role, npc.definition.role)
	row.manages = row.colleague and employer.manages(npc.definition.role, other.definition.role)
	return row


static func travel(service: NpcService, npc: NpcState) -> Dictionary:
	var links: Array = npc.plan.get("links", [])
	return {"place": npc.place, "position": service.position_of(npc.id),
		"target": npc.plan.get("place", ""),
		"legs_left": links.slice(npc.plan.get("leg", 0)).map(
				func(i: int) -> String: return service.routes.links[i].id),
		"reroutes": npc.plan.get("reroutes", 0),
		"body": service.stage.inspect(npc.id) if is_instance_valid(service.stage) else {}}


static func why(service: NpcService, id: String, count := 12) -> Array:
	return service.journal.filter(func(row: Dictionary) -> bool: return row.npc == id).slice(-count)


static func spots(service: NpcService, term := "*") -> Array:
	var rows := []
	for id: String in service.spots.rows:
		var spot: Dictionary = service.spots.rows[id]
		var row := {"id": id, "place": spot.place, "capabilities": Array(spot.capabilities),
			"holders": service.spots.holders(id),
			"capacity": spot.capacity, "device": spot.device,
			"state": service.devices.state(spot.device).duplicate() if spot.device else {}}
		if term == "*" or JSON.stringify(row.values()).containsn(term):
			rows.append(row)
	return rows.slice(0, 24)


# Everything dialogue may use. Built from the speaker's beliefs, never from world state.
static func dialogue(service: NpcService, speaker: String, listener: String) -> Dictionary:
	var npc: NpcState = service.npcs.get(speaker)
	if not npc:
		return {}
	var recent := []
	var exchanged := []
	for entry: String in npc.facts:
		var fact: Dictionary = npc.facts[entry]
		if fact.from == "observed" and service.now() - fact.at < 8 * 60 * NpcSchedule.MINUTE:
			recent.append(entry)
		if listener in fact.told or String(fact.from).ends_with(":" + listener):
			exchanged.append(entry)
	return {"speaker": identity(service, npc), "activity": goal(service, npc),
		"known": knowledge(service, npc),
		"relation": npc.relations.get(listener, {}).duplicate(true), "recent": recent,
		"exchanged": exchanged,
		"news": NpcMemory.news(npc, listener, service.now())}
