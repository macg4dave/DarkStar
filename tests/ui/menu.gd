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
	await press(KEY_ESCAPE)
	check(menu.visible and paused, "Escape must open the menu and pause")
	if "--keep-pictures" in OS.get_cmdline_user_args():
		for i in 30:
			await process_frame
		root.get_texture().get_image().save_png("res://.local/menu.png")
	menu._keys[&"walk_forward"].pressed.emit()
	await press(KEY_ESCAPE)
	check(menu.visible and GameSettings.written(GameSettings.current(&"walk_forward")) == "W", "Escape must keep the old key")
	menu._keys[&"walk_forward"].pressed.emit()
	await press(KEY_I)
	check(GameSettings.written(GameSettings.current(&"walk_forward")) == "I", "The new key was not taken")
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
	check(stored.load(FILE) == OK and stored.get_value("keys", "walk_forward") == "I", "The key was not stored")
	# An action in progress uses Escape itself.
	var action := InteractionAction.new()
	player.interactor.active = action
	send(KEY_ESCAPE, true)
	check(not menu.visible, "Escape must cancel an action before opening the menu")
	player.interactor.active = null
	send(KEY_ESCAPE, false)
	DirAccess.remove_absolute(FILE)
	room.queue_free()
	await process_frame
	print("MENU_READY" if failures == 0 else "MENU_FAILED")
	quit(int(failures > 0))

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
