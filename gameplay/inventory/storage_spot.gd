class_name StorageSpot
extends Node3D
## Places in a drawer, tray or shelf that hold small things still. What it holds moves with it.

## The player asked to put something from the inventory in here.
signal wanted

## How far from the middle of a place a thing may be let go and still go in.
const NEAR := 0.12

## Permanent name, kept in saves.
@export var id: String
@export var title: String
## Middle of the floor of each place.
@export var places: Array[Vector3]
## Room in each place.
@export var sizes: Array[Vector3]
## The moving body around the places, which must not be stopped by its own contents.
@export var carrier: PhysicsBody3D
## Says whether a hand can get in, for a spot that can be shut.
var opened: Callable
var held: Dictionary[int, Interactable] = {}


func _ready() -> void:
	add_to_group(&"storage_spot")
	set_notify_transform(true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		for place in held:
			_seat(held[place], place)


func fits(item: Interactable, place: int) -> bool:
	if place < 0 or place >= places.size():
		return false
	var size := _bounds(item).size
	var space := sizes[place]
	return size.y <= space.y and (_lies(size, space) or _lies(Vector3(size.z, 0, size.x), space))


## The first empty place that takes the item, or -1.
func vacancy(item: Interactable) -> int:
	for place in places.size():
		if not held.has(place) and fits(item, place):
			return place
	return -1


## The empty place an item was let go over, or -1.
func beneath(item: Interactable) -> int:
	var middle := item.get_parent_node_3d().global_transform * _bounds(item).get_center()
	var best := -1
	var least := NEAR
	for place in places.size():
		var away := to_global(places[place]).distance_to(middle)
		if away < least and not held.has(place) and fits(item, place):
			least = away
			best = place
	return best


func hold(item: Interactable, place: int) -> bool:
	if held.has(place) or not fits(item, place):
		return false
	held[place] = item
	if carrier:
		carrier.add_collision_exception_with(item.get_parent())
	_seat(item, place)
	return true


func release(item: Interactable) -> void:
	var place: Variant = held.find_key(item)
	if place == null:
		return
	held.erase(place)
	if carrier:
		carrier.remove_collision_exception_with(item.get_parent())


func _seat(item: Interactable, place: int) -> void:
	var box := _bounds(item)
	var turned := Basis.IDENTITY
	if not _lies(box.size, sizes[place]):
		turned = Basis(Vector3.UP, PI / 2)
	var base := box.get_center()
	base.y = box.position.y
	var pose := Transform3D(turned, places[place] - turned * base)
	item.get_parent_node_3d().global_transform = global_transform * pose


static func _lies(size: Vector3, space: Vector3) -> bool:
	return size.x <= space.x and size.z <= space.z


static func _bounds(item: Interactable) -> AABB:
	var box := AABB()
	for node: CollisionShape3D in item.get_parent().find_children(
			"*", "CollisionShape3D", false, false):
		var part := node.transform * node.shape.get_debug_mesh().get_aabb()
		box = box.merge(part) if box.has_surface() else part
	return box


## Ask for something from the inventory to be put in here.
func ask() -> void:
	wanted.emit()
