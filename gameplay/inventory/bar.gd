extends VBoxContainer
## What the player carries, always in view at the bottom of the screen: a picture and a number for
## each item. Pressing the number, or clicking the picture with the free pointer, takes the item
## in hand, and doing so again puts it back. The line above names the item and what it works with.

const Picker := preload("res://gameplay/inventory/picker.gd")
const SLOTS := 9
const SIDE := 64.0
## Seconds between looks at what the item in hand works with.
const PERIOD := 0.25

var inventory: Inventory
var picker: Picker
var actor: Interactor
var browse := Button.new()
var store := Button.new()
var candidate: Interactable
## The item behind each number. One in hand keeps its place.
var items: Array[Interactable] = []
var words := Label.new()
var slots: Array[Button] = []
var _row := HBoxContainer.new()
## The item in hand can be dropped here.
var _takes := false
var _held: Interactable
var _wait := 0.0


func _ready() -> void:
	name = "InventoryBar"
	actor.action_bar = _row
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_bottom = -18
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	words.add_theme_stylebox_override("normal", plate(Color(0, 0, 0, 0.6), Color.TRANSPARENT))
	add_child(words)
	_row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_row.add_theme_constant_override("separation", 6)
	add_child(_row)
	_row.add_child(browse)
	for i in SLOTS:
		slots.append(_slot(i))
		_row.add_child(slots[i])
	_row.add_child(store)
	for button: Button in [browse, store]:
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(120, SIDE)
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_color_override("font_disabled_color", Color.WHITE)
		for state: String in ["normal", "disabled"]:
			button.add_theme_stylebox_override(state, plate(Color(0, 0, 0, 0.55), Color.TRANSPARENT))
	browse.pressed.connect(_open)
	store.pressed.connect(_store)
	actor.acquired.connect(_focus)
	actor.bar_used.connect(_press)
	inventory.changed.connect(_refresh)
	_refresh()


## This item is on its way to the hand.
func expect(item: Interactable) -> void:
	_held = item


static func plate(fill: Color, edge: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(2)
	box.set_corner_radius_all(4)
	box.content_margin_left = 10
	box.content_margin_right = 10
	return box


func _slot(index: int) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2.ONE * SIDE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(func() -> void: inventory.pick(items[index]))
	var view := TextureRect.new()
	view.name = "Picture"
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 5)
	button.add_child(view)
	var number := Label.new()
	number.text = str(index + 1)
	number.position = Vector2(5, 0)
	number.add_theme_constant_override("outline_size", 5)
	number.add_theme_color_override("font_outline_color", Color.BLACK)
	button.add_child(number)
	return button


func _process(delta: float) -> void:
	visible = not actor.captured and actor.camera.current and not picker.visible
	browse.disabled = not actor.pointing
	var held := actor.in_hand()
	if held and not inventory.kinds.has(held):
		held = null
	if not actor.pointing and candidate:
		candidate = null
		_refresh()
	elif actor.pointing and not candidate:
		_focus(actor.target)
	var takes := actor.pointing and held != null
	_wait -= delta
	if takes != _takes or held != _held:
		_takes = takes
		_held = held
		_wait = 0
		_refresh()
	if _wait <= 0:
		_wait = PERIOD
		_describe()


## The use key works on the buttons as a click does.
func _press(at: Vector2) -> void:
	for button: Button in _row.get_children():
		if button.is_visible_in_tree() and button.get_global_rect().has_point(at):
			button.pressed.emit()
			return


func _focus(item: Interactable) -> void:
	if item and inventory.kinds.has(item) and item.state.location in ["world", "storage"]:
		candidate = item
		_refresh()


func _refresh() -> void:
	var carried := inventory.matching()
	items = items.filter(func(item: Variant) -> bool:
		return is_instance_valid(item) and (item in carried or item == _held))
	for item in carried:
		if item not in items:
			items.append(item)
	for i in SLOTS:
		slots[i].visible = i < items.size()
		if i >= items.size():
			continue
		(slots[i].get_node("Picture") as TextureRect).texture = inventory.picture(items[i])
		var edge := Color(1, 1, 1, 0.25)
		if items[i] == _held:
			edge = InteractionHighlight.TINTS[InteractionHighlight.Style.FIT]
		for state: String in ["normal", "hover", "pressed"]:
			var fill := Color(0.25, 0.28, 0.3, 0.85 if state == "normal" else 1.0)
			slots[i].add_theme_stylebox_override(state, plate(fill, edge))
	var key := GameSettings.label(&"inventory")
	browse.text = "%s  Inventory\n%d carried" % [key, carried.size()]
	if _takes:
		browse.text = "Drop here\nto keep"
	if candidate and candidate.state.location not in ["world", "storage"]:
		candidate = null
	store.visible = is_instance_valid(candidate) and not _takes
	if store.visible:
		store.text = "Add %s\nto inventory" % candidate.title
	_describe()


## Name the item in hand, or the one under the free pointer, and what it works with.
func _describe() -> void:
	var item := _held
	var said := "Holding "
	if not item and actor.over_bar():
		for i in mini(SLOTS, items.size()):
			if slots[i].get_global_rect().has_point(actor.pointer):
				item = items[i]
				said = ""
	words.visible = item != null
	if item:
		words.text = said + item.title
		var places := HeldUse.places(HeldUse.gather(get_tree(), item))
		if places:
			words.text += "   ·   Use with: " + ", ".join(places)


func _open() -> void:
	inventory.browse()


func _store() -> void:
	if candidate and candidate.state.location in ["world", "storage"]:
		actor.use_from_bar(candidate)
