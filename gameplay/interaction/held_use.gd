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
## Magnetic capture radius (metres) around a compatible insertion/attachment spot.
const MAGNET_RADIUS := 0.22
## Maximum distance (metres) from the pointer ray before the magnet releases cleanly.
const MAGNET_RAY := 0.24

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


## Nearest compatible insertion/attachment place within magnetic capture range of the held item
## or pointer ray, ignoring writing surfaces and keep-in-hand actions (such as opening a shut tray).
static func nearby(uses: Array[HeldUse], item_pos: Vector3, camera: Camera3D, ahead: Vector3,
		mask: int, ignored: Array[RID]) -> HeldUse:
	var from := camera.global_position
	var best: HeldUse
	var best_score := INF
	for use in uses:
		if use.keeps or use.draw.is_valid():
			continue
		var center := use.middle()
		var eye_dist := from.distance_to(center)
		if eye_dist > REACH:
			continue
		var along := (center - from).dot(ahead)
		if along <= 0.0:
			continue
		var ray_dist := center.distance_to(from + ahead * along)
		if ray_dist > MAGNET_RAY:
			continue
		var item_dist := item_pos.distance_to(center)
		if item_dist > MAGNET_RADIUS and ray_dist > MAGNET_RADIUS * 0.65:
			continue
		var score := ray_dist + item_dist * 0.5
		if score < best_score:
			var ray := PhysicsRayQueryParameters3D.create(from, center, mask, ignored)
			var hit := camera.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit and from.distance_to(hit.position) < eye_dist - VEIL:
				continue
			best_score = score
			best = use
	return best
