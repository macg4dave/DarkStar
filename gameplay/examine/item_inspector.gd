class_name ItemInspector
extends PauseScreen
## Context-aware 3D item examiner. Works directly from first-person look (Examine key) or from the
## inventory without the free pointer. Supports smooth 3D rotation, zoom, pan, clicking TouchParts
## directly on the model, reading text/books, operating the item, and combining compatible items.

signal closed

const TURN := 0.008
const CLICK_DRAG := 6.0
const PRINT_SHADER := preload("res://rooms/office/print.gdshader")

var inventory: Inventory
var item: Interactable
var from_inventory := false
var writing_surface: WritingSurface
var writing_tool_item: Interactable
var writing_tool: WritingTool
var pivot := Node3D.new()
var camera := Camera3D.new()
var zoom := 1.0
var span := 1.0
var pan := Vector2.ZERO

var _view := SubViewport.new()
var _stage: TextureRect
var _orient := Basis.IDENTITY
var _model: Node3D
var _bounds := AABB()
var _title_label := Label.new()
var _details_label := Label.new()
var _part_tip := Label.new()
var _hint_label := Label.new()
var _actions_row := HBoxContainer.new()
var _sheet := PanelContainer.new()
var _sheet_text := Label.new()
var _part_box: MeshInstance3D
var _hovered_part: TouchPart
var _hovered_action: InteractionAction
var _press_pos := Vector2.ZERO
var _dragged := false
var _dragging := false
var _writing := false
var _last_uv := Vector2.INF
var _buttons: Dictionary[String, Button] = {}


func _ready() -> void:
	name = "ItemInspector"
	layer = 18
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	var shade := ColorRect.new()
	shade.color = Color("0c151df0")
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.size = Vector2i(1920, 1080)
	_view.msaa_3d = Viewport.MSAA_4X
	add_child(_view)
	_stage = picture(_view.get_texture())
	_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.z = 2.0
	_view.add_child(camera)
	_view.add_child(pivot)
	for side: int in [-1, 1]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-32 * side, -35 * side, 0)
		light.light_energy = 1.45 if side == 1 else 0.65
		_view.add_child(light)
	_build_hud()
	_build_sheet()


func _build_hud() -> void:
	_title_label = _make_label(34, Color("79e5cb"))
	_title_label.position = Vector2(44, 30)
	add_child(_title_label)
	_details_label = _make_label(19, Color(0.92, 0.96, 0.96))
	_details_label.position = Vector2(44, 80)
	add_child(_details_label)
	_part_tip = _make_label(18, InteractionHighlight.TINTS[InteractionHighlight.Style.AIMED])
	_part_tip.hide()
	add_child(_part_tip)
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = 44
	bottom.offset_right = -44
	bottom.offset_bottom = -22
	bottom.add_theme_constant_override("separation", 10)
	add_child(bottom)
	_actions_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions_row.add_theme_constant_override("separation", 10)
	bottom.add_child(_actions_row)
	_hint_label = _make_label(17, Color("bcdbdc"))
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom.add_child(_hint_label)


func _build_sheet() -> void:
	_sheet.hide()
	_sheet.set_anchors_preset(Control.PRESET_CENTER)
	_sheet.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sheet.grow_vertical = Control.GROW_DIRECTION_BOTH
	_sheet.custom_minimum_size = Vector2(620, 440)
	_sheet.add_theme_stylebox_override("panel", plate(Color("efe7d3"), 6, Vector2i(28, 24)))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(564, 392)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sheet.add_child(scroll)
	_sheet_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_sheet_text.custom_minimum_size.x = 550
	_sheet_text.add_theme_font_size_override("font_size", 20)
	_sheet_text.add_theme_color_override("font_color", Color("2a2622"))
	scroll.add_child(_sheet_text)
	add_child(_sheet)


func _make_label(pixels: int, tint: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_outline_color", Color("0c151d"))
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Open Examine Mode for an item. Returns to the inventory on close when opened from there.
func open(target: Interactable, return_to_inventory := false) -> void:
	if not is_instance_valid(target):
		return
	writing_surface = null
	writing_tool_item = null
	writing_tool = null
	_writing = false
	_last_uv = Vector2.INF
	item = target
	from_inventory = return_to_inventory
	zoom = 1.0
	pan = Vector2.ZERO
	_orient = Basis.IDENTITY
	_hovered_part = null
	_hovered_action = null
	_sheet.hide()
	_rebuild_model()
	if _bounds.size.y < _bounds.size.z * 0.5:
		_orient = Basis(Vector3.RIGHT, PI / 2)
	if item.state.has("print"):
		_orient = _orient * Basis(Vector3.UP, PI / 2)
	_frame()
	_refresh_ui()
	pause()


## Open Examine Mode directly on a real 3D WritingSurface with a carried WritingTool active.
func open_writing(surface: WritingSurface, tool_item: Interactable,
		return_to_inventory := true) -> void:
	if not is_instance_valid(surface) or not is_instance_valid(surface.keeper):
		return
	surface.ensure_texture()
	open(surface.keeper, return_to_inventory)
	writing_surface = surface
	writing_tool_item = tool_item
	writing_tool = tool_item.get_meta(&"tool") as WritingTool
	_orient = surface.transform.basis.inverse().orthonormalized()
	_frame()
	_refresh_ui()


func close() -> void:
	if not visible:
		return
	if writing_surface:
		writing_surface.finish_stroke()
		if inventory and writing_surface.keeper:
			inventory.refresh_picture(writing_surface.keeper)
	var focus_after := writing_surface.keeper if writing_surface else item
	writing_surface = null
	writing_tool_item = null
	writing_tool = null
	_writing = false
	_last_uv = Vector2.INF
	_sheet.hide()
	_clear_hover()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	var go_back := from_inventory
	from_inventory = false
	resume()
	closed.emit()
	if go_back and inventory:
		inventory.browse(focus_after)


## Look up a context button by its label, for tests.
func button_named(label: String) -> Button:
	return _buttons.get(label)


func _rebuild_model() -> void:
	if _model:
		_model.queue_free()
		_model = null
	_part_box = null
	var body := item.get_parent_node_3d()
	_model = ItemPicture.shape_of(body)
	pivot.add_child(_model)
	_bounds = ItemShape.seen(_model)
	span = maxf(0.05, _bounds.get_longest_axis_size() * 1.32)
	if item.state.has("contact"):
		for copy: MeshInstance3D in _model.get_children():
			var film := ShaderMaterial.new()
			film.shader = PRINT_SHADER
			var local := copy.transform.affine_inverse() * _point(item.state.contact)
			film.set_shader_parameter("contact", local)
			copy.material_overlay = film
	_model.position = -_bounds.get_center()
	_part_box = MeshInstance3D.new()
	_part_box.mesh = BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.58, 0.16, 0.38)
	mat.no_depth_test = true
	_part_box.material_override = mat
	_part_box.hide()
	_model.add_child(_part_box)


func _refresh_ui() -> void:
	if not is_instance_valid(item):
		return
	_title_label.text = item.title
	_details_label.text = _details_text()
	if writing_surface and writing_tool_item:
		_hint_label.text = (
				("Drag on page to %s with %s   ·   Right-drag to rotate   ·   "
				+ "Wheel to zoom   ·   %s or Esc to finish")
				% ["wipe" if writing_tool.wipes else "write", writing_tool_item.title,
						GameSettings.label(&"examine")]
		)
	else:
		_hint_label.text = (
				"Drag to rotate   ·   Click parts to operate   ·   Right-drag to pan   ·   "
				+ "Wheel to zoom   ·   %s or Esc to close" % GameSettings.label(&"examine")
		)
	_rebuild_actions()


func _details_text() -> String:
	var lines: Array[String] = []
	if writing_surface and writing_tool_item:
		lines.append("Using: " + writing_tool_item.title)
	var slot := _slot_of(item)
	if slot:
		if slot.content:
			var status := "Playing" if item.state.get("on", false) else "Loaded"
			lines.append("%s: %s" % [status, slot.content.title])
		else:
			lines.append("Empty %s slot" % slot.noun)
	if item.has_meta(&"recording"):
		var rec := item.get_meta(&"recording") as TapeRecording
		var wound := float(item.state.get("wound", 0.0))
		lines.append("Tape position: %s / %s" % [_clock(wound), _clock(rec.length())])
	if item.has_meta(&"text"):
		var page := int(item.state.get("page", 0))
		lines.append("Readable book" + (" (page %d)" % (page - 1) if page >= 2 else ""))
	if item.state.has("origin"):
		var body := item.get_parent_node_3d()
		var moved := body.global_position.distance_to(_point(item.state.origin))
		lines.append("Moved %.1f cm from first pickup" % (moved * 100))
	if item.state.has("contact"):
		lines.append("Last grip highlighted")
	if item.state.get("mounted", false):
		lines.append("Mount reported by computer")
	return "\n".join(lines) if lines else "No recorded handling"


func _rebuild_actions() -> void:
	for child in _actions_row.get_children():
		_actions_row.remove_child(child)
		child.queue_free()
	_buttons.clear()
	if _readable_text():
		_add_button("Hide text" if _sheet.visible else "Read text", _toggle_sheet)
	var seen_ids: Array[StringName] = []
	for action in item.actions:
		if action.mode == InteractionAction.Mode.MOVE or action.id == &"store":
			continue
		if action.id in seen_ids or not action.matches(item.state):
			continue
		seen_ids.append(action.id)
		_add_button(action.label, _run_action.bind(action))
	if inventory and inventory.kinds.has(item) and not writing_surface:
		var loc: String = item.state.get("location", "world")
		if loc in ["world", "storage"]:
			_add_button("Add to inventory", _take_to_inventory)
			_add_button("Hold", _hold_item)
		elif loc == "inventory":
			_add_button("Hold", _hold_item)
			_add_button("Drop", _drop_item)
	_add_button("Done" if writing_surface else "Close", close)


func _add_button(label: String, act: Callable) -> void:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(116, 40)
	for look: Array in [["normal", Color(0.2, 0.24, 0.28)], ["hover", Color(0.3, 0.36, 0.42)]]:
		button.add_theme_stylebox_override(look[0], plate(look[1], 4, Vector2i(14, 0)))
	button.pressed.connect(act)
	_actions_row.add_child(button)
	_buttons[label] = button


func _run_action(action: InteractionAction) -> void:
	if action.id == &"read" and item.has_meta(&"text") and inventory:
		resume()
		inventory.open_book_from_inspector(item, from_inventory)
		return
	if action.id == &"slot_insert":
		var slot := _slot_of(item)
		if slot and inventory:
			var candidates := inventory.matching().filter(slot.accepts)
			if candidates.size() == 1:
				slot.insert(candidates[0])
				_rebuild_model()
				_refresh_ui()
				return
			var return_inv := from_inventory
			resume()
			inventory.picker.choose(item.title, candidates, "Insert", func(chosen: Interactable) -> void:
				slot.insert(chosen)
				open(item, return_inv))
			return
	item.commit(action, {})
	_rebuild_model()
	_refresh_ui()


func _take_to_inventory() -> void:
	if inventory:
		inventory.move(item, "inventory")
		_refresh_ui()


func _hold_item() -> void:
	var target := item
	from_inventory = false
	close()
	if not inventory:
		return
	if target.state.get("location", "world") == "inventory":
		inventory.hand(target)
	else:
		inventory.player.interactor.hold(target)


func _drop_item() -> void:
	var target := item
	from_inventory = false
	close()
	if inventory:
		inventory.take_out(target)


func _readable_text() -> String:
	if item.has_meta(&"readable_text"):
		return str(item.get_meta(&"readable_text"))
	if item.state.has("words"):
		return str(item.state.words)
	return ""


func _toggle_sheet() -> void:
	if _sheet.visible:
		_sheet.hide()
	else:
		_sheet_text.text = _readable_text()
		_sheet.show()
	_rebuild_actions()


func _frame() -> void:
	pivot.basis = _orient
	camera.size = span / zoom
	camera.position = Vector3(pan.x, pan.y, 2.0)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("menu") or event.is_action_pressed("examine"):
		get_viewport().set_input_as_handled()
		if _sheet.visible:
			_toggle_sheet()
		else:
			close()
		return
	if _sheet.visible:
		if event is InputEventMouseButton and event.pressed and not _over_ui(event.position):
			get_viewport().set_input_as_handled()
			_toggle_sheet()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if _over_ui(mb.position) and not _dragging:
			return
		get_viewport().set_input_as_handled()
		_handle_mouse_button(mb)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging:
			get_viewport().set_input_as_handled()
			_handle_drag(mm)
		elif not _over_ui(mm.position):
			_update_hover(mm.position)
		else:
			_clear_hover()


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		zoom = minf(6.0, zoom * 1.2)
		_frame()
	elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom = maxf(0.6, zoom / 1.2)
		_frame()
	elif mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if mb.pressed:
			_press_pos = mb.position
			_dragged = false
			if writing_surface and mb.button_index == MOUSE_BUTTON_LEFT:
				var uv := _surface_uv(mb.position)
				if uv != Vector2.INF:
					_writing = true
					_dragging = true
					writing_surface.stroke_uv(uv, uv, writing_tool)
					_last_uv = uv
					return
			_writing = false
			_dragging = true
		else:
			var was_click := mb.button_index == MOUSE_BUTTON_LEFT and not _dragged and not _writing
			_dragging = false
			_writing = false
			_last_uv = Vector2.INF
			if was_click and _hovered_action:
				_run_action(_hovered_action)
				_update_hover(mb.position)


func _handle_drag(mm: InputEventMouseMotion) -> void:
	if _writing and writing_surface and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
		var uv := _surface_uv(mm.position)
		if uv != Vector2.INF:
			var from := uv if _last_uv == Vector2.INF else _last_uv
			writing_surface.stroke_uv(from, uv, writing_tool)
			_last_uv = uv
		else:
			_last_uv = Vector2.INF
		return
	if mm.position.distance_to(_press_pos) > CLICK_DRAG:
		_dragged = true
		_clear_hover()
	var turn_mask := MOUSE_BUTTON_MASK_RIGHT if writing_surface else MOUSE_BUTTON_MASK_LEFT
	if mm.button_mask & turn_mask:
		_orient = (Basis(Vector3.UP, mm.relative.x * TURN)
				* Basis(Vector3.RIGHT, mm.relative.y * TURN) * _orient).orthonormalized()
	elif not writing_surface and (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT):
		var height := get_viewport().get_visible_rect().size.y
		pan += Vector2(-mm.relative.x, mm.relative.y) * camera.size / height
		pan = pan.limit_length(span * 0.55)
	_frame()


## Raycast a screen point onto the real 3D WritingSurface plane on the inspected model.
func _surface_uv(screen_pos: Vector2) -> Vector2:
	if not writing_surface or not _model:
		return Vector2.INF
	var rect := _stage.get_global_rect()
	if rect.size.x <= 0 or rect.size.y <= 0:
		return Vector2.INF
	var vp_pos := (screen_pos - rect.position) / rect.size * Vector2(_view.size)
	var ray_from := camera.project_ray_origin(vp_pos)
	var ray_dir := camera.project_ray_normal(vp_pos)
	var surface_xform := _model.global_transform * writing_surface.transform
	var back := surface_xform.affine_inverse()
	var hit: Variant = Plane(Vector3.BACK).intersects_ray(back * ray_from, back.basis * ray_dir)
	if hit == null:
		return Vector2.INF
	var half := writing_surface.size / 2
	if absf(hit.x) > half.x or absf(hit.y) > half.y:
		return Vector2.INF
	return Vector2(hit.x / writing_surface.size.x + 0.5, 0.5 - hit.y / writing_surface.size.y)


func _update_hover(screen_pos: Vector2) -> void:
	if not is_instance_valid(item) or not _model:
		_clear_hover()
		return
	var rect := _stage.get_global_rect()
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	var vp_pos := (screen_pos - rect.position) / rect.size * Vector2(_view.size)
	var ray_from := camera.project_ray_origin(vp_pos)
	var ray_dir := camera.project_ray_normal(vp_pos)
	var inv := _model.global_transform.affine_inverse()
	var local_from := inv * ray_from
	var local_dir := (inv.basis * ray_dir).normalized()
	var best_part: TouchPart = null
	var best_action: InteractionAction = null
	var nearest := INF
	for marker in item.points:
		var part := marker as TouchPart
		if not part:
			continue
		var action := _part_action(part.name)
		if not action:
			continue
		var box := AABB(part.position - part.size / 2, part.size).grow(TouchPart.MARGIN)
		var hit: Variant = box.intersects_ray(local_from, local_dir)
		if hit != null:
			var dist := local_from.distance_to(hit as Vector3)
			if dist < nearest:
				nearest = dist
				best_part = part
				best_action = action
	if best_part:
		_hovered_part = best_part
		_hovered_action = best_action
		_part_box.position = best_part.position
		(_part_box.mesh as BoxMesh).size = best_part.size + Vector3.ONE * 0.004
		_part_box.show()
		_part_tip.text = "%s: %s" % [String(best_part.name), best_action.label]
		_part_tip.position = screen_pos + Vector2(18, -10)
		_part_tip.show()
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	else:
		_clear_hover()


func _clear_hover() -> void:
	_hovered_part = null
	_hovered_action = null
	if _part_box:
		_part_box.hide()
	_part_tip.hide()
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _part_action(part_name: StringName) -> InteractionAction:
	for action in item.actions:
		if action.point == part_name and action.matches(item.state):
			return action
	return null


func _over_ui(pos: Vector2) -> bool:
	if _actions_row.get_global_rect().has_point(pos):
		return true
	if _sheet.visible and _sheet.get_global_rect().has_point(pos):
		return true
	return false


static func _slot_of(target: Interactable) -> ItemSlot:
	var parent := target.get_parent()
	if not parent:
		return null
	for child in parent.get_children():
		if child is ItemSlot:
			return child as ItemSlot
	return null


static func _point(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


static func _clock(seconds: float) -> String:
	var whole := maxi(0, int(seconds))
	return "%d:%02d" % [whole / 60, whole % 60]
