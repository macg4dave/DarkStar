class_name Interactor
extends Node
## Finds what the player aims at and runs one action on it at a time. The pointer and the item in
## the hand look after themselves.

signal lifecycle(entity: String, action: StringName, phase: String, reason: String)
signal acquired(item: Interactable)
## The use key was pressed with the free pointer over the action bar.
signal bar_used(at: Vector2)

## Metres from the eyes to a carried item without a handle.
const CARRY_DISTANCE := 1.2
## Keeping the use key or button down this long does what a thing offers for holding instead.
const TAP_SECONDS := 0.35

@export var distance := 3.5
@export_flags_3d_physics var mask := 1
@onready var camera := get_parent() as Camera3D
var probe := InteractionProbe.new()
var pointer := InteractionPointer.new()
var hand := HeldItem.new()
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
## An action begun with the pointer stays on the spot it took hold of, wherever the mouse goes.
var gripped := false
var _grip := Vector3.ZERO
## The player clicked this in the action bar.
var _bar_item: Interactable
## The button went down on this draggable thing. Pulling drags it and letting go uses it.
var _pending: Interactable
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


## Show the player why something did not happen.
func tell(reason: String) -> void:
	_report(&"", "failed", reason)


## Recheck the selected item against the world on the next physics tick.
func use_from_bar(item: Interactable) -> void:
	if pointer.on and not active:
		_bar_item = item


## Take hold of an item at once, such as one that comes out of the inventory.
func hold(item: Interactable) -> void:
	cancel("Took something else")
	# The click that brought it out does not drag it.
	pointer.pressed = false
	point = &""
	_acquire(item)
	choices = item.available(point)
	probe.hit_position = item.global_position
	# It may come out of a part of something else.
	probe.point = point
	for choice in choices:
		if choice.mode == InteractionAction.Mode.MOVE:
			_request(choice)
			return


func _acquire(item: Interactable) -> void:
	target = item
	entity = item.entity_id if item else ""
	selected = 0
	acquired.emit(item)


func _physics_process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	_tick(delta)
	cost_us = Time.get_ticks_usec() - start


## Whether an action began since the last tick, also when it was let go again between two ticks.
func _edge(name_id: String) -> bool:
	var pressed := Input.is_action_pressed(name_id)
	var began := pressed or Input.is_action_just_pressed(name_id)
	var fresh: bool = began and not down.get(name_id, false)
	down[name_id] = pressed
	return fresh


func _set_pointing(up: bool) -> void:
	if pointer.on == up:
		return
	var gripping := pointer.pressed
	pointer.show(up, get_viewport())
	selected = 0
	_bar_item = null
	_pending = null
	hand.dragging = false
	if up:
		if active and not gripped:
			_take_grip()
	elif gripping and active and active.mode == InteractionAction.Mode.HOLD:
		cancel("Pointer released")


func _take_grip() -> void:
	gripped = true
	# A carried item turns, so hold it by the middle.
	_grip = Vector3.ZERO
	if active.mode != InteractionAction.Mode.MOVE:
		_grip = target.get_parent_node_3d().to_local(probe.hit_position)


## Where the player is pointing: under the mouse, or the middle of the view.
func _ahead() -> Vector3:
	return camera.project_ray_normal(pointer.at) if pointer.on else -camera.global_basis.z


## Where to look for the target.
func _direction() -> Vector3:
	if gripped and is_instance_valid(target):
		var spot := target.get_parent_node_3d().to_global(_grip)
		return camera.global_position.direction_to(spot)
	return _ahead()


func _tick(delta: float) -> void:
	var clicked := pointer.clicked
	var pressed := _edge("interact")
	var use := clicked or pressed
	var next := _edge("interaction_next")
	var switch := _edge("interaction_pointer")
	var leave := _edge("interaction_cancel") or pointer.dismissed
	var scroll := pointer.scrolled
	pointer.settle()
	if (
			suspended or not camera.current or get_viewport().gui_get_focus_owner()
			or (captured and Input.mouse_mode != used_mouse)
	):
		_set_pointing(false)
		cancel("Input lost")
		return
	if switch and not captured:
		pointer.wanted = not pointer.wanted
	# A fast click and the key that ends pointing may arrive before the same physics tick.
	var finishing := pointer.on and not pointer.pressed and (
			clicked or _pending != null or hand.dragging)
	_set_pointing(not captured and (pointer.wanted or finishing))
	if pressed and not active and pointer.over_bar():
		bar_used.emit(pointer.at)
		return
	var requested := _bar_item
	_bar_item = null
	if not _aim(requested, clicked, use):
		return
	_list_choices()
	selected = clampi(selected, 0, maxi(0, choices.size() - 1))
	if active:
		_go_on(delta, use, next, leave, scroll)
	elif leave:
		_pending = null
	elif requested and choices:
		_store()
	else:
		_begin(delta, clicked, use, scroll)


## Find the target. Returns false when what was clicked in the action bar cannot be reached.
func _aim(requested: Interactable, clicked: bool, use: bool) -> bool:
	var found: Interactable
	if is_instance_valid(hand.handle) and is_instance_valid(target):
		found = target
	elif is_instance_valid(requested):
		var way := camera.global_position.direction_to(requested.global_position)
		found = probe.scan(camera, way, null, distance, mask)
		if found != requested:
			tell("Item out of reach or blocked")
			return false
	elif not pointer.over_bar() or _pending or use:
		var direction := _direction()
		if pointer.on and not active and (clicked or is_instance_valid(_pending)):
			direction = camera.project_ray_normal(pointer.click_at)
		found = probe.scan(camera, direction, target, distance, mask)
	if found != target or (not gripped and point != probe.point) or (entity != "" and not found):
		cancel("Target lost")
		_tapping = -1
		point = probe.point
		_acquire(found)
	return true


## Keep up with the action under way.
func _go_on(delta: float, use: bool, next: bool, leave: bool, scroll: int) -> void:
	if leave:
		cancel("Cancelled")
	elif not active in choices:
		cancel("Unavailable")
	elif _long and not _pressing():
		cancel("Let go too soon")
	else:
		hand.shift(scroll, distance)
		_update(delta, use)
		if next:
			store_held()


## Start what the player asks of the target.
func _begin(delta: float, clicked: bool, use: bool, scroll: int) -> void:
	if choices.is_empty():
		if clicked and not pointer.on:
			# Looking around, a click only does what the orange ring promises.
			return
		_pending = null
		if use and not movable:
			tell(probe.reason if not target else "Unavailable")
		return
	selected = posmod(selected + scroll, choices.size())
	if _tapping >= 0:
		_tap(delta)
		return
	if clicked and pointer.on and target.drag_action and selected == 0:
		_pending = target
	if is_instance_valid(_pending):
		_pull()
	elif use and selected == 0 and long_choice():
		_tapping = 0
	elif use:
		_request(choices[selected])


## The button went down on something draggable. See whether it is pulled or let go.
func _pull() -> void:
	if pointer.pulled():
		_pending = null
		if target.drag_action in choices:
			_request(target.drag_action)
			if active:
				hand.drag()
	elif not pointer.pressed:
		_pending = null
		_request(choices[0])


func _pressing() -> bool:
	return pointer.pressed or Input.is_action_pressed("interact")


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
	if pointer.on or active:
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
	if pointer.on:
		_take_grip()
	if moves and handle:
		hand.take(handle, probe.hit_position, camera.global_position, pointer.pressed)
	target.busy = true
	elapsed = 0
	duration = maxf(0, decision.get("seconds", action.seconds))
	if action.mode in [InteractionAction.Mode.FOCUS, InteractionAction.Mode.MODAL]:
		_capture(action.mode == InteractionAction.Mode.FOCUS)
	_report(action.id, "started", "")
	if active:
		target.begin(action)
	if active and action.mode == InteractionAction.Mode.INSTANT:
		_finish(true, action.feedback, decision)


## Give the mouse and keyboard to the target.
func _capture(zooms: bool) -> void:
	_set_pointing(false)
	pointer.pressed = false
	captured = true
	previous_mouse = Input.mouse_mode
	saved_fov = camera.fov
	if zooms and not target.in_place:
		camera.fov = minf(45, saved_fov)
	Input.mouse_mode = (
			Input.MOUSE_MODE_CONFINED_HIDDEN if target.in_place else Input.MOUSE_MODE_VISIBLE
	)
	# Some displays, such as the headless one, keep their own mode.
	used_mouse = Input.mouse_mode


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
			if hand.handle:
				var eyes := camera.global_position
				hand.find(target, self, _ahead(), delta)
				hand.draw(eyes, _ahead(), use, _pressing())
				if not hand.move(eyes, _ahead(), _rotating(), delta):
					cancel("Out of reach")
					return
				done = hand.dropped(pointer, elapsed) or use
			else:
				_carry(target.get_parent() as CharacterBody3D, delta)
	target.activity.emit(active, "updated", elapsed)
	if done and active:
		var chosen := hand.fit
		if chosen and chosen.keeps:
			if chosen.act.is_valid():
				chosen.act.call()
			hand.look_again()
			return
		_finish(true, active.feedback, decision)
		if chosen:
			chosen.act.call()


## Move a body that has no handle of its own.
func _carry(body: CharacterBody3D, delta: float) -> void:
	var destination := camera.global_position + _ahead() * CARRY_DISTANCE
	body.move_and_collide((destination - body.global_position).limit_length(3 * delta))
	if _rotating():
		var pose := body.global_transform.rotated_local(Vector3.UP, delta)
		if not body.test_move(pose, Vector3.ZERO, null, 0.001, true):
			body.global_transform = pose


func _rotating() -> bool:
	return pointer.turning or Input.is_action_pressed("interaction_rotate")


func cancel(reason := "Interrupted") -> void:
	_pending = null
	if active:
		_finish(false, reason, {})


func _finish(success: bool, feedback: String, decision: Dictionary) -> void:
	var action := active
	active = null
	gripped = false
	_long = false
	hand.let_go()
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
	if pointer.on and event is InputEventMouse:
		pointer.at = event.position
		if pointer.over_bar() and not (active or pointer.pressed or _pending):
			return
		get_viewport().set_input_as_handled()
		pointer.use(event)
		return
	if not captured:
		var button := event as InputEventMouseButton
		if button and button.button_index == MOUSE_BUTTON_LEFT:
			pointer.press(button.pressed)
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("interaction_cancel"):
		cancel("Cancelled")
	elif is_instance_valid(target) and event is InputEventFromWindow:
		_route(event)


## Pass an event to the screen in use, measured on that screen.
func _route(event: InputEvent) -> void:
	var mapped := event.duplicate() as InputEvent
	if mapped is InputEventMouse:
		var ratio := target.surface_size / get_viewport().get_visible_rect().size
		mapped.position = event.position * ratio
		mapped.global_position = mapped.position
		if mapped is InputEventMouseMotion:
			mapped.relative = event.relative * ratio
	target.routed.emit(mapped)


func _notification(what: int) -> void:
	# While the game is paused the button may come up in a window.
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_PAUSED]:
		_set_pointing(false)
		pointer.pressed = false
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		cancel("Focus lost")


func describe() -> Dictionary:
	var rows := []
	if is_instance_valid(target):
		for action in target.available(point):
			rows.append({"id": action.id, "mode": InteractionAction.Mode.keys()[action.mode],
				"requirements": action.requirements, "decision": evaluate(target, action)})
	return {"target": entity, "point": point, "actions": rows, "selected": selected, "phase": phase,
		"active": active.id if active else &"", "pointing": pointer.on,
		"uses": hand.fits.map(func(use: HeldUse) -> String: return use.label),
		"use": hand.fit.label if hand.fit else "",
		"owner": entity if captured else "player",
		"reason": probe.reason, "message": message, "history": history, "elapsed": elapsed,
		"us": cost_us, "rays": probe.rays}
