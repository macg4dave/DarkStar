extends PauseScreen
## Polished Grid + Detail inventory window. Browse mode shows a clean visual card grid on the left
## and a focused detail/action pane on the right, with drag-and-drop and one-click combining.
## Choose mode uses the same visual card grid for picking an item for a drive, drawer, or slot.

## Something is to be done with an item while it stays in the inventory.
signal performed(item: Interactable, action: InteractionAction)

const COLUMNS := 3
const GRID_HEIGHT := 420.0
const DETAIL_WIDTH := 316.0
const HERO_SIZE := 156.0

var inventory: Inventory
## The card button for each item shown, in display order.
var main: Dictionary[Interactable, Button] = {}
var list: VBoxContainer
var selected_item: Interactable

var _browse := true
var _verb := "Hold"
var _then: Callable
var _items: Array[Interactable] = []
var _grid: GridContainer
var _scroll: ScrollContainer
var _detail_panel: PanelContainer
var _detail_body: VBoxContainer
var _close_btn: Button


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("menu") or event.is_action_pressed("inventory"):
		get_viewport().set_input_as_handled()
		resume()
	elif _browse and is_instance_valid(selected_item) and event.is_action_pressed("examine"):
		get_viewport().set_input_as_handled()
		_examine(selected_item)


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	hide()
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.03, 0.045, 0.065, 0.78)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var shell := PanelContainer.new()
	var shell_style := plate(Color(0.065, 0.09, 0.118, 0.97), 12, Vector2i.ZERO)
	shell_style.border_color = Color(0.24, 0.34, 0.42, 0.65)
	shell_style.set_border_width_all(1)
	shell_style.shadow_color = Color(0, 0, 0, 0.55)
	shell_style.shadow_size = 24
	shell.add_theme_stylebox_override("panel", shell_style)
	center.add_child(shell)
	var edge := inset(Vector2i(24, 20))
	shell.add_child(edge)
	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 16)
	edge.add_child(list)


## Offer the items under a verb. In browse mode (empty heading) shows the full Grid + Detail UI.
func choose(heading: String, items: Array[Interactable], verb: String, then: Callable,
		focus: Interactable = null) -> void:
	_then = then
	_verb = verb
	_browse = heading.is_empty()
	_items = items
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	main.clear()
	selected_item = null
	list.add_child(_build_header(heading, items.size()))
	if items.is_empty():
		list.add_child(_build_empty())
	else:
		list.add_child(_build_body(items, focus))
	_close_btn = _styled_button("Close" if _browse else "Cancel", "muted", resume)
	_close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_close_btn.custom_minimum_size = Vector2(120, 36)
	list.add_child(_close_btn)
	pause()
	if _browse and selected_item and main.has(selected_item):
		main[selected_item].grab_focus()
	elif not items.is_empty():
		main[items[0]].grab_focus()
	else:
		_close_btn.grab_focus()


## Select an item in browse mode and update the detail pane and compatibility highlights.
func select(target: Interactable) -> void:
	if not _browse or not is_instance_valid(target) or target not in _items:
		return
	selected_item = target
	_refresh_cards()
	_rebuild_detail()


func _build_header(heading: String, count: int) -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	var title := Label.new()
	title.text = "INVENTORY" if _browse else "%s  ·  Choose to %s" % [heading, _verb.to_lower()]
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("d8f0ec"))
	bar.add_child(title)
	var pill := PanelContainer.new()
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.add_theme_stylebox_override("panel", plate(Color(0.13, 0.18, 0.23, 0.95), 10,
			Vector2i(10, 3)))
	var count_lbl := Label.new()
	count_lbl.text = "%d %s" % [count, "item" if count == 1 else "items"]
	count_lbl.add_theme_font_size_override("font_size", 12)
	count_lbl.add_theme_color_override("font_color", Color("89b5be"))
	pill.add_child(count_lbl)
	bar.add_child(pill)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	var hint := Label.new()
	hint.text = ("%s Examine  ·  Drag to combine  ·  %s / Esc Close"
			% [GameSettings.label(&"examine"), GameSettings.label(&"inventory")]
			if _browse else "Click an item to %s  ·  Esc Cancel" % _verb.to_lower())
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.56, 0.67, 0.74))
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(hint)
	return bar


func _build_empty() -> Control:
	var box := CenterContainer.new()
	box.custom_minimum_size = Vector2(520, 220)
	var empty := Label.new()
	empty.text = "Your inventory is empty" if _browse else "Nothing suitable in the inventory"
	empty.add_theme_font_size_override("font_size", 17)
	empty.add_theme_color_override("font_color", Color(0.62, 0.72, 0.78))
	box.add_child(empty)
	return box


func _build_body(items: Array[Interactable], focus: Interactable) -> Control:
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 22)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	var cols := COLUMNS if _browse else mini(COLUMNS, maxi(1, items.size()))
	var grid_w := cols * (ItemCard.CARD_SIZE.x + 10) + 12
	var rows := ceili(float(items.size()) / float(cols))
	var grid_h := minf(GRID_HEIGHT, maxf(170.0, rows * (ItemCard.CARD_SIZE.y + 10) + 8))
	_scroll.custom_minimum_size = Vector2(grid_w, grid_h)
	_grid = GridContainer.new()
	_grid.columns = cols
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	var grid_pad := inset(Vector2i(4, 4))
	grid_pad.add_child(_grid)
	_scroll.add_child(grid_pad)
	split.add_child(_scroll)
	var combiner := inventory.can_combine if _browse else Callable()
	for item in items:
		var card := ItemCard.new()
		var slot_num := _bar_number(item) if _browse else 0
		card.setup(item, inventory.picture(item), slot_num, _short_badge(item), combiner)
		if _browse:
			card.pressed.connect(select.bind(item))
			card.activated.connect(_select)
			card.combined.connect(_drag_combine)
		else:
			card.pressed.connect(_select.bind(item))
		_grid.add_child(card)
		main[item] = card
	if _browse:
		_build_detail_panel()
		split.add_child(_detail_panel)
		var initial := focus if (focus and focus in items) else items[0]
		select(initial)
	return split


func _build_detail_panel() -> void:
	_detail_panel = PanelContainer.new()
	_detail_panel.custom_minimum_size = Vector2(DETAIL_WIDTH, GRID_HEIGHT)
	var style := plate(Color(0.085, 0.115, 0.15, 0.98), 10, Vector2i.ZERO)
	style.border_color = Color(0.20, 0.28, 0.35, 0.75)
	style.set_border_width_all(1)
	_detail_panel.add_theme_stylebox_override("panel", style)
	var pad := inset(Vector2i(18, 18))
	_detail_panel.add_child(pad)
	_detail_body = VBoxContainer.new()
	_detail_body.add_theme_constant_override("separation", 10)
	pad.add_child(_detail_body)


func _refresh_cards() -> void:
	for item in _items:
		var card := main[item] as ItemCard
		var is_sel := item == selected_item
		var is_fit := (not is_sel and is_instance_valid(selected_item)
				and inventory.can_combine(selected_item, item))
		card.set_visual(is_sel, is_fit, _short_badge(item))


func _rebuild_detail() -> void:
	for child in _detail_body.get_children():
		_detail_body.remove_child(child)
		child.queue_free()
	var item := selected_item
	if not is_instance_valid(item):
		return
	_detail_body.add_child(_build_hero(item))
	var title := Label.new()
	title.text = item.title
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("eef7f6"))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD
	_detail_body.add_child(title)
	var status := _status_of(item)
	if status:
		var note := Label.new()
		note.text = status
		note.add_theme_font_size_override("font_size", 14)
		note.add_theme_color_override("font_color", Color("79e5cb"))
		_detail_body.add_child(note)
	var places := inventory.compatible_places(item)
	if places:
		var hint := Label.new()
		hint.text = "Works with: " + ", ".join(places)
		hint.add_theme_font_size_override("font_size", 13)
		hint.add_theme_color_override("font_color", Color("f0a44b"))
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD
		_detail_body.add_child(hint)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_body.add_child(spacer)
	_add_detail_actions(item)


func _build_hero(item: Interactable) -> Control:
	var hero := Button.new()
	hero.custom_minimum_size = Vector2(0, HERO_SIZE)
	hero.focus_mode = Control.FOCUS_NONE
	hero.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hero.tooltip_text = "Click to examine in 3D"
	hero.pressed.connect(_examine.bind(item))
	hero.add_theme_stylebox_override("normal",
			ItemCard._box(Color(0.11, 0.15, 0.195, 1.0), Color(0.22, 0.31, 0.38, 0.7), 1))
	hero.add_theme_stylebox_override("hover",
			ItemCard._box(Color(0.13, 0.19, 0.24, 1.0), Color("6ee2c8"), 1))
	hero.add_theme_stylebox_override("pressed",
			ItemCard._box(Color(0.12, 0.21, 0.24, 1.0), Color("6ee2c8"), 2))
	var view := picture(inventory.picture(item))
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(view)
	return hero


func _add_detail_actions(item: Interactable) -> void:
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	_detail_body.add_child(stack)
	var has_primary := false
	for entry: Dictionary in inventory.direct_uses(item):
		has_primary = true
		if entry.in_inventory:
			stack.add_child(_styled_button(entry.label, "amber",
					_combine.bind(entry.act, entry.host)))
		else:
			stack.add_child(_styled_button(entry.label, "amber", _do.bind(entry.act)))
	for action in item.actions:
		if Inventory.CARRIED in action.tags and action.matches(item.state):
			var tone := "primary" if not has_primary else "secondary"
			has_primary = true
			stack.add_child(_styled_button(action.label, tone, _perform.bind(item, action)))
	var hold_tone := "primary" if not has_primary else "secondary"
	stack.add_child(_styled_button(_verb, hold_tone, _select.bind(item)))
	var util := HBoxContainer.new()
	util.add_theme_constant_override("separation", 8)
	var examine := _styled_button("Examine", "secondary", _examine.bind(item))
	examine.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var drop := _styled_button("Drop", "muted", _drop.bind(item))
	drop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	util.add_child(examine)
	util.add_child(drop)
	stack.add_child(util)


func _styled_button(words: String, tone: String, then: Callable) -> Button:
	var button := Button.new()
	button.text = words
	button.custom_minimum_size = Vector2(0, 38)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 14)
	var colors := {
		"primary": [Color("1c5a54"), Color("26756d"), Color("6ee2c8")],
		"amber": [Color("5a3b16"), Color("764e1e"), Color("f0a44b")],
		"secondary": [Color(0.14, 0.185, 0.23), Color(0.20, 0.26, 0.32), Color(0.28, 0.37, 0.45)],
		"muted": [Color(0.105, 0.135, 0.17), Color(0.17, 0.21, 0.26), Color(0.22, 0.28, 0.34)],
	}
	var palette: Array = colors[tone]
	button.add_theme_stylebox_override("normal", ItemCard._box(palette[0], palette[2], 1))
	button.add_theme_stylebox_override("hover", ItemCard._box(palette[1], palette[2], 1))
	button.add_theme_stylebox_override("pressed", ItemCard._box(palette[1], palette[2], 2))
	button.pressed.connect(then)
	return button


func _short_badge(item: Interactable) -> String:
	for slot: ItemSlot in inventory.slots.values():
		if slot.owner_item == item and slot.content:
			return "PLAY" if item.state.get("on", false) else "IN"
	return ""


func _status_of(item: Interactable) -> String:
	for slot: ItemSlot in inventory.slots.values():
		if slot.owner_item == item:
			if slot.content:
				var state := "Playing" if item.state.get("on", false) else "Loaded"
				return "%s  ·  %s" % [state, slot.content.title]
			return "Empty %s slot" % slot.noun
	if item.has_meta(&"text"):
		var page := int(item.state.get("page", 0))
		return "Book  ·  Page %d" % (page - 1) if page >= 2 else "Readable book"
	if item.has_meta(&"recording"):
		return "Audio cassette"
	return ""


func _bar_number(item: Interactable) -> int:
	var idx := inventory.bar.items.find(item)
	return idx + 1 if idx >= 0 else 0


func _drag_combine(source: Interactable, target: Interactable) -> void:
	var host := inventory.combine(source, target)
	if host:
		inventory.browse(host)


func _examine(item: Interactable) -> void:
	resume()
	inventory.inspector.open(item, true)


func _combine(act: Callable, host: Interactable) -> void:
	act.call()
	inventory.browse(host)


func _drop(item: Interactable) -> void:
	resume()
	inventory.take_out(item)


func _do(act: Callable) -> void:
	resume()
	act.call()


func _perform(item: Interactable, action: InteractionAction) -> void:
	resume()
	performed.emit(item, action)


func _select(item: Interactable) -> void:
	resume()
	_then.call(item)
