extends CanvasLayer
## Pauses the room while choosing one item from a filtered inventory.

signal selected(item: Interactable)

var list: VBoxContainer
var previous_mouse: Input.MouseMode


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("menu"):
		get_viewport().set_input_as_handled()
		_close()


func _exit_tree() -> void:
	if visible:
		_close()


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	hide()
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	list = VBoxContainer.new()
	list.custom_minimum_size.x = 300
	panel.add_child(list)


func choose(heading: String, items: Array[Interactable]) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var title := Label.new()
	title.text = "Inventory · " + heading
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	list.add_child(title)
	if items.is_empty():
		var empty := Label.new()
		empty.text = "No matching disks in inventory"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(empty)
	for item in items:
		var button := Button.new()
		button.text = "Insert " + item.title
		button.pressed.connect(_select.bind(item))
		list.add_child(button)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(_close)
	list.add_child(cancel)
	previous_mouse = Input.mouse_mode
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()
	(list.get_child(1) as Button if items else cancel).grab_focus()


func _select(item: Interactable) -> void:
	_close()
	selected.emit(item)


func _close() -> void:
	hide()
	get_viewport().gui_release_focus()
	Input.mouse_mode = previous_mouse
	get_tree().paused = false
