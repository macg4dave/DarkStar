class_name OfficePlug
extends RigidBody3D
## E seats the connector in its own outlet. When released the plug falls and the
## exposed length of flex limits travel from the last fixed cable guide.

signal moved

const SLACK := 0.12
var socket: Transform3D
var guide: Vector3
var length: float
var _move: InteractionAction
var _item: Interactable


func _init() -> void:
	freeze = true
	mass = 0.065
	continuous_cd = true
	angular_damp = 2.0
	collision_layer = PropHandle.LOOSE
	collision_mask = PropHandle.FIXED | PropHandle.LOOSE


func attach(at: Vector3) -> void:
	_item = get_node("Interactable")
	_move = preload("res://gameplay/interaction/pick_up.tres").duplicate() as InteractionAction
	_move.when = {"on": false}
	_move.label = "Move plug"
	_item.actions.append(_move)
	var handle := PropHandle.new()
	handle.name = "Handle"
	add_child(handle)
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		# Baked bounce would stay at the socket when the plug drops.
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	socket = global_transform
	guide = at
	length = socket.origin.distance_to(guide) + SLACK
	set_notify_transform(true)


func connect_power(connected: bool) -> void:
	_item.drag_action = null if connected else _move
	if connected == freeze:
		return
	if connected:
		freeze = true
		global_transform = socket
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
	else:
		global_position = socket.origin + socket.basis.z * 0.035
		freeze = false
		sleeping = false
		linear_velocity = socket.basis.z * 0.2
		angular_velocity = socket.basis.x * 1.5


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
		moved.emit()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var delta := state.transform.origin - guide
	if delta.length_squared() <= length * length:
		return
	var out := delta.normalized()
	var pose := state.transform
	pose.origin = guide + out * length
	state.transform = pose
	state.linear_velocity -= out * maxf(0.0, state.linear_velocity.dot(out))
