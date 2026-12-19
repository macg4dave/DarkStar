class_name Player
extends CharacterBody3D
## First-person walking, looking and crouching at an indoor pace.

const STAND := 1.75
const CROUCH := 1.0
## Eyes sit this far below the top of the body.
const BROW := 0.13

@export var speed := 1.6
@export var crouch_speed := 0.8
@export var acceleration := 10.0
@export var sensitivity := 0.002
@onready var eyes: Camera3D = $Eyes
@onready var collider: CollisionShape3D = $Shape
@onready var capsule: CapsuleShape3D = collider.shape
var height := STAND

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interaction_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotation.y -= event.relative.x * sensitivity
		eyes.rotation.x = clampf(eyes.rotation.x - event.relative.y * sensitivity, -1.5, 1.5)

func _physics_process(delta: float) -> void:
	var typing := get_viewport().gui_get_focus_owner() != null
	stoop(Input.is_action_pressed("crouch") and not typing, delta)
	var wish := Vector2.ZERO if typing else Input.get_vector("walk_left", "walk_right", "walk_forward", "walk_back")
	var pace := crouch_speed if height < STAND - 0.1 else speed
	var goal := basis * Vector3(wish.x, 0, wish.y) * pace
	var flat := Vector3(velocity.x, 0, velocity.z).move_toward(goal, acceleration * delta)
	var fall := 0.0 if is_on_floor() else velocity.y + get_gravity().y * delta
	velocity = Vector3(flat.x, fall, flat.z)
	move_and_slide()

## Ease towards the wanted height, staying low while something is overhead.
func stoop(low: bool, delta: float) -> void:
	var next := move_toward(height, CROUCH if low else STAND, 3.0 * delta)
	if next > height and test_move(global_transform, Vector3.UP * (next - height)):
		return
	height = next
	capsule.height = height
	collider.position.y = height / 2
	eyes.position.y = height - BROW
