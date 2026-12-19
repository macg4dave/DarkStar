class_name NpcService
extends RefCounted

# Authoritative owner of NPC state. Wakes each NPC through one durable clock job and never polls.
signal activity_changed(entity: String, cause: int)
signal place_changed(entity: String, cause: int)
signal fact_learned(entity: String, cause: int)
signal message_attempted(entity: String, cause: int)
signal message_received(entity: String, cause: int)
signal group_changed(entity: String, cause: int)

const Scope = preload("res://core/sim_scope.gd")
const World = preload("res://core/world_state.gd")
const OWNER := "npcs"
const REGION := "npcs"
const FALLBACK := &"idle"
const DOUBT := 45 * NpcSchedule.MINUTE
const CAPACITY := 2000
const SPEECH_METRES := 6.0
const EVENT_LIFE := 30 * NpcSchedule.MINUTE
# Margin a rival activity needs over the current one, during and after commitment.
const COMMITTED := 0.35
const SETTLED := 0.05
# Milliseconds between decisions, then between observations, for each level of detail.
const THINK := [30000, 300000, 900000]
const SENSE := [2000, 60000, 0]

var scope: Scope
var registry: ContentRegistry
var world: World
var digital := NpcDigital.new()
var spots := NpcSpots.new()
var routes := NpcRoutes.new()
var devices := NpcDevices.new()
var messages := NpcMessages.new()
var groups := NpcGroups.new()
var npcs: Dictionary[String, NpcState] = {}
var items := {}
var events := {}
var loaded := {}
var steps := {}
var random_seed := 0
var diagnostics := false
var skipping := false
var journal: Array[Dictionary] = []
var costs := {"decide": 0, "sense": 0, "step": 0, "digital": 0}
var calls := {"decide": 0, "sense": 0, "step": 0, "digital": 0}
# Null when nothing is loaded.
var stage: NpcStage
var _occupants := {}
var _fallback := NpcActivity.new()
var _cause := 0


func _init(session: Scope, content: ContentRegistry, records: World, seed_value := 0) -> void:
	scope = session
	registry = content
	world = records
	random_seed = seed_value
	devices.world = records
	devices.registry = content
	devices.changed.connect(_device_changed)
	_fallback.id = FALLBACK
	_fallback.label = "Wait"
	_fallback.steps = ["perform"]
	_fallback.minutes = Vector2(1, 3)
	_fallback.resumable = false
	_fallback.commitment_minutes = 0
	NpcActions.install(self)
	scope.clock.register("npc", _wake)
	scope.register(OWNER, summary, ["spawn", "observe", "disturb", "set_device", "assign",
		"cancel_block", "cancel_group"],
		[activity_changed, place_changed, fact_learned, message_attempted, message_received,
			group_changed])
	bind_schema(records)


static func bind_schema(records: World) -> void:
	records.component("npc", NpcState.VERSION, NpcState.valid)
	records.component("npc_spot", 1, func(data: Variant) -> bool: return data is String)
	records.component("npc_session", 1, func(data: Variant) -> bool:
		return (data is Dictionary and data.get("events") is Dictionary and data.has("seed")
			and NpcMessages.valid(data.get("messages")) and NpcGroups.valid(data.get("groups"))))

# Setup


func register_step(kind: String, start: Callable, finish: Callable) -> bool:
	if steps.has(kind) or not start.is_valid() or not finish.is_valid():
		return false
	steps[kind] = [start, finish]
	return true


# Pass an instance of the region scene, in the tree or not, to read its spots and devices.
func add_site(site: NpcSite, scene: Node3D = null) -> PackedStringArray:
	if not routes.add(site):
		return PackedStringArray(["Duplicate place in " + site.region])
	var found := {"spots": {}, "devices": {}, "errors": PackedStringArray()}
	if scene:
		found = NpcSurvey.scan(scene, site, routes)
		for item: Interactable in scene.find_children("*", "Interactable", true, false):
			world.definitions[item.definition_id] = world.definitions.get(item.definition_id, 1)
			if not world.records.has(item.entity_id) and not world.capture(item, site.region):
				found.errors.append("Cannot record " + item.entity_id)
	found.spots.merge(site.spots)
	for id: String in found.devices:
		if not devices.add(id, found.devices[id]):
			found.errors.append("Duplicate device " + id)
	for id: String in found.spots:
		if not spots.add(id, found.spots[id]):
			found.errors.append("Duplicate spot " + id)
	for link in site.links:
		if link.get("door", "") and not devices.rows.has(link.door):
			found.errors.append("Link %s has no door %s" % [link.id, link.door])
	return found.errors


# Cross-references that single definitions cannot check.
func audit(definition: NpcDefinition) -> PackedStringArray:
	var errors := PackedStringArray()
	var template := registry.get_definition(definition.archetype) as NpcArchetype
	if not template:
		return PackedStringArray(["%s: unknown archetype" % definition.id])
	if not registry.get_definition(definition.appearance) is NpcAppearance:
		errors.append("%s: unknown appearance" % definition.id)
	for place: StringName in [definition.home, definition.workplace]:
		if place and not routes.places.has(String(place)):
			errors.append("%s: unknown place %s" % [definition.id, place])
	for id in definition.spots:
		if not spots.rows.has(id):
			errors.append("%s: unknown spot %s" % [definition.id, id])
	for row: Dictionary in template.schedule + definition.schedule:
		if not registry.get_definition(row.activity) is NpcActivity:
			errors.append("%s: unknown activity %s" % [definition.id, row.activity])
		if row.get("place", "") and not routes.places.has(row.place):
			errors.append("%s: unknown place %s" % [definition.id, row.place])
	for id in template.activities:
		var candidate := registry.get_definition(id) as NpcActivity
		if not candidate:
			errors.append("%s: unknown activity %s" % [definition.id, id])
			continue
		for step in candidate.steps:
			if not steps.has(step):
				errors.append("%s: unknown step %s" % [id, step])
	if definition.organisation:
		var employer := registry.get_definition(definition.organisation) as NpcOrganisation
		if not employer or not employer.roles.has(String(definition.role)):
			errors.append("%s: unknown organisation or role" % definition.id)
	return errors


# Options override scenario state: place, position, facts, relations and changes.
func spawn(entity: String, definition_id: StringName, options := {}) -> bool:
	var definition := registry.get_definition(definition_id) as NpcDefinition
	if (
			not definition or npcs.has(entity) or npcs.size() >= CAPACITY
			or not audit(definition).is_empty()
	):
		return false
	for item: String in definition.possessions:
		if (
				world.records.has(item) or not world.definitions.has(
						String(definition.possessions[item]))
		):
			return false
	if (
			not routes.places.has(String(options.get("place", definition.home)))
			or not world.add(entity, String(definition_id), REGION, {})
	):
		return false
	for item: String in definition.possessions:
		var kind := String(definition.possessions[item])
		world.add(item, kind, REGION, {})
		world.transfer(item, REGION, entity)
		items[item] = {"definition": kind, "npc": entity, "spot": ""}
	var npc := _build(entity, definition)
	npc.seed_defaults()
	npc.place = options.get("place", npc.place)
	npc.position = options.get("position", Vector3.ZERO)
	npc.relations.merge(options.get("relations", {}), true)
	npc.facts.merge(options.get("facts", {}), true)
	npc.changes = options.get("changes", [])
	npc.compile()
	_admit(npc)
	npc.think_at = now() + 1 + int(roll(npc, "stagger") * 60000)
	_book(npc)
	return true


func _build(entity: String, definition: NpcDefinition) -> NpcState:
	var npc := NpcState.new()
	npc.configure(entity, definition, registry.get_definition(definition.archetype) as NpcArchetype,
		registry.get_definition(definition.organisation) as NpcOrganisation)
	return npc


func _admit(npc: NpcState) -> void:
	npcs[npc.id] = npc
	_occupy(npc.place, npc.id)
	groups.enrol(npc)
	npc.detail = NpcState.Detail.REDUCED if loaded.has(npc.place) else NpcState.Detail.ABSTRACT
	npc.sense_at = _next_sense(npc)


func add_item(item: String, definition: String, spot: String) -> bool:
	if (
			not spots.rows.has(spot) or not world.add(item, definition, REGION,
					{"npc_spot": {"v": 1, "data": spot}})
	):
		return false
	items[item] = {"definition": definition, "npc": "", "spot": spot}
	return true


# The caller must move possessions first, as with any world record.
func remove(entity: String) -> bool:
	var npc: NpcState = npcs.get(entity)
	if not npc or not scope.idle() or not world.remove(entity):
		return false
	_enter()
	_leave_group(npc)
	spots.release(entity)
	scope.clock.cancel(npc.job)
	_despawn(npc)
	_occupants[npc.place].erase(entity)
	groups.withdraw(entity)
	messages.take(entity)
	npcs.erase(entity)
	scope.leave(OWNER)
	return true

# Queries


func now() -> int:
	return scope.clock.tick


func activity(id: StringName) -> NpcActivity:
	return _fallback if id == FALLBACK else registry.get_definition(id) as NpcActivity


func step_of(npc: NpcState) -> String:
	return activity(npc.plan.activity).steps[npc.plan.step] if npc.plan else ""


func occupants(place: String) -> Array:
	return _occupants.get(place, {}).keys()


func carries(entity: String, definition: String) -> bool:
	for item: String in items:
		if items[item].npc == entity and items[item].definition == definition:
			return true
	return false


# How absorbed an NPC is. Someone walking is not yet absorbed by what they are walking to.
func attention(npc: NpcState) -> float:
	return activity(npc.plan.activity).attention if npc.plan and step_of(npc) != "travel" else 0.0


# Who this NPC believes handles something.
func contact(npc: NpcState, duty: String) -> String:
	for entry: String in npc.facts:
		if (
				NpcMemory.property(entry) == "handles" and NpcMemory.same(npc.facts[entry].v, duty)
				and npcs.has(NpcMemory.subject(entry))
		):
			return NpcMemory.subject(entry)
	return ""


func whereabouts(subject: String) -> Dictionary:
	if events.has(subject):
		return {"place": events[subject].place, "position": vector(events[subject].position)}
	var spot := spots.for_device(subject)
	if spot:
		return {"place": spots.rows[spot].place, "position": spots.rows[spot].position}
	if devices.rows.has(subject):
		return {"place": devices.rows[subject].place, "position": devices.rows[subject].position}
	return {}


# Uses only links this NPC may use and has no reason to think are closed.
func route(npc: NpcState, to: String) -> Dictionary:
	if npc.place == to:
		return {"ok": true, "links": [], "metres": 0.0}
	var avoid := []
	for i in routes.links.size():
		var link := routes.links[i]
		if (link.permission and not npc.permissions.has(link.permission)) \
				or NpcMemory.recall(npc, link.id + ":blocked", now(), DOUBT) == true \
				or (link.door and NpcMemory.recall(npc, link.door + ":locked", now(), DOUBT)
						== true):
			avoid.append(i)
	return routes.path(npc.place, to, avoid)


# Repeatable per NPC, decision and purpose, so no generator state needs saving.
func roll(npc: NpcState, purpose: String) -> float:
	return (hash([random_seed, npc.id, npc.serial, purpose]) % 100000) / 100000.0


static func vector(value: Variant) -> Vector3:
	return value if value is Vector3 else Vector3(value[0], value[1], value[2])


func position_of(entity: String) -> Vector3:
	var npc := npcs[entity]
	if npc.detail == NpcState.Detail.FULL and is_instance_valid(stage):
		npc.position = stage.locate(entity)
	return npc.position


func facing(npc: NpcState) -> Vector3:
	return stage.facing(npc.id) if is_instance_valid(stage) else Vector3.FORWARD


func clear_view(npc: NpcState, from: Vector3, to: Vector3) -> bool:
	return not is_instance_valid(stage) or stage.clear_view(npc.id, from, to)


func summary() -> Dictionary:
	var counts := [0, 0, 0]
	for npc: NpcState in npcs.values():
		counts[npc.detail] += 1
	return {"population": npcs.size(), "full": counts[0], "reduced": counts[1],
		"abstract": counts[2],
		"time": NpcSchedule.stamp(now()), "cost_us": costs.duplicate(), "calls": calls.duplicate(),
		"searches": routes.searches}

# Commands


func _enter() -> bool:
	if not scope.enter(OWNER):
		return false
	_cause = 0
	return true


func disturb(kind: String, place: String, position: Vector3, loudness: float) -> String:
	if not routes.places.has(place) or loudness <= 0 or not _enter():
		return ""
	for old: String in events.keys():
		if now() - events[old].at > EVENT_LIFE:
			events.erase(old)
	var id := "event_%d" % scope.record(OWNER, "disturbance", place)
	events[id] = {"kind": kind, "place": place, "position": [position.x, position.y, position.z],
		"loudness": loudness, "at": now(), "handled": false}
	NpcPerception.hear(self, id, events[id])
	for entity: String in npcs:
		_book(npcs[entity])
	scope.leave(OWNER)
	return id


func set_device(id: String, values: Dictionary) -> Error:
	if not _enter():
		return ERR_BUSY
	var result := devices.set_state(id, values)
	scope.record(OWNER, "device", id, 0, result)
	scope.leave(OWNER)
	return result


func assign(entity: String, block: Dictionary) -> bool:
	var npc: NpcState = npcs.get(entity)
	if (
			not npc or not NpcSchedule.problems(npc.changes + [block]).is_empty()
			or not activity(block.activity)
	):
		return false
	npc.changes.append(block.duplicate(true))
	_replan(npc)
	return true


func cancel_block(entity: String, block: String, day: int) -> bool:
	var npc: NpcState = npcs.get(entity)
	if not npc or not npc.blocks.any(func(row: Dictionary) -> bool: return row.id == block):
		return false
	npc.cancelled["%s@%d" % [block, day]] = true
	_replan(npc)
	return true


func _replan(npc: NpcState) -> void:
	npc.compile()
	groups.enrol(npc)
	npc.think_at = now() + 1
	_book(npc)


func cancel_group(group: String) -> bool:
	if not groups.members.has(group) or not _enter():
		return false
	var run := groups.fetch(group, now())
	var open: bool = run.status in ["gathering", "running"]
	if open:
		run.status = "cancelled"
		end_group(run)
	scope.leave(OWNER)
	return open


# Controlled evidence from tests, scenarios and other systems that decide what reaches an NPC.
func observe(entity: String, entry: String, value: Variant, source := "observed",
		confidence := 1.0) -> bool:
	if not npcs.has(entity) or entry.get_slice_count(":") != 2 or not _enter():
		return false
	learn(npcs[entity], entry, value, source, confidence)
	_book(npcs[entity])
	scope.leave(OWNER)
	return true


# Advance game time in slices small enough for the clock's dispatch budget.
func advance(milliseconds: int) -> Error:
	var remaining := milliseconds
	while remaining > 0:
		var slice := mini(remaining, NpcSchedule.MINUTE)
		var target := now() + slice
		var result := scope.clock.advance(slice)
		var retries := 64
		while result == ERR_BUSY and now() < target and not scope.clock.paused and retries > 0:
			retries -= 1
			result = scope.clock.advance(target - now())
		if result != OK:
			return result
		remaining -= slice
	return OK


# Jump ahead. Bodies cannot keep up, so nobody is fully simulated until the stage promotes them
# again.
func skip(milliseconds: int) -> Error:
	for entity: String in npcs:
		if npcs[entity].detail == NpcState.Detail.FULL:
			set_detail(entity, NpcState.Detail.REDUCED)
	skipping = true
	var result := advance(milliseconds)
	skipping = false
	return result

# Waking


func _wake(entity: String, cause: int) -> Error:
	var npc: NpcState = npcs.get(entity)
	if not npc:
		return OK
	npc.job = 0
	if _enter():
		_cause = cause
		_run(npc)
		scope.leave(OWNER)
	_book(npc)
	return OK


func _run(npc: NpcState) -> void:
	var start := Time.get_ticks_usec()
	if npc.step_at and npc.step_at <= now():
		npc.step_at = 0
		_progress(npc, true)
		start = _spent("step", start)
	if npc.sense_at and npc.sense_at <= now():
		npc.sense_at = _next_sense(npc)
		position_of(npc.id)
		NpcPerception.sense(self, npc)
		start = _spent("sense", start)
	if npc.think_at <= now():
		_think(npc)
		_spent("decide", start)


func _spent(kind: String, start: int) -> int:
	var end := Time.get_ticks_usec()
	costs[kind] += end - start
	calls[kind] += 1
	return end


# Keep exactly one job at the earliest deadline.
func _book(npc: NpcState) -> void:
	var next := npc.think_at
	for other: int in [npc.step_at, npc.sense_at]:
		if other and other < next:
			next = other
	next = maxi(next, now() + 1)
	if npc.job and npc.booked == next:
		return
	npc.booked = next
	if npc.job and scope.clock.reschedule(npc.job, next - now()):
		return
	npc.job = scope.clock.schedule("npc", npc.id, next - now())
	if not npc.job:
		push_error("Clock refused a job for " + npc.id)


func _next_sense(npc: NpcState) -> int:
	var interval: int = SENSE[npc.detail]
	@warning_ignore("integer_division") # Half a millisecond does not matter.
	return now() + interval / 2 + int(roll(npc, "sense") * interval / 2) if interval else 0


func _next_think(npc: NpcState) -> int:
	var interval: int = THINK[npc.detail]
	@warning_ignore("integer_division") # Half a millisecond does not matter.
	var next := now() + interval / 2 + int(roll(npc, "think") * interval / 2)
	return mini(next, NpcSchedule.boundary(npc.blocks, now(), npc.cancelled)
			+ int(roll(npc, "edge") * 20000))

# Decisions


func _think(npc: NpcState) -> void:
	for attempt in 5:
		var rows := NpcMind.rank(self, npc)
		var best := rows[0]
		if npc.plan:
			if not _should_switch(npc, rows, best):
				break
			stop(npc, "Interrupted by " + best.activity)
		if attempt == 4:
			best = rows.filter(
					func(row: Dictionary) -> bool: return row.activity == String(FALLBACK))[0]
		if _start(npc, best, rows):
			break
	# A plan that finished inside this decision needs another soon, not in this call.
	npc.think_at = _next_think(npc) if npc.plan else now() + 1000


func _should_switch(npc: NpcState, rows: Array[Dictionary], best: Dictionary) -> bool:
	var plan := npc.plan
	if best.activity == plan.activity:
		return false
	var current := {}
	for row in rows:
		if row.activity == plan.activity:
			current = row
	# Failing only the target search is normal mid-plan. Steps handle lost spots and routes
	# themselves.
	if (
			current.is_empty() or (current.reason and not current.reason.begins_with("No usable")
					and current.reason != "No known route")
	):
		return true
	if activity(best.activity).urgent and not activity(plan.activity).urgent:
		return true
	var committed: bool = now() - plan.since < activity(
			plan.activity).commitment_minutes * NpcSchedule.MINUTE
	return best.score > current.score + (COMMITTED if committed else SETTLED)


# Returns false when the plan failed, so the caller can choose again.
func _start(npc: NpcState, row: Dictionary, rows: Array[Dictionary]) -> bool:
	var spot: String = row.spot
	if spot and not spots.reserve(spot, npc.id):
		return false
	npc.serial += 1
	var point: Vector3 = row.position + (spots.offset(spot, npc.id) if spot else Vector3.ZERO)
	npc.plan = {"activity": row.activity, "spot": spot, "subject": row.subject, "place": row.place,
		"position": [point.x, point.y, point.z], "step": 0, "serial": npc.serial, "since": now(),
		"score": row.score,
		"group": row.block.get("group", ""), "until": 0,
		"slot": spots.slot_of(spot, npc.id) if spot else 0}
	if row.block:
		npc.plan.until = now() - now() % NpcSchedule.DAY + row.block.to
	if npc.suspended:
		if npc.suspended.activity == row.activity and npc.suspended.expires > now():
			npc.plan.left = npc.suspended.left
		if npc.suspended.activity == row.activity or npc.suspended.expires <= now():
			npc.suspended = {}
	if diagnostics:
		var rejected := {}
		for other in rows:
			if other.reason:
				rejected[other.activity] = other.reason
		note(npc, "started", row.activity, "%.2f at %s" % [row.score, spot if spot else row.place],
				rejected)
	_announce(npc, activity_changed)
	return _progress(npc, false)


func _progress(npc: NpcState, finishing: bool) -> bool:
	for guard in 32:
		var current := activity(npc.plan.activity)
		if npc.plan.step >= current.steps.size():
			_complete(npc)
			return true
		var handlers: Array = steps[current.steps[npc.plan.step]]
		var error := ""
		if not finishing:
			npc.step_at = 0
			error = handlers[0].call(self, npc)
			if error == "" and npc.step_at > now():
				return true
		if error == "":
			error = handlers[1].call(self, npc)
		finishing = false
		if error == NpcActions.AGAIN:
			continue
		if error:
			_fail(npc, error)
			return false
		npc.plan.step += 1
	_fail(npc, "Step limit")
	return false


func _complete(npc: NpcState) -> void:
	var id: String = npc.plan.activity
	npc.counts[id] = npc.counts.get(id, 0) + 1
	if activity(id).cooldown_minutes > 0:
		_cool(npc, id, activity(id).cooldown_minutes)
	note(npc, "completed", id, "")
	_clear_plan(npc)


func _fail(npc: NpcState, why: String) -> void:
	var id: String = npc.plan.activity
	# Having learned why, the NPC may retry the same goal elsewhere at once.
	if not npc.plan.get("retry", false):
		_cool(npc, id, activity(id).failure_minutes)
	npc.counts["failed"] = npc.counts.get("failed", 0) + 1
	note(npc, "failed", id, why)
	_clear_plan(npc)


func _cool(npc: NpcState, id: String, minutes: float) -> void:
	for old: String in npc.cooldowns.keys():
		if npc.cooldowns[old] <= now():
			npc.cooldowns.erase(old)
	npc.cooldowns[id] = now() + int(minutes * NpcSchedule.MINUTE)


func stop(npc: NpcState, why: String) -> void:
	if activity(npc.plan.activity).resumable and npc.step_at > now() and step_of(npc) == "perform":
		npc.suspended = {"activity": npc.plan.activity, "left": npc.step_at - now(),
			"expires": now() + 120 * NpcSchedule.MINUTE}
	note(npc, "interrupted", npc.plan.activity, why)
	_clear_plan(npc)


func _clear_plan(npc: NpcState) -> void:
	_leave_group(npc)
	halt(npc)
	spots.release(npc.id)
	npc.plan = {}
	npc.step_at = 0
	npc.think_at = now()
	_announce(npc, activity_changed)


func _leave_group(npc: NpcState) -> void:
	if not npc.plan or not npc.plan.group:
		return
	var run := groups.fetch(npc.plan.group, now())
	if run.arrived.has(npc.id) and not run.left.has(npc.id):
		run.left[npc.id] = now()
		if run.status == "running" and NpcGroups.present(run).is_empty():
			run.status = "done"
			end_group(run)


func _announce(npc: NpcState, channel: Signal) -> void:
	_cause = scope.record(OWNER, "npc", npc.id, _cause)
	scope.dispatch(OWNER, channel, npc.id, _cause)


func note(npc: NpcState, kind: String, id: String, why: String, rejected := {}) -> void:
	if not diagnostics:
		return
	if journal.size() >= 256:
		journal.pop_front()
	journal.append({"tick": now(), "time": NpcSchedule.stamp(now()), "npc": npc.id, "kind": kind,
		"activity": id, "why": why, "rejected": rejected})

# Used by steps


func operate(npc: NpcState, device: String, action: String) -> Error:
	var result := devices.operate(device, action, npc.permissions)
	scope.record(OWNER, action, device, _cause, result)
	return result


func compute(npc: NpcState, operation: String, subject: String) -> String:
	var start := Time.get_ticks_usec()
	var station: String = spots.rows.get(npc.plan.spot, {}).get("device", "")
	var user: String = npc.account.get("user", "")
	var error := "Digital service unavailable"
	if operation in NpcDigital.OPERATIONS and user and digital.available(user, station):
		error = digital.perform({"op": operation, "account": user, "station": station,
			"npc": npc.id,
			"activity": npc.plan.activity, "subject": subject, "at": now(),
			"key": "%s_%d_%s" % [npc.id, npc.serial, operation]})
	scope.record(OWNER, operation, npc.id, _cause, ERR_UNAVAILABLE if error else OK)
	_spent("digital", start)
	return error


func learn(npc: NpcState, entry: String, value: Variant, source: String, confidence := 1.0,
		at := -1) -> bool:
	if not NpcMemory.learn(npc, entry, value, now() if at < 0 else at, source, confidence):
		return false
	# React after a short human delay instead of instantly.
	if npc.think_at > now():
		npc.think_at = mini(npc.think_at, now() + 500 + int(roll(npc, entry) * 1500))
	if diagnostics:
		note(npc, "learned", "", "%s=%s from %s" % [entry, value, source])
	_announce(npc, fact_learned)
	return true


# Returns queued, received or failed.
func send(npc: NpcState, to: String, channel: String, entry: String) -> String:
	if not npcs.has(to) or not npc.facts.has(entry):
		return "failed"
	var row := messages.open(npc.id, to, channel, entry, npc.facts[entry], now())
	_announce(npc, message_attempted)
	if channel == "message":
		if messages.queue(row):
			_told(npc, entry, to)
		return row.status
	var listener := npcs[to]
	if (
			listener.place != npc.place or attention(listener) >= 0.9
			or position_of(to).distance_to(position_of(npc.id)) > SPEECH_METRES
	):
		row.status = "failed"
		return row.status
	_receive(listener, row)
	_told(npc, entry, to)
	_book(listener)
	return row.status


func _told(npc: NpcState, entry: String, to: String) -> void:
	if not to in npc.facts[entry].told:
		npc.facts[entry].told.append(to)


func _receive(npc: NpcState, row: Dictionary) -> void:
	var trust: float = npc.relations.get(row.from, {}).get("trust", 0.3)
	row.status = "received"
	row.received = now()
	# After a load the queued row and its receipt are separate copies.
	for receipt: Dictionary in messages.receipts:
		if receipt.id == row.id:
			receipt.merge(row, true)
	learn(npc, row.entry, row.v, "%s:%s" % [row.channel, row.from], row.c * (0.5 + trust / 2),
			row.at)
	_announce(npc, message_received)


func read_inbox(npc: NpcState) -> void:
	for row: Dictionary in messages.take(npc.id):
		_receive(npc, row)


func transfer_item(item: String, entity: String, spot := "") -> bool:
	if not items.has(item) or (entity == "") == (spot == "") or (spot and not spots.rows.has(spot)):
		return false
	if not world.transfer(item, REGION, entity):
		return false
	var parts: Dictionary = world.records[item].parts
	parts.erase("npc_spot")
	if spot:
		parts.npc_spot = {"v": 1, "data": spot}
	items[item].npc = entity
	items[item].spot = spot
	scope.record(OWNER, "item_moved", item, _cause)
	return true


func resume_step(entity: String) -> void:
	npcs[entity].step_at = now() + 1
	_book(npcs[entity])


# Equipment that fails during use ends the step early, which then inspects it.
func recheck(npc: NpcState, device: String) -> void:
	var spot: Dictionary = spots.rows.get(spots.held(npc.id), {})
	if (
			not spot or spot.device != device or step_of(npc) != "perform"
			or npc.step_at <= now() + 2000
	):
		return
	for property: Variant in spot.needs:
		if devices.state(device).get(property) != spot.needs[property]:
			npc.step_at = now() + 1000
			return


func end_group(run: Dictionary) -> void:
	for entity: String in groups.members.get(run.group, {}):
		var npc := npcs[entity]
		if npc.think_at > now():
			npc.think_at = now() + 1
		if (
				run.status == "cancelled" and npc.plan.get("group", "") == run.group
				and npc.step_at > now() and step_of(npc) == "gather"
		):
			npc.step_at = now() + 1
		_book(npc)
	_cause = scope.record(OWNER, "group", run.group, _cause)
	scope.dispatch(OWNER, group_changed, run.group, _cause)


func _device_changed(id: String) -> void:
	# Let occupants notice soon through normal perception. Nobody else is told.
	for entity: String in occupants(devices.rows[id].place if devices.rows.has(id) else ""):
		var npc := npcs[entity]
		if npc.sense_at and npc.sense_at > now() + 500:
			npc.sense_at = now() + 500
			_book(npc)

# Places and levels of detail


func _occupy(place: String, entity: String) -> void:
	if not _occupants.has(place):
		_occupants[place] = {}
	_occupants[place][entity] = true


func enter_place(npc: NpcState, place: String) -> void:
	position_of(npc.id)
	_occupants[npc.place].erase(npc.id)
	npc.place = place
	_occupy(place, npc.id)
	if not loaded.has(place):
		_detail(npc, NpcState.Detail.ABSTRACT)
	elif npc.detail == NpcState.Detail.ABSTRACT:
		_detail(npc, NpcState.Detail.REDUCED)
	_announce(npc, place_changed)


func _detail(npc: NpcState, level: NpcState.Detail) -> bool:
	if npc.detail == level:
		return false
	_despawn(npc)
	npc.detail = level
	npc.sense_at = _next_sense(npc)
	if level == NpcState.Detail.FULL:
		stage.spawn(npc)
	return true


func _despawn(npc: NpcState) -> void:
	if npc.detail == NpcState.Detail.FULL and is_instance_valid(stage):
		npc.position = stage.locate(npc.id)
		stage.despawn(npc.id)


func set_detail(entity: String, level: NpcState.Detail) -> bool:
	var npc: NpcState = npcs.get(entity)
	if not npc or (level == NpcState.Detail.FULL and (skipping or not is_instance_valid(stage))) \
			or (level == NpcState.Detail.ABSTRACT) == loaded.has(npc.place) or not _enter():
		return false
	if _detail(npc, level):
		_resume(npc)
	_book(npc)
	scope.leave(OWNER)
	return true


# Continue the current step in the new representation. Travel restarts its leg from the current
# position.
func _resume(npc: NpcState) -> void:
	if step_of(npc) == "travel" and npc.step_at:
		_progress(npc, false)
	elif npc.plan and npc.detail == NpcState.Detail.FULL:
		pose(npc, activity(npc.plan.activity).posture)


func load_places(region: String, active: bool) -> void:
	for id: String in routes.places:
		if routes.places[id].region != region or not routes.places[id].has("min"):
			continue
		if active:
			loaded[id] = true
		else:
			loaded.erase(id)
		for entity: String in occupants(id):
			set_detail(entity, NpcState.Detail.REDUCED if active else NpcState.Detail.ABSTRACT)


func walk(npc: NpcState, point: Vector3) -> bool:
	return is_instance_valid(stage) and stage.walk(npc.id, point)


func halt(npc: NpcState) -> void:
	if npc.detail == NpcState.Detail.FULL and is_instance_valid(stage):
		stage.halt(npc.id)


func pose(npc: NpcState, posture: String) -> void:
	if npc.detail == NpcState.Detail.FULL and is_instance_valid(stage):
		stage.pose(npc.id, posture, spots.rows.get(npc.plan.get("spot", ""), {}))


# Called by the stage when a body reaches its target or gives up.
func arrived(entity: String, success: bool) -> void:
	var npc: NpcState = npcs.get(entity)
	if npc and npc.step_at and step_of(npc) == "travel":
		npc.plan.arrived = success
		npc.step_at = now() + 1
		_book(npc)

# Persistence


func capture(records: World) -> String:
	if records != world or not scope.idle():
		return "NPC state is busy or belongs to another world"
	var error := devices.capture()
	if error:
		return error
	for entity: String in npcs:
		position_of(entity)
		records.records[entity].parts.npc = {"v": NpcState.VERSION, "data": npcs[entity].snapshot()}
	records.globals.npc_session = {"v": 1, "data": {"seed": random_seed,
		"events": events.duplicate(true),
		"messages": messages.snapshot(), "groups": groups.runs.duplicate(true)}}
	return ""


# Builds every NPC in a staged world without touching current state. Returns npcs or error.
func preflight(records: World) -> Dictionary:
	var jobs := {}
	for row: Dictionary in records.globals.get("sim_clock", {"data": {"jobs": []}}).data.jobs:
		if row.kind == "npc":
			if jobs.has(row.target):
				return {"error": "Duplicate NPC job"}
			jobs[row.target] = row
	var staged: Dictionary[String, NpcState] = {}
	for entity: String in records.records:
		var row: Dictionary = records.records[entity]
		if row.removed or not row.parts.has("npc"):
			continue
		var definition := registry.get_definition(row.definition) as NpcDefinition
		if not definition:
			return {"error": "Unknown NPC definition " + row.definition}
		var npc := _build(entity, definition)
		npc.restore(row.parts.npc.data)
		var error := _reject(npc, jobs)
		if error:
			return {"error": "%s: %s" % [entity, error]}
		npc.booked = int(jobs[entity].at)
		staged[entity] = npc
	if jobs.size() != staged.size():
		return {"error": "Orphaned NPC job"}
	return {"npcs": staged}


# Call after scope.load_state. Replaces every NPC only when all of them are valid.
func load_state(records: World) -> String:
	if not scope.idle():
		return "Simulation busy"
	var result := preflight(records)
	if result.has("error"):
		return result.error
	var staged: Dictionary[String, NpcState] = result.npcs
	for entity: String in npcs:
		_despawn(npcs[entity])
	world = records
	npcs.clear()
	items.clear()
	_occupants.clear()
	spots.clear_holders()
	groups.members.clear()
	journal.clear()
	if not devices.rebind(records):
		return "Device restore failed"
	var session: Dictionary = NpcState.whole(
			records.globals.get("npc_session", {"data": {"seed": 0, "events": {},
		"messages": {"serial": 0, "inbox": {}, "receipts": []}, "groups": {}}}).data)
	random_seed = session.seed
	events = session.events
	messages.restore(session.messages)
	groups.runs = session.groups
	for entity: String in records.records:
		var row: Dictionary = records.records[entity]
		if not row.removed and (staged.has(row.owner) or row.parts.has("npc_spot")):
			items[entity] = {"definition": row.definition, "npc": row.owner,
				"spot": row.parts.get("npc_spot", {}).get("data", "")}
	for entity: String in staged:
		_readmit(staged[entity])
	return ""


func _reject(npc: NpcState, jobs: Dictionary) -> String:
	if not routes.places.has(npc.place):
		return "Unknown place"
	if not jobs.has(npc.id) or int(jobs[npc.id].id) != npc.job:
		return "Missing or mismatched job"
	if npc.plan:
		var current := activity(npc.plan.activity)
		if (
				not current or npc.plan.step >= current.steps.size()
				or (npc.plan.spot and not spots.rows.has(npc.plan.spot))
		):
			return "Unknown activity, step or spot"
	return ""


# Reservations are derived from plans, so a loaded world cannot hold a seat twice.
func _readmit(npc: NpcState) -> void:
	var sense := npc.sense_at
	_admit(npc)
	if sense and npc.sense_at:
		npc.sense_at = sense
	if npc.plan and npc.plan.spot and not spots.reserve(npc.plan.spot, npc.id, npc.plan.slot):
		npc.plan = {}
		npc.step_at = 0
		npc.think_at = now() + 1
	# A walking body saved only a safety deadline. Timed travel keeps its remaining time.
	if step_of(npc) == "travel" and npc.step_at and npc.plan.get("walking", false) and _enter():
		_resume(npc)
		scope.leave(OWNER)
	_book(npc)


func close() -> void:
	for entity: String in npcs:
		_despawn(npcs[entity])
		npcs[entity].detail = NpcState.Detail.REDUCED
	devices.unbind_all()
	stage = null
