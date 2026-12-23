class_name InteractionPointer
extends RefCounted
## The free mouse pointer and what its buttons did since the last tick. While it is up the view
## stays still and the mouse picks things in it.

## Window pixels of hand jitter allowed for a click on a draggable item.
const JITTER := 6.0

var on := false
## The pointer key was pressed to ask for it. It gives way to a screen or menu and comes back.
var wanted := false
## Where it is in the window, and where its button last went down.
var at := Vector2.ZERO
var click_at := Vector2.ZERO
## The room action bar receives ordinary GUI clicks before world targeting.
var bar: Control
var pressed := false
var clicked := false
var using := false
var used := false
var use_released := false
var use_at := Vector2.ZERO
var looking := false
var looked := false
var look_delta := Vector2.ZERO
var turning := false
var zoom_steps := 0
var _mouse: Input.MouseMode


## Bring the pointer up in the middle of the window, or put it away.
func show(up: bool, view: Viewport) -> void:
	on = up
	turning = false
	pressed = false
	using = false
	looking = false
	looked = false
	look_delta = Vector2.ZERO
	zoom_steps = 0
	settle()
	if up:
		_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED
		at = view.get_visible_rect().size / 2
		view.warp_mouse(at)
	else:
		Input.mouse_mode = _mouse


## Forget what has been dealt with on this tick.
func settle() -> void:
	clicked = false
	used = false
	use_released = false


## Read and clear camera zoom wheel notches accumulated since the last frame.
func consume_zoom() -> int:
	var steps := zoom_steps
	zoom_steps = 0
	return steps


## Read and clear camera look pixels accumulated during a right-click drag.
func consume_look() -> Vector2:
	var delta := look_delta
	look_delta = Vector2.ZERO
	return delta


func over_bar() -> bool:
	return on and bar and bar.is_visible_in_tree() and bar.get_global_rect().has_point(at)


## Whether the pointer has been pulled away from where the left button went down.
func pulled() -> bool:
	return at.distance_to(click_at) >= JITTER


## Whether the pointer has been pulled away from where the right button went down.
func right_pulled() -> bool:
	return at.distance_to(use_at) >= JITTER


func press(down: bool) -> void:
	pressed = down
	clicked = clicked or down


## Left taps to examine pick-up-ables or drags to move, right taps to operate or drags to look,
## middle rotates and the wheel zooms.
func use(event: InputEventMouse, can_look := true) -> void:
	var motion := event as InputEventMouseMotion
	if motion:
		if using and can_look:
			if not looking and right_pulled():
				looking = true
				looked = true
			if looking:
				look_delta += motion.screen_relative
		return
	var button := event as InputEventMouseButton
	if not button:
		return
	match button.button_index:
		MOUSE_BUTTON_LEFT:
			if button.pressed:
				click_at = at
			press(button.pressed)
		MOUSE_BUTTON_MIDDLE:
			turning = button.pressed
		MOUSE_BUTTON_RIGHT:
			if button.pressed:
				use_at = at
				looking = false
				looked = false
				look_delta = Vector2.ZERO
			else:
				if not looked:
					use_released = true
				looking = false
			using = button.pressed
			used = used or button.pressed
		MOUSE_BUTTON_WHEEL_DOWN:
			zoom_steps += int(button.pressed)
		MOUSE_BUTTON_WHEEL_UP:
			zoom_steps -= int(button.pressed)
