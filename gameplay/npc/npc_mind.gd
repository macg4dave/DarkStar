class_name NpcMind
extends RefCounted

# Utility scoring. Each activity either has a reason it cannot run or a score and target.
const SCHEDULE_BONUS := 0.5


static func rank(service: NpcService, npc: NpcState) -> Array[Dictionary]:
	var now := service.now()
	var block := NpcSchedule.current(npc.blocks, now, npc.cancelled)
	var ids := {}
	for id in npc.archetype.activities:
		ids[id] = true
	if block:
		ids[block.activity] = true
	var rows: Array[Dictionary] = []
	for id: String in ids:
		rows.append(evaluate(service, npc, id, block, now))
	rows.append({"activity": String(NpcService.FALLBACK), "score": 0.0, "reason": "", "spot": "",
		"subject": "",
		"place": npc.place, "position": npc.position, "block": {}})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if (a.reason == "") != (b.reason == ""):
			return a.reason == ""
		return a.score > b.score if a.score != b.score else a.activity < b.activity)
	return rows


static func evaluate(service: NpcService, npc: NpcState, id: String, block: Dictionary,
		now: int) -> Dictionary:
	var row := {"activity": id, "score": 0.0, "reason": "", "spot": "", "subject": "",
		"place": npc.place,
		"position": npc.position, "block": block if block and block.activity == id else {}}
	var activity := service.activity(id)
	if not activity:
		row.reason = "Unknown activity"
		return row
	row.score = activity.priority
	if row.block:
		row.score += SCHEDULE_BONUS + row.block.priority
	for trait_id: Variant in activity.traits:
		row.score += activity.traits[trait_id] * (float(npc.traits.get(trait_id, 0.5)) - 0.5)
	row.reason = _blocker(service, npc, activity, row, now)
	if row.reason == "":
		row.reason = _target(service, npc, activity, row, now)
	return row


static func _blocker(service: NpcService, npc: NpcState, activity: NpcActivity, row: Dictionary,
		now: int) -> String:
	var minute := (now % NpcSchedule.DAY) / float(NpcSchedule.MINUTE)
	if activity.scheduled and not row.block:
		return "Not scheduled"
	if minute < activity.hours.x or minute >= activity.hours.y:
		return "Outside hours"
	if npc.cooldowns.get(row.activity, 0) > now:
		return "Cooling down"
	var needs := activity.needs
	if needs.has("permission") and not npc.permissions.has(String(needs.permission)):
		return "Missing permission"
	if needs.has("responsibility") and not npc.responsible(needs.responsibility):
		return "Not responsible"
	if needs.has("without") and npc.responsible(needs.without):
		return "Handles this personally"
	if needs.has("item") and not service.carries(npc.id, needs.item):
		return "Missing item " + String(needs.item)
	if needs.has("lacks") and service.carries(npc.id, needs.lacks):
		return "Already has " + String(needs.lacks)
	if activity.digital and npc.account.is_empty():
		return "No account"
	if activity.trigger:
		var entry := NpcMemory.find(npc, activity.trigger, now)
		if entry == "":
			return "Nothing known"
		row.subject = NpcMemory.subject(entry)
		if activity.contact:
			var contact := service.contact(npc, activity.contact)
			if contact == "":
				return "No known contact"
			if contact in npc.facts[entry].told:
				return "Already reported"
	if (
			row.block and row.block.group and service.groups.status(row.block.group,
					now) in ["done", "cancelled"]
	):
		return "Group " + service.groups.status(row.block.group, now)
	return ""


static func _target(service: NpcService, npc: NpcState, activity: NpcActivity, row: Dictionary,
		now: int) -> String:
	if activity.at_subject:
		var target := service.whereabouts(row.subject)
		if target.is_empty():
			return "Unknown location"
		row.merge(target, true)
		return "" if service.route(npc, row.place).ok else "No known route"
	if activity.capability.is_empty():
		return ""
	var only := ""
	if activity.where == "home":
		only = npc.definition.home
	elif activity.where == "workplace":
		only = npc.definition.workplace
	if row.block and row.block.place:
		only = row.block.place
	var region: String = (
			service.routes.places[npc.place].region if activity.where == "nearby" else ""
	)
	if region and not service.routes.places[npc.place].has("min"):
		return "Nowhere nearby"
	row.spot = _choose(service, npc, String(activity.capability), only, region, now)
	if row.spot == "":
		return "No usable %s" % activity.capability
	row.place = service.spots.rows[row.spot].place
	row.position = service.spots.rows[row.spot].position
	return ""


# Assigned spots first, then the current one, then the nearest believed to work.
static func _choose(service: NpcService, npc: NpcState, capability: String, only: String,
		region: String, now: int) -> String:
	for id: String in Array(npc.definition.spots) + [service.spots.held(npc.id)]:
		if service.spots.offers(id, capability) and _suits(service, npc, id, only, region, now):
			return id
	var best := ""
	var nearest := INF
	for id: String in service.spots.offering(capability):
		if not _suits(service, npc, id, only, region, now):
			continue
		var place: String = service.spots.rows[id].place
		var metres: float = service.routes.path(npc.place, place).metres
		if metres < nearest or (metres == nearest and id < best):
			nearest = metres
			best = id
	return best


static func _suits(service: NpcService, npc: NpcState, id: String, only: String, region: String,
		now: int) -> bool:
	var spot: Dictionary = service.spots.rows.get(id, {})
	if (
			spot.is_empty() or (only and spot.place != only)
			or (spot.permission and not npc.permissions.has(spot.permission))
	):
		return false
	if region and service.routes.places[spot.place].region != region:
		return false
	# Reservations are visible arrangements between colleagues. Faults must be discovered.
	if (
			not service.spots.free_for(id, npc.id)
			or NpcMemory.recall(npc, id + ":usable", now, NpcService.DOUBT) == false
	):
		return false
	return service.route(npc, spot.place).ok
