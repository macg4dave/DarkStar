class_name HeldUse
extends RefCounted
## One thing the player can do with the item in hand, such as putting a plug in an outlet. A node
## offers these by joining the group held_uses and giving a method held_uses(item) that returns
## an Array[HeldUse]. The Interactor does the one that is aimed at. The highlight frames them all.

const GROUP := &"held_uses"
## Metres from the eyes.
const REACH := 2.5
## How far behind the first surface in the way a place may lie and still be seen.
const VEIL := 0.01

## What the prompt says.
var label: String
var at: Transform3D
## Where to aim, measured from at.
var boxes: Array[AABB]
var act: Callable
## Plain name of the place, shown beside it, such as Floppy drive.
var place := ""
## Does it at once from the inventory window, for places where no aiming is needed.
var direct: Callable
## The item stays in the hand, as when the way has to be opened first.
var keeps := false
## For things done by holding the use key or button, such as writing. Called on each tick that
## this is aimed at, with the eyes, the line of sight and whether the key is down.
var draw: Callable


static func make(words: String, place: Transform3D, where: Array[AABB], then: Callable) -> HeldUse:
	var use := HeldUse.new()
	use.label = words
	use.at = place
	use.boxes = where
	use.act = then
	return use


## Say what the place is called, and how to use it straight from the inventory.
func named(title: String, at_once := Callable()) -> HeldUse:
	place = title
	direct = at_once
	return self


## Middle of the place in the room.
func middle() -> Vector3:
	return at * boxes[0].get_center()


## The highest point of the place, above its middle, for its name.
func top() -> Vector3:
	var box := at * boxes[0]
	return box.get_center() + Vector3.UP * box.size.y / 2


## The names of all places an item can be used now, each once.
static func places(uses: Array[HeldUse]) -> PackedStringArray:
	var found := PackedStringArray()
	for use in uses:
		if use.place and use.place not in found:
			found.append(use.place)
	return found


static func gather(tree: SceneTree, item: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	for node in tree.get_nodes_in_group(GROUP):
		found.append_array(node.held_uses(item))
	return found


## The collision boxes of a body that are in use now.
static func boxes_of(body: CollisionObject3D) -> Array[AABB]:
	var found: Array[AABB] = []
	for shape: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
		if shape.shape and not shape.disabled:
			found.append(shape.transform * shape.shape.get_debug_mesh().get_aabb())
	return found


## Metres along a line of sight to this place, or infinity when the line misses it.
func depth(from: Vector3, ahead: Vector3) -> float:
	var back := at.affine_inverse()
	var nearest := INF
	for box in boxes:
		var hit: Variant = box.intersects_ray(back * from, back.basis * ahead)
		if hit != null:
			nearest = minf(nearest, from.distance_to(at * (hit as Vector3)))
	return nearest


## The nearest place on the line of sight that nothing hides.
static func aimed(uses: Array[HeldUse], camera: Camera3D, ahead: Vector3, mask: int,
		ignored: Array[RID]) -> HeldUse:
	var from := camera.global_position
	var best: HeldUse
	var nearest := REACH
	for use in uses:
		var away := use.depth(from, ahead)
		if away < nearest:
			nearest = away
			best = use
	if not best:
		return null
	var ray := PhysicsRayQueryParameters3D.create(from, from + ahead * nearest, mask, ignored)
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit and from.distance_to(hit.position) < nearest - VEIL:
		return null
	return best
