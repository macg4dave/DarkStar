class_name OfficeAccessories
extends Node3D
## Local indicators only. No host network, phone or device access.

signal switched

const AT := Vector3(-1.19, 0, 0.8)
const NAMES: Array[String] = ["Modem", "Speakers", "OutletThree", "OutletFour"]
var switches: Array[Interactable] = []
var plugs: Array[Interactable] = []
var lamps: Array[MeshInstance3D] = []
var speakers: Array[MeshInstance3D] = []
var board: OfficeSockets
var previous := false
var startup: Tween
var wires: Array[MeshInstance3D] = []
## Where each outlet is on the strip.
var outlets: Array[Transform3D] = []


## Fed says whether the strip itself has power.
func setup(corner: Node3D, sockets: OfficeSockets, fed: Callable) -> void:
	board = sockets
	var strip := OfficeProp.new()
	strip.name = "StripModel"
	strip.model = preload("models/strip.glb")
	strip.position = AT
	add_child(strip)
	_body("Strip", AT + Vector3.UP * 0.015, Vector3(0.293, 0.03, 0.069))
	for i in 4:
		var position_on_strip := AT + Vector3(-0.099 + i * 0.066, 0.033, 0)
		var id: String = NAMES[i]
		var button := _body(id + "Switch", position_on_strip + Vector3(0.021, 0.003, 0),
				Vector3(0.014, 0.012, 0.026))
		var rocker := OfficeProp.new()
		rocker.model = preload("models/rocker.glb")
		rocker.scale.x = 0.72
		button.add_child(rocker)
		var control := OfficeControl.make(button, OfficeControl.words(id),
				"Switch on", "Switch off", i < 2)
		switches.append(control)
		_listen(control)
		var frame := Transform3D(Basis(Vector3.RIGHT, -PI / 2), position_on_strip)
		outlets.append(frame.translated(-AT))
		board.add(id, frame, func() -> bool: return control.state.on and fed.call())
		if i < 2:
			_plug(i, position_on_strip)
	var modem := OfficeProp.new()
	modem.name = "ModemModel"
	modem.model = preload("models/modem.glb")
	modem.position = Vector3(-1.2, 1.152, -1.6)
	modem.rotation.y = PI / 2
	add_child(modem)
	_body("Modem", modem.position + Vector3.UP * 0.02, Vector3(0.118, 0.04, 0.178))
	for part: MeshInstance3D in modem.find_children("LED*", "MeshInstance3D", true, false):
		lamps.append(part)
	for id: String in ["SpeakerNear", "SpeakerFar"]:
		var part := corner.get_node(id).find_child("Body", true, false) as MeshInstance3D
		speakers.append(part)
	update_leads()
	refresh()


func _body(id: String, at: Vector3, size: Vector3) -> StaticBody3D:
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


func _plug(i: int, at: Vector3) -> void:
	var plug := OfficePlug.new()
	plug.name = NAMES[i] + "Plug"
	plug.position = at
	plug.rotation.x = -PI / 2
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.045, 0.045, 0.026)
	hit.position.z = 0.014
	hit.shape = box
	plug.add_child(hit)
	var prop := OfficeProp.new()
	prop.model = preload("models/plug.glb")
	plug.add_child(prop)
	add_child(plug)
	var item := OfficeControl.make(plug, NAMES[i] + " plug", "Plug in", "Unplug", true)
	plugs.append(item)
	plug.attach(Vector3(-1.43, 0.01, 0.656 + i * 0.04), OfficePlug.SPARE)
	plug.join(board, NAMES[i])
	_listen(item)
	var wire := MeshInstance3D.new()
	wires.append(wire)
	wire.material_override = Finish.named("cable")
	add_child(wire)
	plug.moved.connect(_wire.bind(plug, wire, i))


func move_sockets() -> void:
	var strip := get_node("StripModel") as Node3D
	for i in outlets.size():
		board.shift(NAMES[i], strip.global_transform * outlets[i])


func update_leads() -> void:
	for i in plugs.size():
		_wire(plugs[i].get_parent() as OfficePlug, wires[i], i)


## Where the leads of the modem and the speakers go in.
func device_ends() -> Array[Vector3]:
	return [(get_node("ModemModel") as Node3D).to_global(Vector3(-0.035, 0.003, -0.105)),
			speakers[0].to_global(Vector3(0, 0.03, -0.054))]


func _wire(plug: OfficePlug, wire: MeshInstance3D, i: int) -> void:
	var start := plug.transform * Vector3(0, -0.035, 0.012)
	var points := OfficeLead.flex(start, plug.guide, plug.shown_length())
	var end := device_ends()[i]
	points.append(Vector3(-1.474, 0.006, 0.55))
	points.append_array(OfficeLead.behind_desk(end, 0.14 if i else 0.03))
	wire.mesh = OfficeLead.tube(points, 0.0023)


func _listen(item: Interactable) -> void:
	item.changed.connect(_changed)
	item.restored.connect(switched.emit)


func _changed(_action: InteractionAction, _decision: Dictionary) -> void:
	switched.emit()


## Show which of these have power. The owner calls it after every change in the circuits.
func refresh() -> void:
	for control in switches:
		var rocker := control.get_parent().get_child(1) as OfficeProp
		rocker.rotation.x = -PI / 2 + (0.28 if control.state.on else -0.28)
	for plug in plugs:
		(plug.get_parent() as OfficePlug).connect_power(plug.state.on)
	var live := board.is_live(plugs[1].get_parent() as OfficePlug)
	for speaker in speakers:
		for i in speaker.mesh.get_surface_count():
			if speaker.mesh.surface_get_material(i).resource_name == "led_green":
				speaker.set_surface_override_material(i,
						Finish.named("led_green" if live else "led_off"))
	var modem_on := board.is_live(plugs[0].get_parent() as OfficePlug)
	if previous == modem_on:
		return
	previous = modem_on
	if startup:
		startup.kill()
	_indicators(modem_on, modem_on)
	if modem_on:
		startup = create_tween()
		startup.tween_interval(0.6)
		startup.tween_callback(_indicators.bind(true, false))


func _indicators(on: bool, test: bool) -> void:
	for i in lamps.size():
		var lit := on and (i == 0 or test)
		lamps[i].material_override = Finish.named("led_green" if lit else "led_off")
