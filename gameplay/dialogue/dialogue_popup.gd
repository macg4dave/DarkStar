class_name DialoguePopup
extends CanvasLayer
## Shows scripted conversations one line at a time and pauses the game meanwhile.

## The player picked a reply that has an id.
signal replied(dialogue: StringName, reply: StringName)
## completed is false when the player left early.
signal finished(dialogue: StringName, completed: bool)

const MARGIN := 18
const GAP := 32.0

## A conversation waits while this player is in the middle of an action, such as typing.
@export var interactor: Interactor
var current: DialogueScript
var index := 0
## Choices for the line on show, in order.
var buttons: Array[Button] = []
var speaker := Label.new()
var words := Label.new()
var _choices := VBoxContainer.new()
var _queue: Array[DialogueScript] = []
var _previous_mouse: Input.MouseMode


func _init() -> void:
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	panel.anchor_left = 0.2
	panel.anchor_right = 0.8
	panel.offset_top = -GAP
	panel.offset_bottom = -GAP
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(panel)
	var inset := MarginContainer.new()
	for edge: String in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + edge, MARGIN)
	panel.add_child(inset)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	inset.add_child(rows)
	speaker.add_theme_font_size_override("font_size", 20)
	rows.add_child(speaker)
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(words)
	rows.add_child(_choices)


func _ready() -> void:
	set_process(not _queue.is_empty())


func _exit_tree() -> void:
	if visible:
		hide()
		current = null
		Input.mouse_mode = _previous_mouse
		get_tree().paused = false


## Runs only while a conversation waits for its turn.
func _process(_delta: float) -> void:
	_open_next()


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("menu"):
		get_viewport().set_input_as_handled()
		_close(false)


## Show a conversation now, or as soon as the player is free. Returns false when it is invalid,
## already on show or already waiting.
func play(dialogue: DialogueScript) -> bool:
	if not dialogue:
		push_error("No dialogue to play")
		return false
	var errors := dialogue.validate()
	if errors:
		push_error("Dialogue %s: %s" % [dialogue.id, ", ".join(errors)])
		return false
	if dialogue == current or dialogue in _queue:
		return false
	_queue.append(dialogue)
	if is_node_ready():
		_open_next()
	return true


func _open_next() -> void:
	var busy := is_instance_valid(interactor) and interactor.active != null
	if not (visible or busy or get_tree().paused or _queue.is_empty()):
		current = _queue.pop_front()
		index = 0
		# Pausing first releases the free pointer back to mouse-look.
		get_tree().paused = true
		_previous_mouse = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		show()
		_show_line()
	set_process(not _queue.is_empty())


func _show_line() -> void:
	var line := current.lines[index]
	speaker.text = str(line.get("speaker", current.speaker))
	words.text = str(line.text)
	# A button may be in the middle of its own signal, so it goes at the end of the frame.
	for button in buttons:
		button.hide()
		button.queue_free()
	buttons.clear()
	for reply: Dictionary in line.get("replies", []):
		_add_button(str(reply.text), _reply.bind(reply))
	if buttons.is_empty():
		var next := str(line.get("next", ""))
		var last := current.after(index, next) < 0
		_add_button("Close" if last else "Continue", _advance.bind(next))
	buttons[0].grab_focus()


func _add_button(title: String, pressed: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.pressed.connect(pressed)
	_choices.add_child(button)
	buttons.append(button)


func _reply(reply: Dictionary) -> void:
	if reply.get("id", ""):
		replied.emit(current.id, StringName(reply.id))
	_advance(str(reply.get("next", "")))


func _advance(next: String) -> void:
	index = current.after(index, next)
	if index < 0:
		_close(true)
	else:
		_show_line()


func _close(completed: bool) -> void:
	var done := current.id
	current = null
	hide()
	get_viewport().gui_release_focus()
	Input.mouse_mode = _previous_mouse
	get_tree().paused = false
	set_process(not _queue.is_empty())
	finished.emit(done, completed)
