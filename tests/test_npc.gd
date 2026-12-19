extends RefCounted

const Demo = preload("npc/demo.gd")
const FAULT := "screen_north1:faulty"
const MINUTE := NpcSchedule.MINUTE
var check: Callable


func run(report: Callable) -> void:
	check = report
	_definitions()
	_schedules()
	_memory()
	_components()
	_day()
	_fault()
	_doors()
	_meetings()
	_interruptions()
	_perception()
	_communication()
	_parting()
	_identity()
	_saves()
	_failures()
	_population()
	_unused_scene()


func fresh(people := Demo.PEOPLE, campaign := "npc_demo") -> Demo:
	var demo := Demo.new(null, 7, campaign, people)
	check.call(demo.errors.is_empty(), str(demo.errors))
	return demo


func _definitions() -> void:
	var demo := fresh()
	var source := demo.registry.get_definition(&"npc_analyst_one") as NpcDefinition
	var broken := source.duplicate() as NpcDefinition
	broken.spots = ["nowhere"]
	broken.role = &"pilot"
	check.call(demo.service.audit(broken).size() == 2, "Audit finds unknown spot and role")
	broken.age = 12
	broken.schedule = [{"id": "bad", "from": "25:00", "to": "26:00",
		"activity": "desk_work"}] as Array[Dictionary]
	check.call(broken.validate().size() == 2, "Invalid age and times")
	var activity := NpcActivity.new()
	activity.steps = ["report"]
	check.call(activity.validate().size() >= 4, "Empty activity rejected")
	var employer := demo.registry.get_definition(&"demo_company") as NpcOrganisation
	check.call(employer.manages(&"coordinator", &"analyst")
			and not employer.manages(&"analyst", &"coordinator"), "Management direction")
	var one := NpcInspect.relation(demo.service, "npc_analyst_one", "npc_coordinator")
	check.call(one.reports_to and one.colleague and not one.manages and one.trust == 0.6,
			"Relationship query")
	check.call(NpcInspect.relation(demo.service, "npc_guard", "npc_analyst_two").kinds == [],
			"Strangers are not stored")


func _schedules() -> void:
	var rows := NpcSchedule.compile([{"id": "night", "from": "22:00", "to": "06:00",
		"activity": "a", "days": [6]},
		{"id": "nap", "from": "23:00", "to": "23:30", "activity": "b", "priority": 0.9}])
	var hour := 60 * MINUTE
	var day := NpcSchedule.DAY
	check.call(NpcSchedule.current(rows, 6 * day + 22 * hour).id == "night", "Saturday night")
	check.call(NpcSchedule.current(rows, 7 * day + 5 * hour).id == "night",
			"Crosses midnight into the next weekday")
	check.call(NpcSchedule.current(rows, 5 * day + 22 * hour).is_empty(), "Wrong weekday")
	check.call(NpcSchedule.current(rows, 6 * day + 23 * hour).id == "nap", "Priority wins")
	check.call(NpcSchedule.current(rows, 6 * day + 23 * hour, {"nap@6": true}).id == "night",
			"Cancelled occurrence")
	check.call(NpcSchedule.boundary(rows, 6 * day + 22 * hour) == 6 * day + 23 * hour,
			"Next boundary")
	check.call(NpcSchedule.boundary(rows, 6 * day + 23 * hour + 1) == 6 * day + 23 * hour
			+ 30 * MINUTE, "End boundary")


func _memory() -> void:
	var npc := NpcState.new()
	check.call(NpcMemory.learn(npc, "a:x", true, 100, "observed"), "New fact")
	check.call(not NpcMemory.learn(npc, "a:x", false, 50, "speech:b")
			and npc.facts["a:x"].v == true, "Older evidence ignored")
	check.call(NpcMemory.learn(npc, "a:x", "gone", 200, "observed"), "Changed type")
	check.call(NpcMemory.recall(npc, "a:x", 300, 50) == null
			and NpcMemory.recall(npc, "a:x", 220, 50) == "gone", "Expiry")
	npc.facts["c:handles"] = {"v": "x", "at": 0, "from": "authored", "c": 1.0, "told": []}
	for i in 100:
		NpcMemory.learn(npc, "n%d:x" % i, i, 1000 + i, "observed")
	check.call(npc.facts.size() == NpcState.FACTS and npc.facts.has("c:handles")
			and npc.facts.has("n99:x") and not npc.facts.has("n1:x"),
			"Bounded, oldest dropped, authored kept")
	check.call(NpcMemory.news(npc, "b", 2000) == "n99:x", "Newest news")
	npc.facts["n99:x"].told.append("b")
	check.call(NpcMemory.news(npc, "b", 2000) == "n98:x", "Not repeated")


func _components() -> void:
	var spots := NpcSpots.new()
	spots.add("chair", {"place": "p", "capabilities": ["sit"]})
	spots.add("sofa", {"place": "p", "capabilities": ["sit"], "capacity": 2,
		"slots": [Vector3.ZERO, Vector3.ONE]})
	check.call(spots.reserve("chair", "a") and not spots.reserve("chair", "b"), "Exclusive")
	check.call(spots.reserve("sofa", "a") and spots.reserve("chair", "b"),
			"Moving frees the first spot")
	check.call(spots.reserve("sofa", "c") and spots.offset("sofa", "c") == Vector3.ONE
			and not spots.reserve("sofa", "d"), "Capacity and slots")
	spots.release("a")
	check.call(spots.reserve("sofa", "e", 1) == false or spots.slot_of("sofa", "e") == 0,
			"Taken slot is not shared")
	spots.release("e")
	check.call(spots.reserve("sofa", "d") and spots.offset("sofa", "d") == Vector3.ZERO,
			"Slot reused")
	spots.remove("sofa")
	check.call(spots.held("c") == "" and spots.offering("sit") == ["chair"],
			"Removed spot releases holders")
	var demo := fresh()
	var routes := demo.service.routes
	check.call(routes.path("district", "it").links == [0, 1, 2], "Shortest path")
	check.call(not routes.path("district", "it", [1]).ok, "Avoided link")
	var searches := routes.searches
	routes.path("district", "it")
	check.call(routes.searches == searches, "Cached path")


func _day() -> void:
	var demo := fresh()
	var service := demo.service
	demo.until("07:30")
	var at_home := func(id: String) -> bool: return service.npcs[id].place == "district"
	check.call(Demo.PEOPLE.all(at_home), "Everyone starts at home")
	demo.until("09:30")
	check.call(demo.spot("npc_analyst_one") == "office_north_1"
			and service.npcs.npc_analyst_one.place == "office", "Assigned workstation")
	check.call(service.spots.holders("office_north_1") == ["npc_analyst_one"], "Reservation")
	demo.until("10:38")
	check.call(demo.doing("npc_analyst_two") == "break_time"
			and service.spots.holders("office_north_2").is_empty(), "Break releases the desk")
	demo.until("12:00")
	check.call(service.groups.status("demo_standup", service.now()) == "done", "Meeting held")
	check.call(service.groups.fetch("demo_standup", service.now()).arrived.size() == 4,
			"Four attended")
	demo.until("19:00")
	check.call(
			Demo.PEOPLE.all(at_home)
			and Demo.PEOPLE.all(func(id: String) -> bool: return demo.doing(id) == "be_home"),
			"Everyone went home")
	check.call(demo.digital.records.size() > 10, "Work left records")
	for row: Dictionary in demo.digital.records:
		check.call(row.account == row.npc.trim_prefix("npc_")
				and row.station.begins_with("screen_"), "Record matches its author")
	demo.until("12:00", 6)
	check.call(Demo.PEOPLE.all(at_home), "Nobody commutes on a day off")
	var twin := fresh()
	twin.until("07:30")
	twin.until("09:30")
	demo = fresh()
	demo.until("07:30")
	demo.until("09:30")
	check.call(str(twin.service.npcs.npc_guard.snapshot())
			== str(demo.service.npcs.npc_guard.snapshot()), "Same seed repeats")


func _fault() -> void:
	var demo := fresh()
	var service := demo.service
	demo.until("08:30")
	service.set_device("screen_north1", {"faulty": true})
	service.skip(1)
	for id in Demo.PEOPLE:
		check.call(not service.npcs[id].facts.has(FAULT),
				id + " cannot know about a fault nobody saw")
	var clock := service.scope.clock
	var attempted := []
	var received := []
	service.message_attempted.connect(
			func(id: String, _cause: int) -> void: attempted.append([id, clock.tick]))
	service.message_received.connect(
			func(id: String, _cause: int) -> void: received.append([id, clock.tick]))
	demo.until("09:08")
	check.call(demo.fact("npc_analyst_one", FAULT) == true
			and service.npcs.npc_analyst_one.facts[FAULT].from == "observed",
			"User discovers the fault")
	check.call(demo.spot("npc_analyst_one") not in ["", "office_north_1"],
			"Alternative workstation")
	check.call(demo.fact("npc_analyst_two", FAULT) == null, "Colleague was not told")
	demo.until("10:25")
	check.call(attempted.size() >= 1 and attempted[0][0] == "npc_analyst_one", "Fault reported")
	check.call(received.size() >= 1 and received[0][0] == "npc_technician"
			and received[0][1] >= attempted[0][1], "Received by the technician")
	check.call(service.npcs.npc_technician.counts.get("fetch_tools", 0) == 1,
			"Fetched the toolkit first")
	check.call(service.npcs.npc_technician.counts.get("repair", 0) == 1
			and service.devices.state("screen_north1").faulty == false, "Repaired")
	demo.until("17:00")
	check.call(service.items.toolkit == {"definition": "demo_toolkit", "npc": "",
		"spot": "tool_store"}, "Toolkit returned")
	check.call(service.npcs.npc_technician.counts.repair == 1, "Repaired once")


func _doors() -> void:
	var demo := fresh()
	var service := demo.service
	demo.until("08:30")
	service.set_device("door_office", {"open": false})
	demo.until("09:30")
	check.call(service.devices.state("door_office").open
			and service.npcs.npc_analyst_one.place == "office", "Closed door is opened")
	demo = fresh()
	service = demo.service
	demo.until("08:30")
	service.set_device("door_office", {"open": false, "locked": true})
	demo.until("09:20")
	check.call(service.npcs.npc_analyst_one.place == "reception"
			and demo.fact("npc_analyst_one", "door_office:locked") == true,
			"Locked out and knows it")
	check.call(demo.doing("npc_analyst_one") not in ["", "desk_work"], "Found something else to do")
	check.call(service.devices.state("door_office").locked, "No access without permission")
	demo.until("10:30")
	check.call(not service.devices.state("door_office").locked
			and service.npcs.npc_guard.place == "reception", "Guard unlocked it on patrol")
	demo.until("12:00")
	check.call(service.npcs.npc_analyst_one.place == "office",
			"Tried again after the belief expired")


func _meetings() -> void:
	var demo := fresh(["npc_analyst_one", "npc_analyst_two"])
	demo.until("11:05")
	check.call(demo.service.groups.status("demo_standup", demo.service.now()) == "gathering",
			"Waits for quorum")
	demo.until("11:12")
	check.call(demo.service.groups.status("demo_standup", demo.service.now()) == "cancelled",
			"No quorum cancels")
	check.call(demo.doing("npc_analyst_one") not in ["", "standup"]
			and demo.doing("npc_analyst_two") not in ["", "standup"], "Attendees move on")
	demo = fresh()
	demo.until("11:10")
	check.call(demo.service.cancel_group("demo_standup")
			and not demo.service.cancel_group("demo_standup"), "Cancelled once")
	demo.service.skip(1000)
	check.call(demo.doing("npc_coordinator") not in ["", "standup"], "Running meeting abandoned")
	demo = fresh()
	demo.service.cancel_block("npc_technician", "standup", 1)
	demo.until("11:10")
	check.call(demo.doing("npc_technician") == "desk_work", "Schedule exception")
	check.call(demo.service.groups.fetch("demo_standup", demo.service.now()).arrived.size() == 3,
			"Absent participant")


func _interruptions() -> void:
	var demo := fresh()
	var service := demo.service
	demo.until("09:20")
	check.call(service.assign("npc_analyst_two",
			{"id": "errand", "day": 1, "from": "09:40", "to": "10:00", "activity": "break_time",
				"priority": 0.9}), "Temporary change")
	check.call(not service.assign("npc_analyst_two",
			{"id": "errand", "day": 1, "from": "09:40", "to": "10:00", "activity": "break_time"}),
			"Duplicate change")
	demo.until("09:45")
	check.call(demo.doing("npc_analyst_two") == "break_time", "Change followed")
	service.load_places("demo_office", true)
	check.call(service.npcs.npc_guard.detail == NpcState.Detail.REDUCED
			and service.npcs.npc_guard.plan.size() > 0, "Reduced detail keeps its plan")
	demo.until("10:05")
	var before := demo.doing("npc_guard")
	var event := service.disturb("noise", "reception", Vector3(-8, 0, 0), 8.0)
	service.skip(3000)
	check.call(before == "guard_desk" and demo.doing("npc_guard") == "investigate"
			and service.npcs.npc_guard.plan.subject == event, "Urgent interruption")
	check.call(service.npcs.npc_guard.suspended.get("activity", "") == "guard_desk"
			and service.spots.holders("front_desk").is_empty(), "Suspended and released")
	var left: int = service.npcs.npc_guard.suspended.left
	service.skip(6 * MINUTE)
	check.call(service.events[event].handled and demo.doing("npc_guard") == "guard_desk",
			"Returned")
	check.call(service.npcs.npc_guard.step_at - service.npcs.npc_guard.plan.since <= left + 10000,
			"Resumed the remaining time")
	var switches := []
	service.activity_changed.connect(func(id: String, _cause: int) -> void: switches.append(id))
	demo.until("10:25")
	check.call(switches.count("npc_coordinator") <= 4,
			"No thrashing, got %d" % switches.count("npc_coordinator"))


func _perception() -> void:
	var demo := fresh()
	var service := demo.service
	demo.until("10:05")
	service.set_device("screen_south3", {"faulty": true})
	service.skip(5 * MINUTE)
	check.call(not service.npcs.npc_coordinator.facts.has("screen_south3:faulty"),
			"Abstract NPCs do not observe surroundings")
	service.load_places("demo_office", true)
	service.skip(3 * MINUTE)
	check.call(demo.fact("npc_coordinator", "screen_south3:faulty") == true, "Present NPC notices")
	check.call(demo.fact("npc_guard", "screen_south3:faulty") == null, "Another room does not")
	check.call(not service.npcs.npc_coordinator.facts.has("screen_south2:faulty"),
			"Ordinary state is not memorised")
	service.set_device("screen_north1", {"faulty": true})
	service.skip(3 * MINUTE)
	check.call(demo.spot("npc_analyst_one") not in ["", "office_north_1"],
			"Failure during use is noticed")
	var event := service.disturb("noise", "it", Vector3(8, 0, 0), 5.0)
	var heard := func(id: String) -> bool: return service.npcs[id].facts.has(event + ":disturbance")
	check.call(event != "" and not Demo.PEOPLE.any(heard), "Too quiet through a wall")
	event = service.disturb("noise", "office", Vector3(0, 0, 0), 12.0)
	check.call(demo.fact("npc_coordinator", event + ":disturbance") == "noise"
			and service.npcs.npc_coordinator.facts[event + ":disturbance"].from == "heard",
			"Heard nearby")
	check.call(service.disturb("noise", "nowhere", Vector3.ZERO, 5.0) == "", "Unknown place")


func _communication() -> void:
	var demo := fresh()
	var service := demo.service
	demo.until("09:30")
	service.observe("npc_analyst_two", "parcel:arrived", true)
	service.npcs.npc_analyst_two.facts["parcel:arrived"].told = []
	check.call(demo.fact("npc_coordinator", "parcel:arrived") == null
			and demo.fact("npc_guard", "parcel:arrived") == null, "Learning is private")
	demo.until("12:00")
	check.call(demo.fact("npc_coordinator", "parcel:arrived") == true, "Shared at the meeting")
	var fact: Dictionary = service.npcs.npc_coordinator.facts["parcel:arrived"]
	check.call(fact.from.begins_with("speech:") and fact.c < 1.0
			and fact.at < service.now() - 60 * MINUTE, "Source, doubt and original time kept")
	check.call(demo.fact("npc_guard", "parcel:arrived") == null, "Absent guard still does not know")
	service.scope.enter("npcs")
	check.call(service.send(service.npcs.npc_analyst_two, "npc_guard", "speech", "parcel:arrived")
			== "failed", "Speech does not cross rooms")
	check.call(service.send(service.npcs.npc_analyst_two, "npc_guard", "message", "parcel:arrived")
			== "queued", "Message sent")
	service.scope.leave("npcs")
	check.call(demo.fact("npc_guard", "parcel:arrived") == null, "Queued is not received")
	check.call(service.messages.receipts.back().status == "queued"
			and service.messages.receipts[-2].status == "failed", "Receipts")
	var context := NpcInspect.dialogue(service, "npc_guard", "npc_analyst_two")
	check.call(not context.known.has("parcel:arrived") and context.speaker.name == "Guard",
			"Dialogue sees only the speaker's beliefs")


# Everyone leaves on the same tick, so the first one processed must still hear the others.
func _parting() -> void:
	var demo := fresh()
	var service := demo.service
	demo.until("11:10")
	service.observe("npc_analyst_two", "parcel:arrived", true)
	check.call(demo.doing("npc_coordinator") == "standup"
			and demo.fact("npc_coordinator", "parcel:arrived") == null, "Meeting before the news")
	service.scope.enter("npcs")
	NpcActions.discuss(service, service.npcs.npc_coordinator)
	NpcActions.discuss(service, service.npcs.npc_analyst_two)
	service.scope.leave("npcs")
	check.call(demo.fact("npc_coordinator", "parcel:arrived") == true,
			"First to leave still hears the news")


func _identity() -> void:
	var demo := fresh()
	var service := demo.service
	var one := service.npcs.npc_analyst_one
	var two := service.npcs.npc_analyst_two
	check.call(one.archetype == two.archetype and one.definition != two.definition,
			"Shared archetype, distinct people")
	service.observe("npc_analyst_one", "x:y", 1)
	one.account.user = "changed"
	check.call(not two.facts.has("x:y") and one.definition.account.user == "analyst_one"
			and two.account.user == "analyst_two", "Independent state")
	one.appearance = "look_dark"
	check.call(NpcInspect.identity(service, one).name == "Analyst One",
			"Identity survives a change of clothes")
	check.call(service.carries("npc_analyst_one", "demo_badge")
			and service.items.badge_one.npc == "npc_analyst_one", "Possession")
	check.call(not service.spawn("npc_analyst_one", &"npc_analyst_one")
			and not service.spawn("copy", &"npc_analyst_one"), "No duplicate person or possession")
	demo.until("09:30")
	check.call(not service.remove("npc_analyst_one") and service.npcs.has("npc_analyst_one"),
			"Possessions block removal")
	check.call(service.transfer_item("badge_one", "", "lounge")
			and service.remove("npc_analyst_one"), "Removal")
	check.call(service.spots.holders("office_north_1").is_empty()
			and not "npc_analyst_one" in service.occupants("office"),
			"Removal releases reservations")
	check.call(service.advance(MINUTE) == OK and not service.spawn("npc_analyst_one",
			&"npc_analyst_one"), "Identity is never reused")


func _saves() -> void:
	var demo := fresh(Demo.PEOPLE, "npc_test_" + Crypto.new().generate_random_bytes(6).hex_encode())
	var service := demo.service
	demo.until("08:30")
	service.set_device("screen_north1", {"faulty": true})
	demo.until("08:50")
	var travelling := Demo.PEOPLE.filter(
			func(id: String) -> bool: return service.step_of(service.npcs[id]) == "travel")
	check.call(not travelling.is_empty(), "Save lands during a journey")
	var early := demo.session.save("early")
	check.call(not early.has("error"), str(early))
	demo.until("10:10")
	var saved := demo.session.save("work")
	check.call(not saved.has("error"), str(saved))
	var before := _digest(demo)
	demo.until("11:40")
	var future := _digest(demo)
	check.call(before != future, "State moved on")
	check.call(demo.session.restore(saved.generation) == "" and _digest(demo) == before,
			"Exact restore")
	demo.until("11:40")
	_compare(future, _digest(demo))
	check.call(_digest(demo) == future, "Restored timeline continues identically")
	check.call(demo.session.restore(early.generation) == ""
			and service.now() == NpcSchedule.DAY + NpcSchedule.clock("08:50"), "Earlier branch")
	demo.until("11:40")
	check.call(_digest(demo) == future, "Interrupted journey neither restarts nor repeats")
	check.call(service.items.size() == 6 and service.npcs.npc_technician.counts.get("repair", 0)
			== 1, "No duplicated items or repairs")
	var held := {}
	for id in Demo.PEOPLE:
		if demo.spot(id) and demo.spot(id) != "lounge":
			check.call(not held.has(demo.spot(id)), "Two holders of one seat")
			held[demo.spot(id)] = true
	_corrupt(demo, saved.generation)
	for entry in DirAccess.get_files_at(demo.session.store.root):
		DirAccess.remove_absolute(demo.session.store.root + entry)
	DirAccess.remove_absolute(demo.session.store.root)


func _corrupt(demo: Demo, generation: String) -> void:
	var staged: NpcService.World = demo.session.store.inspect(generation).state
	var part: Dictionary = staged.records.npc_guard.parts.npc.data
	check.call(not demo.service.preflight(staged).has("error"), "Valid state passes")
	part.job = 999999
	check.call(demo.service.preflight(staged).get("error", "").contains("job"), "Mismatched job")
	part.place = "nowhere"
	check.call(demo.service.preflight(staged).get("error", "").contains("place"), "Unknown place")
	part.erase("facts")
	check.call(staged.validate() != "", "Missing field")


func _compare(a: String, b: String) -> void:
	var first: Dictionary = JSON.parse_string(a)
	var second: Dictionary = JSON.parse_string(b)
	for key: String in first:
		if first[key] is Dictionary:
			for part: String in first[key]:
				if first[key][part] != second[key].get(part):
					print("DIFFERS ", key, ".", part, " ", first[key][part], " | ",
							second[key].get(part))


func _digest(demo: Demo) -> String:
	var rows := {}
	for id in Demo.PEOPLE:
		rows[id] = NpcState.whole(demo.service.npcs[id].snapshot())
		# Job numbers are bookkeeping. Deadlines are compared through the state.
		rows[id].erase("job")
	rows.items = demo.service.items
	rows.groups = NpcState.whole(demo.service.groups.runs)
	rows.digital = NpcState.whole(demo.digital.records)
	rows.device = demo.service.devices.state("screen_north1")
	return JSON.stringify(rows, "", true)


func _failures() -> void:
	var demo := fresh()
	var service := demo.service
	demo.digital.offline = true
	demo.until("10:00")
	check.call(demo.digital.records.is_empty()
			and demo.doing("npc_analyst_one") not in ["", "idle"],
			"Service outage leads to other work")
	demo = fresh()
	service = demo.service
	for id: String in service.devices.rows:
		if id.begins_with("screen"):
			service.set_device(id, {"faulty": true})
	service.set_device("door_office", {"open": false, "locked": true})
	for hour in range(8, 23):
		check.call(service.skip(60 * MINUTE) == OK, "Clock survives a hopeless day")
	var occupied := func(id: String) -> bool:
		return service.npcs[id].job > 0 and service.npcs[id].plan.size() > 0
	check.call(Demo.PEOPLE.all(occupied), "Nobody is stuck")
	check.call(service.scope.clock.failures == 0 and service.scope.blocked == 0,
			"No swallowed errors")
	var refuse := func(_service: NpcService, _npc: NpcState) -> String: return ""
	check.call(service.register_step("wave", refuse, refuse)
			and not service.register_step("travel", refuse, refuse),
			"Steps are extensible, not replaceable")
	demo.service.digital = NpcDigital.new()
	check.call(not demo.service.digital.available("a", "b")
			and demo.service.digital.perform({}) != "", "Base digital contract fails closed")


func _population() -> void:
	var previous := 0.0
	for size: int in [100, 400, 1600]:
		var demo := fresh([] as Array[String])
		var people: Array[NpcDefinition] = []
		demo.service.spots.rows.lounge.capacity = size
		for i in size:
			var source := demo.registry.get_definition(
					Demo.PEOPLE[i % 5]).duplicate() as NpcDefinition
			source.possessions = {}
			# Proportionate desks, as a population this size would have.
			source.spots = ["desk_%d" % i]
			demo.service.spots.add("desk_%d" % i, {"place": "office", "capabilities": ["computer"]})
			source.id = &"crowd_%d" % i
			people.append(source)
			demo.registry._entries[source.id] = source
			demo.service.world.definitions[String(source.id)] = 1
			demo.digital.accounts[source.account.user] = true
		demo.until("07:30")
		var memory := Performance.get_monitor(Performance.MEMORY_STATIC)
		var start := Time.get_ticks_usec()
		for source in people:
			check.call(demo.service.spawn(String(source.id), source.id), "Spawn crowd")
		var spawned := Time.get_ticks_usec() - start
		# Starts on a working morning. The largest crowd covers arrival and first breaks only.
		start = Time.get_ticks_usec()
		var hours := 4 if size > 400 else 10
		check.call(demo.service.skip(hours * Demo.HOUR) == OK, "Crowd advances")
		var elapsed := Time.get_ticks_usec() - start
		var each := elapsed / float(size)
		@warning_ignore("integer_division") # Whole milliseconds are enough.
		print("NPC_PROFILE ", JSON.stringify(
				{"npcs": size, "hours": hours, "spawn_us": spawned, "day_ms": elapsed / 1000,
					"us_per_npc_hour": snappedf(each / hours, 0.1),
			"bytes_per_npc": int((Performance.get_monitor(Performance.MEMORY_STATIC)
					- memory) / size), "costs": demo.service.costs, "calls": demo.service.calls}))
		each /= hours
		check.call(previous == 0.0 or each < previous * 3, "Cost per NPC grows too fast")
		previous = each


# The full run instantiates every scene without adding it to the tree.
func _unused_scene() -> void:
	var before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var office := (load("res://tests/npc/office.tscn") as PackedScene).instantiate()
	office.free()
	check.call(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == before,
			"Office freed before use leaks nodes")
