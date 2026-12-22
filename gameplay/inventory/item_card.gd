class_name ItemCard
extends Button
## One visual tile in the inventory grid. Shows the item picture, short title, hotbar number,
## and active or combine-compatible badges. Supports click, double-click, and drag-and-drop
## combining with other cards.

signal activated(item: Interactable)
signal combined(source: Interactable, target: Interactable)

const CARD_SIZE := Vector2(154, 150)
const ICON_SIZE := 84.0
const BG_NORMAL := Color(0.10, 0.135, 0.175, 0.96)
const BG_HOVER := Color(0.14, 0.19, 0.24, 1.0)
const BG_SELECTED := Color(0.12, 0.21, 0.24, 1.0)
const BG_FIT := Color(0.19, 0.15, 0.10, 1.0)
const BORDER_NORMAL := Color(0.22, 0.30, 0.37, 0.8)
const BORDER_HOVER := Color(0.42, 0.56, 0.66, 0.95)
const BORDER_SELECTED := Color("6ee2c8")
const BORDER_FIT := Color("f0a44b")

var item: Interactable
var can_combine: Callable
var _badge := Label.new()
var _badge_box := PanelContainer.new()
var _number := Label.new()
var _title := Label.new()
var _icon: TextureRect


func setup(target: Interactable, texture: Texture2D, slot_num: int, status_tag: String,
		combiner: Callable) -> void:
	item = target
	can_combine = combiner
	custom_minimum_size = CARD_SIZE
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		root.add_theme_constant_override(side, 10)
	add_child(root)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)
	_icon = PauseScreen.picture(texture)
	_icon.custom_minimum_size = Vector2.ONE * ICON_SIZE
	_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_icon)
	_title.text = target.title
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.custom_minimum_size.x = CARD_SIZE.x - 20
	_title.add_theme_font_size_override("font_size", 14)
	_title.add_theme_color_override("font_color", Color(0.92, 0.95, 0.97))
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_title)
	if slot_num > 0:
		_number.text = str(slot_num)
		_number.position = Vector2(9, 6)
		_number.add_theme_font_size_override("font_size", 12)
		_number.add_theme_color_override("font_color", Color(0.58, 0.70, 0.78))
		_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_number)
	_build_badge(status_tag)
	set_visual(false, false)


func _build_badge(status_tag: String) -> void:
	_badge_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_badge_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_badge_box.offset_top = 6
	_badge_box.offset_right = -7
	_badge_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.add_theme_font_size_override("font_size", 11)
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_box.add_child(_badge)
	add_child(_badge_box)
	_set_badge(status_tag, Color("79e5cb"), Color(0.08, 0.25, 0.24, 0.95))


func _set_badge(words: String, ink: Color, fill: Color) -> void:
	_badge_box.visible = not words.is_empty()
	if words.is_empty():
		return
	_badge.text = words
	_badge.add_theme_color_override("font_color", ink)
	_badge_box.add_theme_stylebox_override("panel", PauseScreen.plate(fill, 4, Vector2i(6, 2)))


func set_visual(is_selected: bool, is_fit: bool, status_tag := "") -> void:
	var fill := BG_SELECTED if is_selected else (BG_FIT if is_fit else BG_NORMAL)
	var border := BORDER_SELECTED if is_selected else (BORDER_FIT if is_fit else BORDER_NORMAL)
	var width := 2 if (is_selected or is_fit) else 1
	add_theme_stylebox_override("normal", _box(fill, border, width))
	add_theme_stylebox_override("hover",
			_box(BG_SELECTED if is_selected else (BG_FIT if is_fit else BG_HOVER),
					border if (is_selected or is_fit) else BORDER_HOVER, width))
	add_theme_stylebox_override("pressed", _box(BG_SELECTED, BORDER_SELECTED, 2))
	add_theme_stylebox_override("focus", _box(fill, BORDER_SELECTED, 2))
	if is_fit:
		_set_badge("FITS", Color("ffd494"), Color(0.36, 0.22, 0.08, 0.95))
	elif status_tag:
		_set_badge(status_tag, Color("79e5cb"), Color(0.08, 0.25, 0.24, 0.95))
	else:
		_badge_box.hide()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click:
		accept_event()
		activated.emit(item)


func _get_drag_data(_at_position: Vector2) -> Variant:
	if not is_instance_valid(item) or not can_combine.is_valid():
		return null
	var preview := PauseScreen.picture(_icon.texture)
	preview.custom_minimum_size = Vector2(72, 72)
	preview.modulate = Color(1, 1, 1, 0.85)
	set_drag_preview(preview)
	return item


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	return (data is Interactable and data != item
			and can_combine.is_valid() and can_combine.call(data, item))


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if data is Interactable:
		combined.emit(data, item)


static func _box(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := PauseScreen.plate(fill, 8, Vector2i.ZERO)
	style.border_color = border
	style.set_border_width_all(width)
	return style
