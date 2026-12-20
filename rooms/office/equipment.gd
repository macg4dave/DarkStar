extends Node3D
## Assemble carryable equipment after the room has installed its controls.

const Portable := preload("portable.gd")
## How far a lead lets equipment move from where it stands.
const LEASH := 0.45

@onready var room := get_parent()
@onready var layout := room.get_node("Layout")
@onready var corner := room.get_node("Corner")
@onready var power := room.get_node("Electrics") as OfficeElectrics
@onready var things := room.get_node("Appliances") as OfficeAppliances
@onready var extras := power.get_node("Accessories") as OfficeAccessories


func _ready() -> void:
	for id: String in ["SpeakerNear", "SpeakerFar"]:
		var speaker := _model(id, corner.get_node(id), 0.55)
		_disable("Computer/" + id)
		if id == "SpeakerNear":
			speaker.shifted.connect(extras.update_leads)
	_model("MouseMat", corner.get_node("Mat"), 0.1).collectable()
	_desk("Keyboard", 0.8, Vector3(0.452, 0.034, 0.165))
	_desk("Mouse", 0.12, Vector3(0.062, 0.038, 0.119))
	_computer()
	_phone()
	_printer()
	_accessories()
	_radio()
	_floor_lamp()
	_wipeboard()
	_tethers()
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
	for plug: OfficePlug in power.sockets.plugs:
		strip.add_collision_exception_with(plug)
	strip.shifted.connect(extras.move_sockets)
	strip.shifted.connect(power.rewire.bind("Extension", strip))
	modem.shifted.connect(extras.update_leads)


func _radio() -> void:
	var body := _box("Radio", things.radio, 2.4, Vector3(0.505, 0.178, 0.12))
	(body.get_child(1) as CollisionShape3D).position.z = 0.008
	for control: Interactable in [things.power, things.tuning]:
		body.bind_part(control.get_parent_node_3d())
	body.bind_part(things.audio)
	body.item.title = "Cassette deck"
	_deck(body)
	body.shifted.connect(power.rewire.bind("Radio", body))


## The radio plays cassettes too. Measured on its front, with the bay at the right.
func _deck(body: Portable) -> void:
	var works := TapePlayer.new()
	works.name = "Works"
	# The tape stands with its label up and its front towards the room.
	works.transform = Transform3D(Basis(Vector3.UP, Vector3.BACK, Vector3.RIGHT),
			OfficeAppliances.BAY)
	works.window = AABB(Vector3(0.005, 0.041, 0.04), Vector3(0.11, 0.076, 0.05))
	works.play_key = AABB(Vector3(0.061, 0.002, 0.04), Vector3(0.049, 0.036, 0.06))
	works.rewind_key = AABB(Vector3(0.012, 0.002, 0.04), Vector3(0.049, 0.036, 0.06))
	works.narrow = true
	works.volume_db = -13
	works.treble = 7000
	works.live = func() -> bool: return power.live("Radio")
	body.add_child(works)
	works.started.connect(things.silence)
	things.power.changed.connect(func(_action: InteractionAction, _decision: Dictionary) -> void:
		if things.power.state.on:
			works.stop())


func _floor_lamp() -> void:
	var body := Portable.new()
	body.setup("FloorLamp", things.standing, 5.0)
	# The weight is in the foot.
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3.UP * 0.12
	body.box(Vector3(0.25, 0.022, 0.25), Vector3.UP * 0.011)
	body.box(Vector3(0.026, 1.3, 0.026), Vector3.UP * 0.66)
	body.box(Vector3(0.27, 0.245, 0.27), Vector3.UP * 1.438)
	add_child(body)
	body.bind_part(things.standing)
	body.bind_part(things.light)
	body.bind_part(power.get_node("FloorLampSwitch"))
	body.shifted.connect(power.rewire.bind("FloorLamp", body))


## Two thin boxes, so that pens can lie in the tray.
func _wipeboard() -> void:
	var board := room.get_node("Clutter/Wipeboard") as Node3D
	var body := Portable.new()
	body.mounted = true
	body.setup("Wipeboard", board, 1.8)
	body.box(Vector3(0.8, 0.52, 0.016), Vector3(0, 0.26, 0.008))
	body.box(Vector3(0.56, 0.006, 0.054), Vector3(0, -0.0025, 0.027))
	body.box(Vector3(0.56, 0.01, 0.003), Vector3(0, 0.004, 0.0535))
	add_child(body)
	body.bind_part(board)
	var face := WritingSurface.new()
	face.name = "Face"
	face.size = Vector2(0.756, 0.476)
	face.tools = [&"marker", &"wiper"]
	face.sharpness = 1500.0
	# The collider is level with the rail, in front of the face.
	face.depth = 0.008
	face.position = Vector3(0, 0.26, 0.009)
	board.add_child(face)
	face.belong(body.item)
	for id: String in ["Marker0", "Marker1", "Marker2", "BoardWiper"]:
		face.home(room.get_node("Clutter/%s/Interactable" % id) as Interactable)


## Leads stop equipment from being carried away. Each starts where its lead last passes
## something fixed.
func _tethers() -> void:
	for id: String in ["Tower", "Monitor"]:
		var end := power.terminals[id]
		_hold(id, Vector3(OfficeLead.WALL, OfficeLead.DESK, end.z), end)
	_hold("Printer", (power.controls["PrinterPlug"].get_parent() as OfficePlug).guide,
			power.terminals["Printer"])
	_hold("PowerStrip", Vector3(-1.44, 0.01, 0.801), power.terminals["Extension"])
	_hold("Radio", Vector3(1.478, 0.556, 0.9), power.terminals["Radio"])
	_hold("FloorLamp", Vector3(1.455, OfficeLead.FLOOR, 1.36), power.terminals["FloorLamp"])
	var ends := extras.device_ends()
	for i in 2:
		_hold(["Modem", "SpeakerNear"][i], Vector3(OfficeLead.WALL, OfficeLead.DESK, ends[i].z),
				ends[i])


func _hold(id: String, anchor: Vector3, end: Vector3) -> void:
	(get_node(id) as Portable).tether(anchor, end, LEASH)
