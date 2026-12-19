class_name NpcActions
extends RefCounted

# Reusable steps. start and finish take the service and NPC and return "" or an error.
# A start that needs time sets npc.step_at. finish may return AGAIN to repeat the step.
const AGAIN := "again"
const REROUTES := 4


static func install(service: NpcService) -> void:
	service.register_step("travel", travel, arrive)
	service.register_step("perform", perform, usable)
	service.register_step("operate", usable, operate)
	service.register_step("compute", usable, compute)
	service.register_step("report", usable, report)
	service.register_step("talk", ready, talk)
	service.register_step("gather", gather, gathered)
	service.register_step("discuss", ready, discuss)
	service.register_step("take", ready, take)
	service.register_step("give", ready, give)
	service.register_step("inspect", ready, inspect)


static func ready(_service: NpcService, _npc: NpcState) -> String:
	return ""


static func _gap(service: NpcService, place: String, from: Vector3, to: Variant) -> float:
	return (
			from.distance_to(to) if to is Vector3 and service.routes.places[place].has("min")
			else 0.0
	)


# The plan position is plain data so it can be saved.
static func _goal(npc: NpcState) -> Vector3:
	return NpcService.vector(npc.plan.position)


static func travel(service: NpcService, npc: NpcState) -> String:
	var plan := npc.plan
	if not plan.has("links"):
		var route := service.route(npc, plan.place)
		if not route.ok:
			return "No known route"
		plan.links = route.links.duplicate()
		plan.leg = 0
	plan.erase("arrived")
	plan.walking = npc.detail == NpcState.Detail.FULL
	var place := npc.place
	var point := npc.position
	var metres := 0.0
	var target: Variant = _goal(npc)
	var last: bool = plan.leg >= plan.links.size()
	for leg: int in range(plan.leg, plan.links.size()):
		var index: int = plan.links[leg]
		target = service.routes.entry(index, place)
		metres += _gap(service, place, point, target) + service.routes.links[index].metres
		place = service.routes.other(index, place)
		point = _entry(service, index, place, point)
		# Abstract travel covers unloaded legs at once. Loaded places are crossed one leg at a time.
		if not _sweeps(service, npc, place):
			break
		last = leg == plan.links.size() - 1
	if last:
		target = _goal(npc)
		metres += _gap(service, place, point, target)
	if metres < 0.05:
		plan.arrived = true
		return ""
	var duration := int(metres / npc.archetype.walk_speed * 1000)
	if npc.detail == NpcState.Detail.FULL and target is Vector3:
		if _gap(service, npc.place, npc.position, target) < 0.05:
			plan.arrived = true
			return ""
		if not service.walk(npc, target):
			return "Cannot move"
		# The body reports arrival. This deadline only catches one that never does.
		duration = duration * 3 + 15000
	npc.step_at = service.now() + maxi(1, duration)
	return ""


static func _sweeps(service: NpcService, npc: NpcState, next: String) -> bool:
	return npc.detail == NpcState.Detail.ABSTRACT and not service.loaded.has(next)


static func _entry(service: NpcService, index: int, place: String, fallback: Vector3) -> Vector3:
	var point: Variant = service.routes.entry(index, place)
	return point if point is Vector3 else fallback


static func arrive(service: NpcService, npc: NpcState) -> String:
	var plan := npc.plan
	var walking := npc.detail == NpcState.Detail.FULL
	var abstract := npc.detail == NpcState.Detail.ABSTRACT
	if walking and not plan.get("arrived", false):
		service.halt(npc)
		return _blocked(service, npc)
	while plan.leg < plan.links.size():
		var index: int = plan.links[plan.leg]
		var error := cross(service, npc, index)
		if error:
			plan.erase("links")
			plan.reroutes = plan.get("reroutes", 0) + 1
			return AGAIN if plan.reroutes <= REROUTES else error
		plan.leg += 1
		if not abstract or service.loaded.has(npc.place):
			return AGAIN
	if not walking:
		npc.position = _goal(npc)
	return ""


static func _blocked(service: NpcService, npc: NpcState) -> String:
	var plan := npc.plan
	plan.reroutes = plan.get("reroutes", 0) + 1
	if plan.leg < plan.links.size():
		service.learn(npc, service.routes.links[plan.links[plan.leg]].id + ":blocked", true,
				"observed")
		plan.erase("links")
		return AGAIN if plan.reroutes <= REROUTES else "Route blocked"
	if plan.spot:
		service.learn(npc, plan.spot + ":usable", false, "observed")
		plan.retry = true
	return "Destination blocked"


static func cross(service: NpcService, npc: NpcState, index: int) -> String:
	var link := service.routes.links[index]
	if link.permission and not npc.permissions.has(link.permission):
		return "Not permitted"
	if link.door:
		for action: String in ["unlock", "open"]:
			if not service.devices.state(link.door).get("open", true):
				service.operate(npc, link.door, action)
		if not service.devices.state(link.door).get("open", true):
			service.learn(npc, link.door + ":locked", true, "observed")
			return "Door locked"
		npc.facts.erase(link.door + ":locked")
	npc.facts.erase(String(link.id) + ":blocked")
	var place := service.routes.other(index, npc.place)
	if npc.detail != NpcState.Detail.FULL:
		npc.position = _entry(service, index, place, npc.position)
	service.enter_place(npc, place)
	return ""


# Checks the reserved spot physically. Discovering a fault changes only this NPC's beliefs.
static func usable(service: NpcService, npc: NpcState) -> String:
	var id: String = npc.plan.spot
	if id == "":
		return ""
	if (
			not service.spots.rows.has(id) or service.spots.held(npc.id) != id
			or npc.place != service.spots.rows[id].place
	):
		npc.plan.retry = true
		return "Spot lost"
	var spot: Dictionary = service.spots.rows[id]
	for property: Variant in spot.needs:
		if service.devices.state(spot.device).get(property) == spot.needs[property]:
			continue
		_routine_fix(service, npc, spot.device, property, spot.needs[property])
		var value: Variant = service.devices.state(spot.device).get(property)
		if value != spot.needs[property]:
			service.learn(npc, NpcMemory.key(spot.device, property), value, "observed")
			service.learn(npc, id + ":usable", false, "observed")
			npc.plan.retry = true
			return "Equipment unusable"
	npc.facts.erase(id + ":usable")
	return ""


# Anyone may do what an action tagged routine does, such as switching a screen on.
static func _routine_fix(service: NpcService, npc: NpcState, device: String, property: String,
		value: Variant) -> void:
	for action in service.devices.available(device):
		if "routine" in action.tags and action.changes.get(property) == value:
			service.operate(npc, device, action.id)
			return


static func perform(service: NpcService, npc: NpcState) -> String:
	var error := usable(service, npc)
	if error:
		return error
	var plan := npc.plan
	var activity := service.activity(plan.activity)
	var minutes := lerpf(activity.minutes.x, activity.minutes.y, service.roll(npc, "minutes"))
	var duration := int(plan.get("left", minutes * NpcSchedule.MINUTE))
	if plan.get("until", 0):
		duration = (
				plan.until - service.now() if plan.group
				else mini(duration, plan.until - service.now())
		)
	npc.step_at = service.now() + maxi(1000, duration)
	service.pose(npc, activity.posture)
	return ""


static func operate(service: NpcService, npc: NpcState) -> String:
	var plan := npc.plan
	var device: String = (
			plan.subject if service.devices.rows.has(plan.subject)
			else service.spots.rows.get(plan.spot, {}).get("device", "")
	)
	for action in service.activity(plan.activity).operates:
		var result := service.operate(npc, device, action)
		if result == ERR_BUSY:
			npc.plan.retry = true
			return "Device busy"
		if result != OK and result != ERR_UNAVAILABLE:
			return "Not permitted"
	for property: Variant in service.devices.rows.get(device, {}).get("normal", {}):
		service.learn(npc, NpcMemory.key(device, property),
				service.devices.state(device).get(property), "observed")
	npc.facts.erase(service.spots.for_device(device) + ":usable")
	return ""


static func compute(service: NpcService, npc: NpcState) -> String:
	var error := usable(service, npc)
	if error:
		return error
	for operation in service.activity(npc.plan.activity).digital:
		error = service.compute(npc, operation, npc.plan.subject)
		if error:
			return error
		if operation == "read_messages":
			service.read_inbox(npc)
	return ""


static func report(service: NpcService, npc: NpcState) -> String:
	var activity := service.activity(npc.plan.activity)
	var entry := NpcMemory.key(npc.plan.subject, activity.trigger.property)
	var contact := service.contact(npc, activity.contact)
	if contact == "" or not npc.facts.has(entry):
		return "Nothing to report"
	if service.send(npc, contact, "speech", entry) == "received":
		return ""
	var error := usable(service, npc)
	if not error:
		error = service.compute(npc, "send_message", contact)
	if error:
		return error
	return "" if service.send(npc, contact, "message", entry) == "queued" else "Delivery failed"


# One exchange with the most trusted acquaintance present.
static func talk(service: NpcService, npc: NpcState) -> String:
	var partner := ""
	for other: String in service.occupants(npc.place):
		if other == npc.id or not npc.relations.has(other):
			continue
		if partner == "" or npc.relations[other].trust > npc.relations[partner].trust:
			partner = other
	if partner:
		var entry := NpcMemory.news(npc, partner, service.now())
		if entry and npc.relations[partner].trust >= 0.3:
			service.send(npc, partner, "speech", entry)
	return ""


static func gather(service: NpcService, npc: NpcState) -> String:
	if not npc.plan.group:
		return "No group"
	var run := service.groups.fetch(npc.plan.group, service.now())
	if run.status in ["done", "cancelled"]:
		return "Group " + run.status
	run.arrived[npc.id] = service.now()
	run.left.erase(npc.id)
	var activity := service.activity(npc.plan.activity)
	if run.status == "gathering" and NpcGroups.present(run).size() >= activity.quorum:
		run.status = "running"
		run.started = service.now()
		for other: String in NpcGroups.present(run):
			if other != npc.id:
				service.resume_step(other)
	if run.status == "gathering":
		var block := NpcSchedule.current(npc.blocks, service.now(), npc.cancelled)
		npc.step_at = maxi(service.now() + 1,
				service.now() - service.now() % NpcSchedule.DAY + int(block.get("from", 0))
			+ int(activity.grace_minutes * NpcSchedule.MINUTE))
	service.pose(npc, activity.posture)
	return ""


static func gathered(service: NpcService, npc: NpcState) -> String:
	var run := service.groups.fetch(npc.plan.group, service.now())
	if run.status == "running":
		return ""
	run.status = "cancelled"
	service.end_group(run)
	return "No quorum"


# Everyone present tells the others one thing, then leaves. The first to finish closes the
# occurrence.
static func discuss(service: NpcService, npc: NpcState) -> String:
	var run := service.groups.fetch(npc.plan.group, service.now())
	# Everyone finishes on the same tick, so whoever was processed first is still in earshot.
	for other: String in run.arrived:
		if run.left.get(other, service.now()) != service.now():
			continue
		var entry := NpcMemory.news(npc, other, service.now()) if other != npc.id else ""
		if entry:
			service.send(npc, other, "speech", entry)
	run.left[npc.id] = service.now()
	if NpcGroups.present(run).is_empty():
		run.status = "done"
		service.end_group(run)
	return ""


static func take(service: NpcService, npc: NpcState) -> String:
	var wanted := String(service.activity(npc.plan.activity).item)
	for item: String in service.items:
		var row: Dictionary = service.items[item]
		if row.definition == wanted and row.spot == npc.plan.spot and row.npc == "":
			return "" if service.transfer_item(item, npc.id) else "Cannot take item"
	service.learn(npc, npc.plan.spot + ":usable", false, "observed")
	npc.plan.retry = true
	return "Item missing"


static func give(service: NpcService, npc: NpcState) -> String:
	var wanted := String(service.activity(npc.plan.activity).item)
	for item: String in service.items:
		if service.items[item].definition == wanted and service.items[item].npc == npc.id:
			return "" if service.transfer_item(item, "", npc.plan.spot) else "Cannot put item down"
	return "Item missing"


static func inspect(service: NpcService, npc: NpcState) -> String:
	var event: Dictionary = service.events.get(npc.plan.subject, {})
	if event:
		event.handled = true
	npc.facts.erase(npc.plan.subject + ":disturbance")
	service.learn(npc, npc.plan.subject + ":checked", true, "observed")
	return ""
