class_name LampHandle
extends MoveHandle
## Pulls the shade of a DeskLamp by hand. The arm folds to suit and stops at solid things.

const SPEED := 1.2

var _offset := Vector3.ZERO
@onready var lamp := get_parent() as DeskLamp


func take(at: Vector3) -> void:
	_offset = lamp.shade() - at


func follow(from: Vector3, ahead: Vector3, reach: float, delta: float) -> bool:
	var now := lamp.shade()
	var step := (from + ahead * reach + _offset - now).limit_length(SPEED * delta)
	# Slide along whatever is in the way.
	for way: Vector3 in [step, Vector3(step.x, 0, step.z), Vector3(0, step.y, 0)]:
		if way.length() < 0.0001:
			continue
		var pose := lamp.solve(now + way)
		if _clear(pose):
			lamp.bend(pose)
			break
	return true


func let_go() -> void:
	lamp.keep()


## Never let the lamp go further into something than it already is.
func _clear(pose: Vector3) -> bool:
	var space := lamp.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = DeskLamp.SHADE_RADIUS
	query.shape = ball
	query.collision_mask = PropHandle.FIXED
	query.transform.origin = lamp.shade(pose)
	if space.intersect_shape(query, 1):
		return false
	return _buried(lamp.elbow(pose)) <= _buried(lamp.elbow()) + 0.0001


## How far a point lies behind a surface, seen from above the post.
func _buried(point: Vector3) -> float:
	var from := lamp.global_position + Vector3.UP * 0.1
	var ray := PhysicsRayQueryParameters3D.create(from, point, PropHandle.FIXED)
	var hit := lamp.get_world_3d().direct_space_state.intersect_ray(ray)
	return point.distance_to(hit.position as Vector3) if hit else 0.0
