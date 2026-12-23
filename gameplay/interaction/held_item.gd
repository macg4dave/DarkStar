class_name HeldItem
extends RefCounted
## The item in the player's hand: how it is moved, and what it can be used on from where it is.

## A click held this long drags, and letting go of the button puts the item down.
const DRAG_SECONDS := 0.25
## Seconds between looks for places that take the item.
const SEEK := 0.1

## Answers for the item. Such an item is never lost from sight.
var handle: MoveHandle
var dragging := false
## Everything the item can be used on now, and the one aimed at.
var fits: Array[HeldUse] = []
var fit: HeldUse
var _reach := 0.0
## The drag began by pulling, so even a short one puts the item down.
var _pulled := false
var _seek := 0.0
## The use key or button went down on something drawn on, and is still down.
var _drawing := false


func take(by: MoveHandle, at: Vector3, eyes: Vector3, pressed: bool) -> void:
	handle = by
	_reach = eyes.distance_to(at)
	dragging = pressed
	_pulled = false
	_seek = 0.0
	handle.take(at)


func let_go() -> void:
	fits = []
	fit = null
	_drawing = false
	if is_instance_valid(handle):
		handle.let_go()
	handle = null


## The button that took the item is still down and pulls it.
func drag() -> void:
	dragging = true
	_pulled = true


## Whether the turn key does anything to the item.
func turns() -> bool:
	return not handle or handle.turns


## Whether the item is held against something that is drawn on.
func on_paper() -> bool:
	return fit != null and fit.draw.is_valid()


## Keep up with what the item can be used on, and which of those is aimed at.
func find(item: Interactable, actor: Interactor, ahead: Vector3, delta: float) -> void:
	_seek -= delta
	if _seek <= 0:
		_seek = SEEK
		fits = HeldUse.gather(actor.get_tree(), item)
	fit = null
	if fits and not actor.pointer.over_bar():
		var ignored := actor.probe.exclude.duplicate()
		ignored.append((item.get_parent() as CollisionObject3D).get_rid())
		fit = HeldUse.aimed(fits, actor.camera, ahead, actor.mask, ignored)
		if not fit:
			fit = HeldUse.nearby(fits, item.global_position, actor.camera, ahead, actor.mask,
					ignored)


## Look again at once, after something was done that keeps the item in the hand.
func look_again() -> void:
	_seek = 0.0


## Write or wipe while the key is down. A drag that brought the item here does not count.
func draw(eyes: Vector3, ahead: Vector3, use: bool, pressing: bool) -> void:
	if use:
		_drawing = on_paper()
	if on_paper():
		fit.draw.call(eyes, ahead, _drawing and (use or pressing))
	if not pressing:
		_drawing = false


## Returns false when the item can no longer be held.
func move(eyes: Vector3, ahead: Vector3, turning: bool, delta: float) -> bool:
	if turning:
		handle.turn(delta * 2)
	# Magnetically guide into compatible insertion/attachment slots; step aside only for keeps.
	handle.magnet = fit.middle() if (fit != null and not on_paper() and not fit.keeps) \
			else Vector3.INF
	handle.aside = fit != null and not on_paper() and fit.keeps
	return handle.follow(eyes, ahead, _reach, delta)


## Whether a drag ends now, which puts the item down.
func dropped(pointer: InteractionPointer, elapsed: float) -> bool:
	if pointer.on and dragging and pointer.pulled():
		_pulled = true
	if not dragging or pointer.pressed:
		return false
	dragging = false
	return _pulled or elapsed > DRAG_SECONDS
