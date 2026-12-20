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
		# A wall can stop the lower rod while the wrist is still free to move.
		pose.y = lamp.pose.y
		if lamp.shade(pose).distance_to(now + step) < step.length() and _clear(pose):
			lamp.bend(pose)
			break
	return true


func let_go() -> void:
	lamp.keep()


## Sample the joint arc when the inverse solution changes rapidly near the post.
func _clear(pose: Vector3) -> bool:
	var change := pose - lamp.pose
	change.x = wrapf(change.x, -PI, PI)
	var steps := maxi(1, ceili(change.length() / 0.025))
	for i in steps:
		if not lamp.fits(lamp.pose + change * (float(i + 1) / steps)):
			return false
	return true
