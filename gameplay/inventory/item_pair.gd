class_name ItemPair
extends RefCounted
## One way two carried items can be used together inside the inventory or Examine Mode.
## Mirrors HeldUse for carried-to-carried interactions: any node joins ItemPair.GROUP and
## implements item_pairs(item: Interactable) -> Array[ItemPair]. Inventory, grid highlights,
## drag-and-drop combining, detail actions, and Examine Mode all discover pairs automatically.

const GROUP := &"item_pairs"

## Plain action verb for buttons, such as "Put in Cassette player" or "Write on Notepad".
var label: String
## The other carried item this pairs with.
var partner: Interactable
## Runs the interaction when clicked or dropped onto the partner card.
var act: Callable
## Item to select in the inventory afterward when keeps_open is true.
var focus: Interactable
## True to stay in the inventory and refresh in place; false when act opens its own screen.
var keeps_open := true


static func make(words: String, other: Interactable, then: Callable, stay_open := true,
		select_after: Interactable = null) -> ItemPair:
	var pair := ItemPair.new()
	pair.label = words
	pair.partner = other
	pair.act = then
	pair.keeps_open = stay_open
	pair.focus = select_after if select_after else other
	return pair


## All carried pairs offered for an item.
static func gather(tree: SceneTree, item: Interactable) -> Array[ItemPair]:
	var found: Array[ItemPair] = []
	for node in tree.get_nodes_in_group(GROUP):
		found.append_array(node.item_pairs(item))
	return found


## First pair connecting two carried items, checked in either order so drag-and-drop works both ways.
static func between(tree: SceneTree, first: Interactable, second: Interactable) -> ItemPair:
	if not is_instance_valid(first) or not is_instance_valid(second) or first == second:
		return null
	for pair in gather(tree, first):
		if pair.partner == second:
			return pair
	for pair in gather(tree, second):
		if pair.partner == first:
			return pair
	return null
