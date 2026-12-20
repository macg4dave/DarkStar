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
var dismissed := false
var turning := false
var scrolled := 0
var _mouse: Input.MouseMode


## Bring the pointer up in the middle of the window, or put it away.
func show(up: bool, view: Viewport) -> void:
	on = up
	turning = false
	pressed = false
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
	dismissed = false
	scrolled = 0


func over_bar() -> bool:
	return on and bar and bar.is_visible_in_tree() and bar.get_global_rect().has_point(at)


## Whether the pointer has been pulled away from where its button went down.
func pulled() -> bool:
	return at.distance_to(click_at) >= JITTER


func press(down: bool) -> void:
	pressed = down
	clicked = clicked or down


## Left uses, right cancels and the wheel changes the choice.
func use(event: InputEventMouse) -> void:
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
			dismissed = dismissed or button.pressed
		MOUSE_BUTTON_WHEEL_DOWN:
			scrolled += int(button.pressed)
		MOUSE_BUTTON_WHEEL_UP:
			scrolled -= int(button.pressed)
