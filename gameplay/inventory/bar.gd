extends HBoxContainer
## With the free pointer up, remember the last collectible while moving to its button.

const Picker := preload("res://gameplay/inventory/picker.gd")

var inventory: Inventory
var picker: Picker
var actor: Interactor
var browse := Button.new()
var store := Button.new()
var candidate: Interactable
## The item in hand can be dropped here.
var _takes := false


func _ready() -> void:
	name = "InventoryBar"
	actor.action_bar = self
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	position = Vector2(24, get_viewport_rect().size.y - 22)
	add_theme_constant_override("separation", 8)
	for button: Button in [browse, store]:
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(144, 40)
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		add_child(button)
	browse.pressed.connect(_open)
	store.pressed.connect(_store)
	actor.acquired.connect(_focus)
	actor.bar_used.connect(_press)
	inventory.changed.connect(_refresh)
	_refresh()


func _process(_delta: float) -> void:
	visible = not actor.captured and actor.camera.current and not picker.visible
	browse.disabled = not actor.pointing
	if not actor.pointing and candidate:
		candidate = null
		_refresh()
	elif actor.pointing and not candidate:
		_focus(actor.target)
	var moving := actor.active and actor.active.mode == InteractionAction.Mode.MOVE
	var takes := actor.pointing and moving and inventory.kinds.has(actor.target)
	if takes != _takes:
		_takes = takes
		var fits := InteractionHighlight.TINTS[InteractionHighlight.Style.FIT]
		modulate = fits if takes else Color.WHITE
		_refresh()


## The use key works on the buttons as a click does.
func _press(at: Vector2) -> void:
	for button: Button in [browse, store]:
		if button.is_visible_in_tree() and button.get_global_rect().has_point(at):
			button.pressed.emit()
			return


func _focus(item: Interactable) -> void:
	if item and inventory.kinds.has(item) and item.state.location in ["world", "storage"]:
		candidate = item
		_refresh()


func _refresh() -> void:
	browse.text = "Inventory  (%d)" % inventory.matching().size()
	if _takes:
		browse.text = "Drop here to keep"
	if candidate and candidate.state.location not in ["world", "storage"]:
		candidate = null
	store.visible = is_instance_valid(candidate) and not _takes
	if store.visible:
		store.text = "  Add %s to inventory  " % candidate.title
	reset_size()


func _open() -> void:
	picker.choose("", inventory.matching(), "Take out", inventory.hand)


func _store() -> void:
	if candidate and candidate.state.location in ["world", "storage"]:
		actor.use_from_bar(candidate)
