class_name Interactor
extends Node

signal lifecycle(entity: String, action: StringName, phase: String, reason: String)
signal acquired(item: Interactable)
## The use key was pressed with the free pointer over the action bar.
signal bar_used(at: Vector2)

## Metres from the eyes to a carried item.
const CARRY_DISTANCE := 1.2
## A click held this long drags, and letting go of the button puts the item down.
const DRAG_SECONDS := 0.25
## Window pixels of hand jitter allowed for a click on a draggable item.
const DRAG_PIXELS := 6.0
## Metres that one step of the wheel moves a held item away.
const WHEEL_STEP := 0.05
## Keeping the use key or button down this long does what a thing offers for holding instead.
const TAP_SECONDS := 0.35
## Seconds between looks for places that take the item in hand.
const SEEK := 0.1

@export var distance := 3.5
@export_flags_3d_physics var mask := 1
@onready var camera := get_parent() as Camera3D
var probe := InteractionProbe.new()
var policy: Callable
var target: Interactable
var active: InteractionAction
var choices: Array[InteractionAction]
## The target can be picked up or collected, which needs the free pointer.
var movable := false
## The target can be read or operated, and not just moved, collected or inspected.
var key := false
var selected := 0
var elapsed := 0.0
var duration := 0.0
var phase := "idle"
var message := ""
var entity := ""
var point: StringName
var cost_us := 0
var previous_mouse: Input.MouseMode
var used_mouse := Input.MOUSE_MODE_VISIBLE
var saved_fov := 0.0
var captured := false
var down := {}
var history: Array[Dictionary] = []
var suspended := false
var debug_draw := false
## The view stays still and the mouse picks things in it.
var pointing := false
## The pointer key was pressed to ask for that. It gives way to a screen or menu and comes back.
var pointer_on := false
## Window position of the free pointer.
var pointer := Vector2.ZERO
## The room action bar receives ordinary GUI clicks before world targeting.
var action_bar: Control
var _bar_item: Interactable
var _pointer_mouse: Input.MouseMode
var _click_at := Vector2.ZERO
var _pending: Interactable
var _turning := false
var _clicked := false
var _pressed := false
var _dismissed := false
var _scrolled := 0
## An action begun with the pointer stays on the spot it took hold of, wherever the mouse goes.
var gripped := false
var _grip := Vector3.ZERO
## Answers for the item in hand. Such an item is never lost from sight.
var _handle: MoveHandle
var _reach := 0.0
var _dragging := false
## The drag began by pulling, so even a short one puts the item down.
var _pulled := false
## Everything the item in hand can be used on now, and the one aimed at.
var fits: Array[HeldUse] = []
var fit: HeldUse
var _seek := 0.0
## The use key or button went down on something drawn on, and is still down.
var _drawing := false
## Seconds the use key has been down on something that can be tapped or held, or less than zero.
var _tapping := -1.0
## The action lasts only while the key is down.
var _long := false


func _ready() -> void:
	add_to_group("interactor")
	if not Performance.has_custom_monitor("interaction/us"):
		Performance.add_custom_monitor("interaction/us", read_cost)


func read_cost() -> int:
	return cost_us


func _exit_tree() -> void:
	_set_pointing(false)
	cancel("Scene exit")
	if (
			Performance.has_custom_monitor("interaction/us")
			and get_tree().get_first_node_in_group("interactor") == self
	):
		Performance.remove_custom_monitor("interaction/us")


func evaluate(item: Interactable, action: InteractionAction) -> Dictionary:
	if policy.is_valid():
		var decision: Dictionary = policy.call(item, action)
		if not decision.get("reason") is String:
			return {"reason": "Missing policy decision"}
		return decision
	return {"reason": "" if action.requirements.is_empty() else "Requirements unmet",
		"seconds": action.seconds}


func over_bar() -> bool:
	return pointing and action_bar and action_bar.is_visible_in_tree() and (
			action_bar.get_global_rect().has_point(pointer))


## Show the player why something did not happen.
func tell(reason: String) -> void:
	_report(&"", "failed", reason)


## Recheck the selected item against the world on the next physics tick.
func use_from_bar(item: Interactable) -> void:
	if pointing and not active:
		_bar_item = item


## Take hold of an item at once, such as one that comes out of the inventory.
func hold(item: Interactable) -> void:
	cancel("Took something else")
	# The click that brought it out does not drag it.
	_pressed = false
	target = item
	point = &""
	entity = item.entity_id
	selected = 0
	acquired.emit(item)
	choices = item.available(point)
	probe.hit_position = item.global_position
	# It may come out of a part of something else.
	probe.point = point
	for choice in choices:
		if choice.mode == InteractionAction.Mode.MOVE:
			_request(choice)
			return


func _physics_process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	_tick(delta)
	cost_us = Time.get_ticks_usec() - start


## Whether an action began since the last tick, also when it was let go again between two ticks.
func _edge(key: String) -> bool:
	var pressed := Input.is_action_pressed(key)
	var began := pressed or Input.is_action_just_pressed(key)
	var fresh: bool = began and not down.get(key, false)
	down[key] = pressed
	return fresh


func _set_pointing(on: bool) -> void:
	if pointing == on:
		return
	var gripping := _pressed
	pointing = on
	selected = 0
	_bar_item = null
	_pending = null
	_turning = false
	_clicked = false
	_dragging = false
	_pressed = false
	_dismissed = false
	_scrolled = 0
	if on:
		_pointer_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED
		pointer = get_viewport().get_visible_rect().size / 2
		get_viewport().warp_mouse(pointer)
		if active and not gripped:
			_take_grip()
	else:
		Input.mouse_mode = _pointer_mouse
		if gripping and active and active.mode == InteractionAction.Mode.HOLD:
			cancel("Pointer released")


## Left uses, right cancels and the wheel changes the choice.
func _use_pointer(event: InputEventMouse) -> void:
	var button := event as InputEventMouseButton
	if not button:
		return
	match button.button_index:
		MOUSE_BUTTON_LEFT:
			if button.pressed:
				_click_at = pointer
			_pressed = button.pressed
			_clicked = _clicked or button.pressed
		MOUSE_BUTTON_MIDDLE:
			_turning = button.pressed
		MOUSE_BUTTON_RIGHT:
			_dismissed = _dismissed or button.pressed
		MOUSE_BUTTON_WHEEL_DOWN:
			_scrolled += int(button.pressed)
		MOUSE_BUTTON_WHEEL_UP:
			_scrolled -= int(button.pressed)


func _take_grip() -> void:
	var body := target.get_parent_node_3d()
	gripped = true
	# A carried item turns, so hold it by the middle.
	_grip = Vector3.ZERO
	if active.mode != InteractionAction.Mode.MOVE:
		_grip = body.to_local(probe.hit_position)


## Where the player is pointing: under the mouse, or the middle of the view.
func _ahead() -> Vector3:
	return camera.project_ray_normal(pointer) if pointing else -camera.global_basis.z


## Where to look for the target.
func _direction() -> Vector3:
	if gripped and is_instance_valid(target):
		var spot := target.get_parent_node_3d().to_global(_grip)
		return camera.global_position.direction_to(spot)
	return _ahead()


func _tick(delta: float) -> void:
	var clicked := _clicked
	var key := _edge("interact")
	var use := clicked or key
	var next := _edge("interaction_next")
	var switch := _edge("interaction_pointer")
	var cycle := _scrolled
	var leave := _edge("interaction_cancel") or _dismissed
	_clicked = false
	_dismissed = false
	var scroll := _scrolled
	_scrolled = 0
	if (
			suspended or not camera.current or get_viewport().gui_get_focus_owner()
			or (captured and Input.mouse_mode != used_mouse)
	):
		_set_pointing(false)
		cancel("Input lost")
		return
	if switch and not captured:
		pointer_on = not pointer_on
	# A fast click and the key that ends pointing may arrive before the same physics tick.
	var finishing := pointing and not _pressed and (clicked or _pending != null or _dragging)
	_set_pointing(not captured and (pointer_on or finishing))
	if key and not active and over_bar():
		bar_used.emit(pointer)
		return
	var requested := _bar_item
	_bar_item = null
	var held := is_instance_valid(_handle) and is_instance_valid(target)
	var direction := _direction()
	if pointing and not active and (clicked or is_instance_valid(_pending)):
		direction = camera.project_ray_normal(_click_at)
	var found: Interactable
	if held:
		found = target
	elif is_instance_valid(requested):
		direction = camera.global_position.direction_to(requested.global_position)
		found = probe.scan(camera, direction, null, distance, mask)
		if found != requested:
			_report(&"", "failed", "Item out of reach or blocked")
			return
	elif not over_bar() or _pending or use:
		found = probe.scan(camera, direction, target, distance, mask)
	if found != target or (not gripped and point != probe.point) or (entity != "" and not found):
		cancel("Target lost")
		_tapping = -1
		target = found
		point = probe.point
		entity = found.entity_id if found else ""
		selected = 0
		acquired.emit(found)
	_list_choices()
	selected = clampi(selected, 0, maxi(0, choices.size() - 1))
	if active:
		if leave:
			cancel("Cancelled")
		elif not active in choices:
			cancel("Unavailable")
		elif _long and not _pressing():
			cancel("Let go too soon")
		else:
			_reach = clampf(_reach - scroll * WHEEL_STEP, 0.3, distance)
			_update(delta, use)
			if next and active and active.mode == InteractionAction.Mode.MOVE:
				store_held()
		return
	if leave:
		_pending = null
		return
	if clicked and not pointing and choices.is_empty():
		# Looking around, a click only does what the orange ring promises.
		return
	if choices.is_empty():
		_pending = null
		if use and not movable:
			_report(&"", "failed", probe.reason if not target else "Unavailable")
		return
	if requested:
		_store()
		return
	selected = posmod(selected + cycle, choices.size())
	if _tapping >= 0:
		_tap(delta)
		return
	if clicked and pointing and target.drag_action and selected == 0:
		_pending = target
	if is_instance_valid(_pending):
		if pointer.distance_to(_click_at) >= DRAG_PIXELS:
			_pending = null
			if target.drag_action in choices:
				_request(target.drag_action)
				_dragging = active != null
				_pulled = _dragging
		elif not _pressed:
			_pending = null
			_request(choices[0])
		return
	if use and selected == 0 and long_choice():
		_tapping = 0
	elif use:
		_request(choices[selected])


func _pressing() -> bool:
	return _pressed or Input.is_action_pressed("interact")


## What holding the key does on a thing whose first choice is done by a tap.
func long_choice() -> InteractionAction:
	if choices.size() < 2 or choices[0].mode != InteractionAction.Mode.INSTANT:
		return null
	for choice in choices.slice(1):
		if choice.mode == InteractionAction.Mode.TIMED:
			return choice
	return null


func _tap(delta: float) -> void:
	_tapping += delta
	var long := long_choice()
	if not _pressing() or not long:
		_tapping = -1
		_request(choices[0])
	elif _tapping >= TAP_SECONDS:
		_tapping = -1
		_request(long)
		_long = active != null
## Picking up, collecting and inspecting are left to the free pointer. Otherwise the use key only
## reads and operates things, so that it never takes what the player happens to look at.
func _list_choices() -> void:
	movable = false
	key = false
	choices = []
	if not is_instance_valid(target):
		return
	var moves: Array[InteractionAction] = []
	for choice in target.available(point):
		if plain(choice):
			moves.append(choice)
		else:
			choices.append(choice)
	# What is orange is read or operated by the first click, and moved by dragging or the wheel.
	key = not choices.is_empty()
	if pointing or active:
		choices.append_array(moves)
	else:
		movable = not moves.is_empty()


func plain(choice: InteractionAction) -> bool:
	return choice.mode == InteractionAction.Mode.MOVE or choice.id in [&"store", &"inspect"]


func _store() -> void:
	for choice in choices:
		if choice.id == &"store":
			_request(choice)
			return


## The item in the hand, if any.
func in_hand() -> Interactable:
	var holding := active and active.mode == InteractionAction.Mode.MOVE
	return target if holding and is_instance_valid(target) else null


## Put the item in hand straight into the inventory, as the key for it does.
func store_held() -> void:
	if in_hand() and can_store():
		_finish(true, active.feedback, {})
		choices = target.available(point)
		_store()


func can_store() -> bool:
	return choices.any(func(choice: InteractionAction) -> bool: return choice.id == &"store")


func _request(action: InteractionAction) -> void:
	_report(action.id, "requested", "")
	var decision := evaluate(target, action)
	var reason: String = decision.get("reason", "")
	if target.busy:
		reason = "Busy"
	var handle := target.get_node_or_null("../Handle") as MoveHandle
	var moves := action.mode == InteractionAction.Mode.MOVE
	if moves and not handle and not target.get_parent() is CharacterBody3D:
		reason = "Requires a movable body"
	if reason:
		_report(action.id, "failed", reason)
		return
	active = action
	if pointing:
		_take_grip()
	if moves and handle:
		_handle = handle
		_reach = camera.global_position.distance_to(probe.hit_position)
		_dragging = _pressed
		_pulled = false
		_seek = 0.0
		handle.take(probe.hit_position)
	target.busy = true
	elapsed = 0
	duration = maxf(0, decision.get("seconds", action.seconds))
	if action.mode in [InteractionAction.Mode.FOCUS, InteractionAction.Mode.MODAL]:
		_set_pointing(false)
		_pressed = false
		captured = true
		previous_mouse = Input.mouse_mode
		saved_fov = camera.fov
		if action.mode == InteractionAction.Mode.FOCUS and not target.in_place:
			camera.fov = minf(45, saved_fov)
		used_mouse = (
				Input.MOUSE_MODE_CONFINED_HIDDEN if target.in_place else Input.MOUSE_MODE_VISIBLE
		)
		Input.mouse_mode = used_mouse
		# Some displays, such as the headless one, keep their own mode.
		used_mouse = Input.mouse_mode
	_report(action.id, "started", "")
	if active:
		target.begin(action)
	if active and action.mode == InteractionAction.Mode.INSTANT:
		_finish(true, action.feedback, decision)


func _update(delta: float, use: bool) -> void:
	var decision := evaluate(target, active)
	if decision.get("reason", ""):
		cancel(decision.reason)
		return
	elapsed += delta
	var done := use
	match active.mode:
		InteractionAction.Mode.TIMED:
			done = elapsed >= duration
		InteractionAction.Mode.HOLD:
			done = not _pressing()
		InteractionAction.Mode.FOCUS:
			done = decision.get("complete", false)
		InteractionAction.Mode.MODAL:
			done = use or decision.get("complete", false)
		InteractionAction.Mode.MOVE:
			if _handle:
				_find_fits(delta)
				_draw(use)
				done = _move(delta) or use
				if not active:
					return
			else:
				var body := target.get_parent() as CharacterBody3D
				var destination := camera.global_position + _ahead() * CARRY_DISTANCE
				body.move_and_collide((destination - body.global_position).limit_length(3 * delta))
				if _rotating():
					var pose := body.global_transform.rotated_local(Vector3.UP, delta)
					if not body.test_move(pose, Vector3.ZERO, null, 0.001, true):
						body.global_transform = pose
	target.activity.emit(active, "updated", elapsed)
	if done and active:
		var chosen := fit
		if chosen and chosen.keeps:
			if chosen.act.is_valid():
				chosen.act.call()
			_seek = 0.0
			return
		_finish(true, active.feedback, decision)
		if chosen:
			chosen.act.call()


## Keep up with what the item in hand can be used on, and which of those is aimed at.
func _find_fits(delta: float) -> void:
	_seek -= delta
	if _seek <= 0:
		_seek = SEEK
		fits = HeldUse.gather(get_tree(), target)
	fit = null
	if fits and not over_bar():
		var ignored := probe.exclude.duplicate()
		ignored.append((target.get_parent() as CollisionObject3D).get_rid())
		fit = HeldUse.aimed(fits, camera, _ahead(), mask, ignored)


## Write or wipe while the key is down. A drag that brought the item here does not count.
func _draw(use: bool) -> void:
	var pressing := _pressing()
	if use:
		_drawing = fit != null and fit.draw.is_valid()
	if fit and fit.draw.is_valid():
		fit.draw.call(camera.global_position, _ahead(), _drawing and (use or pressing))
	if not pressing:
		_drawing = false


## Move the item in hand. Returns true when a drag ends.
func _move(delta: float) -> bool:
	if _rotating():
		_handle.turn(delta * 2)
	# Keep the place it goes to in sight.
	_handle.aside = fit != null and not fit.draw.is_valid()
	if pointing and _dragging and pointer.distance_to(_click_at) >= DRAG_PIXELS:
		_pulled = true
	if not _handle.follow(camera.global_position, _ahead(), _reach, delta):
		cancel("Out of reach")
		return false
	if not _dragging or _pressed:
		return false
	_dragging = false
	return _pulled or elapsed > DRAG_SECONDS


func _rotating() -> bool:
	return _turning or Input.is_action_pressed("interaction_rotate")


func dragging() -> bool:
	return _dragging


## Whether the turn key does anything to the item in hand.
func turns() -> bool:
	return not _handle or _handle.turns


func cancel(reason := "Interrupted") -> void:
	_pending = null
	if active:
		_finish(false, reason, {})


func _finish(success: bool, feedback: String, decision: Dictionary) -> void:
	var action := active
	active = null
	gripped = false
	fits = []
	fit = null
	_drawing = false
	_long = false
	if is_instance_valid(_handle):
		_handle.let_go()
	_handle = null
	if captured:
		captured = false
		Input.mouse_mode = previous_mouse
		if not (is_instance_valid(target) and target.in_place):
			camera.fov = saved_fov
	if is_instance_valid(target):
		target.end(action, success, decision, elapsed)
	if is_instance_valid(target):
		_list_choices()
		selected = 0
	_report(action.id, "completed" if success else "cancelled", feedback)


func _report(id: StringName, stage: String, reason: String) -> void:
	phase = stage
	message = reason
	history.append({"entity": entity, "action": id, "phase": phase, "reason": reason})
	if history.size() > 6:
		history.pop_front()
	lifecycle.emit(entity, id, phase, reason)


func _input(event: InputEvent) -> void:
	if pointing and event is InputEventMouse:
		pointer = event.position
		if over_bar() and not (active or _pressed or _pending):
			return
		get_viewport().set_input_as_handled()
		_use_pointer(event)
		return
	if not captured:
		var button := event as InputEventMouseButton
		if button and button.button_index == MOUSE_BUTTON_LEFT:
			_pressed = button.pressed
			_clicked = _clicked or button.pressed
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("interaction_cancel"):
		cancel("Cancelled")
	elif is_instance_valid(target) and event is InputEventFromWindow:
		var mapped := event.duplicate() as InputEvent
		if mapped is InputEventMouse:
			var ratio := target.surface_size / get_viewport().get_visible_rect().size
			mapped.position = event.position * ratio
			mapped.global_position = mapped.position
			if mapped is InputEventMouseMotion:
				mapped.relative = event.relative * ratio
		target.routed.emit(mapped)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_set_pointing(false)
		_pressed = false
		cancel("Focus lost")
	elif what == NOTIFICATION_PAUSED:
		# The button may come up while a window is open.
		_set_pointing(false)
		_pressed = false


func describe() -> Dictionary:
	var rows := []
	if is_instance_valid(target):
		for action in target.available(point):
			rows.append({"id": action.id, "mode": InteractionAction.Mode.keys()[action.mode],
				"requirements": action.requirements, "decision": evaluate(target, action)})
	return {"target": entity, "point": point, "actions": rows, "selected": selected, "phase": phase,
		"active": active.id if active else &"", "pointing": pointing,
		"uses": fits.map(func(use: HeldUse) -> String: return use.label),
		"use": fit.label if fit else "",
		"owner": entity if captured else "player",
		"reason": probe.reason, "message": message, "history": history, "elapsed": elapsed,
		"us": cost_us, "rays": probe.rays}
