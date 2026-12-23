class_name OfficePrinter
extends Node3D
## The colour inkjet in the room. It takes pages from the computer one at a time when powered and
## loaded with paper in its rear feeder. Each sheet feeds down from the rear tray, reveals ink
## progressively only after passing under the moving printhead, and stacks onto the output tray.

## Most sheets in the room, because each is saved.
const MOST := 30
const SHEET := Vector3(0.297, 0.001, 0.21)
const REVEAL_SHADER := preload("res://rooms/office/print_reveal.gdshader")
const FEEDER_SPOT := "printer_feeder"
## Seconds for feeding a sheet in, printing one strip, and stepping the rollers.
const FEED_TIME := 0.36
const CROSS := 1.05
const ROLL := 0.12
## The middle of the sheet when its edge is at the mouth, and when it lies in the tray.
const INSIDE := -0.0185
const OUT := 0.235
const LEVEL := 0.085
## Printhead carriage travel in the model's local X (parked at the right capping station).
const PARK_X := 0.098
const LEFT_X := -0.094
const RIGHT_X := 0.092
const LID_HINGE := Vector3(0, 0.18, -0.094)
const ROLLER_AXLE := Vector3(0, 0.094, 0.133)
const ROLLER_STEP := 1.09
const RIBBON_SEGMENTS := 12
const FEED_TILT := deg_to_rad(-6.0)
const FEED_TOP := Vector3(-0.123, 0.255, 0.0)
const FEED_THROAT := Vector3(-0.112, 0.115, 0.0)

var lid: MeshInstance3D
var head: MeshInstance3D
var rollers: MeshInstance3D
var cover: Interactable
var feed: Interactable
var feeder: Interactable
var page: MeshInstance3D
var carriage: Tween
var powered := false
var pages: Array[LooseProp] = []
var machine: VirtualMachine
var sound := InkjetSound.new()
## What is currently being printed, and pages waiting in line behind it.
var _shown: PrintedPage
var _queue: Array[PrintedPage] = []
var _asked := false
## Where to look next for a sheet that makes way for a new one.
var _turn := 0
var _lid_angle := 0.0
var _lid_tween: Tween
var _roller_angle := 0.0
var _ribbon_mesh: ImmediateMesh
var _ribbon_node: MeshInstance3D
var _last_head_x := INF
## Loaded paper stack and animated feed-in sheet in the rear feeder.
var _stack_mesh: MeshInstance3D
var _feed_sheet: MeshInstance3D
var _feeder_body: StaticBody3D
var _reveal_mat: ShaderMaterial
var _sweep_dir := 0.0


func setup(printer: LayoutBlock, computer: VirtualMachine) -> void:
	add_to_group(HeldUse.GROUP)
	position = printer.position
	machine = computer
	machine.changed.connect(_connected)
	machine.restarted.connect(_connected)
	machine.printed.connect(_receive)
	lid = printer.find_child("Lid", true, false) as MeshInstance3D
	head = printer.find_child("Carriage", true, false) as MeshInstance3D
	rollers = printer.find_child("Rollers", true, false) as MeshInstance3D
	if head:
		head.position.x = PARK_X
		_setup_ribbon()
	var cover_body := OfficeControl.target(self, "PrinterCover", Vector3(0.016, 0.2, 0),
			Vector3(0.22, 0.016, 0.31))
	cover = OfficeControl.make(cover_body, "Printer lid", "Open", "Close", false)
	cover.models = [lid]
	cover.changed.connect(func(_action: InteractionAction, _decision: Dictionary) -> void:
		_position_lid(false))
	cover.restored.connect(func() -> void: _position_lid(true))
	var control := OfficeControl.target(self, "PaperFeed", Vector3(0.033, 0.789 - position.y, -0.175),
			Vector3(0.054, 0.013, 0.023))
	feed = OfficeControl.press(control, "Printer", "Feed a sheet")
	feed.changed.connect(_feed)
	feed.state.count = 0
	feed.state.paper = 0
	feed.restored.connect(_restore)
	_setup_feeder()
	page = PaperSheet.make_visual(Finish.named("paper"), null, 0.009, 1)
	page.visible = false
	add_child(page)
	sound.position = Vector3(0, 0.12, 0)
	add_child(sound)
	_position_lid(true)
	_refresh_stack()


func _setup_feeder() -> void:
	_feeder_body = OfficeControl.target(self, "PaperTray", Vector3(-0.132, 0.255, 0.0),
			Vector3(0.045, 0.21, 0.23))
	feeder = OfficeControl.press(_feeder_body, "Paper feeder", "Load paper")
	feeder.changed.connect(_use_feeder)
	# Stack of loaded sheets standing in the angled rear feeder.
	_stack_mesh = Finish.block(Vector3(0.002, 0.232, 0.21), "paper")
	_stack_mesh.name = "LoadedPaper"
	_stack_mesh.position = FEED_TOP
	_stack_mesh.rotation.z = FEED_TILT
	_stack_mesh.visible = false
	add_child(_stack_mesh)
	# Single sheet animated sliding down from the rear feeder into the throat.
	_feed_sheet = Finish.block(Vector3(0.0006, 0.232, 0.21), "paper")
	_feed_sheet.name = "FeedingSheet"
	_feed_sheet.position = FEED_TOP
	_feed_sheet.rotation.z = FEED_TILT
	_feed_sheet.visible = false
	add_child(_feed_sheet)


func _process(_delta: float) -> void:
	if head and _ribbon_mesh and not is_equal_approx(head.position.x, _last_head_x):
		_last_head_x = head.position.x
		_draw_ribbon(head.position.x)
	if _reveal_mat and head and _sweep_dir != 0.0:
		var u := clampf(inverse_lerp(RIGHT_X, LEFT_X, head.position.x), 0.0, 1.0)
		_reveal_mat.set_shader_parameter("head_u", u)


func supply(live: bool) -> void:
	powered = live
	_refresh()


func paper_count() -> int:
	return int(feed.state.get("paper", 0))


## Whether a page is on its way through, which a save would lose.
func working() -> bool:
	return not _queue.is_empty() or (carriage != null and carriage.is_valid())


func _ready_to_print() -> bool:
	return powered and paper_count() > 0 and not page.visible and not _feed_sheet.visible


func _refresh() -> void:
	feed.state.disabled = not _ready_to_print()
	_refresh_stack()
	if carriage and carriage.is_valid():
		if powered:
			carriage.play()
		else:
			carriage.pause()
	if not _ready_to_print():
		return
	if not _queue.is_empty():
		var waiting: PrintedPage = _queue.pop_front()
		_print(waiting)
	elif not _asked and machine.state == VirtualMachine.State.RUNNING:
		_asked = true
		machine.take_page()


func _refresh_stack() -> void:
	var loaded := paper_count()
	if _stack_mesh:
		_stack_mesh.visible = loaded > 0
		if loaded > 0:
			_stack_mesh.scale.x = clampf(float(loaded) * 0.6, 0.5, 5.5)
	if feeder and feeder.actions.size() > 0:
		feeder.actions[0].label = "Take paper" if loaded > 0 else "Load paper"


func _is_blank_paper(item: Interactable) -> bool:
	return item != null and bool(item.get_meta(&"blank_paper", false)) and not item.state.has("print")


## Allow any held blank sheet of paper to be loaded directly into the rear paper feeder.
func held_uses(held: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	if not _is_blank_paper(held) or not _feeder_body:
		return found
	var boxes := ItemShape.boxes(_feeder_body)
	found.append(HeldUse.make("Load paper", _feeder_body.global_transform, boxes,
			load_paper.bind(held)).named("Paper feeder", load_paper.bind(held)))
	return found


## Load a blank sheet into the rear feeder and start printing any waiting job.
func load_paper(sheet_item: Interactable) -> void:
	if not _is_blank_paper(sheet_item):
		return
	var inventory := _inventory()
	if inventory:
		sheet_item.state.spot = FEEDER_SPOT
		inventory.move(sheet_item, ItemSlot.LOCATION)
	feed.state.paper = paper_count() + 1
	_refresh()


func _use_feeder(_action: InteractionAction, _decision: Dictionary) -> void:
	var inventory := _inventory()
	if paper_count() > 0:
		feed.state.paper = paper_count() - 1
		var stored := _take_stored_paper()
		if stored and inventory:
			inventory.give(stored)
		else:
			var sheet := _spawn(_tray_pose())
			_dress(sheet, null)
			feed.state.count = pages.size()
			if inventory:
				inventory.give(sheet.get_node("Interactable") as Interactable)
		_refresh()
		return
	if inventory:
		inventory.ask("Paper feeder", _is_blank_paper, load_paper)


func _take_stored_paper() -> Interactable:
	for node in get_tree().get_nodes_in_group("interactable"):
		var item := node as Interactable
		if item and item.state.get("location", "") == ItemSlot.LOCATION \
				and item.state.get("spot", "") == FEEDER_SPOT:
			return item
	return null


func _connected() -> void:
	# The new start knows nothing of an earlier request.
	_asked = false
	_refresh()


func _receive(printed: PrintedPage) -> void:
	_asked = false
	_queue.append(printed)
	_refresh()


func _position_lid(instant := false) -> void:
	var target := -1.14 if cover.state.on else 0.0
	if _lid_tween and _lid_tween.is_valid():
		_lid_tween.kill()
	if instant:
		_set_lid_angle(target)
	else:
		_lid_tween = create_tween()
		_lid_tween.tween_method(_set_lid_angle, _lid_angle, target, 0.26) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var body := cover.get_parent_node_3d()
	body.position = Vector3(-0.058, 0.29, 0) if cover.state.on else Vector3(0.016, 0.2, 0)
	body.rotation.z = 1.14 if cover.state.on else 0.0
	# Printing sounds slightly louder with the access cover open.
	sound.volume_db = 3.5 if cover.state.on else 0.0
	_refresh()


func _set_lid_angle(angle: float) -> void:
	_lid_angle = angle
	if lid:
		var turn := Basis(Vector3.RIGHT, angle)
		lid.transform = Transform3D(turn, LID_HINGE - turn * LID_HINGE)


func _set_roller_angle(angle: float) -> void:
	_roller_angle = angle
	if rollers:
		var turn := Basis(Vector3.RIGHT, angle)
		rollers.transform = Transform3D(turn, ROLLER_AXLE - turn * ROLLER_AXLE)


func _feed(_action: InteractionAction, _decision: Dictionary) -> void:
	if not feed.state.disabled:
		_print(null)


## Consume one sheet from the rear feeder, pull it down into the throat, then print strip by strip.
func _print(printed: PrintedPage) -> void:
	if paper_count() <= 0:
		return
	feed.state.paper = paper_count() - 1
	_refresh_stack()
	_shown = printed
	feed.state.disabled = true
	_feed_sheet.position = FEED_TOP
	_feed_sheet.visible = true
	carriage = create_tween()
	carriage.tween_callback(sound.roll)
	carriage.tween_property(_feed_sheet, "position", FEED_THROAT, FEED_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	carriage.tween_callback(_begin_sheet.bind(printed))
	var strip := SHEET.x / PrintedPage.STRIPS
	var side := -1
	var started_head := false
	for i in PrintedPage.STRIPS:
		if printed and printed.inked and printed.inked[i]:
			if head and not started_head:
				started_head = true
				carriage.tween_property(head, "position:x", LEFT_X, 0.18) \
						.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
				side = 1
			# Moving LEFT_X -> RIGHT_X decreases UV.x (-1.0); RIGHT_X -> LEFT_X increases UV.x (+1.0).
			var dir := -1.0 if side > 0 else 1.0
			carriage.tween_callback(_start_strip.bind(i, dir))
			carriage.tween_callback(sound.cross)
			if head:
				var goal_x := RIGHT_X if side > 0 else LEFT_X
				side = -side
				carriage.tween_property(head, "position:x", goal_x, CROSS) \
						.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			else:
				carriage.tween_interval(CROSS)
		carriage.tween_callback(_finish_strip.bind(i + 1))
		carriage.tween_callback(sound.roll)
		var place := minf(INSIDE + strip * (i + 1), OUT)
		var roll_end := _roller_angle + ROLLER_STEP
		if rollers:
			carriage.tween_property(page, "position:x", place, ROLL)
			carriage.parallel().tween_method(_set_roller_angle, _roller_angle, roll_end, ROLL)
			_roller_angle = roll_end
		else:
			carriage.tween_property(page, "position:x", place, ROLL)
	if head and started_head:
		carriage.tween_property(head, "position:x", PARK_X, 0.25) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	carriage.tween_callback(_finish)


func _begin_sheet(printed: PrintedPage) -> void:
	_feed_sheet.visible = false
	page.position = Vector3(INSIDE, LEVEL, 0)
	_sweep_dir = 0.0
	if printed:
		_reveal_mat = ShaderMaterial.new()
		_reveal_mat.shader = REVEAL_SHADER
		_reveal_mat.set_shader_parameter("albedo_texture", ImageTexture.create_from_image(printed.image))
		_reveal_mat.set_shader_parameter("progress", 0.0)
		_reveal_mat.set_shader_parameter("strip_height", 1.0 / float(PrintedPage.STRIPS))
		_reveal_mat.set_shader_parameter("head_u", 1.0)
		_reveal_mat.set_shader_parameter("sweep_dir", 0.0)
		page.set_surface_override_material(0, _reveal_mat)
		page.set_surface_override_material(1, Finish.named("paper"))
	else:
		_reveal_mat = null
		PaperSheet.apply_surface(page, Finish.named("paper"), null)
	page.visible = true


func _start_strip(strip_index: int, dir: float) -> void:
	_sweep_dir = dir
	if _reveal_mat:
		_reveal_mat.set_shader_parameter("progress", float(strip_index) / float(PrintedPage.STRIPS))
		_reveal_mat.set_shader_parameter("sweep_dir", dir)
		_reveal_mat.set_shader_parameter("head_u", 1.0 if dir < 0.0 else 0.0)


func _finish_strip(done_strips: int) -> void:
	_sweep_dir = 0.0
	if _reveal_mat:
		_reveal_mat.set_shader_parameter("progress", float(done_strips) / float(PrintedPage.STRIPS))
		_reveal_mat.set_shader_parameter("sweep_dir", 0.0)


func _finish() -> void:
	# Deposit the finished sheet directly onto the output tray stack so the next page can print
	# immediately when more paper is loaded.
	var sheet := _spawn(_tray_pose())
	_dress(sheet, _shown)
	_shown = null
	_reveal_mat = null
	_sweep_dir = 0.0
	feed.state.count = pages.size()
	page.visible = false
	# A finished tween still counts as valid here, so forget it.
	carriage = null
	_refresh()


## Place a finished sheet cleanly on top of any sheets already resting in the output tray.
func _tray_pose() -> Transform3D:
	var tray_center := global_transform * Vector3(OUT, LEVEL, 0.0)
	var stacked := 0
	for existing in pages:
		if not is_instance_valid(existing):
			continue
		var item := existing.get_node_or_null("Interactable") as Interactable
		if item and item.state.get("location", "world") != "world":
			continue
		var delta := existing.global_position - tray_center
		if Vector2(delta.x, delta.z).length() < 0.14 and absf(delta.y) < 0.06:
			stacked += 1
	var jitter := float((stacked * 37) % 11 - 5)
	var offset := Vector3(OUT + jitter * 0.0003, LEVEL + stacked * 0.0014, jitter * 0.0004)
	var yaw := jitter * 0.003
	return global_transform * Transform3D(Basis(Vector3.UP, yaw), offset)


func _restore() -> void:
	if carriage:
		carriage.kill()
		carriage = null
	_queue.clear()
	_shown = null
	_reveal_mat = null
	_sweep_dir = 0.0
	if head:
		head.position.x = PARK_X
	_feed_sheet.visible = false
	page.visible = false
	page.position = Vector3(OUT, LEVEL, 0)
	_refresh()


func _saved(state: Dictionary) -> PrintedPage:
	return PrintedPage.unpack(state.print, state.get("words", "")) if state.has("print") else null


func set_sheet_count(count: int) -> void:
	while pages.size() > count:
		var extra: LooseProp = pages.pop_back()
		remove_child(extra)
		extra.queue_free()
	while pages.size() < count:
		_spawn()


func _inventory() -> Inventory:
	return get_tree().get_first_node_in_group(Inventory.OWNER) as Inventory


## Take away the sheet that is missed least and return its number. Blank sheets lying about go
## first, then printed ones. What the player holds, carries or has put away goes last.
func _clear_one() -> int:
	var inventory := _inventory()
	var least := 4
	var found := 0
	for i in MOST:
		var number := (_turn + i) % MOST
		var item := pages[number].get_node("Interactable") as Interactable
		var kept: bool = item.state.get("location", "world") != "world" \
				or (inventory != null and inventory.player.interactor.in_hand() == item)
		var worth := int(item.state.has("print")) + 2 * int(kept)
		if worth < least:
			least = worth
			found = number
	_turn = (found + 1) % MOST
	var old := pages[found]
	remove_child(old)
	old.queue_free()
	return found


func _spawn(at := Transform3D.IDENTITY) -> LooseProp:
	var number := pages.size()
	if number == MOST:
		number = _clear_one()
	var pose := at if at != Transform3D.IDENTITY else \
			global_transform * Transform3D(Basis.IDENTITY, Vector3(OUT, LEVEL, 0))
	var loose := LooseProp.make("Sheet%d" % number, "Printer paper", 0.005, pose)
	loose.top_level = true
	loose.sheet = true
	loose.add_child(PaperSheet.make_visual(Finish.named("paper"), null, 0.011, number + 7))
	add_child(loose)
	if number == pages.size():
		pages.append(loose)
	else:
		pages[number] = loose
	var item := loose.get_node("Interactable") as Interactable
	item.set_meta(&"blank_paper", true)
	item.restored.connect(func() -> void: _dress(loose, _saved(item.state)))
	return loose


## Put a print on a loose sheet, or take it off.
func _dress(sheet: LooseProp, printed: PrintedPage) -> void:
	var item := sheet.get_node("Interactable") as Interactable
	var shown := sheet.get_node("SheetMesh") as MeshInstance3D
	item.title = "Printed page" if printed else "Printer paper"
	if printed:
		item.state.print = printed.packed
		item.state.words = printed.words
		item.set_meta(&"blank_paper", false)
	else:
		item.state.erase("print")
		item.state.erase("words")
		item.set_meta(&"blank_paper", true)
	PaperSheet.apply_surface(shown, Finish.named("paper"), printed)


## Flexible flat data ribbon curving from the rear bulkhead into the moving printhead carriage.
func _setup_ribbon() -> void:
	_ribbon_mesh = ImmediateMesh.new()
	_ribbon_node = MeshInstance3D.new()
	_ribbon_node.name = "Ribbon"
	_ribbon_node.mesh = _ribbon_mesh
	_ribbon_node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_ribbon_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("d8d6ce")
	mat.roughness = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ribbon_node.material_override = mat
	head.get_parent().add_child(_ribbon_node)
	_draw_ribbon(head.position.x)


func _draw_ribbon(head_x: float) -> void:
	_ribbon_mesh.clear_surfaces()
	_ribbon_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var p0 := Vector3(-0.085, 0.140, -0.072)
	var p1 := Vector3(-0.085, 0.142, -0.056)
	var p2 := Vector3(head_x, 0.145, -0.054)
	var p3 := Vector3(head_x, 0.142, -0.022)
	var half_w := 0.007
	for i in RIBBON_SEGMENTS + 1:
		var t := float(i) / RIBBON_SEGMENTS
		var u := 1.0 - t
		var pt := u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3
		_ribbon_mesh.surface_set_normal(Vector3.BACK)
		_ribbon_mesh.surface_add_vertex(pt + Vector3(0, -half_w, 0))
		_ribbon_mesh.surface_set_normal(Vector3.BACK)
		_ribbon_mesh.surface_add_vertex(pt + Vector3(0, half_w, 0))
	_ribbon_mesh.surface_end()
