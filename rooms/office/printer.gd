class_name OfficePrinter
extends Node3D
## Local feed test. No print service or new communication channel into the guest.

## Sheets in the printer. Each stays in the room once taken.
const MOST := 30

var lid: MeshInstance3D
var cover: Interactable
var feed: Interactable
var page: MeshInstance3D
var carriage: Tween
var powered := false
var tray: StaticBody3D
var pages: Array[LooseProp] = []


func setup(printer: LayoutBlock) -> void:
	position = printer.position
	lid = printer.find_child("Lid", true, false) as MeshInstance3D
	var cover_body := _target("PrinterCover", Vector3(0.016, 0.2, 0),
			Vector3(0.22, 0.016, 0.31))
	cover = OfficeControl.make(cover_body, "Printer lid", "Open", "Close", false)
	cover.models = [lid]
	cover.changed.connect(_cover_changed)
	cover.restored.connect(_position_lid)
	var control := _target("PaperFeed", Vector3(0.033, 0.789 - position.y, -0.175),
			Vector3(0.054, 0.013, 0.023))
	feed = OfficeControl.press(control, "Printer", "Feed a sheet")
	feed.changed.connect(_feed)
	feed.state.output = false
	feed.state.count = 0
	feed.restored.connect(_restore)
	page = MeshInstance3D.new()
	var sheet := BoxMesh.new()
	sheet.size = Vector3(0.297, 0.001, 0.21)
	page.mesh = sheet
	page.material_override = Finish.named("paper")
	page.visible = false
	add_child(page)
	tray = _target("OutputSheet", Vector3(0.24, 0.087, 0), Vector3(0.14, 0.006, 0.21))
	tray.collision_layer = 0
	var remove := OfficeControl.press(tray, "Output tray", "Take sheet")
	remove.changed.connect(_remove)
	_position_lid()


func _target(id: String, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = id
	body.position = at
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	hit.shape = box
	body.add_child(hit)
	add_child(body)
	return body


func supply(live: bool) -> void:
	powered = live
	_refresh()


func _refresh() -> void:
	var running: bool = powered and not cover.state.on
	feed.state.disabled = not running or page.visible or pages.size() >= MOST
	if carriage and carriage.is_valid():
		if running:
			carriage.play()
		else:
			carriage.pause()


func _cover_changed(_action: InteractionAction, _decision: Dictionary) -> void:
	_position_lid()


func _position_lid() -> void:
	var hinge := Vector3(0, 0.18, -0.094)
	var turn := Basis(Vector3.RIGHT, -1.14 if cover.state.on else 0.0)
	lid.transform = Transform3D(turn, hinge - turn * hinge)
	var body := cover.get_parent_node_3d()
	body.position = Vector3(-0.058, 0.29, 0) if cover.state.on else Vector3(0.016, 0.2, 0)
	body.rotation.z = 1.14 if cover.state.on else 0.0
	_refresh()


func _feed(_action: InteractionAction, _decision: Dictionary) -> void:
	if feed.state.disabled:
		return
	feed.state.output = true
	page.visible = true
	page.position = Vector3(-0.005, 0.084, 0)
	feed.state.disabled = true
	carriage = create_tween()
	carriage.tween_property(page, "position:x", 0.165, 1.6)
	carriage.tween_callback(func() -> void: tray.collision_layer = PropHandle.FIXED)


func _remove(_action: InteractionAction, _decision: Dictionary) -> void:
	_spawn()
	feed.state.count = pages.size()
	feed.state.output = false
	page.visible = false
	tray.collision_layer = 0
	_refresh()


func _restore() -> void:
	if carriage:
		carriage.kill()
	page.visible = feed.state.output
	page.position = Vector3(0.165, 0.084, 0)
	tray.collision_layer = PropHandle.FIXED if page.visible else 0
	_refresh()


func set_sheet_count(count: int) -> void:
	while pages.size() > count:
		var extra: LooseProp = pages.pop_back()
		remove_child(extra)
		extra.queue_free()
	while pages.size() < count:
		_spawn()


func _spawn() -> void:
	var loose := LooseProp.new()
	loose.name = "Sheet%d" % pages.size()
	loose.title = "Printer paper"
	loose.mass = 0.01
	loose.position = Vector3(0.38, 0.105, 0)
	loose.transform = global_transform * loose.transform
	loose.top_level = true
	var copy := MeshInstance3D.new()
	copy.mesh = page.mesh
	copy.material_override = page.material_override
	loose.add_child(copy)
	add_child(loose)
	pages.append(loose)
