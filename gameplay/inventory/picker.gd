extends PauseScreen
## One inventory window for taking things out and for choosing what goes into a drive or drawer.

## Something is to be done with an item while it stays in the inventory.
signal performed(item: Interactable, action: InteractionAction)

## Part of the window height that a long list may fill before it scrolls.
const TALLEST := 0.75
const PICTURE := 76.0

var inventory: Inventory
## The main button of each item shown.
var main: Dictionary[Interactable, Button] = {}
var list: VBoxContainer
var _scroll := ScrollContainer.new()
var _body := MarginContainer.new()

var _then: Callable


func _input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("menu") or event.is_action_pressed("inventory")):
		get_viewport().set_input_as_handled()
		resume()


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	hide()
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	# Solid enough that the room behind does not show through the words.
	panel.add_theme_stylebox_override("panel", plate(Color(0.08, 0.1, 0.12, 0.95), 6, Vector2i.ZERO))
	var edge := inset(Vector2i(18, 18))
	panel.add_child(edge)
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	list.custom_minimum_size.x = 620
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	# Room inside the scrolled area for the frame round the chosen button.
	_body.add_theme_constant_override("margin_left", 4)
	_body.add_theme_constant_override("margin_right", 4)
	_body.add_theme_constant_override("margin_bottom", 4)
	_body.add_child(list)
	_scroll.add_child(_body)
	edge.add_child(_scroll)


## Offer the items under a verb. The chosen one goes to the callable once play resumes.
func choose(heading: String, items: Array[Interactable], verb: String, then: Callable) -> void:
	_then = then
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	main.clear()
	var title := Label.new()
	var browse := heading.is_empty()
	title.text = "Inventory" if browse else "%s: choose what to %s" % [heading, verb.to_lower()]
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	list.add_child(title)
	if items.is_empty():
		var empty := Label.new()
		empty.text = "No items collected" if browse else "Nothing suitable in the inventory"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_child(empty)
	for item in items:
		list.add_child(_row(item, verb, browse))
	var cancel := Button.new()
	cancel.text = "Close" if browse else "Cancel"
	cancel.pressed.connect(resume)
	list.add_child(cancel)
	pause()
	for button: Button in list.find_children("*", "Button", true, false):
		button.custom_minimum_size = Vector2(104, 40)
		for look: Array in [["normal", Color(0.2, 0.24, 0.28)], ["hover", Color(0.3, 0.36, 0.42)]]:
			button.add_theme_stylebox_override(look[0], plate(look[1], 4, Vector2i(14, 0)))
	var room := get_viewport().get_visible_rect().size.y * TALLEST
	_scroll.custom_minimum_size.y = minf(_body.get_combined_minimum_size().y, room)
	_scroll.scroll_vertical = 0
	(list.find_children("*", "Button", true, false)[0] as Button).grab_focus()


## A picture of the item, its name and what it works with, then a button for each thing to do.
func _row(item: Interactable, verb: String, browse: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var view := picture(inventory.picture(item))
	view.custom_minimum_size = Vector2.ONE * PICTURE
	row.add_child(view)
	var about := VBoxContainer.new()
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	about.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(about)
	var title := Label.new()
	title.text = item.title
	title.add_theme_font_size_override("font_size", 19)
	about.add_child(title)
	var uses := HeldUse.gather(get_tree(), item)
	var places := HeldUse.places(uses)
	if browse and places:
		var hint := Label.new()
		hint.text = "Use with: " + ", ".join(places)
		hint.modulate = InteractionHighlight.TINTS[InteractionHighlight.Style.FIT]
		about.add_child(hint)
	main[item] = _button(row, verb, _select.bind(item))
	if not browse:
		return row
	var eyes := get_viewport().get_camera_3d().global_position
	for use in uses:
		if use.direct.is_valid() and eyes.distance_to(use.middle()) < HeldUse.REACH:
			_button(row, "Put in " + use.place, _do.bind(use.direct))
	# In the window every part is at hand.
	for action in item.actions:
		if Inventory.CARRIED in action.tags and action.matches(item.state):
			_button(row, action.label, _perform.bind(item, action))
	return row


func _button(row: Control, words: String, then: Callable) -> Button:
	var button := Button.new()
	button.text = words
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(then)
	row.add_child(button)
	return button


func _do(act: Callable) -> void:
	resume()
	act.call()


func _perform(item: Interactable, action: InteractionAction) -> void:
	resume()
	performed.emit(item, action)


func _select(item: Interactable) -> void:
	resume()
	_then.call(item)
