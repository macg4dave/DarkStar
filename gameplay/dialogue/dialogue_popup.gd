class_name DialoguePopup
extends CanvasLayer
## Shows scripted conversations one line at a time and pauses the game meanwhile.

## The player picked a reply that has an id.
signal replied(dialogue: StringName, reply: StringName)
## completed is false when the player left early.
signal finished(dialogue: StringName, completed: bool)

const MARGIN := 30
const GAP := 54.0
const ACCENT := Color("79e5cb")
const MUTED := Color("adbec6")
const LAST_SHORTCUT := 9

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
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color("101b24fa")
	surface.border_width_top = 3
	surface.border_color = ACCENT
	surface.shadow_size = 16
	surface.shadow_color = Color("00000055")
	panel.add_theme_stylebox_override("panel", surface)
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
	rows.add_theme_constant_override("separation", 18)
	inset.add_child(rows)
	var heading := HBoxContainer.new()
	rows.add_child(heading)
	speaker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speaker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	speaker.uppercase = true
	speaker.add_theme_color_override("font_color", ACCENT)
	speaker.add_theme_font_size_override("font_size", 22)
	heading.add_child(speaker)
	var leave := Label.new()
	leave.text = "Esc   /   Leave"
	leave.add_theme_color_override("font_color", MUTED)
	leave.add_theme_font_size_override("font_size", 19)
	heading.add_child(leave)
	words.add_theme_font_size_override("font_size", 28)
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(words)
	_choices.add_theme_constant_override("separation", 8)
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
	if not visible:
		return
	if event.is_action_pressed("menu"):
		get_viewport().set_input_as_handled()
		_close(false)
	elif event is InputEventKey and event.pressed and not event.echo:
		var choice: int = event.get_keycode_with_modifiers() - KEY_1
		var replies: Array = current.lines[index].get("replies", [])
		if choice >= 0 and choice < mini(replies.size(), LAST_SHORTCUT):
			get_viewport().set_input_as_handled()
			_reply(replies[choice])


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
		var number := buttons.size() + 1
		var prefix := "%d     " % number if number <= LAST_SHORTCUT else ""
		_add_button(prefix + str(reply.text), _reply.bind(reply))
	if buttons.is_empty():
		var next := str(line.get("next", ""))
		var last := current.after(index, next) < 0
		_add_button("Close" if last else "Continue", _advance.bind(next))
	buttons[0].grab_focus()


func _add_button(title: String, pressed: Callable) -> void:
	var button := Button.new()
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", 23)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("20303c")
	normal.content_margin_left = 22
	normal.content_margin_right = 22
	normal.content_margin_top = 12
	normal.content_margin_bottom = 12
	button.add_theme_stylebox_override("normal", normal)
	var highlight := normal.duplicate() as StyleBoxFlat
	highlight.bg_color = Color("29504f")
	highlight.border_width_left = 5
	highlight.border_color = ACCENT
	button.add_theme_stylebox_override("hover", highlight)
	button.add_theme_stylebox_override("pressed", highlight)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.set_border_width_all(2)
	focus.border_color = ACCENT
	button.add_theme_stylebox_override("focus", focus)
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
