class_name ItemSlot
extends Node3D
## The place in a thing that holds one other item, such as the tape in a cassette player. It gives
## its owner the same three actions everywhere: put something in, take it out again at any time,
## and swap it for the item in hand. What is inside is saved with the room.
##
## Add it below the body of an Interactable, where the item lies, after setting the fields here.

## Something went in or came out by the player's doing. Not sent when a save is loaded.
signal filled(item: Interactable)
signal emptied(item: Interactable)
## What is inside is different now, for any reason.
signal changed

## Where the inventory says an item in a slot is. The state of the item also names the slot.
const LOCATION := "slot"

## Permanent name, kept in saves.
@export var id: String
## What goes in, for the prompt, such as a tape.
@export var noun := "item"
## The part of the owner to aim at. Empty is anywhere on it.
@export var part: StringName
## Only the part takes the item, not the whole thing. For big things.
@export var narrow := false
## Says whether an item goes in here.
var accepts: Callable
var owner_item: Interactable
var inventory: Inventory
var content: Interactable
## A copy of what is inside, because the item itself is put away.
var shown: Node3D
var _take: InteractionAction


func _ready() -> void:
	add_to_group(HeldUse.GROUP)
	add_to_group(ItemPair.GROUP)
	owner_item = get_node("../Interactable")
	owner_item.state.merge({"loaded": false})
	Inventory.add_carried(owner_item, &"slot_insert", "Choose a " + noun, {"loaded": false}, part)
	_take = Inventory.add_carried(owner_item, &"slot_take", "Take out " + noun, {"loaded": true},
			part)
	owner_item.changed.connect(_used)
	owner_item.restored.connect(_refresh)
	_find.call_deferred()


func _find() -> void:
	inventory = get_tree().get_first_node_in_group(Inventory.OWNER) as Inventory
	if inventory:
		inventory.slots[id] = self
		inventory.changed.connect(_refresh)
		_refresh()


func insert(item: Interactable) -> bool:
	if content or not accepts.call(item):
		return false
	item.state.spot = id
	inventory.move(item, LOCATION)
	filled.emit(item)
	return true


## Give the item back: into the hand, or into the inventory when the owner is carried there.
func take_out() -> void:
	var item := content
	if not item:
		return
	inventory.give(item, owner_item.state.get("location", "world") != "inventory")
	emptied.emit(item)


func swap(item: Interactable) -> void:
	take_out()
	insert(item)


func held_uses(held: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	var body := owner_item.get_parent() as CollisionObject3D
	if held == owner_item or not body.is_visible_in_tree() or not accepts.call(held):
		return found
	var words := "Insert " + held.title
	if content:
		words = "Swap for " + content.title
	var boxes := ItemShape.boxes(body)
	if narrow:
		var opening := body.get_node(String(part)) as TouchPart
		boxes = [opening.transform * opening.box()]
	found.append(HeldUse.make(words, body.global_transform, boxes, swap.bind(held)).named(
			owner_item.title, swap.bind(held)))
	return found


## Carried-to-carried slot insertion/swapping for the inventory and Examine Mode.
func item_pairs(item: Interactable) -> Array[ItemPair]:
	var found: Array[ItemPair] = []
	if (not is_instance_valid(owner_item) or item == owner_item
			or owner_item.state.get("location", "world") != "inventory"
			or not accepts.call(item)):
		return found
	var verb := "Swap into " if content else "Put in "
	found.append(ItemPair.make(verb + owner_item.title, owner_item, swap.bind(item), true,
			owner_item))
	return found


func _used(action: InteractionAction, _decision: Dictionary) -> void:
	if action == _take:
		take_out()
	elif action.id == &"slot_insert":
		var in_inv: bool = owner_item.state.get("location", "world") == "inventory"
		inventory.picker.choose(owner_item.title, inventory.matching().filter(accepts), "Insert",
				func(chosen: Interactable) -> void:
					insert(chosen)
					if in_inv:
						inventory.browse())


## Follow the saved state of the items.
func _refresh() -> void:
	var now := inventory.inside(id) if inventory else null
	owner_item.state.loaded = now != null
	if now == content:
		return
	content = now
	if shown:
		shown.queue_free()
		shown = null
	if content:
		_take.label = "Take out " + content.title
		_show()
	changed.emit()


func _show() -> void:
	shown = ItemPicture.shape_of(content.get_parent_node_3d())
	add_child(shown)
