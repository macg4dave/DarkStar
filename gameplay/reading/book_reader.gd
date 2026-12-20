class_name BookReader
extends CanvasLayer
## Shows a BookText as an open book, two pages at a time, and pauses play. The book remembers the
## page it was left at.

signal closed

const SERIF := preload("res://assets/office/font_serif.otf")
const FLIP := preload("res://assets/office/office_book_flip1.ogg")
const PAPER := Color("efe7d3")
const INK := Color("2a2622")
const COVER := Color("4a2f24")
const PAGE := Vector2(660, 880)
const MARGIN := Vector2(62, 60)
## Room for text on a page, above the page number.
const AREA := Vector2(536, 730)
const BODY := 25
const HEADING := 36
const GAP := 14.0

var item: Interactable
## Every page is a list of blocks with words, size and, on the contents page, the page to go to.
var pages: Array[Array] = []
## The left page of the two on show. Always even.
var left := 0
var sides: Array[VBoxContainer] = []
var _numbers: Array[Label] = []
var _buttons: Dictionary[String, Button] = {}
var _previous_mouse: Input.MouseMode
var _sound := AudioStreamPlayer.new()


func _ready() -> void:
	layer = 19
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	_sound.stream = FLIP
	_sound.volume_db = -16
	add_child(_sound)
	var shade := ColorRect.new()
	shade.color = Color("0c151de8")
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	center.add_child(column)
	var cover := PanelContainer.new()
	cover.add_theme_stylebox_override("panel", _box(COVER, 12, 8))
	column.add_child(cover)
	var open := HBoxContainer.new()
	open.add_theme_constant_override("separation", 0)
	cover.add_child(open)
	for side in 2:
		open.add_child(_make_side(side))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	column.add_child(row)
	for entry: Array in [["Previous page", turn.bind(-1)], ["Close", close],
			["Next page", turn.bind(1)]]:
		var button := Button.new()
		button.text = entry[0]
		button.custom_minimum_size = Vector2(170, 42)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(entry[1])
		row.add_child(button)
		_buttons[entry[0]] = button


func _exit_tree() -> void:
	if visible:
		_release()


func open(book: Interactable, text: BookText) -> void:
	item = book
	pages = flow(text)
	left = clampi(int(item.state.get("page", 0)), 0, pages.size() - 1)
	left -= left % 2
	get_tree().paused = true
	_previous_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()
	_sound.play()
	_fill()


func close() -> void:
	_release()
	closed.emit()


func turn(by: int) -> void:
	go_to(left + by * 2)


func go_to(page: int) -> void:
	page -= posmod(page, 2)
	if page < 0 or page >= pages.size() or page == left:
		return
	left = page
	item.state.page = left
	_sound.play()
	_fill()


## Divide a book into pages: a title page, the contents, then each section from a new page.
static func flow(text: BookText) -> Array[Array]:
	var body: Array[Array] = []
	var starts: Array[int] = []
	for section in text.sections:
		starts.append(body.size() + 2)
		var page: Array[Dictionary] = [{"words": section.title, "size": HEADING}]
		var used := height_of(section.title, HEADING) + GAP
		for part: String in (section.text as String).strip_edges().split("\n\n", false):
			var rest := part.strip_edges()
			while rest:
				var fits := _fitting(rest, AREA.y - used)
				if fits == 0:
					body.append(page)
					page = []
					used = 0.0
					continue
				var words := rest.left(fits).strip_edges()
				page.append({"words": words, "size": BODY})
				used += height_of(words, BODY) + GAP
				rest = rest.substr(fits).strip_edges()
		if page:
			body.append(page)
	var front: Array[Dictionary] = [{"words": text.title, "size": 58}]
	if text.subtitle:
		front.append({"words": text.subtitle, "size": 28})
	var contents: Array[Dictionary] = [{"words": "Contents", "size": HEADING}]
	for i in starts.size():
		contents.append({"words": text.sections[i].title, "size": BODY, "to": starts[i]})
	var all: Array[Array] = [front, contents]
	all.append_array(body)
	return all


static func height_of(words: String, size: int) -> float:
	return SERIF.get_multiline_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, AREA.x, size).y


## How many characters fit in a height, ending between two words. Zero asks for a new page.
static func _fitting(words: String, room: float) -> int:
	if height_of(words, BODY) <= room:
		return words.length()
	var low := 0
	var high := words.length()
	while high - low > 1:
		var middle := (low + high) >> 1
		if height_of(words.left(middle), BODY) <= room:
			low = middle
		else:
			high = middle
	var end := maxi(words.rfind(" ", low), words.rfind("\n", low))
	# Do not leave a single line behind at the foot of a page.
	if end <= 0 or height_of(words.left(end), BODY) < SERIF.get_height(BODY) * 1.5:
		return 0 if room < AREA.y else maxi(low, 1)
	return end


func _fill() -> void:
	for side in 2:
		var column := sides[side]
		for child in column.get_children():
			column.remove_child(child)
			child.queue_free()
		var page := left + side
		_numbers[side].text = str(page - 1) if page >= 2 and page < pages.size() else ""
		column.alignment = (
				BoxContainer.ALIGNMENT_CENTER if page == 0 else BoxContainer.ALIGNMENT_BEGIN)
		if page >= pages.size():
			continue
		for block: Dictionary in pages[page]:
			column.add_child(_link(block) if block.has("to") else _words(block, page == 0))
	_buttons["Previous page"].disabled = left == 0
	_buttons["Next page"].disabled = left + 2 >= pages.size()


func _words(block: Dictionary, centred: bool) -> Label:
	var label := Label.new()
	label.text = block.words
	label.add_theme_font_override("font", SERIF)
	label.add_theme_font_size_override("font_size", block.size)
	label.add_theme_color_override("font_color", INK)
	label.add_theme_constant_override("line_spacing", 0)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.custom_minimum_size.x = AREA.x
	if centred:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


func _link(block: Dictionary) -> Button:
	var button := Button.new()
	button.text = "%s   %d" % [block.words, block.to - 1]
	button.flat = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", SERIF)
	button.add_theme_font_size_override("font_size", block.size)
	button.add_theme_color_override("font_color", INK)
	for mood: String in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(mood, Color("8a3b12"))
	button.pressed.connect(go_to.bind(block.to))
	return button


func _make_side(side: int) -> Control:
	var sheet := PanelContainer.new()
	sheet.custom_minimum_size = PAGE
	sheet.add_theme_stylebox_override("panel", _box(PAPER, 0, 3))
	# The paper darkens towards the fold.
	var fold := TextureRect.new()
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.085])
	ramp.colors = PackedColorArray([Color(0.25, 0.17, 0.1, 0.3), Color(0.25, 0.17, 0.1, 0)])
	var picture := GradientTexture2D.new()
	picture.gradient = ramp
	fold.texture = picture
	fold.flip_h = side == 0
	fold.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.add_child(fold)
	var inset := MarginContainer.new()
	for edge: String in ["left", "right"]:
		inset.add_theme_constant_override("margin_" + edge, int(MARGIN.x))
	inset.add_theme_constant_override("margin_top", int(MARGIN.y))
	inset.add_theme_constant_override("margin_bottom", 34)
	sheet.add_child(inset)
	var column := VBoxContainer.new()
	inset.add_child(column)
	var text := VBoxContainer.new()
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", int(GAP))
	column.add_child(text)
	sides.append(text)
	var number := Label.new()
	number.add_theme_font_override("font", SERIF)
	number.add_theme_font_size_override("font_size", 20)
	number.add_theme_color_override("font_color", INK)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(number)
	_numbers.append(number)
	return sheet


static func _box(colour: Color, inset: int, corner: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = colour
	box.set_content_margin_all(inset)
	box.set_corner_radius_all(corner)
	return box


func _release() -> void:
	hide()
	Input.mouse_mode = _previous_mouse
	get_tree().paused = false


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var step := 0
	if event.is_action_pressed("menu"):
		get_viewport().set_input_as_handled()
		close()
		return
	if event is InputEventMouseButton and event.pressed:
		step = int(event.button_index == MOUSE_BUTTON_WHEEL_DOWN) \
				- int(event.button_index == MOUSE_BUTTON_WHEEL_UP)
	elif event is InputEventKey:
		if event.pressed and not event.echo:
			step = int(event.keycode in [KEY_RIGHT, KEY_PAGEDOWN] or event.is_action("interact")) \
					- int(event.keycode in [KEY_LEFT, KEY_PAGEUP])
		get_viewport().set_input_as_handled()
	if step:
		get_viewport().set_input_as_handled()
		turn(step)
