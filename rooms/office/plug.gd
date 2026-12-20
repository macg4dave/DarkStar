class_name OfficePlug
extends RigidBody3D
## Seats in any free outlet its lead can reach: drag it there, or click to use the last one. When
## released the plug falls and the exposed length of flex limits travel from the last cable guide.

signal moved

const SLACK := 0.12
## Spare flex of mains leads, enough for the outlets nearby.
const SPARE := 0.45
## How near an outlet a dragged plug must be let go to go in.
const SNAP := 0.08
var socket: Transform3D
var guide: Vector3
var length: float
var board: OfficeSockets
## Outlets it cannot use, such as those an extension lead feeds itself.
var refused: Array[String] = []
var _home: String
var _move: InteractionAction
var _item: Interactable


func _init() -> void:
	freeze = true
	mass = 0.065
	continuous_cd = true
	angular_damp = 2.0
	collision_layer = PropHandle.LOOSE
	collision_mask = PropHandle.FIXED | PropHandle.LOOSE


func attach(at: Vector3, spare := SLACK) -> void:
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
	length = socket.origin.distance_to(guide) + spare
	set_notify_transform(true)


## Start in an outlet of the board. Call before anything that reads the power listens to the item.
func join(sockets: OfficeSockets, id: String) -> void:
	board = sockets
	_home = id
	_item.state.socket = id
	board.plugs.append(self)
	_item.changed.connect(_choose)


func seated() -> bool:
	return _item.state.on


func outlet() -> String:
	return _item.state.get("socket", _home)


func reaches(at: Vector3) -> bool:
	return at.distance_to(guide) <= length


## Flex to draw. The rest of a seated lead stays out of sight behind its guide.
func shown_length() -> float:
	return minf(length, global_position.distance_to(guide) + SLACK) if freeze else length


func _choose(action: InteractionAction, _decision: Dictionary) -> void:
	if action == _move:
		var near := board.nearest(self, global_position, SNAP)
		if near:
			_item.state.merge({"on": true, "socket": near}, true)
	elif seated() and not board.can_take(outlet(), self):
		var other := board.nearest(self, global_position)
		_item.state.merge({"on": not other.is_empty(), "socket": other if other else outlet()}, true)


func pull_out() -> void:
	_item.state.on = false
	connect_power(false)


func connect_power(connected: bool) -> void:
	_item.drag_action = null if connected else _move
	if connected and board:
		socket = board.frames.get(outlet(), board.frames[_home])
	if connected:
		freeze = true
		if not global_transform.is_equal_approx(socket):
			global_transform = socket
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
	elif freeze:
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
