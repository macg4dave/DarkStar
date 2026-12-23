class_name OfficeSave
extends Node

## Manual physical room snapshots. Guest disks retain their independent lifetime.

const Drives := preload("res://gameplay/computer/media_drives.gd")

const Store := preload("res://core/save_store.gd")
const World := preload("res://core/world_state.gd")
const SLOT := "office"
const MISMATCH := {"error": "This save does not match the office."}

@export var menu: SettingsMenu
@export var computer: DeskComputer
@export var lamp: DeskLamp
@export var player: Player
@export var electrics: Node3D
var campaign := "home_office"
var development := false
var printer: OfficePrinter
## How every item stood when the room opened, for saves made before it was added.
var starts: Dictionary[String, Dictionary] = {}
@onready var drives: Drives = $"../Drives"


func _ready() -> void:
	printer = electrics.get_node("Inkjet") as OfficePrinter
	var buttons := menu.get_node("%Resume").get_parent()
	for label: String in ["Save room", "Load room"]:
		var button := Button.new()
		button.text = label
		button.pressed.connect(_request.bind(label == "Save room"))
		buttons.add_child(button)
		buttons.move_child(button, buttons.get_child_count() - 2)
	# Later siblings add their items after this node is ready.
	_note_starts.call_deferred()


func _note_starts() -> void:
	for item in _items():
		starts[item.entity_id] = item.snapshot()


func _request(writing: bool) -> void:
	var result := save_room() if writing else load_room()
	if result.has("error"):
		menu.note.text = result.error
	else:
		menu.note.text = "Room saved" if writing else "Room loaded"


func _items() -> Array[Interactable]:
	var items: Array[Interactable] = []
	for item: Interactable in get_tree().get_nodes_in_group("interactable"):
		if not get_parent().is_ancestor_of(item):
			continue
		if computer.is_ancestor_of(item) and item != computer.monitor_item:
			continue
		items.append(item)
	return items


func create_store(name_id: String, disposable: bool) -> Store:
	var store := Store.new(name_id, disposable)
	store.world.component("pose", 1, World.valid_pose)
	store.world.component("interaction", 1, _valid_state)
	for item in _items():
		store.world.definitions[item.definition_id] = 1
	return store


static func _valid_state(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	for key: String in value:
		match key:
			"location":
				if value[key] not in ["world", "inventory", "drive", "storage", ItemSlot.LOCATION]:
					return false
			"open", "on", "disabled", "fresh", "output", "mounted", "released", "loaded":
				if not value[key] is bool:
					return false
			"origin", "contact":
				if not World.valid_pose([value[key], [0, 0, 0]]):
					return false
			"pose":
				if not World.valid_pose([value.pose, [0, 0, 0]]):
					return false
			"spot":
				if not World.valid(value.spot):
					return false
			"writing":
				if not value.writing is String or value.writing.length() > WritingSurface.LIMIT:
					return false
			"print":
				if not PrintedPage.valid(value.print):
					return false
			"words":
				if not value.words is String or value.words.length() > PrintedPage.WORDS:
					return false
			"op", "display":
				if not value[key] is String or value[key].length() > 12:
					return false
			"socket":
				if not World.valid(value.socket):
					return false
			"height", "swivel", "lhs", "count", "place", "station", "page", "wound", "paper":
				if not (value[key] is float or value[key] is int) or not is_finite(value[key]):
					return false
			_:
				return false
	return true


func _busy(items: Array[Interactable]) -> String:
	if drives.moving():
		return "Wait for the drive to finish."
	if computer.machine.is_on():
		return "Shut down the computer first. Room saves exclude its disk."
	if printer.working():
		return "The printer still has a page to print."
	for item in items:
		if item.busy:
			return "Finish the current interaction first."
		if item.get_parent() is OfficeCasement and item.get_parent().is_physics_processing():
			return "Wait for the window to stop."
		if item.get_parent() is OfficeDrawer and item.get_parent().is_physics_processing():
			return "Wait for the drawers to stop."
	return ""


func save_room(store: Store = null, slot := SLOT) -> Dictionary:
	var items := _items()
	var reason := _busy(items)
	if reason:
		return {"error": reason}
	lamp.keep()
	for page: WritingSurface in get_tree().get_nodes_in_group(WritingSurface.GROUP):
		if get_parent().is_ancestor_of(page):
			page.keep()
	if not store:
		store = create_store(campaign, development)
	for item in items:
		if store.world.records.has(item.entity_id) or not store.world.capture(item, SLOT):
			return {"error": "Cannot save " + item.entity_id}
	return store.save(slot)


func load_room(store: Store = null, generation := "") -> Dictionary:
	var items := _items()
	var reason := _busy(items)
	if reason:
		return {"error": reason}
	if not store:
		store = create_store(campaign, development)
	if generation.is_empty():
		var saves := store.list_saves(SLOT)
		if saves.is_empty():
			return {"error": "No saved room yet."}
		generation = saves[0].generation
	var result := store.restore(generation)
	if result.has("error"):
		return result
	var count := _sheets(store.world.records)
	if count < 0 or not _items_match(items, store.world.records):
		return MISMATCH
	player.stand()
	printer.set_sheet_count(count)
	for item in _items():
		if not _restore(item, store.world):
			return MISMATCH
	drives.refresh()
	return result


## Whether a save fits this room: every item as it is known, and no more than one thing in each
## drive and slot.
func _items_match(items: Array[Interactable], records: Dictionary) -> bool:
	for item in items:
		if item.get_parent() is LooseProp and item.get_parent() in printer.pages:
			continue
		if records.has(item.entity_id) and not _matches(item, records):
			return false
	var occupied: Array[String] = []
	for item: Interactable in drives.inventory.kinds:
		if not records.has(item.entity_id):
			continue
		var state: Dictionary = records[item.entity_id].parts.interaction.data
		if state.location == ItemSlot.LOCATION:
			if state.get("spot", "") == OfficePrinter.FEEDER_SPOT:
				continue
			var slot: ItemSlot = drives.inventory.slots.get(state.get("spot", ""))
			if not slot or not slot.accepts.call(item) or slot.id in occupied:
				return false
			occupied.append(slot.id)
		if state.location == "drive":
			var kind := drives.inventory.kinds[item]
			if kind not in drives.slots or kind in occupied:
				return false
			occupied.append(kind)
	return true


## How many sheets a save has in the room, or -1 when that cannot be right.
func _sheets(records: Dictionary) -> int:
	if not records.has(printer.feed.entity_id):
		return -1
	var paper: Dictionary = records[printer.feed.entity_id].parts.interaction.data
	var count := int(paper.get("count", -1))
	if count < 0 or count > OfficePrinter.MOST or count != paper.count:
		return -1
	for i in count:
		var row: Dictionary = records.get("office_sheet_%d" % i, {})
		if (
				row.get("definition") != "office_loose"
				or not row.parts.has_all(["interaction", "pose"])
		):
			return -1
	return count


func _restore(item: Interactable, world: World) -> bool:
	var body := item.get_parent_node_3d()
	# A synced tray defers its transform and leaves the contents unsupported on load.
	if body is OfficeDrawer:
		body.sync_to_physics = false
	var known := world.records.has(item.entity_id)
	var restored := world.restore(item) if known else item.restore(starts[item.entity_id])
	if body is OfficeDrawer:
		body.force_update_transform()
		body.sync_to_physics = true
	if restored and body is RigidBody3D:
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = true
		# Supply refresh can release a plug. Apply the saved free end after release.
		if known and body is OfficePlug and not body.freeze:
			world.restore(item)
	return restored


func _matches(item: Interactable, records: Dictionary) -> bool:
	var row: Dictionary = records.get(item.entity_id, {})
	if row.get("definition") != item.definition_id or row.get("removed", true):
		return false
	if not row.parts.has_all(["interaction", "pose"]):
		return false
	# An older save lacks what the item has learned to remember since.
	var state: Dictionary = row.parts.interaction.data
	state.merge(starts[item.entity_id].state.duplicate(true))
	return true
