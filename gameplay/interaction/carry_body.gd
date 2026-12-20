class_name CarryBody
extends CharacterBody3D

@export var socket_group: StringName
@export var snap_radius := 0.25
var falling := 0.0


func _ready() -> void:
	var item := get_node("Interactable") as Interactable
	item.activity.connect(_activity)
	set_physics_process(false)


func _activity(action: InteractionAction, phase: String, _elapsed: float) -> void:
	if action.mode != InteractionAction.Mode.MOVE or phase == "updated":
		return
	falling = 0
	set_physics_process(phase != "started")
	if phase != "completed" or socket_group.is_empty():
		return
	var nearest: Marker3D
	var gap := snap_radius
	for socket: Marker3D in get_tree().get_nodes_in_group(socket_group):
		var offset := socket.global_position - global_position
		if offset.length() < gap and not test_move(global_transform, offset):
			gap = offset.length()
			nearest = socket
	if nearest:
		global_position = nearest.global_position
		set_physics_process(false)


func _physics_process(delta: float) -> void:
	falling = minf(falling + get_gravity().length() * delta, 8)
	if move_and_collide(Vector3.DOWN * falling * delta):
		set_physics_process(false)
