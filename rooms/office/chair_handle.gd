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
## The edge of the seat above the height lever.
var lever: TouchPart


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
	adjust.point = &"Lever"
	lever = TouchPart.add(item, adjust.point, _lever())
	item.actions.append(adjust)
	item.changed.connect(_use)
	item.restored.connect(_restore)


func _use(action: InteractionAction, _decision: Dictionary) -> void:
	if action == item.actions[0]:
		chair.linear_velocity = Vector3.ZERO
		player.sit(seat)
	elif action.id == &"adjust_height":
		var next := 0.065 if height == 0.0 else 0.0
		var travel := Vector3.UP * (next - height)
		if not _clear(back, back.transform, travel):
			return
		var cushion := chair.get_node("Cushion") as CollisionShape3D
		if not _clear(cushion, cushion.transform, travel):
			return
		height = next
		_apply()


func take(at: Vector3) -> void:
	offset = chair.global_position - at


func follow(from: Vector3, ahead: Vector3, reach: float, _delta: float) -> bool:
	var step := from + ahead * reach + offset - chair.global_position
	step.y = 0
	chair.linear_velocity = (step * 7).limit_length(1.15)
	return true


func turn(angle: float) -> void:
	# Check the intervening arc as well as the final orientation.
	var steps := maxi(1, ceili(absf(angle) / 0.04))
	for i in steps:
		var next := wrapf(swivel + angle / steps, -PI, PI)
		if not _clear(back, _back_pose(next)):
			break
		swivel = next
	_apply()


func _clear(part: CollisionShape3D, at: Transform3D, travel := Vector3.ZERO) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = part.shape
	query.transform = chair.global_transform * at
	query.exclude = [chair.get_rid()]
	var space := chair.get_world_3d().direct_space_state
	if not travel.is_zero_approx():
		query.motion = travel
		if space.cast_motion(query)[0] < 1.0:
			return false
		query.motion = Vector3.ZERO
		query.transform.origin += travel
	return space.intersect_shape(query, 1).is_empty()


func _back_pose(angle: float) -> Transform3D:
	var yaw := Basis(Vector3.UP, angle)
	return Transform3D(yaw, yaw * Vector3(0.23, 0.82 + height, 0))


func _lever() -> AABB:
	return AABB(Vector3(-0.2, 0.34 + height, 0.15), Vector3(0.28, 0.2, 0.1))


func _apply() -> void:
	lever.transform = Transform3D(Basis(Vector3.UP, swivel)) * Transform3D(Basis.IDENTITY,
			_lever().get_center())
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
