extends PauseScreen
## Inspect a frozen copy of the visible surfaces without moving the physical object.

const TURN := 0.008
var pivot := Node3D.new()
var camera := Camera3D.new()

var zoom := 1.0
var span := 1.0
var pitch := 0.0
var yaw := 0.0
var pan := Vector2.ZERO


func show_item(item: Interactable) -> void:
	name = "Inspection"
	layer = 18
	process_mode = Node.PROCESS_MODE_ALWAYS
	pause()
	var shade := ColorRect.new()
	shade.color = Color("0c151df5")
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var view := SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.size = Vector2i(1920, 1080)
	view.msaa_3d = Viewport.MSAA_4X
	add_child(view)
	var shown := picture(view.get_texture())
	shown.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shown)
	view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.z = 2
	view.add_child(pivot)
	for side: int in [-1, 1]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-32 * side, -35 * side, 0)
		light.light_energy = 1.45 if side == 1 else 0.65
		view.add_child(light)
	var body := item.get_parent_node_3d()
	var bounds := _copy(body, item.state)
	span = bounds.get_longest_axis_size() * 1.32
	if bounds.size.y < bounds.size.z * 0.5:
		pitch = PI / 2
	if item.state.has("print"):
		# The top of a printed page points along X.
		yaw = PI / 2
	_frame()
	_label(item.title, 36, 34, Color("79e5cb"))
	var details := "No recorded handling"
	if item.state.has("origin"):
		var moved := body.global_position.distance_to(_point(item.state.origin))
		details = "Moved %.1f cm from first pickup" % (moved * 100)
	if item.state.has("contact"):
		details += "\nLast grip highlighted"
	if item.state.get("mounted", false):
		details += "\nMount reported by computer"
	_label(details, 88, 21, Color.WHITE)
	_label("Drag to rotate     Right drag to pan     Wheel to zoom     Esc to close",
			-62, 22, Color("bcdbdc"))


func _point(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


func _copy(body: Node3D, state: Dictionary) -> AABB:
	var model := ItemPicture.shape_of(body)
	pivot.add_child(model)
	var bounds := ItemShape.seen(model)
	if state.has("contact"):
		for copy: MeshInstance3D in model.get_children():
			var film := ShaderMaterial.new()
			film.shader = preload("print.gdshader")
			var local := copy.transform.affine_inverse() * _point(state.contact)
			film.set_shader_parameter("contact", local)
			copy.material_overlay = film
	model.position = -bounds.get_center()
	return bounds


func _label(words: String, y: int, pixels: int, tint: Color) -> void:
	var label := Label.new()
	label.text = words
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_outline_color", Color("0c151d"))
	label.add_theme_constant_override("outline_size", 6)
	if y < 0:
		label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	label.offset_left = 48
	label.offset_top = y
	add_child(label)


func _frame() -> void:
	pivot.basis = Basis(Vector3.RIGHT, pitch) * Basis(Vector3.UP, yaw)
	camera.size = span / zoom
	camera.position = Vector3(pan.x, pan.y, 2)


func _input(event: InputEvent) -> void:
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("menu"):
		queue_free()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = minf(6, zoom * 1.2)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = maxf(0.7, zoom / 1.2)
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			yaw += event.relative.x * TURN
			pitch += event.relative.y * TURN
		elif event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			var height := get_viewport().get_visible_rect().size.y
			pan += Vector2(-event.relative.x, event.relative.y) * camera.size / height
			pan = pan.limit_length(span * 0.55)
	_frame()
