extends RefCounted

const World = preload("world_state.gd")
const LIMIT := 4096
const MAX_TICK := 9_007_199_254_740_991
var tick := 0
var paused := false
var busy := false
var _serial := 0
var _jobs := []
var _handlers := {}
var costs := {}
var failures := 0


# Handlers are trusted owner methods (target: String, cause: int) -> Error.
func register(kind: String, handler: Callable) -> Error:
	if not World.valid(kind) or not handler.is_valid() or _handlers.has(kind):
		return ERR_INVALID_PARAMETER
	_handlers[kind] = handler
	return OK


static func _before(a: Dictionary, b: Dictionary) -> bool:
	return a.id < b.id if a.at == b.at else a.at < b.at


func _insert(job: Dictionary) -> void:
	_jobs.insert(_jobs.bsearch_custom(job, _before), job)


func schedule(kind: String, target: String, delay: int, cause := 0) -> int:
	if (
			not _handlers.has(kind) or not _handlers[kind].is_valid() or not World.valid(target)
			or delay <= 0 or delay > MAX_TICK - tick or _jobs.size() >= LIMIT or _serial >= MAX_TICK
			or cause < 0 or cause > MAX_TICK
	):
		return 0
	_serial += 1
	_insert({"id": _serial, "at": tick + delay, "kind": kind, "target": target, "cause": cause})
	return _serial


# Looked up by ID. Array.erase would compare whole jobs.
func _place(id: int) -> int:
	return _jobs.find_custom(func(job: Dictionary) -> bool: return job.id == id)


func cancel(id: int) -> bool:
	var place := _place(id)
	if place < 0:
		return false
	_jobs.remove_at(place)
	return true


func reschedule(id: int, delay: int) -> bool:
	if delay <= 0 or delay > MAX_TICK - tick:
		return false
	var place := _place(id)
	if place < 0:
		return false
	var job: Dictionary = _jobs.pop_at(place)
	job.at = tick + delay
	_insert(job)
	return true


func advance(delta: int) -> Error:
	if paused or busy:
		return ERR_BUSY
	if delta < 0 or delta > MAX_TICK - tick:
		return ERR_INVALID_PARAMETER
	var end := tick + delta
	var budget := LIMIT
	busy = true
	while _jobs and _jobs[0].at <= end:
		var job: Dictionary = _jobs[0]
		var handler: Callable = _handlers[job.kind]
		if budget == 0 or not handler.is_valid():
			busy = false
			failures += 1
			return ERR_BUSY if budget == 0 else ERR_UNAVAILABLE
		budget -= 1
		_jobs.pop_front()
		tick = job.at
		var start := Time.get_ticks_usec()
		var result: Error = handler.call(job.target, job.cause)
		costs[job.kind] = costs.get(job.kind, 0) + Time.get_ticks_usec() - start
		if result != OK:
			failures += 1
			busy = false
			return result
	tick = end
	busy = false
	return OK


func pending() -> int:
	return _jobs.size()


func snapshot() -> Dictionary:
	return {"tick": tick, "serial": _serial, "jobs": _jobs.duplicate(true)}


static func _number(n: Variant) -> bool:
	return (n is int or n is float) and n >= 0 and n <= MAX_TICK and n == floor(n)


func valid(data: Variant) -> bool:
	if (
			not data is Dictionary or not _number(data.get("tick"))
			or not _number(data.get("serial")) or not data.get("jobs") is Array
			or data.jobs.size() > LIMIT
	):
		return false
	var seen := {}
	for job: Variant in data.jobs:
		if (
				not job is Dictionary or job.size() != 5 or not World.valid(job.get("target"))
				or not World.valid(job.get("kind")) or not _handlers.has(job.kind)
		):
			return false
		if (
				not _number(job.get("at")) or job.at < data.tick or not _number(job.get("cause"))
				or not _number(job.get("id")) or job.id < 1 or job.id > data.serial
				or seen.has(int(job.id))
		):
			return false
		seen[int(job.id)] = true
	return true


func capture(world: World) -> String:
	if busy:
		return "Clock dispatch in progress"
	world.globals.sim_clock = {"v": 1, "data": snapshot()}
	return ""


func load_state(world: World) -> bool:
	if busy:
		return false
	var data: Dictionary = world.globals.get("sim_clock",
			{"data": {"tick": 0, "serial": 0, "jobs": []}}).data
	if not valid(data):
		return false
	tick = int(data.tick)
	_serial = int(data.serial)
	_jobs = data.jobs.duplicate(true)
	for job: Dictionary in _jobs:
		for key: String in ["at", "cause", "id"]:
			job[key] = int(job[key])
	_jobs.sort_custom(_before)
	return true


func inspect() -> Dictionary:
	return {"tick": tick, "paused": paused, "pending": _jobs.size(),
		"jobs": _jobs.slice(0, 16, 1, true), "handlers": _handlers.keys(),
		"cost_us": costs.duplicate(), "failures": failures}
