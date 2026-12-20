extends RefCounted

const Scope = preload("res://core/sim_scope.gd")
const Store = preload("res://core/save_store.gd")


class Power:
	var online := true

	func available() -> bool:
		return online


class Door:
	signal unlocked(entity: String, cause: int)
	var locked := true
	var scope: Scope

	func is_locked() -> bool:
		return locked

	func unlock(cause: int) -> Error:
		if not scope.enter("door"):
			return ERR_BUSY
		if locked:
			locked = false
			scope.dispatch("door", unlocked, "gate", cause)
		scope.leave("door")
		return OK


class Device:
	var power: Callable
	var door: Door
	var scope: Scope

	func available() -> bool:
		return power.call()

	func operate(target: String, cause: int) -> Error:
		var result := OK
		if target != "gate":
			result = ERR_UNAUTHORIZED
		elif not available():
			result = ERR_UNAVAILABLE
		scope.record("device", "validate", target, cause, result)
		return door.unlock(cause) if result == OK else result


class Terminal:
	var device: Device

	func request(packet: Variant) -> Error:
		var scope := device.scope
		if (
				not packet is Dictionary or packet.size() != 2 or packet.get("op") != "unlock"
				or not Scope.World.valid(packet.get("target"))
		):
			scope.record("terminal", "reject", "", 0, ERR_INVALID_PARAMETER)
			return ERR_INVALID_PARAMETER
		var cause := scope.record("terminal", "request", packet.target)
		return device.operate(packet.target, cause)

	func endpoint() -> String:
		return "device"


class Security:
	var count := 0
	var scope: Scope

	func note(entity: String, cause: int) -> void:
		count += 1
		scope.record("security", "recorded", entity, cause)

	func records() -> int:
		return count


class Objective:
	var door: Door
	var complete := false

	func evaluate(entity: String, cause: int) -> void:
		complete = not door.is_locked()
		if cause:
			door.scope.record("objective", "evaluated", entity, cause)

	func satisfied() -> bool:
		return complete

var scope := Scope.new()
var power := Power.new()
var device := Device.new()
var terminal := Terminal.new()
var door := Door.new()
var security := Security.new()
var objective := Objective.new()
var store := Store.new("simulation_demo", true)
var generation := ""


func _init() -> void:
	door.scope = scope
	device.power = power.available
	device.scope = scope
	device.door = door
	terminal.device = device
	security.scope = scope
	objective.door = door
	door.unlocked.connect(security.note)
	door.unlocked.connect(objective.evaluate)
	scope.register("terminal", terminal.endpoint, ["request"], [])
	scope.register("power", power.available, ["on", "off"], [])
	scope.register("device", device.available, ["operate"], [])
	scope.register("door", door.is_locked, ["unlock"], [door.unlocked])
	scope.register("security", security.records, [], [])
	scope.register("objective", objective.satisfied, [], [])
	scope.clock.register("operate", device.operate)
	scope.bind(store.world)
	store.world.component("fixture", 1, _valid)
	store.capture = _capture


func _valid(data: Variant) -> bool:
	return (
			data is Dictionary and data.get("online") is bool and data.get("locked") is bool
			and Scope.Clock._number(data.get("records"))
	)


func _capture(world: Scope.World) -> String:
	var error := scope.capture(world)
	if not error:
		world.globals.fixture = {"v": 1, "data": {"online": power.online, "locked": door.locked,
			"records": security.count}}
	return error


func register(bus: DevCommands) -> void:
	var operations := ("request|reject|off|on|schedule|cancel|advance|pause|resume|save|load"
			+ "|trace|quiet|reset")
	bus.register("sim", "Simulation demo actions and clock",
			[["op", operations], ["value", "int", "1"]], "state", "simulation", true, command)
	bus.register("simulation", "Owners, routes, schedule and costs", [], "state", "simulation",
			false, scope.inspect)
	bus.register("chain", "Recent simulation trace",
			[["kind", "text", "*"], ["entity", "text", "*"], ["owner", "text", "*"],
				["cause", "int", "0"], ["since", "int", "0"], ["until", "int", "999999999"]],
			"rows", "simulation", false, scope.recent)


func command(op: String, value := 1) -> Dictionary:
	var result := OK
	var id := 0
	match op:
		"request", "reject":
			result = terminal.request({"op": "unlock",
				"target": "gate" if op == "request" else "other"})
		"off", "on":
			power.online = op == "on"
		"trace", "quiet":
			scope.tracing = op == "trace"
		"pause", "resume":
			scope.clock.paused = op == "pause"
		"schedule":
			id = scope.clock.schedule("operate", "gate", value,
					scope.record("terminal", "schedule", "gate"))
			if not id:
				result = ERR_INVALID_PARAMETER
		"cancel":
			if not scope.clock.cancel(value):
				result = ERR_DOES_NOT_EXIST
		"advance":
			result = scope.clock.advance(value)
		"save":
			var saved := store.save("demo")
			if saved.has("error"):
				return {"error": saved.error, "result": FAILED}
			generation = saved.generation
		"load":
			var loaded := store.restore(generation)
			if loaded.has("error"):
				return {"error": loaded.error, "result": FAILED}
			if not scope.load_state(store.world):
				return {"result": FAILED}
			var data: Dictionary = store.world.globals.fixture.data
			power.online = data.online
			door.locked = data.locked
			security.count = int(data.records)
			objective.evaluate("gate", 0)
		"reset":
			scope.load_state(Store.World.new())
			scope.reset_metrics()
			scope.tracing = false
			scope.clock.paused = false
			door.locked = true
			power.online = true
			security.count = 0
			objective.evaluate("gate", 0)
			generation = ""
		_:
			result = ERR_METHOD_NOT_FOUND
			scope.record("terminal", "unknown", "", 0, result)
	return {"result": result, "accepted": result == OK, "id": id, "locked": door.locked,
		"records": security.count, "complete": objective.complete, "tick": scope.clock.tick}
