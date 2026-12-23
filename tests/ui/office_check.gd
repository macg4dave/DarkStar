extends SceneTree
## What every check that plays the office shares: opening and closing it, real input and pictures.
## A check extends this, calls open first and close last. Widen a function here before writing one
## in a check. Pass --keep-pictures in a small window to save .local/CHECK_*.png.

## The audio server lets go of playing sounds a little later, in real time. Fixed frames run faster.
const AUDIO_RELEASE_MS := 300
var failures := 0
var room: Node
var player: Player
var actor: Interactor
var inventory: Inventory
## The name of the check, from its file.
var title := (get_script() as Script).resource_path.get_file().get_basename()


func check(passed: bool, context: String) -> void:
	if not passed:
		failures += 1
		push_error(context)


## Check equality and print actual vs. expected on failure to avoid debug-print reruns.
func check_eq(actual: Variant, expected: Variant, context: String) -> void:
	if actual != expected:
		check(false, "%s (got %s, expected %s)" % [context, var_to_str(actual), var_to_str(expected)])


## Check float proximity and print actual vs. expected on failure.
func check_near(actual: float, expected: float, tolerance: float, context: String) -> void:
	if absf(actual - expected) > tolerance:
		check(false, "%s (got %.4f, expected %.4f +- %.4f)" % [context, actual, expected, tolerance])


## Run stage callables, optionally filtered by --only NAME[,NAME...] after --.
func run_stages(stages: Array[Callable]) -> void:
	var filters := only_filters()
	var matched := 0
	for stage in stages:
		var name := String(stage.get_method())
		if not filters.is_empty() and not matches_filter(name, filters):
			continue
		matched += 1
		await stage.call()
	if not filters.is_empty() and matched == 0:
		var names: PackedStringArray = []
		for stage in stages:
			names.append(String(stage.get_method()))
		check(false, "No stage matched --only %s (available: %s)" % [",".join(filters), ", ".join(names)])


func only_filters() -> PackedStringArray:
	var args := OS.get_cmdline_user_args()
	var filters: PackedStringArray = []
	for i in args.size():
		var arg := args[i]
		if arg == "--only" and i + 1 < args.size():
			filters.append_array(args[i + 1].split(",", false))
		elif arg.begins_with("--only="):
			filters.append_array(arg.substr(7).split(",", false))
	return filters


func matches_filter(name: String, filters: PackedStringArray) -> bool:
	var lower := name.to_lower()
	for raw in filters:
		var needle := raw.strip_edges().to_lower()
		if not needle.is_empty() and needle in lower:
			return true
	return false


## Walking is for checks that move the player by key. The others place the eyes themselves.
func open(walking := false) -> void:
	DirAccess.remove_absolute(settings())
	room = (load("res://rooms/office/office.tscn") as PackedScene).instantiate()
	# Never touch the real settings.
	(room.get_node("Menu") as SettingsMenu).path = settings()
	# Deferred, as the tree has not started yet. Nothing moves before the check looks.
	root.add_child.call_deferred(room)
	await room.ready
	player = room.get_node("Player")
	player.set_physics_process(walking)
	actor = player.interactor
	inventory = room.get_node("Inventory")


func close() -> void:
	DirAccess.remove_absolute(settings())
	room.queue_free()
	Synth.clear_cache()
	SoundLibrary.clear_cache()
	var freed := Time.get_ticks_msec()
	while Time.get_ticks_msec() - freed < AUDIO_RELEASE_MS:
		await process_frame
	print(title.to_upper() + ("_READY" if failures == 0 else "_FAILED"))
	quit(int(failures > 0))


func settings() -> String:
	return "user://%s_check.cfg" % title


func item(path: String) -> Interactable:
	return room.get_node(path + "/Interactable") as Interactable


func look(from: Vector3, at: Vector3) -> void:
	player.eyes.global_position = from
	player.eyes.look_at(at)


## Turn the free pointer on or off.
func point(on: bool) -> void:
	if actor.pointer.wanted != on:
		await tap(KEY_ALT)


## Move the free pointer to a place in the room.
func aim(at: Vector3) -> void:
	move_to(player.eyes.unproject_position(at))


func move_to(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	root.push_input(event, true)


## The left or right button at a place in the room.
func button(at: Vector3, down: bool, index := MOUSE_BUTTON_LEFT) -> void:
	mouse(player.eyes.unproject_position(at), down, index)


func mouse(at: Vector2, down: bool, index := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = down
	event.position = at
	root.push_input(event, true)


## Scroll the mouse wheel at `at` (negative steps zoom in / wheel up, positive zoom out / wheel down).
func wheel(steps: int, at := Vector2(-1, -1)) -> void:
	var pos := root.get_visible_rect().size / 2 if at.x < 0 else at
	var index := MOUSE_BUTTON_WHEEL_UP if steps < 0 else MOUSE_BUTTON_WHEEL_DOWN
	for i in absi(steps):
		mouse(pos, true, index)
		mouse(pos, false, index)


## A right click in the middle of the view.
func right_click(held := 2) -> void:
	var middle := root.get_visible_rect().size / 2
	mouse(middle, true, MOUSE_BUTTON_RIGHT)
	await ticks(held)
	mouse(middle, false, MOUSE_BUTTON_RIGHT)
	await ticks(3)


## A left click in the middle of the view, held for some ticks and pulled aside if asked.
func click(held := 2, moved := Vector2.ZERO) -> void:
	var middle := root.get_visible_rect().size / 2
	mouse(middle, true)
	await ticks(held)
	if moved:
		move_to(middle + moved)
		await ticks(5)
		check(actor.active and actor.active.mode == InteractionAction.Mode.MOVE,
				"Pulling does not move it")
	mouse(middle + moved, false)
	await ticks(3)


func send(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(key: Key) -> void:
	send(key, true)
	await ticks(2)
	send(key, false)
	await ticks(3)


## For windows that pause play.
func press(key: Key) -> void:
	send(key, true)
	await process_frame
	send(key, false)
	await process_frame


## A button in the inventory window.
func choice(text: String) -> Button:
	for found: Button in inventory.picker.list.find_children("*", "Button", true, false):
		if found.text == text:
			return found
	return null


## Wait for `count` 60 Hz-equivalent physics ticks (scaled automatically to physics_ticks_per_second).
func ticks(count: int) -> void:
	var steps := maxi(1, roundi(float(count) * Engine.physics_ticks_per_second / 60.0))
	for i in steps:
		await physics_frame


## Wait up to `limit` 60 Hz-equivalent physics ticks for `done` to return true.
func wait_until(done: Callable, limit := 120) -> bool:
	var steps := maxi(1, roundi(float(limit) * Engine.physics_ticks_per_second / 60.0))
	for i in steps:
		if done.call():
			return true
		await physics_frame
	return done.call()


func frames(count: int) -> void:
	for i in count:
		await process_frame


func picture(name: String) -> void:
	if "--keep-pictures" in OS.get_cmdline_user_args():
		await frames(30)
		root.get_texture().get_image().save_png("res://.local/%s_%s.png" % [title, name])


## Use an action of a thing by its id, or the first one its part offers, without aiming.
func act(thing: Interactable, id := &"", part := &"") -> void:
	for action in thing.actions if id else thing.available(part):
		if not id or (action.id == id and action.matches(thing.state)):
			thing.commit(action, {})
			return
	check(false, "%s does not offer %s" % [thing.title, id if id else &"anything"])
