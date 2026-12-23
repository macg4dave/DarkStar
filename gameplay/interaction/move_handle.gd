class_name MoveHandle
extends Node
## How a body answers to being moved by hand. Add one named Handle beside its Interactable and
## give the item a MOVE action. The Interactor calls take, then follow on each tick, then let_go.

## Whether the turn key does anything.
@export var turns := true
## The player is aiming at a place this fits. Hold it beside the line of sight, so that the place
## stays in view.
var aside := false
## World point of a compatible target slot magnetically pulling this item, or Vector3.INF.
var magnet := Vector3.INF


## Begin at the world point that was grabbed.
func take(_at: Vector3) -> void:
	pass


## Move towards the line of sight from the eyes. Reach is the distance wanted along it.
## Returns false when the item can no longer be held.
func follow(_from: Vector3, _ahead: Vector3, _reach: float, _delta: float) -> bool:
	return true


## Turn by an angle in radians.
func turn(_angle: float) -> void:
	pass


func let_go() -> void:
	pass
