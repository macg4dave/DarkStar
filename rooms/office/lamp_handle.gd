class_name LampHandle
extends MoveHandle
## Pulls the shade of a DeskLamp by hand. The arm folds to suit and stops at solid things.

const SPEED := 1.2

var _offset := Vector3.ZERO
var _sliding := false
var _grip_x := 0.0
@onready var lamp := get_parent() as DeskLamp


func _ready() -> void:
	var item := get_node("../Interactable") as Interactable
	item.activity.connect(_activity)


func _activity(action: InteractionAction, phase: String, _time: float) -> void:
	if phase == "started":
		_sliding = action.id == &"slide_clamp"


func take(at: Vector3) -> void:
	_offset = lamp.shade() - at
	_grip_x = lamp.global_position.x - at.x


func follow(from: Vector3, ahead: Vector3, reach: float, delta: float) -> bool:
	if _sliding:
		var x := clampf(from.x + ahead.x * reach + _grip_x, -1.43, -0.75)
		var next := move_toward(lamp.global_position.x, x, SPEED * delta)
		var offset := Vector3.RIGHT * (next - lamp.global_position.x)
		if not offset.is_zero_approx() and lamp.fits(lamp.pose, offset):
			lamp.global_position += offset
			lamp.bend(lamp.pose)
			lamp.clamp_moved.emit()
		return true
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
