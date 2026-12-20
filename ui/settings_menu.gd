class_name SettingsMenu
extends CanvasLayer
## Pause and settings menu. Escape opens it, and closes it again. Every change is saved at once.

const IDLE := "Changes are saved as you make them."
## Height of the 3D picture. The detail saved on a larger monitor pays for better light.
const LINES := 1080

@export var player: Player
## The settings file, normally beside the room that uses it.
@export_file("*.cfg") var path: String
var settings: GameSettings
var _waiting := &""
var _keys: Dictionary[StringName, Button] = {}
@onready var rows: GridContainer = %Keys
@onready var note: Label = %Note
@onready var speed: HSlider = %Sensitivity
@onready var speed_value: Label = %SensitivityValue
@onready var view: HSlider = %Fov
@onready var view_value: Label = %FovValue
@onready var invert: CheckButton = %Invert
@onready var fullscreen: CheckButton = %Fullscreen


func _ready() -> void:
	hide()
	settings = GameSettings.new(GameSettings.writable(path))
	settings.load_file()
	for action in GameSettings.ACTIONS:
		if player.interactor.pointer_only and action in [
				&"interact", &"interaction_next", &"interaction_rotate"]:
			continue
		var title := Label.new()
		title.text = GameSettings.ACTIONS[action]
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.add_child(title)
		var button := Button.new()
		button.custom_minimum_size = Vector2(190, 38)
		button.pressed.connect(_listen.bind(action))
		rows.add_child(button)
		_keys[action] = button
	speed.value_changed.connect(_change_speed)
	view.value_changed.connect(_change_view)
	invert.toggled.connect(_change_invert)
	fullscreen.toggled.connect(_change_fullscreen)
	(%Resume as Button).pressed.connect(close)
	(%Reset as Button).pressed.connect(_reset)
	(%Quit as Button).pressed.connect(get_tree().quit)
	get_window().size_changed.connect(_apply_scale)
	_apply_scale()
	_apply()


func _exit_tree() -> void:
	if visible:
		get_tree().paused = false


## Runs before the buttons, so a key being chosen does not also press one.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _waiting:
		_choose(event)
	elif event.is_action_pressed("menu"):
		close()
		get_viewport().set_input_as_handled()


## Whatever is in use handles Escape first, so leaving the computer does not open the menu.
func _unhandled_input(event: InputEvent) -> void:
	if not visible and event.is_action_pressed("menu") and not player.interactor.active:
		open()
		get_viewport().set_input_as_handled()


func open() -> void:
	if visible:
		return
	note.text = IDLE
	_refresh()
	show()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	(%Resume as Button).grab_focus()


func close() -> void:
	if not visible:
		return
	_waiting = &""
	hide()
	get_viewport().gui_release_focus()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _listen(action: StringName) -> void:
	_waiting = action
	_refresh()
	_keys[action].text = "..."
	note.text = "Press a key or mouse button for %s. Escape keeps the old one." % (
		GameSettings.ACTIONS[action].to_lower())


func _choose(event: InputEvent) -> void:
	if not (event is InputEventKey or event is InputEventMouseButton):
		return
	get_viewport().set_input_as_handled()
	if not event.is_pressed() or event.is_echo():
		return
	var action := _waiting
	if event.is_action_pressed("menu"):
		note.text = IDLE
	elif not GameSettings.accepts(event):
		note.text = "That one cannot be used. Try another."
		return
	else:
		var other := settings.bind(action, event)
		note.text = IDLE
		if other:
			note.text = "%s now uses %s, because the two swapped." % [
				GameSettings.ACTIONS[other], GameSettings.label(other)]
		_save()
	_waiting = &""
	_refresh()


func _change_speed(value: float) -> void:
	settings.sensitivity = value
	_save()


func _change_view(value: float) -> void:
	settings.fov = value
	_save()


func _change_invert(on: bool) -> void:
	settings.invert = on
	_save()


func _change_fullscreen(on: bool) -> void:
	settings.fullscreen = on
	_save()


func _reset() -> void:
	settings.reset()
	note.text = "Everything is back to the standard settings."
	_save()
	_refresh()


func _save() -> void:
	if settings.save_file():
		note.text = "The settings could not be saved. They last until you quit."
	_apply()
	_show_values()


func _apply() -> void:
	player.sensitivity = settings.sensitivity
	player.invert = settings.invert
	player.set_fov(settings.fov)
	_apply_window()


## Draw the 3D view at no more than LINES, whatever the monitor. Text in front of it stays sharp.
## FSR 2 gathers detail over several frames, which keeps small print readable and smooths edges.
func _apply_scale() -> void:
	var window := get_window()
	var share := minf(1.0, float(LINES) / maxi(window.size.y, 1))
	window.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	window.scaling_3d_scale = share


## Follow the full screen setting, except where the window belongs to someone else: AI sessions
## start with --small, and the editor shows the game inside itself.
func _apply_window() -> void:
	if "--small" in OS.get_cmdline_user_args() or Engine.is_embedded_in_editor():
		return
	if DisplayServer.get_name() == "headless":
		return
	var mode := DisplayServer.window_get_mode()
	var full := mode in [
		DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	if full != settings.fullscreen:
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN if settings.fullscreen
			else DisplayServer.WINDOW_MODE_WINDOWED)


func _refresh() -> void:
	for action in _keys:
		_keys[action].text = GameSettings.label(action)
	speed.set_value_no_signal(settings.sensitivity)
	view.set_value_no_signal(settings.fov)
	invert.set_pressed_no_signal(settings.invert)
	fullscreen.set_pressed_no_signal(settings.fullscreen)
	_show_values()


func _show_values() -> void:
	speed_value.text = "%.1f" % (settings.sensitivity * 1000)
	view_value.text = "%d°" % roundi(settings.fov)
