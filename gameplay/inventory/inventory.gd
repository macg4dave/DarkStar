class_name Inventory
extends Node
## Small things the player has put away. Each keeps its identity and is in one location at a time:
## the world, the inventory, a drive or a storage spot. The room snapshot saves that location.

signal changed

const Picker := preload("picker.gd")
const Bar := preload("bar.gd")
## Distances from the eyes tried when taking something out, in metres. Big things need the last.
const REACHES: Array[float] = [0.6, 0.45, 0.3, 0.9]
## And how far below the line of sight, for things too tall to hold at eye level.
const DROPS: Array[float] = [0.0, 0.35, 0.7, 1.0]
const OWNER := &"inventory"
## Tag of an action that also works from the inventory window while the item is carried.
const CARRIED := "carried"

@export var player: Player
var kinds: Dictionary[Interactable, String] = {}
var spots: Dictionary[String, StorageSpot] = {}
## Places inside things, by their permanent names.
var slots: Dictionary[String, ItemSlot] = {}
# Made on entering the tree. A room that is freed before that would leak them.
@onready var picker := Picker.new()
@onready var bar := Bar.new()
@onready var reader := BookReader.new()
@onready var inspector := ItemInspector.new()
## Action to run when the book reader closes (e.g. returning to the inventory or Examine Mode).
var _after_book: Callable
## Most recently carried item, pre-selected when opening the inventory.
var _last_added: Interactable
var _pictures: Dictionary[Interactable, ItemPicture] = {}


func _ready() -> void:
	add_to_group(HeldUse.GROUP)
	add_child(picker)
	picker.performed.connect(_perform)
	picker.inventory = self
	add_child(reader)
	reader.closed.connect(_put_book_down)
	add_child(inspector)
	inspector.inventory = self
	player.interactor.examined.connect(func(item: Interactable) -> void:
		if is_instance_valid(item) and not get_tree().paused:
			inspector.open(item, false)
	)
	bar.inventory = self
	bar.picker = picker
	bar.actor = player.interactor
	player.get_node("Hud").add_child(bar)
	for spot: StorageSpot in get_tree().get_nodes_in_group(&"storage_spot"):
		if get_parent().is_ancestor_of(spot):
			spots[spot.id] = spot
			spot.wanted.connect(_offer.bind(spot))
	for item: Interactable in get_tree().get_nodes_in_group(&"storable"):
		if get_parent().is_ancestor_of(item):
			_register(item, item.get_meta(&"kind"))
	add_to_group(OWNER)


## Let something made after the room opened, such as a printed page, be collected too.
static func offer(item: Interactable) -> void:
	var owner_of := item.get_tree().get_first_node_in_group(OWNER) as Inventory
	if owner_of and owner_of.get_parent().is_ancestor_of(item):
		owner_of._register(item, item.get_meta(&"kind"))


## Add an action that also works from the inventory window. It goes after Pick up, if any, and before
## Inspect. A part limits it to one part of the item.
static func add_carried(item: Interactable, id: StringName, label: String, when := {},
		part := &"") -> InteractionAction:
	var action := InteractionAction.make(id, label, when, part)
	action.tags = PackedStringArray([CARRIED])
	var place := mini(1, item.actions.size())
	while place < item.actions.size() and CARRIED in item.actions[place].tags:
		place += 1
	item.actions.insert(place, action)
	return action


func _forget(item: Interactable) -> void:
	for spot: StorageSpot in spots.values():
		spot.release(item)
	kinds.erase(item)
	if _pictures.has(item):
		_pictures[item].queue_free()
		_pictures.erase(item)


func _register(item: Interactable, kind: String) -> void:
	if kinds.has(item):
		return
	kinds[item] = kind
	item.state.location = "world"
	item.set_meta(&"layer", (item.get_parent() as RigidBody3D).collision_layer)
	item.tree_exiting.connect(_forget.bind(item))
	var store := InteractionAction.make(&"store", "Add to inventory")
	store.feedback = "Added to inventory"
	store.tags = PackedStringArray(["inventory"])
	item.actions.append(store)
	item.changed.connect(_used.bind(item))
	item.restored.connect(_sync.bind(item))
	(item.get_node("../Handle") as PropHandle).taken.connect(_taken.bind(item))


## The inventory and examine keys work whenever nothing else has the keyboard, and so do the
## numbers of the bar.
func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key.pressed or key.echo or get_tree().paused or not player.interactor.camera.current:
		return
	if event.is_action_pressed("inventory"):
		get_viewport().set_input_as_handled()
		browse()
		return
	if event.is_action_pressed("examine") and not player.interactor.captured:
		var target := player.interactor.in_hand()
		if not target:
			target = player.interactor.target
		if is_instance_valid(target):
			get_viewport().set_input_as_handled()
			inspector.open(target, false)
			return
	var index := key.physical_keycode - KEY_1
	if index < 0 or index >= Bar.SLOTS or _bound(event):
		return
	get_viewport().set_input_as_handled()
	if index < bar.items.size():
		pick(bar.items[index])


func _bound(event: InputEvent) -> bool:
	return GameSettings.ACTIONS.keys().any(func(action: StringName) -> bool:
		return event.is_action(action))


## Open the inventory window, optionally focusing a specific item.
func browse(focus: Interactable = null) -> void:
	var carried := matching()
	var wanted := focus if (focus and focus in carried) else _last_added
	picker.choose("", carried, "Hold", hand, wanted)


## A place of the bar was chosen. The item comes into the hand, or goes back when it is there.
func pick(item: Interactable) -> void:
	if player.interactor.in_hand() == item:
		player.interactor.store_held()
	elif item.state.location == "inventory":
		hand(item)


## The picture of an item. It shows what the item looked like when it was last put away.
func picture(item: Interactable) -> Texture2D:
	if not _pictures.has(item):
		_pictures[item] = ItemPicture.of(item)
		add_child(_pictures[item])
	return _pictures[item].get_texture()


func _perform(item: Interactable, action: InteractionAction) -> void:
	_after_book = browse if action.id == &"read" else Callable()
	item.commit(action, {})


## Open a book and optionally run a callback when it closes.
func open_book(item: Interactable, after := Callable()) -> void:
	_after_book = after
	reader.open(item, item.get_meta(&"text"))


func _put_book_down() -> void:
	if _after_book.is_valid():
		var next := _after_book
		_after_book = Callable()
		next.call()


## The ItemSlot owned by this item, if any.
func slot_of(item: Interactable) -> ItemSlot:
	for slot: ItemSlot in slots.values():
		if slot.owner_item == item:
			return slot
	return null


## Short human-readable status line for a carried or inspected item.
func status_of(item: Interactable) -> String:
	var slot := slot_of(item)
	if slot:
		if slot.content:
			var state := "Playing" if item.state.get("on", false) else "Loaded"
			return "%s  ·  %s" % [state, slot.content.title]
		return "Empty %s slot" % slot.noun
	if item.has_meta(&"text"):
		var page := int(item.state.get("page", 0))
		return "Book  ·  Page %d" % (page - 1) if page >= 2 else "Readable book"
	if item.has_meta(&"recording"):
		return "Audio cassette"
	return ""


## Re-render an item's inventory thumbnail (e.g. after writing on a carried notepad).
func refresh_picture(item: Interactable) -> void:
	if _pictures.has(item):
		_pictures[item].take()


## Open Examine Mode to write directly on a real 3D WritingSurface with a carried tool.
func open_writing(surface: WritingSurface, tool_item: Interactable) -> void:
	inspector.open_writing(surface, tool_item, true)


## Run the ItemPair connecting two carried items. Returns the item to focus if inventory stays open.
func combine(first: Interactable, second: Interactable) -> Interactable:
	var pair := ItemPair.between(get_tree(), first, second)
	if not pair:
		return null
	if not pair.keeps_open:
		picker.resume()
	pair.act.call()
	return pair.focus if pair.keeps_open else null


## Nearby world places within reach that accept this item directly from the inventory.
func world_uses(item: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return found
	var eyes := camera.global_position
	for use in HeldUse.gather(get_tree(), item):
		if use.direct.is_valid() and eyes.distance_to(use.middle()) < HeldUse.REACH:
			found.append(use)
	return found


func matching(kind := "", location := "inventory") -> Array[Interactable]:
	var result: Array[Interactable] = []
	for item: Interactable in kinds:
		if (kind.is_empty() or kinds[item] == kind) and item.state.location == location:
			result.append(item)
	result.sort_custom(func(a: Interactable, b: Interactable) -> bool:
		return a.title.naturalnocasecmp_to(b.title) < 0)
	return result


func move(item: Interactable, location: String) -> void:
	item.state.location = location
	if location == "inventory":
		_last_added = item
		if _pictures.has(item):
			_pictures[item].take()
	_sync(item)


## Put an item in a place of a storage spot. Returns false when it does not fit or is taken.
func put(item: Interactable, spot: StorageSpot, place: int) -> bool:
	if spot.held.has(place) or not spot.fits(item, place):
		return false
	item.state.merge({"spot": spot.id, "place": place}, true)
	move(item, "storage")
	return true


## The item in a slot, if any.
func inside(slot: String) -> Interactable:
	for item in kinds:
		if item.state.location == ItemSlot.LOCATION and item.state.get("spot") == slot:
			return item
	return null


## Give the player an item that comes out of something. It goes into the hand when that is free and
## there is room, and otherwise stays in the inventory.
func give(item: Interactable, to_hand := true) -> void:
	move(item, "inventory")
	if to_hand:
		# The action that gave it back has to end first.
		_hand_over.call_deferred(item)


func _hand_over(item: Interactable) -> void:
	if item.state.location == "inventory" and not player.interactor.active and _hold_out(item):
		player.interactor.hold(item)


## Hold an item out in front of the player and let it drop. Returns false when nothing is free.
func take_out(item: Interactable) -> bool:
	if _hold_out(item):
		return true
	player.interactor.tell("No room to take it out here")
	return false


func _hold_out(item: Interactable) -> bool:
	var camera := player.interactor.camera
	var body := item.get_parent() as RigidBody3D
	var space := body.get_world_3d().direct_space_state
	var turned := Basis(Vector3.UP, camera.global_rotation.y)
	var box := ItemShape.join(ItemShape.boxes(body))
	for drop in DROPS:
		for reach in REACHES:
			var middle := camera.global_position - camera.global_basis.z * reach
			middle.y -= drop
			# Never on the far side of a wall.
			var way := PhysicsRayQueryParameters3D.create(camera.global_position, middle,
					PropHandle.FIXED, [player.get_rid()])
			var pose := Transform3D(turned, middle - turned * box.get_center())
			if space.intersect_ray(way).is_empty() and ItemShape.clear(body, pose):
				body.global_transform = pose
				body.linear_velocity = Vector3.ZERO
				body.angular_velocity = Vector3.ZERO
				PhysicsServer3D.body_set_state(body.get_rid(),
						PhysicsServer3D.BODY_STATE_TRANSFORM, pose)
				move(item, "world")
				return true
	return false


## Take something out and keep it in the hand. What was there goes back to the inventory.
func hand(item: Interactable) -> void:
	player.interactor.store_held()
	# It keeps its number on the bar while it is in the hand.
	bar.expect(item)
	if take_out(item):
		player.interactor.hold(item)


## The empty places of the storage spots that the item in hand fits.
func held_uses(item: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	if not kinds.has(item):
		return found
	for spot: StorageSpot in spots.values():
		if spot.opened.is_valid() and not spot.opened.call():
			continue
		for place in spot.places.size():
			if spot.held.has(place) or not spot.fits(item, place):
				continue
			var size := spot.sizes[place]
			var base := spot.places[place] - Vector3(size.x, 0, size.z) / 2
			var boxes: Array[AABB] = [AABB(base, size)]
			found.append(HeldUse.make("Put away", spot.global_transform, boxes,
					_put_aimed.bind(item, spot, place)).named(spot.title))
	return found


func _put_aimed(item: Interactable, spot: StorageSpot, place: int) -> void:
	if item.state.location == "world":
		put(item, spot, place)


func _offer(spot: StorageSpot) -> void:
	var items := matching().filter(func(item: Interactable) -> bool: return spot.vacancy(item) >= 0)
	picker.choose(spot.title, items, "Put away", func(item: Interactable) -> void:
		put(item, spot, spot.vacancy(item)))


func _used(action: InteractionAction, _decision: Dictionary, item: Interactable) -> void:
	if action.id == &"read":
		reader.open(item, item.get_meta(&"text"))
	elif action.id == &"store":
		if item.state.location in ["world", "storage"]:
			move(item, "inventory")
	elif action.mode == InteractionAction.Mode.MOVE:
		if player.interactor.pointer.over_bar():
			move(item, "inventory")
			return
		for spot: StorageSpot in spots.values():
			var place := spot.beneath(item)
			if place >= 0:
				put(item, spot, place)
				return


func _taken(_at: Vector3, item: Interactable) -> void:
	if item.state.location == "storage":
		move(item, "world")


func _sync(item: Interactable) -> void:
	for spot: StorageSpot in spots.values():
		spot.release(item)
	var body := item.get_parent() as RigidBody3D
	if item.state.location == "storage":
		var spot: StorageSpot = spots.get(item.state.get("spot", ""))
		if not spot or not spot.hold(item, int(item.state.get("place", -1))):
			item.state.location = "world"
	var stored: bool = item.state.location == "storage"
	if not stored:
		item.state.erase("place")
		if item.state.location != ItemSlot.LOCATION:
			item.state.erase("spot")
	var loose: bool = item.state.location == "world"
	body.visible = loose or stored
	body.freeze_mode = (
			RigidBody3D.FREEZE_MODE_KINEMATIC if stored else RigidBody3D.FREEZE_MODE_STATIC)
	body.freeze = not loose or (body.has_method("hung") and body.hung())
	body.collision_layer = item.get_meta(&"layer") if loose or stored else 0
	body.collision_mask = (PropHandle.FIXED | PropHandle.LOOSE) if loose else 0
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	changed.emit()
