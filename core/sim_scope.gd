extends RefCounted

const Clock = preload("sim_clock.gd")
const World = preload("world_state.gd")
var clock := Clock.new()
var tracing := false
var blocked := 0
var unhandled := 0
var published := 0
var _owners := {}
var _history := []
var _sequence := 0
var _active := {}
var _remaining := 0
var _cost := {}
var _emitting := {}
var _started := Time.get_ticks_usec()


func metrics() -> Dictionary:
	var elapsed := maxi(1, Time.get_ticks_usec() - _started)
	return {"sim_events": published, "sim_events_s": published * 1000000.0 / elapsed,
		"sim_pending": clock.pending(), "sim_blocked": blocked, "sim_dispatch_us": _total_cost()}


func _total_cost() -> int:
	var total := 0
	for duration: int in _cost.values():
		total += duration
	return total


func reset_metrics() -> void:
	published = 0
	blocked = 0
	unhandled = 0
	_cost.clear()
	clock.costs.clear()
	clock.failures = 0
	_started = Time.get_ticks_usec()


func unregister(id: String) -> bool:
	return not _active.has(id) and _owners.erase(id)


func register(id: String, query: Callable, commands: Array, events: Array[Signal]) -> bool:
	if not World.valid(id) or _owners.has(id) or not query.is_valid():
		return false
	_owners[id] = {"query": query, "commands": commands.duplicate(), "events": events.duplicate()}
	return true


func inspect() -> Dictionary:
	var owners := {}
	var count := 0
	for id: String in _owners:
		var entry: Dictionary = _owners[id]
		var query: Callable = entry.query
		var routes := {}
		for channel: Signal in entry.events:
			if channel.is_null() or not is_instance_valid(channel.get_object()):
				continue
			var listeners := []
			for link: Dictionary in channel.get_connections():
				var callback: Callable = link.callable
				listeners.append("%s.%s" % [callback.get_object_id(), callback.get_method()])
				count += 1
			routes[str(channel.get_name())] = listeners
		owners[id] = {"instance": query.get_object_id(), "query": str(query.get_method()),
			"state": query.call() if query.is_valid() else null,
			"commands": entry.commands.duplicate(), "events": routes}
	return {"owners": owners, "clock": clock.inspect(), "subscribers": count,
		"published": published, "blocked": blocked, "unhandled": unhandled,
		"dispatch_us": _cost.duplicate(), "tracing": tracing}


# Enter before mutation. Nested owners share a bounded synchronous reaction chain.
func enter(owner: String) -> bool:
	if _active.is_empty():
		_remaining = 64
	if _active.has(owner) or _active.size() >= 16 or _remaining == 0:
		blocked += 1
		return false
	_remaining -= 1
	_active[owner] = true
	return true


func leave(owner: String) -> void:
	_active.erase(owner)


func idle() -> bool:
	return _active.is_empty() and not clock.busy


func record(owner: String, kind: String, entity: String, cause := 0, result := OK) -> int:
	_sequence += 1
	if result == ERR_METHOD_NOT_FOUND:
		unhandled += 1
	if cause == 0:
		cause = _sequence
	if tracing:
		if _history.size() >= 256:
			_history.pop_front()
		_history.append({"seq": _sequence, "tick": clock.tick, "owner": owner, "kind": kind,
			"entity": entity, "cause": cause, "result": result})
	return cause


func dispatch(owner: String, channel: Signal, entity: String, cause: int) -> void:
	if not _active.has(owner) or _emitting.has(owner):
		blocked += 1
		return
	_emitting[owner] = true
	record(owner, str(channel.get_name()), entity, cause)
	published += 1
	var start := Time.get_ticks_usec()
	channel.emit(entity, cause)
	_emitting.erase(owner)
	_cost[owner] = _cost.get(owner, 0) + Time.get_ticks_usec() - start


func recent(kind := "*", entity := "*", owner := "*", cause := 0, since := 0,
		until := Clock.MAX_TICK) -> Array:
	var rows := []
	for row: Dictionary in _history:
		if (
				kind in ["*", row.kind] and entity in ["*", row.entity]
				and owner in ["*", row.owner] and cause in [0, row.cause] and since <= row.tick
				and row.tick <= until
		):
			rows.append(row.duplicate())
	return rows.slice(-32)


func capture(world: World) -> String:
	if not idle():
		return "Simulation busy"
	world.globals.sim_sequence = {"v": 1, "data": _sequence}
	return clock.capture(world)


func bind(world: World) -> void:
	world.component("sim_clock", 1, clock.valid)
	world.component("sim_sequence", 1, Clock._number)


func load_state(world: World) -> bool:
	if not idle() or not clock.load_state(world):
		return false
	_sequence = int(world.globals.get("sim_sequence", {"data": 0}).data)
	_history.clear()
	return true
