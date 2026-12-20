extends Node3D
## Assemble carryable equipment after the room has installed its controls.

const Portable := preload("portable.gd")

@onready var room := get_parent()
@onready var layout := room.get_node("Layout")
@onready var corner := room.get_node("Corner")
@onready var power := room.get_node("Electrics")
@onready var extras := power.get_node("Accessories") as OfficeAccessories


func _ready() -> void:
	for id: String in ["SpeakerNear", "SpeakerFar"]:
		var speaker := _model(id, corner.get_node(id), 0.55)
		_disable("Computer/" + id)
		if id == "SpeakerNear":
			speaker.shifted.connect(extras.update_leads)
	_model("MouseMat", corner.get_node("Mat"), 0.1)
	_desk("Keyboard", 0.8, Vector3(0.452, 0.034, 0.165))
	_desk("Mouse", 0.12, Vector3(0.062, 0.038, 0.119))
	_computer()
	_phone()
	_printer()
	_accessories()
	_model("Noticeboard", room.get_node("Clutter/Noticeboard"), 1.4, true)
	_model("Calendar", room.get_node("Clutter/Calendar"), 0.15, true)
	for id: String in ["Picture", "Seascape", "Clock"]:
		var block := layout.get_node("Walls/" + id) as LayoutBlock
		block.solid = false
		_box(id, block, 0.7, block.size, true)


func _disable(path: String) -> void:
	(layout.get_node(path) as LayoutBlock).solid = false


func _desk(id: String, weight: float, size: Vector3) -> Portable:
	_disable("Computer/" + id)
	return _box(id, corner.get_node(id), weight, size)


func _box(id: String, model: Node3D, weight: float, size: Vector3, hung := false) -> Portable:
	var body := Portable.new()
	body.mounted = hung
	body.setup(id, model, weight)
	body.box(size, Vector3.UP * size.y / 2)
	add_child(body)
	body.bind_part(model)
	return body


func _model(id: String, model: Node3D, weight: float, hung := false) -> Portable:
	var bounds := AABB()
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var local := model.global_transform.affine_inverse() * mesh.global_transform
		var box := local * mesh.get_aabb()
		bounds = bounds.merge(box) if bounds.has_surface() else box
	var body := Portable.new()
	body.mounted = hung
	body.setup(id, model, weight)
	body.box(bounds.size.max(Vector3.ONE * 0.002), bounds.get_center())
	add_child(body)
	body.bind_part(model)
	return body


func _computer() -> void:
	var pc := room.get_node("Computer") as DeskComputer
	var tower := _desk("Tower", 9.0, Vector3(0.192, 0.422, 0.43))
	tower.bind_part(pc.get_node("Tower"))
	var sound := room.get_node("Sound")
	tower.bind_part(sound.fan)
	tower.bind_part(sound.get_node("Disk"))
	tower.bind_part(sound.get_node("Media"))
	var drives := room.get_node("Drives") as MediaDrives
	tower.bind_part(drives)
	tower.shifted.connect(drives.follow_tower)
	tower.shifted.connect(power.rewire.bind("Tower", tower))
	for id: String in ["Stand", "Tube", "Bezel"]:
		_disable("Computer/" + id)
	# Keep space under the tube, and the glass and front controls clear.
	var monitor := Portable.new()
	monitor.setup("Monitor", pc.monitor, 16.0)
	monitor.box(Vector3(0.25, 0.074, 0.25), Vector3(0, 0.037, -0.17))
	monitor.box(Vector3(0.406, 0.38, 0.072), Vector3(0, 0.262, -0.037))
	monitor.box(Vector3(0.33, 0.31, 0.35), Vector3(0, 0.266, -0.245))
	add_child(monitor)
	monitor.bind_part(pc.monitor)
	monitor.bind_part(pc.get_node("Monitor"))
	monitor.bind_part(pc.glow)
	monitor.shifted.connect(power.rewire.bind("Monitor", monitor))


func _phone() -> void:
	_disable("Phone/Body")
	var phone := _box("Telephone", corner.get_node("Phone"), 0.85, Vector3(0.175, 0.037, 0.215))
	var controls := room.get_node("Telephone")
	phone.bind_part(controls)
	phone.shifted.connect(controls.update_lead)


func _printer() -> void:
	var printer := layout.get_node("Cabinet/Printer") as LayoutBlock
	var paper := layout.get_node("Cabinet/Paper") as LayoutBlock
	printer.solid = false
	paper.solid = false
	var body := Portable.new()
	body.setup("Printer", printer, 4.5)
	body.box(Vector3(0.32, 0.06, 0.43), Vector3(0, 0.03, 0))
	body.box(Vector3(0.288, 0.12, 0.424), Vector3(-0.014, 0.12, 0))
	body.box(Vector3(0.1, 0.01, 0.26), Vector3(0.174, 0.073, 0))
	body.box(Vector3(0.03, 0.2, 0.22), Vector3(-0.13, 0.28, 0))
	add_child(body)
	body.bind_part(printer)
	body.bind_part(paper)
	body.bind_part(power.get_node("Inkjet"))
	body.bind_part(power.get_node("PrinterPower"))
	body.shifted.connect(power.rewire.bind("Printer", body))


func _accessories() -> void:
	var modem := _model("Modem", extras.get_node("ModemModel"), 0.28)
	var strip := _model("PowerStrip", extras.get_node("StripModel"), 0.42)
	(extras.get_node("Modem") as StaticBody3D).collision_layer = 0
	(extras.get_node("Strip") as StaticBody3D).collision_layer = 0
	for control in extras.switches:
		strip.bind_part(control.get_parent_node_3d())
	for control in extras.plugs:
		strip.add_collision_exception_with(control.get_parent_node_3d())
	strip.shifted.connect(extras.move_sockets)
	strip.shifted.connect(power.rewire.bind("Extension", strip))
	modem.shifted.connect(extras.update_leads)
