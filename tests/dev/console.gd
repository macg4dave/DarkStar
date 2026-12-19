extends CanvasLayer

var bus: DevCommands
var output := TextEdit.new()
var entry := LineEdit.new()
var history := PackedStringArray()
var index := 0
var pending := []


func setup(commands: DevCommands) -> void:
	bus = commands
	layer = 100
	visible = false
	var panel := VBoxContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	output.custom_minimum_size.y = 260
	output.editable = false
	panel.add_child(output)
	panel.add_child(entry)
	entry.placeholder_text = "help [term]   Tab complete   ↑↓ history   F10 close"
	entry.max_length = 2048
	entry.text_submitted.connect(submit)


func submit(line_text: String) -> void:
	if line_text.strip_edges().is_empty() or pending.size() >= 8:
		return
	history.append(line_text)
	if history.size() > 64:
		history.remove_at(0)
	index = history.size()
	pending.append(Array(line_text.strip_edges().split(" ", false)))
	entry.clear()


func tick() -> void:
	if pending:
		var words: Array = pending.pop_front()
		show_line("> " + " ".join(words) + "\n"
				+ JSON.stringify(bus.execute(words), "  ").left(4096))


func show_line(message: String) -> void:
	output.text = (output.text + "\n" + message).right(16384)
	output.scroll_vertical = output.get_line_count()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	if handle_key(event.keycode):
		get_viewport().set_input_as_handled()


func handle_key(keycode: Key) -> bool:
	if keycode == KEY_F10:
		visible = not visible
		if visible and is_inside_tree():
			entry.grab_focus()
		elif is_inside_tree():
			entry.release_focus()
	elif visible and keycode in [KEY_UP, KEY_DOWN]:
		index = clampi(index + (-1 if keycode == KEY_UP else 1), 0, history.size())
		entry.text = history[index] if index < history.size() else ""
	elif visible and keycode == KEY_TAB:
		var matches := []
		for key: String in bus.specs:
			if key.begins_with(entry.text):
				matches.append(key)
		if matches.size() == 1:
			entry.text = matches[0] + " "
		else:
			show_line(str(matches.slice(0, 24)))
	else:
		return false
	entry.caret_column = entry.text.length()
	return true
