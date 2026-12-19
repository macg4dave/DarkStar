class_name OfficeAccessories
extends Node3D
## Local indicators only. No host network, phone or device access.

const AT := Vector3(-1.19, 0, 0.8)
const NAMES := ["Modem", "Speakers", "OutletThree", "OutletFour"]
var switches: Array[Interactable] = []
var plugs: Array[Interactable] = []
var lamps: Array[MeshInstance3D] = []
var speakers: Array[MeshInstance3D] = []
var powered := false
var previous := false
var startup: Tween


func setup(corner: Node3D) -> void:
	var strip := OfficeProp.new()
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
		if i < 2:
			_plug(i, position_on_strip)
	var modem := OfficeProp.new()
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
	_refresh()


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
	_listen(item)
	plug.attach(Vector3(-1.43, 0.01, 0.656 + i * 0.04))
	var wire := MeshInstance3D.new()
	wire.material_override = Finish.named("cable")
	add_child(wire)
	plug.moved.connect(_wire.bind(plug, wire, i))
	_wire(plug, wire, i)


func _wire(plug: OfficePlug, wire: MeshInstance3D, i: int) -> void:
	var start := plug.transform * Vector3(0, -0.035, 0.012)
	var points := OfficeLead.flex(start, plug.guide, plug.length)
	var end := Vector3(-1.305, 1.155, -1.565) if i == 0 else Vector3(-1.254, 0.76, -0.84)
	points.append(Vector3(-1.478, 0.006, 0.55))
	points.append(Vector3(-1.478, 0.006, end.z))
	points.append(Vector3(-1.478, 0.13, end.z))
	points.append(Vector3(-1.494, end.y, end.z))
	points.append(end)
	wire.mesh = OfficeLead.tube(points, 0.0023)


func _listen(item: Interactable) -> void:
	item.changed.connect(_changed)
	item.restored.connect(_refresh)


func _changed(_action: InteractionAction, _decision: Dictionary) -> void:
	_refresh()


func supply(live: bool) -> void:
	powered = live
	_refresh()


func _refresh() -> void:
	for control in switches:
		var rocker := control.get_parent().get_child(1) as OfficeProp
		rocker.rotation.x = -PI / 2 + (0.28 if control.state.on else -0.28)
	for plug in plugs:
		(plug.get_parent() as OfficePlug).connect_power(plug.state.on)
	var live: bool = powered and plugs[1].state.on and switches[1].state.on
	for speaker in speakers:
		for i in speaker.mesh.get_surface_count():
			if speaker.mesh.surface_get_material(i).resource_name == "led_green":
				speaker.set_surface_override_material(i,
						Finish.named("led_green" if live else "led_off"))
	var modem_on: bool = powered and plugs[0].state.on and switches[0].state.on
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
