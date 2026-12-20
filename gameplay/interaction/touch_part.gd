class_name TouchPart
extends Marker3D
## A part of a thing that does its own job when it is aimed at, such as a key or a lid. Actions
## whose point is the name of the part are offered there, before those of the whole thing.

## Metres outside the box that still count, so that small keys are not hard to hit.
const MARGIN := 0.004

## Size of the box around this point.
@export var size := Vector3.ONE * 0.05


## Add a part to an item. The box is measured from the body, or from another node that moves it.
static func add(item: Interactable, id: StringName, box: AABB, on: Node3D = null) -> TouchPart:
	var part := TouchPart.new()
	part.name = id
	part.size = box.size
	part.position = box.get_center()
	(on if on else item.get_parent_node_3d()).add_child(part)
	item.points.append(part)
	return part


## How far a place in the world is outside the box. Zero is inside.
func away(at: Vector3) -> float:
	var near := (to_local(at).abs() - size / 2).max(Vector3.ZERO)
	return near.length()


func box() -> AABB:
	return AABB(-size / 2, size)
