class_name PauseScreen
extends CanvasLayer
## A window that stops play while it is open, and gives the mouse back when it goes. It also holds
## the parts that such windows and the bar are made of.

var _mouse: Input.MouseMode


func _exit_tree() -> void:
	if visible:
		resume()


## Show the window and stop play.
func pause() -> void:
	# Pausing first releases the free pointer back to mouse-look.
	get_tree().paused = true
	_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	show()


func resume() -> void:
	hide()
	get_viewport().gui_release_focus()
	Input.mouse_mode = _mouse
	get_tree().paused = false


## A flat background, with this much room sideways and up or down around what is on it.
static func plate(fill: Color, corner := 4, room := Vector2i(10, 0),
		border := Color.TRANSPARENT, width := 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(corner)
	if room.x:
		box.content_margin_left = room.x
		box.content_margin_right = room.x
	if room.y:
		box.content_margin_top = room.y
		box.content_margin_bottom = room.y
	if width > 0:
		box.border_color = border
		box.set_border_width_all(width)
	return box


## A container that keeps its content this far from its edges, sideways and up or down.
static func inset(room: Vector2i) -> MarginContainer:
	var made := MarginContainer.new()
	for edge: String in ["left", "right"]:
		made.add_theme_constant_override("margin_" + edge, room.x)
	for edge: String in ["top", "bottom"]:
		made.add_theme_constant_override("margin_" + edge, room.y)
	return made


## A picture that fills the space it gets without being stretched.
static func picture(texture: Texture2D = null) -> TextureRect:
	var view := TextureRect.new()
	view.texture = texture
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return view
