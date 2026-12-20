extends SceneTree
## Uses the settings menu in the office through real input events. Run by cargo dev test.
## Pass --keep-pictures in a small window to save .local/menu.png.

const FILE := "user://menu_check.cfg"
var failures := 0
var menu: SettingsMenu
var player: Player


func check(passed: bool, context: String) -> void:
	if not passed:
		failures += 1
		push_error(context)


func _initialize() -> void:
	DirAccess.remove_absolute(FILE)
	var room := (load("res://rooms/office/office.tscn") as PackedScene).instantiate()
	menu = room.get_node("Menu")
	# Never touch the real key map.
	menu.path = FILE
	root.add_child(room)
	await process_frame
	player = room.get_node("Player")
	var was := root.size
	root.size = Vector2i(3840, 2160)
	check(is_equal_approx(root.scaling_3d_scale, 0.5), "A 4K window must draw 1080 lines in 3D")
	root.size = Vector2i(960, 540)
	check(is_equal_approx(root.scaling_3d_scale, 1.0), "A small window must draw every pixel")
	root.size = was
	await press(KEY_ESCAPE)
	check(menu.visible and paused, "Escape must open the menu and pause")
	if "--keep-pictures" in OS.get_cmdline_user_args():
		for i in 30:
			await process_frame
		root.get_texture().get_image().save_png("res://.local/menu.png")
	menu._keys[&"walk_forward"].pressed.emit()
	await press(KEY_ESCAPE)
	check(menu.visible and GameSettings.written(GameSettings.current(&"walk_forward")) == "W",
			"Escape must keep the old key")
	menu._keys[&"walk_forward"].pressed.emit()
	await press(KEY_I)
	check(GameSettings.written(GameSettings.current(&"walk_forward")) == "I",
			"The new key was not taken")
	menu.view.value = 85
	await press(KEY_ESCAPE)
	check(not menu.visible and not paused, "Escape must close the menu")
	check(is_equal_approx(player.eyes.fov, 85), "The field of view did not change")
	check(root.gui_get_focus_owner() == null, "The menu kept the keyboard")
	var start := player.position
	send(KEY_I, true)
	for i in 20:
		await physics_frame
	send(KEY_I, false)
	check(player.position.distance_to(start) > 0.1, "The new key does not walk")
	var stored := ConfigFile.new()
	check(stored.load(FILE) == OK and stored.get_value("keys", "walk_forward") == "I",
			"The key was not stored")
	# An action in progress uses Escape itself.
	var action := InteractionAction.new()
	player.interactor.active = action
	send(KEY_ESCAPE, true)
	check(not menu.visible, "Escape must cancel an action before opening the menu")
	player.interactor.active = null
	send(KEY_ESCAPE, false)
	check_look()
	await check_pointer()
	await check_lean()
	DirAccess.remove_absolute(FILE)
	room.queue_free()
	await process_frame
	print("MENU_READY" if failures == 0 else "MENU_FAILED")
	quit(int(failures > 0))


## The view turns by window pixels, whatever the window is scaled to.
func check_look() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var yaw := player.rotation.y
	move_mouse()
	var turned := angle_difference(player.rotation.y, yaw)
	check(is_equal_approx(turned, 100 * player.sensitivity),
			"The mouse turned the view by %.3f" % turned)


## Holding the pointer key keeps the view still, and the menu takes the mouse away from it.
func check_pointer() -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var yaw := player.rotation.y
	move_mouse()
	check(not captured or player.rotation.y != yaw, "The mouse does not turn the view")
	await point(true)
	await physics_frame
	await physics_frame
	check(player.interactor.pointing, "The pointer key does not free the pointer")
	check(not captured or Input.mouse_mode == Input.MOUSE_MODE_CONFINED, "The pointer is not shown")
	yaw = player.rotation.y
	move_mouse()
	check(player.rotation.y == yaw, "The view turned with the pointer free")
	check(player.interactor.pointer == Vector2(300, 200), "The pointer did not move")
	menu.open()
	check(not player.interactor.pointing, "The menu must end pointing")
	check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "The menu needs the mouse")
	menu.close()
	await physics_frame
	await physics_frame
	check(player.interactor.pointing, "The free pointer did not come back after the menu")
	await point(false)
	await physics_frame
	check(not player.interactor.pointing, "A second press does not end the free pointer")
	check(not captured or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "Looking did not return")


func move_mouse() -> void:
	var event := InputEventMouseMotion.new()
	event.position = Vector2(300, 200)
	event.relative = Vector2(50, 0)
	event.screen_relative = Vector2(100, 0)
	root.push_input(event, true)


## Open the computer screen with a click to one side of the view. No guest is needed.
func check_lean() -> void:
	var item := (root.find_children("*", "DeskComputer", true,
			false)[0] as DeskComputer).screen_item
	var glass := item.get_parent_node_3d().global_position
	var front := item.get_parent_node_3d().global_basis.z.normalized()
	var actor := player.interactor
	player.global_position = Vector3(glass.x, player.global_position.y, glass.z) + front * 1.0
	player.look_at(Vector3(glass.x, player.global_position.y, glass.z))
	player.rotation.y += 0.35
	player.eyes.rotation.x = 0
	item.state.lit = true
	await point(true)
	await physics_frame
	await physics_frame
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = player.eyes.unproject_position(glass)
	for down: bool in [true, false]:
		click.pressed = down
		root.push_input(click, true)
	var before := -player.eyes.global_basis.z
	await physics_frame
	await physics_frame
	check(actor.captured, "The click did not open the screen: %s" % actor.describe())
	await process_frame
	var turned := before.angle_to(-player.eyes.global_basis.z)
	check(turned < 0.15, "The view jumped by %.2f" % turned)
	# The same key typed at the computer belongs to the computer.
	send(KEY_ALT, true)
	await physics_frame
	send(KEY_ALT, false)
	for i in 90:
		await physics_frame
	check(actor.captured, "Leaning in lost the screen: %s" % actor.message)
	actor.cancel("Checked")
	for i in 90:
		await physics_frame
	check(not player._place, "The player did not lean back")
	check(actor.pointing, "The free pointer did not come back after the computer")
	await point(false)
	check(not actor.pointing, "The free pointer stayed on")


func point(on: bool) -> void:
	if player.interactor.pointer_on == on:
		return
	for down: bool in [true, false]:
		send(KEY_ALT, down)
		await physics_frame
		await physics_frame


func send(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func press(key: Key) -> void:
	send(key, true)
	await process_frame
	send(key, false)
	await process_frame
