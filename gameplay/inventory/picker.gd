extends CanvasLayer
## One inventory window for taking things out and for choosing what goes into a drive or drawer.

## Part of the window height that a long list may fill before it scrolls.
const TALLEST := 0.75

var list: VBoxContainer
var _scroll := ScrollContainer.new()
var previous_mouse: Input.MouseMode
var _then: Callable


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
	var inset := MarginContainer.new()
	for edge: String in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + edge, 18)
	panel.add_child(inset)
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	list.custom_minimum_size.x = 300
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.add_child(list)
	inset.add_child(_scroll)


## Offer the items under a verb. The chosen one goes to the callable once play resumes.
func choose(heading: String, items: Array[Interactable], verb: String, then: Callable) -> void:
	_then = then
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var title := Label.new()
	var browse := heading.is_empty()
	title.text = "Inventory" if browse else "Inventory · " + heading
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	list.add_child(title)
	if items.is_empty():
		var empty := Label.new()
		empty.text = "No items collected" if browse else "Nothing suitable in the inventory"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(empty)
	for item in items:
		var button := Button.new()
		button.text = "%s %s" % [verb, item.title]
		button.pressed.connect(_select.bind(item))
		list.add_child(button)
	var cancel := Button.new()
	cancel.text = "Close" if browse else "Cancel"
	cancel.pressed.connect(_close)
	list.add_child(cancel)
	# Pausing first releases the free pointer back to mouse-look.
	get_tree().paused = true
	previous_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()
	var room := get_viewport().get_visible_rect().size.y * TALLEST
	_scroll.custom_minimum_size.y = minf(list.get_combined_minimum_size().y, room)
	_scroll.scroll_vertical = 0
	var first := list.get_child(1) as Button
	(first if first else cancel).grab_focus()


func _select(item: Interactable) -> void:
	_close()
	_then.call(item)


func _close() -> void:
	hide()
	get_viewport().gui_release_focus()
	Input.mouse_mode = previous_mouse
	get_tree().paused = false
