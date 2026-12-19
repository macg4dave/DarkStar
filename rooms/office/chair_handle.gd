class_name ChairHandle
extends MoveHandle
## Pull the rolling base on the carpet, swivel the upper assembly around the gas lift.

var player: Player
var upper: Node3D
var back: CollisionShape3D
var seat: Camera3D
var offset: Vector3
var swivel := 0.0
var height := 0.0
var item: Interactable
var chair: RigidBody3D


func setup(body: RigidBody3D) -> void:
	chair = body
	item = OfficeControl.press(chair, "Office chair", "Sit")
	item.actions[0].feedback = "Move to stand"
	var roll := InteractionAction.new()
	roll.id = &"roll"
	roll.category = &"interaction"
	roll.mode = InteractionAction.Mode.MOVE
	roll.label = "Roll and swivel"
	item.actions.append(roll)
	var adjust := InteractionAction.new()
	adjust.id = &"adjust_height"
	adjust.category = &"interaction"
	adjust.label = "Adjust height"
	item.actions.append(adjust)
	item.changed.connect(_use)
	item.restored.connect(_restore)


func _use(action: InteractionAction, _decision: Dictionary) -> void:
	if action == item.actions[0]:
		chair.linear_velocity = Vector3.ZERO
		player.sit(seat)
	elif action.id == &"adjust_height":
		height = 0.065 if height == 0.0 else 0.0
		_apply()


func take(at: Vector3) -> void:
	offset = chair.global_position - at


func follow(from: Vector3, ahead: Vector3, reach: float, _delta: float) -> bool:
	var step := from + ahead * reach + offset - chair.global_position
	step.y = 0
	chair.linear_velocity = (step * 7).limit_length(1.15)
	return true


func turn(angle: float) -> void:
	var next := wrapf(swivel + angle, -PI, PI)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = back.shape
	query.transform = chair.global_transform * _back_pose(next)
	query.exclude = [chair.get_rid()]
	if chair.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
		swivel = next
		_apply()


func _back_pose(angle: float) -> Transform3D:
	var yaw := Basis(Vector3.UP, angle)
	return Transform3D(yaw, yaw * Vector3(0.23, 0.82 + height, 0))


func _apply() -> void:
	upper.rotation.y = swivel
	upper.position.y = height
	back.transform = _back_pose(swivel)
	(chair.get_node("Cushion") as Node3D).position.y = 0.47 + height
	seat.rotation.y = PI / 2 + swivel
	seat.position.y = 1.15 + height
	item.state.swivel = swivel
	item.state.height = height


func _restore() -> void:
	swivel = item.state.get("swivel", 0.0)
	height = item.state.get("height", 0.0)
	_apply()
