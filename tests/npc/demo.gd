extends RefCounted

# Builds the demonstration population. Works with or without the office scene loaded.
const Digital = preload("digital.gd")
const PEOPLE: Array[String] = ["npc_analyst_one", "npc_analyst_two", "npc_coordinator", "npc_technician", "npc_guard"]
const SUITE := preload("res://prefabs/demo/environments/suite.tscn")
const HOUR := 60 * NpcSchedule.MINUTE
const MONDAY := NpcSchedule.DAY
var registry := ContentRegistry.new()
var session: NpcSession
var service: NpcService
var digital := Digital.new()
var site: NpcSite
var errors := PackedStringArray()

func _init(scene: Node3D = null, random_seed := 7, campaign := "npc_demo", people := PEOPLE) -> void:
	errors = registry.discover("res://tests/content")
	if errors:
		return
	session = NpcSession.new(registry, campaign, true, random_seed)
	session.store.world.component("demo_digital", 1, func(data: Variant) -> bool: return data is Array)
	service = session.service
	service.digital = digital
	session.capturing.connect(digital.capture)
	session.restored.connect(digital.restore)
	site = registry.get_definition(&"demo_site") as NpcSite
	var office := scene if scene else build(registry)
	errors = service.add_site(site, office)
	if not scene:
		office.free()
	if not service.add_item("toolkit", "demo_toolkit", "tool_store"):
		errors.append("No toolkit")
	for id in people:
		digital.accounts[id.trim_prefix("npc_")] = true
		errors.append_array(service.audit(registry.get_definition(id) as NpcDefinition))
		if not service.spawn(id, id):
			errors.append("Cannot spawn " + id)

# The prefab suite plus the interactions its doors and monitors need.
static func build(content: ContentRegistry) -> Node3D:
	var suite := SUITE.instantiate() as Node3D
	for path: String in ["Office/Door_west_0", "Office/Door_east_0", "Reception/Door_south_0"]:
		var door := suite.get_node(path) as Node3D
		var leaf := door.get_node("Leaf") as StaticBody3D
		var art := door.get_node("Visual/Model/doorway(Clone)/door") as Node3D
		var pose := leaf.transform.affine_inverse() * NpcSurvey.frame(art, door)
		art.owner = null
		art.get_parent().remove_child(art)
		leaf.add_child(art)
		art.transform = pose
		var id: String = {"Office/Door_west_0": "door_office", "Office/Door_east_0": "door_it", "Reception/Door_south_0": "door_main"}[path]
		equip(leaf, id, "door", ["open", "close", "secure", "unlock"], {"open": true, "locked": false}, content)
		var drive := StateMotion.new()
		drive.turn = Vector3(0, -PI / 2, 0)
		drive.pivot = Vector3(0, -1.2, -0.526)
		leaf.add_child(drive)
	for path: String in ["North1", "North2", "North3", "South1", "South2", "South3"]:
		var screen := suite.get_node("Office/%s/Screen" % path) as Node3D
		var body := StaticBody3D.new()
		body.position.y = 0.22
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.59, 0.44, 0.16)
		shape.shape = box
		body.add_child(shape)
		screen.add_child(body)
		equip(body, "screen_" + path.to_lower(), "monitor", ["power", "off", "npc_repair"], {"on": true, "faulty": false}, content)
	return suite

static func equip(body: Node3D, id: String, definition: String, actions: Array, state: Dictionary, content: ContentRegistry) -> void:
	var item := Interactable.new()
	item.name = "Interactable"
	item.entity_id = id
	item.definition_id = definition
	item.title = id.capitalize()
	item.state = state
	for key: String in actions:
		item.actions.append(content.get_definition(key) as InteractionAction)
	body.add_child(item)

# Skip to a time on the first working day.
func until(clock: String, day := 1) -> Error:
	return service.skip(day * NpcSchedule.DAY + NpcSchedule.clock(clock) - service.now())

func doing(id: String) -> String:
	return service.npcs[id].plan.get("activity", "")

func spot(id: String) -> String:
	return service.npcs[id].plan.get("spot", "")

func fact(id: String, entry: String) -> Variant:
	return service.npcs[id].facts.get(entry, {}).get("v")
