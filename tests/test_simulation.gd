extends RefCounted

const Demo = preload("dev/simulation.gd")
var demo: Demo
var recursive := OK
var observed := false


func react(_entity: String, cause: int) -> void:
	observed = not demo.door.is_locked() and not demo.scope.idle()
	recursive = demo.door.unlock(cause)


func run(check: Callable) -> void:
	demo = Demo.new()
	var scope := demo.scope
	scope.tracing = true
	check.call(demo.terminal.request({"op": "unlock", "target": "gate", "path": "x"})
			== ERR_INVALID_PARAMETER, "Extra guest field")
	check.call(demo.terminal.request({"op": "exec", "target": "gate"}) == ERR_INVALID_PARAMETER,
			"Unknown guest verb")
	check.call(not demo.command("reject").accepted and demo.door.locked, "Controller denied target")
	demo.command("off")
	check.call(demo.command("request").result == ERR_UNAVAILABLE and not scope.published
			and not demo.security.count, "No false success")
	demo.device.power = func() -> bool: return true
	demo.door.unlocked.connect(react)
	check.call(demo.command("request").complete and observed and recursive == ERR_BUSY
			and scope.blocked == 1, "Committed before emit and reentry blocked")
	var cause: int = scope.recent("request").back().cause
	var rows := scope.recent("*", "gate", "*", cause)
	check.call(rows.size() == 5 and rows[1].kind == "validate" and rows[2].kind == "unlocked"
			and scope.recent("recorded", "gate", "security", cause).size() == 1,
			"Correlated consequences")
	check.call(demo.command("request").records == 1 and scope.published == 1, "Idempotent unlock")
	demo.door.unlocked.disconnect(react)
	var observer := Demo.Security.new()
	demo.door.unlocked.connect(observer.note)
	check.call(scope.inspect().subscribers == 3, "Subscription visible")
	observer = null
	check.call(scope.inspect().subscribers == 2, "Subscription released")
	var other := Demo.new()
	check.call(other.door.locked and other.security.count == 0, "Session isolation")
	check.call(other.command("missing").result == ERR_METHOD_NOT_FOUND
			and other.scope.unhandled == 1, "Unknown command")
	_schedule(check, other)
	_order(check)
	var start := Time.get_ticks_usec()
	for i in 10000:
		demo.door.locked = true
		demo.door.unlock(cause)
	print("SIM_PROFILE 10000 events us=", Time.get_ticks_usec() - start, " dispatch_us=",
			scope.inspect().dispatch_us)
	check.call(demo.security.count == 10001 and scope.recent().size() == 32
			and scope.recent("*", "*", "*", 0, 1).is_empty(), "Bounded trace and exact delivery")
	demo = null


func _schedule(check: Callable, fixture: Demo) -> void:
	var clock := fixture.scope.clock
	check.call(not clock.schedule("unknown", "gate", 1)
			and not clock.schedule("operate", "gate", 0), "Reject invalid jobs")
	var id: int = fixture.command("schedule", 3).id
	check.call(id and clock.cancel(id) and not clock.cancel(id) and clock.advance(3) == OK
			and fixture.door.locked, "Interrupted operation")
	id = fixture.command("schedule", 9).id
	check.call(clock.reschedule(id, 2), "Reschedule")
	clock.paused = true
	check.call(clock.advance(2) == ERR_BUSY and clock.tick == 3, "Paused")
	clock.paused = false
	var bad := clock.snapshot()
	bad.jobs[0].kind = "unknown"
	check.call(not clock.valid(bad) and clock.snapshot().jobs[0].kind == "operate",
			"Detached query and schema")
	fixture.store.root += "test_" + Crypto.new().generate_random_bytes(8).hex_encode() + "/"
	check.call(fixture.command("save").result == OK, "Save pending")
	fixture.command("off")
	check.call(clock.advance(3) == ERR_UNAVAILABLE and clock.tick == 5 and fixture.door.locked,
			"Consume failed action and stop")
	check.call(fixture.command("load").result == OK and clock.tick == 3 and fixture.power.online,
			"Restore pending")
	check.call(clock.advance(1) == OK and fixture.door.locked and clock.advance(1) == OK
			and fixture.objective.complete, "Exact due tick")
	check.call(fixture.command("save").result == OK, "Save committed")
	fixture.security.count = 0
	check.call(fixture.command("load").result == OK and clock.advance(30) == OK
			and fixture.security.count == 1 and fixture.scope.published == 1, "No replay")
	for entry in DirAccess.get_files_at(fixture.store.root):
		DirAccess.remove_absolute(fixture.store.root + entry)
	DirAccess.remove_absolute(fixture.store.root)


func _order(check: Callable) -> void:
	var clock := Demo.Scope.Clock.new()
	var order := []
	var handler := func(target: String, _cause: int) -> Error:
		order.append(target)
		return OK
	clock.register("test", handler)
	clock.schedule("test", "first", 2)
	clock.schedule("test", "second", 2)
	clock.schedule("test", "early", 1)
	check.call(clock.advance(2) == OK and order == ["early", "first", "second"],
			"Due time then insertion order")
	var weak_clock := weakref(clock) as WeakRef
	var loop := func(target: String, cause: int) -> Error:
		weak_clock.get_ref().schedule("repeat", target, 1, cause)
		return OK
	clock.register("repeat", loop)
	clock.schedule("repeat", "job", 1)
	check.call(clock.advance(5000) == ERR_BUSY and clock.tick == 4098 and clock.pending() == 1,
			"Feedback budget preserves pending work")
	var fixture := Demo.new()
	fixture.scope.enter("door")
	check.call(fixture.store.begin("busy") != "" and fixture.store.worker == null,
			"Reject mid-transition save")
	fixture.scope.leave("door")
	var corrupt := clock.snapshot()
	corrupt.jobs.append(corrupt.jobs[0].duplicate())
	check.call(not clock.valid(corrupt), "Reject duplicate scheduled identity")
