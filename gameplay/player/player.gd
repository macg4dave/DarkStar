class_name Player
extends CharacterBody3D
## First-person walking, looking and crouching at an indoor pace.

const STAND := 1.75
const CROUCH := 1.0
## Eyes sit this far below the top of the body.
const BROW := 0.13
## Seconds to lean in to something, or back.
const LEAN := 0.45
## Minimum field of view when zoomed in during Free pointer mode.
const ZOOM_MIN := 24.0
## Degrees per scroll-wheel notch when zooming in Free pointer mode.
const ZOOM_STEP := 6.0
## Smoothing rate for Free pointer camera zoom.
const ZOOM_SPEED := 12.0
## Fraction of viewport width/height along each border that pans the camera in Free pointer mode.
const EDGE_MARGIN := 0.08
## Maximum angular speed (rad/s) for Free pointer edge panning.
const EDGE_YAW := 0.85
const EDGE_PITCH := 0.6

@export var speed := 1.6
@export var crouch_speed := 0.8
@export var acceleration := 10.0
@export var sensitivity := 0.002
@export var invert := false
@onready var eyes: Camera3D = $Eyes
@onready var collider: CollisionShape3D = $Shape
@onready var capsule: CapsuleShape3D = collider.shape
@onready var interactor: Interactor = $Eyes/Interactor
var height := STAND
## One press of the crouch key goes down and the next one stands up again.
var crouched := false
var _place: Camera3D
var _rest: Transform3D
var _rest_fov := 0.0
var _zoom_fov := 0.0
var _aim: Vector3
var _leaning := 0.0
var _seated := false
var _standing_view: Transform3D


func _ready() -> void:
	_rest_fov = eyes.fov
	interactor.probe.exclude = [get_rid()]
	var prompt := preload("res://ui/interaction_prompt.gd").new()
	prompt.player = interactor
	($Hud as CanvasLayer).add_child(prompt)
	var highlight := InteractionHighlight.new()
	highlight.actor = interactor
	add_child(highlight)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif (
			event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			and not _place
	):
		# Window pixels, so the size of the window does not change the speed.
		var turn: Vector2 = event.screen_relative * sensitivity
		_turn(turn.x, -turn.y if invert else turn.y)


func _turn(yaw: float, pitch: float) -> void:
	if _seated:
		eyes.rotation.y -= yaw
	else:
		rotation.y -= yaw
	eyes.rotation.x = clampf(eyes.rotation.x - pitch, -1.5, 1.5)


func _process(delta: float) -> void:
	if not _place:
		_pointer_camera(delta)
		return
	var wanted := float(interactor.captured)
	_leaning = move_toward(_leaning, wanted, delta / LEAN)
	var along := smoothstep(0.0, 1.0, _leaning)
	var from := global_transform * _rest
	var to := _place.global_transform
	# Keep looking at the thing while moving, so that it stays the target.
	var spot := from.origin.lerp(to.origin, along)
	var aim := _aim.lerp(to.origin - to.basis.z * 0.35, along)
	eyes.global_transform = Transform3D(Basis.looking_at(aim - spot), spot)
	eyes.fov = lerpf(_rest_fov, _place.fov, along)
	if not _leaning and not wanted:
		eyes.transform = _rest
		_place = null


## Zoom with the scroll wheel, rotate on right-click drag, and slowly pan at the viewport edges
## while in Free pointer mode.
func _pointer_camera(delta: float) -> void:
	var pointer := interactor.pointer
	var steps := pointer.consume_zoom()
	var drag := pointer.consume_look()
	if pointer.on and not interactor.captured:
		if steps != 0:
			var base := _zoom_fov if _zoom_fov > 0.0 else _rest_fov
			_zoom_fov = clampf(base + steps * ZOOM_STEP, ZOOM_MIN, _rest_fov)
		if drag != Vector2.ZERO:
			var turn := drag * sensitivity
			_turn(turn.x, -turn.y if invert else turn.y)
		elif get_viewport().gui_get_focus_owner() == null and not pointer.looking and (
				not pointer.over_bar() or interactor.active != null
		):
			var pan := _edge_pan(pointer.at, get_viewport().get_visible_rect().size)
			if pan != Vector2.ZERO:
				_turn(pan.x * EDGE_YAW * delta, pan.y * EDGE_PITCH * delta)
	else:
		_zoom_fov = 0.0
	var goal_fov := _zoom_fov if _zoom_fov > 0.0 else _rest_fov
	if goal_fov > 0.0 and not is_equal_approx(eyes.fov, goal_fov):
		eyes.fov = lerpf(eyes.fov, goal_fov, minf(1.0, delta * ZOOM_SPEED))


## Normalized [-1, 1] edge-pan vector when the pointer enters the outer viewport margin.
func _edge_pan(at: Vector2, view: Vector2) -> Vector2:
	if view.x <= 0.0 or view.y <= 0.0:
		return Vector2.ZERO
	var mx := view.x * EDGE_MARGIN
	var my := view.y * EDGE_MARGIN
	var px := 0.0
	if at.x < mx:
		px = -(mx - at.x) / mx
	elif at.x > view.x - mx:
		px = (at.x - (view.x - mx)) / mx
	var py := 0.0
	if at.y < my:
		py = -(my - at.y) / my
	elif at.y > view.y - my:
		py = (at.y - (view.y - my)) / my
	px = clampf(px, -1.0, 1.0)
	py = clampf(py, -1.0, 1.0)
	return Vector2(px * (0.35 + 0.65 * absf(px)), py * (0.35 + 0.65 * absf(py)))


## Lean in to a place while an item is in use. The player leans back when the use ends.
func lean(place: Camera3D) -> void:
	_zoom_fov = 0.0
	if not _place:
		_rest = eyes.transform
		if _rest_fov <= 0.0:
			_rest_fov = eyes.fov
		_aim = interactor.probe.hit_position
		if interactor.gripped:
			# Picked with the pointer, perhaps off to one side, so start from the present view.
			var reach := eyes.global_position.distance_to(_aim)
			_aim = eyes.global_position - eyes.global_basis.z * reach
	_place = place


## Keep the standing capsule at the approach point while the eyes are at the seat.
func sit(view: Camera3D) -> void:
	if _seated or _place:
		return
	_standing_view = eyes.transform
	eyes.global_transform = view.global_transform
	velocity = Vector3.ZERO
	_seated = true


func stand() -> void:
	if _seated:
		eyes.transform = _standing_view
		_seated = false


## Change the normal field of view, also while leaning in.
func set_fov(degrees: float) -> void:
	_rest_fov = degrees
	if _zoom_fov > 0.0:
		_zoom_fov = clampf(_zoom_fov, ZOOM_MIN, _rest_fov)
	elif not _place:
		eyes.fov = degrees


func _physics_process(delta: float) -> void:
	if _place:
		velocity = Vector3.ZERO
		return
	# The press that leaves the chair does not also crouch.
	var rising := _seated
	if _seated:
		var walk := Input.get_vector("walk_left", "walk_right", "walk_forward", "walk_back")
		if walk.is_zero_approx() and not Input.is_action_just_pressed("crouch"):
			return
		stand()
	var typing := get_viewport().gui_get_focus_owner() != null
	if not (typing or rising) and Input.is_action_just_pressed("crouch"):
		crouched = not crouched
	stoop(crouched, delta)
	var wish := (
			Vector2.ZERO if typing else Input.get_vector("walk_left", "walk_right", "walk_forward",
					"walk_back")
	)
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
