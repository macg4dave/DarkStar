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
## The computer's modem, whose lamps these are. Without it only the power lamp lights.
var modem: Modem
var _shown: Array[bool] = []


## Fed says whether the strip itself has power.
func setup(corner: Node3D, sockets: OfficeSockets, fed: Callable) -> void:
	board = sockets
	var strip := OfficeProp.of(preload("models/strip.glb"))
	strip.name = "StripModel"
	strip.position = AT
	add_child(strip)
	OfficeControl.target(self, "Strip", AT + Vector3.UP * 0.015, Vector3(0.293, 0.03, 0.069))
	for i in 4:
		var position_on_strip := AT + Vector3(-0.099 + i * 0.066, 0.033, 0)
		var id: String = NAMES[i]
		var button := OfficeControl.target(self, id + "Switch", position_on_strip + Vector3(0.021, 0.003, 0),
				Vector3(0.014, 0.012, 0.026))
		var rocker := OfficeProp.of(preload("models/rocker.glb"))
		rocker.scale.x = 0.72
		button.add_child(rocker)
		var control := OfficeControl.make(button, OfficeControl.words(id),
				"Switch on", "Switch off", i < 2)
		switches.append(control)
		_listen(control)
		var frame := Transform3D(Basis(Vector3.RIGHT, -PI / 2), position_on_strip)
		board.add(id, frame, func() -> bool: return control.state.on and fed.call())
		if i < 2:
			_plug(i, position_on_strip)
	var box := OfficeProp.of(preload("models/modem.glb"))
	box.name = "ModemModel"
	box.position = Vector3(-1.2, 1.152, -1.6)
	box.rotation.y = PI / 2
	add_child(box)
	OfficeControl.target(self, "Modem", box.position + Vector3.UP * 0.02, Vector3(0.118, 0.04, 0.178))
	for part: MeshInstance3D in box.find_children("LED*", "MeshInstance3D", true, false):
		lamps.append(part)
	# In the order of Modem.LAMPS, from left to right as seen from the front.
	var across := func(part: MeshInstance3D) -> float:
		return (box.global_transform.affine_inverse() * part.global_transform
				* part.get_aabb().get_center()).x
	lamps.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D) -> bool:
		return across.call(a) < across.call(b))
	for id: String in ["SpeakerNear", "SpeakerFar"]:
		var part := corner.get_node(id).find_child("Body", true, false) as MeshInstance3D
		speakers.append(part)
	update_leads()
	refresh()


func _plug(i: int, at: Vector3) -> void:
	var plug := OfficePlug.new()
	plug.name = NAMES[i] + "Plug"
	plug.position = at
	plug.rotation.x = -PI / 2
	ItemShape.add_box(plug, Vector3(0.045, 0.045, 0.026), Vector3(0, 0, 0.014))
	plug.add_child(OfficeProp.of(preload("models/plug.glb")))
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
	item.changed.connect(switched.emit.unbind(2))
	item.restored.connect(switched.emit)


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
	if modem:
		modem.powered = modem_on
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


## The lamps follow the modem once it has power and has tested them.
func _process(_delta: float) -> void:
	if modem and previous and not (startup and startup.is_running()):
		_light(modem.lamps())


func _indicators(on: bool, test: bool) -> void:
	var lit: Array[bool] = []
	for i in lamps.size():
		lit.append(on and (i == 0 or test))
	_light(lit)


func _light(lit: Array[bool]) -> void:
	if lit == _shown:
		return
	_shown = lit
	for i in lamps.size():
		lamps[i].material_override = Finish.named("led_green" if lit[i] else "led_off")
