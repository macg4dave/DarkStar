extends Node3D
## The receiver, line plug and keypad all share one analogue line.

const ROWS := [697, 770, 852, 941]
const COLUMNS := [1209, 1336, 1477]
const RATE := 16000
const LIFT := Vector3(-0.046, 0.158, 0)
@export var phone: OfficeProp
@export var proxy: LayoutBlock
@export var socket: LayoutBlock
var hook: Interactable
var line: Interactable
var receiver: MeshInstance3D
var cord: MeshInstance3D
var extended: MeshInstance3D
var keys: Array[Interactable] = []
@onready var audio := AudioStreamPlayer3D.new()
@onready var lead := MeshInstance3D.new()
@onready var jack := OfficePlug.new()


func _ready() -> void:
	transform = phone.transform
	proxy.solid = false
	receiver = phone.find_child("Handset", true, false) as MeshInstance3D
	cord = phone.find_child("Coil", true, false) as MeshInstance3D
	extended = phone.find_child("Extended", true, false) as MeshInstance3D
	var body := _target("Receiver", Vector3(-0.052, 0.073, 0), Vector3(0.054, 0.037, 0.216))
	hook = OfficeControl.make(body, "Handset", "Lift", "Replace", false)
	jack.name = "PhonePlug"
	add_child(jack)
	jack.global_position = socket.global_position + Vector3(0.02, 0.043, 0)
	jack.global_basis = Basis(Vector3.UP, PI / 2)
	var hit := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.021, 0.02, 0.03)
	hit.shape = shape
	jack.add_child(hit)
	var tip := MeshInstance3D.new()
	var plastic := BoxMesh.new()
	plastic.size = shape.size
	tip.mesh = plastic
	tip.material_override = Finish.named("phone")
	jack.add_child(tip)
	line = OfficeControl.make(jack, "Phone line", "Plug in", "Unplug", true)
	for item: Interactable in [hook, line]:
		item.changed.connect(_changed)
		item.restored.connect(_refresh)
	for i in 12:
		var y := 0.028 - floorf(i / 3.0) * 0.019
		var at := Vector3(0.013 + (i % 3) * 0.0225, 0.05 + y * 0.149, -y)
		var key := _target("PhoneKey%d" % i, at, Vector3(0.018, 0.009, 0.014))
		var digit := "123456789*0#"[i]
		var item := OfficeControl.press(key, "Telephone", "Dial " + digit)
		item.changed.connect(_dial.bind(i))
		keys.append(item)
	add_child(audio)
	add_child(lead)
	lead.top_level = true
	lead.global_transform = Transform3D.IDENTITY
	lead.material_override = Finish.named("cable_beige")
	audio.volume_db = -12
	jack.attach(Vector3(-1.487, 0.007, 0.64))
	jack.moved.connect(_wire)
	_wire()
	_refresh()


func _target(id: String, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = id
	body.position = at
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	return body


func _changed(_action: InteractionAction, _decision: Dictionary) -> void:
	_refresh()


func _refresh() -> void:
	var up: bool = hook.state.on
	receiver.position = LIFT if up else Vector3.ZERO
	hook.get_parent_node_3d().position = Vector3(-0.052, 0.073, 0) + receiver.position
	cord.visible = not up
	extended.visible = up
	jack.connect_power(line.state.on)
	_update_line(up and line.state.on)


func _wire() -> void:
	var start := to_global(Vector3(-0.05, 0.0022, -0.3))
	var points := PackedVector3Array([
		start, Vector3(-1.47, 0.733, start.z), Vector3(-1.488, 0.716, start.z),
		Vector3(-1.488, 0.035, start.z), Vector3(-1.488, 0.007, start.z + 0.04)])
	var end := jack.to_global(Vector3.BACK * 0.014)
	points.append_array(OfficeLead.flex(jack.guide, end, jack.length))
	lead.mesh = OfficeLead.tube(points, 0.002)


func _update_line(connected: bool) -> void:
	for key in keys:
		key.state.disabled = not connected
	if connected:
		_play(350, 440, true)
	else:
		audio.stop()


func _dial(_action: InteractionAction, _decision: Dictionary, index: int) -> void:
	_play(ROWS[floori(index / 3.0)], COLUMNS[index % 3], false)


func _play(low: int, high: int, repeat: bool) -> void:
	var tone := AudioStreamWAV.new()
	tone.format = AudioStreamWAV.FORMAT_16_BITS
	tone.mix_rate = RATE
	var frames := 1600 if repeat else 2400
	var samples := PackedByteArray()
	samples.resize(2 * frames)
	for i in frames:
		var phase := TAU * i / RATE
		var gain := 1.0 if repeat else minf(1.0, mini(i, frames - i) / 80.0)
		var value := sin(phase * low) + sin(phase * high)
		samples.encode_s16(2 * i, roundi(value * 9000 * gain))
	tone.data = samples
	if repeat:
		tone.loop_mode = AudioStreamWAV.LOOP_FORWARD
		tone.loop_end = frames
	audio.stream = tone
	audio.play()
