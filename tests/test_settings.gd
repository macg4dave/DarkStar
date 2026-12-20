extends RefCounted

const FILE := "user://settings_check.cfg"


func key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	return event


func run(check: Callable) -> void:
	var settings := GameSettings.new(FILE)
	settings.reset()
	for action in GameSettings.ACTIONS:
		check.call(InputMap.has_action(action), "Unknown action " + action)
		var event := GameSettings.current(action)
		var again := GameSettings.parse(GameSettings.written(event))
		check.call(again != null and again.is_match(event), "%s does not survive the file" % action)
	check.call(settings.bind(&"interact", key(KEY_F)) == &"", "F was free")
	check.call(key(KEY_F).is_action("interact") and not key(KEY_SPACE).is_action("interact"),
			"Key not changed")
	check.call(settings.bind(&"crouch", key(KEY_F)) == &"interact", "Conflict not found")
	check.call(key(KEY_F).is_action("crouch") and key(KEY_CTRL).is_action("interact"),
			"Keys not swapped")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	settings.bind(&"interact", click)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	check.call(not GameSettings.accepts(wheel), "The wheel cannot be held")
	check.call(not GameSettings.accepts(key(KEY_F10)), "F10 belongs to the console")
	settings.fov = 80
	settings.invert = true
	check.call(settings.save_file() == OK, "Cannot save")
	settings.reset()
	check.call(key(KEY_SPACE).is_action("interact") and settings.fov == 70, "Reset incomplete")
	check.call(settings.load_file() == OK, "Cannot load")
	check.call(click.is_action("interact") and key(KEY_F).is_action("crouch"), "Keys not restored")
	check.call(settings.fov == 80 and settings.invert, "View not restored")
	var damaged := ConfigFile.new()
	damaged.set_value("keys", "interact", "Nonsense")
	damaged.set_value("view", "fov", 500)
	damaged.save(FILE)
	settings.load_file()
	check.call(key(KEY_SPACE).is_action("interact"), "A bad key must leave the standard one")
	check.call(settings.fov == GameSettings.FOV.y, "Field of view not limited")
	DirAccess.remove_absolute(FILE)
	settings.reset()
	var kept := "res://rooms/office/controls.cfg"
	check.call(GameSettings.writable(kept, false) == kept,
			"The editor must use the file beside the room")
	check.call(GameSettings.writable(kept, true) == "user://rooms_office_controls.cfg",
			"An exported game cannot write there")
	check.call(GameSettings.writable(FILE, true) == FILE, "A user:// file must stay")
