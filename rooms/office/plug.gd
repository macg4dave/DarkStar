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
## Speed of a plug pulled from its outlet, in metres a second. Slower ones fell behind the printer.
const PULL := 0.5
## Where to aim at an outlet, measured from the seated plug.
const FACE := AABB(Vector3(-0.035, -0.035, -0.02), Vector3(0.07, 0.07, 0.04))
var socket: Transform3D
var guide: Vector3
var length: float
var board: OfficeSockets
## Outlets it cannot use, such as those an extension lead feeds itself.
var refused: Array[String] = []
var _home: String
var _move: InteractionAction
var _item: Interactable
## Where it was when its lead was last drawn.
var _drawn: Transform3D


func _init() -> void:
	freeze = true
	mass = 0.065
	continuous_cd = true
	angular_damp = 2.0
	collision_layer = PropHandle.LOOSE
	collision_mask = PropHandle.FIXED | PropHandle.LOOSE


func attach(at: Vector3, spare := SLACK) -> void:
	add_to_group(HeldUse.GROUP)
	_item = get_node("Interactable")
	_move = preload("res://gameplay/interaction/pick_up.tres").duplicate() as InteractionAction
	_move.when = {"on": false}
	_move.label = "Move plug"
	_item.actions.append(_move)
	var handle := PropHandle.new()
	handle.name = "Handle"
	add_child(handle)
	Finish.unbaked(self)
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


## Every free outlet in reach of the lead, while this plug is in the hand.
func held_uses(item: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	if item != _item:
		return found
	var boxes: Array[AABB] = [FACE]
	if not board:
		found.append(HeldUse.make("Plug in", socket, boxes, _plug_into.bind("")).named("Socket"))
		return found
	for id in board.frames:
		if board.can_take(id, self):
			found.append(HeldUse.make("Plug in", board.frames[id], boxes,
					_plug_into.bind(id)).named("Outlet"))
	return found


func _plug_into(id: String) -> void:
	if board and not board.can_take(id, self):
		return
	if seated():
		if not board or outlet() == id:
			return
		_item.state.on = false
	if board:
		_item.state.socket = id
	for action in _item.available(&""):
		if action.id == &"plug_in":
			_item.commit(action, {})
			return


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
		linear_velocity = socket.basis.z * PULL
		angular_velocity = socket.basis.x * 1.5


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree():
		_report_move()


## The engine sends no notice when the physics moves a body, as it does for a plug in hand.
func _process(_delta: float) -> void:
	if global_transform != _drawn:
		_report_move()


func _report_move() -> void:
	_drawn = global_transform
	moved.emit()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var pose := state.transform
	var moved_pose := false
	var delta := pose.origin - guide
	if delta.length_squared() > length * length:
		var out := delta.normalized()
		pose.origin = guide + out * length
		state.linear_velocity -= out * maxf(0.0, state.linear_velocity.dot(out))
		moved_pose = true
	if pose.origin.y < 0.015:
		pose.origin.y = 0.015
		if state.linear_velocity.y < 0.0:
			state.linear_velocity.y = 0.0
		moved_pose = true
	if moved_pose:
		state.transform = pose
