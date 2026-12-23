class_name GameSettings
extends RefCounted
## Key map and view settings, kept in a readable file that any room can share.
## Keys are stored by position, so a map works the same on every keyboard layout.

## Actions the player may change, with their names in the menu.
const ACTIONS: Dictionary[StringName, String] = {
	&"walk_forward": "Walk forward",
	&"walk_back": "Walk back",
	&"walk_left": "Walk left",
	&"walk_right": "Walk right",
	&"crouch": "Crouch or stand up",
	&"interact": "Use or put down",
	&"examine": "Examine item",
	&"interaction_pointer": "Free pointer on or off",
	&"inventory": "Open inventory",
	&"interaction_next": "Put held object in inventory",
	&"interaction_rotate": "Turn held object",
	&"interaction_cancel": "Cancel or leave",
}
const BUTTONS: Dictionary[String, MouseButton] = {
	"Mouse Left": MOUSE_BUTTON_LEFT,
	"Mouse Right": MOUSE_BUTTON_RIGHT,
	"Mouse Middle": MOUSE_BUTTON_MIDDLE,
	"Mouse 4": MOUSE_BUTTON_XBUTTON1,
	"Mouse 5": MOUSE_BUTTON_XBUTTON2,
}
## F10 opens the developer console.
const RESERVED: Array[Key] = [KEY_NONE, KEY_F10]
const SENSITIVITY := Vector2(0.0005, 0.006)
const FOV := Vector2(55, 95)

var path: String
var sensitivity := 0.002
var invert := false
var fov := 70.0
var fullscreen := true


func _init(file := "") -> void:
	path = file


## Where a settings file is kept. An exported game cannot write to res://, so each file has its own
## name in user:// there.
static func writable(file: String, exported := not OS.has_feature("editor")) -> String:
	if not exported or not file.begins_with("res://"):
		return file
	return "user://" + file.trim_prefix("res://").replace("/", "_")


## Read the file and apply its keys. A missing file leaves the defaults. Bad entries are reported
## and skipped.
func load_file() -> Error:
	reset()
	var file := ConfigFile.new()
	var error := file.load(path)
	if error == ERR_FILE_NOT_FOUND:
		return OK
	if error:
		push_error("Cannot read settings %s: %s" % [path, error_string(error)])
		return error
	for action in ACTIONS:
		if not file.has_section_key("keys", action):
			continue
		var event := parse(str(file.get_value("keys", action)))
		if event:
			_set_event(action, event)
		else:
			push_warning("Unknown key for %s in %s" % [action, path])
	sensitivity = _number(file, "sensitivity", sensitivity, SENSITIVITY)
	fov = _number(file, "fov", fov, FOV)
	invert = file.get_value("view", "invert", false) == true
	fullscreen = file.get_value("view", "fullscreen", true) == true
	return OK


func save_file() -> Error:
	var file := ConfigFile.new()
	for action in ACTIONS:
		file.set_value("keys", action, written(current(action)))
	file.set_value("view", "sensitivity", snappedf(sensitivity, 0.0001))
	file.set_value("view", "fov", fov)
	file.set_value("view", "invert", invert)
	file.set_value("view", "fullscreen", fullscreen)
	var error := file.save(path)
	if error:
		push_error("Cannot save settings %s: %s" % [path, error_string(error)])
	return error


## Go back to the keys in the project settings and the standard view.
func reset() -> void:
	for action in ACTIONS:
		var standard: Dictionary = ProjectSettings.get_setting("input/" + action)
		_set_event(action, (standard.events as Array)[0])
	sensitivity = 0.002
	invert = false
	fov = 70.0
	fullscreen = true


## Give an action a key or mouse button. Returns the action that had it, which takes the old key
## in exchange, or an empty name.
func bind(action: StringName, event: InputEvent) -> StringName:
	var plain := parse(written(event))
	if not plain or not ACTIONS.has(action):
		return &""
	var other := &""
	for candidate in ACTIONS:
		if candidate != action and written(current(candidate)) == written(plain):
			other = candidate
			_set_event(other, current(action))
	_set_event(action, plain)
	return other


## Whether a key or button may be used for an action.
static func accepts(event: InputEvent) -> bool:
	return parse(written(event)) != null


static func current(action: StringName) -> InputEvent:
	var events := InputMap.action_get_events(action)
	return events[0] if events else null


## Name of an action's key as printed on the player's keyboard.
static func label(action: StringName) -> String:
	var event := current(action)
	if event is InputEventKey and DisplayServer.get_name() != "headless":
		var key := (event as InputEventKey).physical_keycode
		var printed := DisplayServer.keyboard_get_label_from_physical(key)
		if printed:
			return OS.get_keycode_string(printed)
	return written(event)


## Text for the file.
static func written(event: InputEvent) -> String:
	if event is InputEventKey:
		var key := event as InputEventKey
		return OS.get_keycode_string(key.physical_keycode if key.physical_keycode else key.keycode)
	if event is InputEventMouseButton:
		var title: Variant = BUTTONS.find_key((event as InputEventMouseButton).button_index)
		return title if title else ""
	return ""


## Event for text from the file, or null.
static func parse(text: String) -> InputEvent:
	if BUTTONS.has(text):
		var button := InputEventMouseButton.new()
		button.button_index = BUTTONS[text]
		return button
	var code := OS.find_keycode_from_string(text)
	if code in RESERVED:
		return null
	var key := InputEventKey.new()
	key.physical_keycode = code
	return key


static func _set_event(action: StringName, event: InputEvent) -> void:
	# Let go first, or a key that is held while it changes stays down.
	Input.action_release(action)
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, event)


func _number(file: ConfigFile, key: String, standard: float, limits: Vector2) -> float:
	var value: Variant = file.get_value("view", key, standard)
	if not (value is float or value is int) or not is_finite(value):
		push_warning("Bad %s in %s" % [key, path])
		return standard
	return clampf(value, limits.x, limits.y)
