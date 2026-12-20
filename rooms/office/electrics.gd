class_name OfficeElectrics
extends Node3D
## Each outlet switch and plug has its own target. Only a closed circuit supplies power, and it
## follows the outlet a plug is really in.

## Power may have changed somewhere.
signal refreshed

const TERMINALS: Dictionary[String, Vector3] = {
	"Lamp": Vector3(-1.207, 0.743, -0.372),
	"Printer": Vector3(-1.415, 0.68, 0.05),
	"Tower": Vector3(-1.412, 0.98, -1.6),
	"Monitor": Vector3(-1.43, 0.734, -1.44),
	"Extension": Vector3(-1.34, 0.018, 0.8),
	"Radio": Vector3(1.398, 0.585, 0.95),
	"FloorLamp": Vector3(1.408, 0.009, 1.55),
}

## Middle of a lead lying on the side table.
const TABLE := 0.5535

@export var walls: Node3D
@export var computer: DeskComputer
@export var ceiling: Light3D
@export var lamp: DeskLamp
@export var printer: LayoutBlock
@export var corner: Node3D
var sockets := OfficeSockets.new()
var accessories: OfficeAccessories
var inkjet: OfficePrinter
var controls: Dictionary[String, Interactable] = {}
var leads: Dictionary[String, MeshInstance3D] = {}
var terminals: Dictionary[String, Vector3] = TERMINALS.duplicate()
var printer_led: MeshInstance3D


func _ready() -> void:
	var plate := walls.get_node("Switch") as LayoutBlock
	add_switch("CeilingSwitch", "Ceiling light", plate.position + Vector3(0, 0.043, -0.009),
			PI, false)
	add_switch("LampSwitch", "Desk lamp", Vector3(-1.16, 0.743, -0.372), PI / 2, true)
	lamp.clamp_switch = controls["LampSwitch"].get_parent() as StaticBody3D
	var housing := MeshInstance3D.new()
	var base := BoxMesh.new()
	base.size = Vector3(0.048, 0.026, 0.03)
	housing.mesh = base
	housing.material_override = Finish.named("rubber")
	housing.position = Vector3(-1.185, 0.743, -0.372)
	add_child(housing)
	lamp.clamp_moved.connect(_move_clamp.bind(housing))
	var desk := walls.get_node("SocketDesk") as LayoutBlock
	var spare := walls.get_node("SocketShelf") as LayoutBlock
	desk.shown = false
	spare.shown = false
	_pair(Vector3(-1.488, 0.343, 0.42), 1, "Tower", "Monitor")
	_pair(Vector3(-1.488, 1.04, 0.211), 1, "Lamp", "Printer")
	_pair(Vector3(1.488, 0.343, 0.3), -1, "SpareLeft", "SpareRight",
			["FloorLamp", "Radio"])
	_pair(Vector3(-1.488, 0.343, 0.766), 1, "Extension", "Spare")
	accessories = OfficeAccessories.new()
	accessories.name = "Accessories"
	add_child(accessories)
	accessories.setup(corner, sockets, live.bind("Extension"))
	accessories.switched.connect(_refresh)
	sockets.pulled.connect(_refresh)
	var extension := controls["ExtensionPlug"].get_parent() as OfficePlug
	extension.refused.assign(OfficeAccessories.NAMES)
	_printer()
	_refresh()


func _move_clamp(housing: MeshInstance3D) -> void:
	var shift := lamp.position.x - lamp.model.position.x
	housing.position.x = -1.185 + shift
	controls["LampSwitch"].get_parent_node_3d().position.x = -1.16 + shift
	terminals["Lamp"] = TERMINALS["Lamp"] + Vector3.RIGHT * shift
	_wire("Lamp")


func _printer() -> void:
	inkjet = OfficePrinter.new()
	inkjet.name = "Inkjet"
	add_child(inkjet)
	inkjet.setup(printer)
	var button := StaticBody3D.new()
	button.name = "PrinterPower"
	button.position = Vector3(-1.18, 0.788, -0.125)
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.023, 0.012, 0.023)
	hit.shape = box
	button.add_child(hit)
	add_child(button)
	_connect(OfficeControl.make(button, "Printer", "Switch on", "Switch off", false))
	printer_led = MeshInstance3D.new()
	var lens := CylinderMesh.new()
	lens.top_radius = 0.0035
	lens.bottom_radius = 0.0035
	lens.height = 0.002
	printer_led.mesh = lens
	button.add_child(printer_led)


## Two outlets on one plate, and the devices plugged into them if their names differ.
func _pair(at: Vector3, side: int, first: String, second: String,
		devices: Array[String] = [first, second]) -> void:
	var face := OfficeProp.new()
	face.model = preload("models/outlet.glb")
	face.position = at
	face.rotation.y = side * PI / 2
	add_child(face)
	for i in 2:
		var device := devices[i]
		var outlet: String = [first, second][i]
		var offset := at + Vector3.BACK * (0.035 if i == 0 else -0.035)
		var frame := Transform3D(face.basis, offset + Vector3(0, -0.013, 0))
		sockets.add(outlet, frame, is_on.bind(outlet + "Outlet"))
		add_switch(outlet + "Outlet", OfficeControl.words(outlet + "Outlet"),
				offset + Vector3(0.005 * side, 0.021, 0), face.rotation.y, true)
		if not TERMINALS.has(device):
			continue
		var plug := OfficePlug.new()
		_body(plug, device + "Plug", frame.origin,
				face.rotation.y, preload("models/plug.glb"), Vector3(0.046, 0.045, 0.03))
		(plug.get_child(0) as CollisionShape3D).position.z = 0.015
		var item := OfficeControl.make(plug, OfficeControl.words(device) + " plug", "Plug in",
				"Unplug", true)
		var lead := MeshInstance3D.new()
		lead.material_override = Finish.named("cable")
		leads[device] = lead
		add_child(lead)
		var guide := Vector3(-1.474 * side, 0.012, offset.z - 0.08 * side)
		if at.y > 0.5:
			guide = Vector3(-1.455, OfficeLead.CABINET, offset.z - 0.03)
		plug.attach(guide, OfficePlug.SPARE)
		plug.join(sockets, outlet)
		_connect(item)
		plug.moved.connect(_wire.bind(device))
		_wire(device)


func _body(body: PhysicsBody3D, id: String, at: Vector3, angle: float,
		model: PackedScene, size: Vector3) -> void:
	body.name = id
	body.position = at
	body.rotation.y = angle
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var prop := OfficeProp.new()
	prop.model = model
	body.add_child(prop)
	add_child(body)


func add_switch(id: String, title: String, at: Vector3, angle: float, initial: bool) -> void:
	var body := StaticBody3D.new()
	_body(body, id, at, angle, preload("models/rocker.glb"), Vector3(0.022, 0.029, 0.014))
	_connect(OfficeControl.make(body, title, "Switch on", "Switch off", initial))


func _connect(item: Interactable) -> void:
	controls[String(item.get_parent().name)] = item
	item.changed.connect(_changed)
	item.restored.connect(_refresh)


func _changed(_action: InteractionAction, _decision: Dictionary) -> void:
	_refresh()


func is_on(id: String) -> bool:
	return controls[id].state.on


## Whether a device gets power from wherever it is plugged in.
func live(device: String) -> bool:
	return sockets.is_live(controls[device + "Plug"].get_parent() as OfficePlug)


func _refresh() -> void:
	for id in controls:
		var body := controls[id].get_parent_node_3d()
		if body is OfficePlug:
			body.connect_power(is_on(id))
		elif id != "PrinterPower":
			(body.get_child(1) as OfficeProp).rotation.x = -0.27 if is_on(id) else 0.27
	accessories.refresh()
	var printing := is_on("PrinterPower") and live("Printer")
	inkjet.supply(printing)
	printer_led.material_override = Finish.named("led_green" if printing else "led_off")
	ceiling.visible = is_on("CeilingSwitch")
	for light in lamp.lights:
		light.visible = is_on("LampSwitch") and live("Lamp")
	computer.supply(live("Tower"), live("Monitor"))
	refreshed.emit()


func rewire(device: String, body: RigidBody3D) -> void:
	var original: Transform3D = body.initial
	terminals[device] = body.global_transform * (original.affine_inverse() * TERMINALS[device])
	_wire(device)


func _wire(device: String) -> void:
	var end := terminals[device]
	var plug := controls[device + "Plug"].get_parent() as OfficePlug
	var start := plug.transform * Vector3(0, -0.035, 0.012)
	var guide := plug.guide
	var high := guide.y > 0.5
	var rest := OfficeLead.CABINET if high and start.y > guide.y else OfficeLead.FLOOR
	var points := PackedVector3Array()
	if high and start.y < guide.y:
		# Over the side of the cabinet, not through it.
		var lip := Vector3(guide.x, OfficeLead.CABINET, 0.32)
		points = OfficeLead.hang(start, lip, OfficePlug.SLACK)
		points.append(guide)
	else:
		points = OfficeLead.flex(start, guide, plug.shown_length(), rest)
	match device:
		"FloorLamp":
			var bend := Vector3(1.455, OfficeLead.FLOOR, 1.36)
			points.append_array(OfficeLead.laid(PackedVector3Array([guide,
					Vector3(1.466, OfficeLead.FLOOR, 0.6), Vector3(1.467, OfficeLead.FLOOR, 1.0),
					bend])))
			points.append_array(OfficeLead.hang(bend, end, 0.03))
		"Radio":
			points.append_array(OfficeLead.laid(PackedVector3Array([guide,
					Vector3(1.473, OfficeLead.FLOOR, 0.6), Vector3(1.476, OfficeLead.FLOOR, 0.85)])))
			points.append_array([Vector3(1.477, 0.13, 0.87), Vector3(1.482, 0.3, 0.885)])
			points.append_array(OfficeLead.hang(Vector3(1.478, 0.556, 0.9), end, 0.03, TABLE))
		"Extension":
			points.append_array([Vector3(-1.44, 0.01, 0.801), end])
		"Printer":
			points.append_array(OfficeLead.hang(guide, end, 0.04, OfficeLead.CABINET))
		"Lamp":
			# Behind the printer, then a loop in the gap between the cabinet and the desk.
			var edge := Vector3(-1.45, OfficeLead.CABINET, -0.215)
			var over := end + Vector3(-0.03, -0.004, 0.05)
			points.append_array(OfficeLead.laid(PackedVector3Array([guide,
					Vector3(-1.44, guide.y, 0.1), Vector3(-1.462, guide.y, -0.06), edge])))
			points.append_array(OfficeLead.hang(edge, over, 0.2))
			points.append(end)
		_:
			points.append_array(OfficeLead.behind_desk(end, 0.1 if device == "Tower" else 0.06))
	leads[device].mesh = OfficeLead.tube(points)
