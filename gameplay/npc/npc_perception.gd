class_name NpcPerception
extends RefCounted

# Turns nearby world state into beliefs. Only the NPC's own place is considered.
const MUFFLED := 0.35
const EYES := Vector3(0, 1.5, 0)


static func sense(service: NpcService, npc: NpcState) -> void:
	var reach := npc.archetype.sight_metres * (1.0 - 0.6 * service.attention(npc))
	for id: String in service.devices.at(npc.place):
		var row: Dictionary = service.devices.rows[id]
		var state := service.devices.state(id)
		for property: Variant in row.normal:
			var value: Variant = state.get(property, row.normal[property])
			var entry := NpcMemory.key(id, property)
			# Ordinary things go unremembered unless they contradict a belief.
			if value == row.normal[property] and not npc.facts.has(entry):
				continue
			if visible(service, npc, row.position, reach):
				service.learn(npc, entry, value, "observed")
				service.recheck(npc, id)
				if value == row.normal[property] and service.spots.for_device(id):
					npc.facts.erase(service.spots.for_device(id) + ":usable")
	for other: String in service.occupants(npc.place):
		if (
				other != npc.id and npc.relations.has(other)
				and visible(service, npc, service.position_of(other), reach)
		):
			service.learn(npc, other + ":place", npc.place, "observed")
	for id: String in service.events:
		var event: Dictionary = service.events[id]
		if (
				event.place == npc.place and not event.handled
				and visible(service, npc, NpcService.vector(event.position), reach)
		):
			service.learn(npc, id + ":disturbance", event.kind, "observed")


static func visible(service: NpcService, npc: NpcState, point: Vector3, reach: float) -> bool:
	var offset := point - npc.position
	if offset.length() > reach:
		return false
	if npc.detail != NpcState.Detail.FULL:
		return true
	var facing := service.facing(npc)
	var flat := Vector3(offset.x, 0, offset.z)
	if flat.length() > 1.0 and facing.angle_to(flat) > deg_to_rad(npc.archetype.sight_degrees / 2):
		return false
	return service.clear_view(npc, npc.position + EYES, point)


# Loudness is the distance in metres at which a normal listener in the same place notices.
static func hear(service: NpcService, id: String, event: Dictionary) -> int:
	var heard := 0
	var origin := NpcService.vector(event.position)
	for place: String in [event.place] + service.routes.neighbours(event.place):
		var reach: float = event.loudness * (1.0 if place == event.place else MUFFLED)
		for listener: String in service.occupants(place):
			var npc: NpcState = service.npcs[listener]
			var remote: bool = (
					npc.detail == NpcState.Detail.ABSTRACT
					or not service.routes.places[place].has("min")
			)
			if not remote and npc.position.distance_to(origin) <= reach * npc.archetype.hearing:
				service.learn(npc, id + ":disturbance", event.kind, "heard", 0.6)
				heard += 1
	return heard
