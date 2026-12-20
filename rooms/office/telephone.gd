extends Node3D
## The receiver, line plug and keypad all share one analogue line. An incoming call rings until
## the receiver is lifted, which opens its conversation.

const ROWS := [697, 770, 852, 941]
const COLUMNS := [1209, 1336, 1477]
const RATE := 16000
const LIFT := Vector3(-0.046, 0.158, 0)
const TONE_DB := -12.0
const RING_DB := -6.0
## Seconds a caller lets it ring before giving up.
const PATIENCE := 30.0
@export var phone: OfficeProp
@export var proxy: LayoutBlock
@export var socket: LayoutBlock
@export var popup: DialoguePopup
## Rings by itself after a while. A missed call is tried again.
@export var first_call: DialogueScript
@export var call_after := 20.0
var hook: Interactable
var line: Interactable
var receiver: MeshInstance3D
var cord: MeshInstance3D
var extended: MeshInstance3D
var keys: Array[Interactable] = []
## The call on the line that nobody has answered yet.
var calling: DialogueScript
var ringing := false
var _next: DialogueScript
var _talking := &""
var _ring_sound := _warble()
@onready var audio := AudioStreamPlayer3D.new()
@onready var lead := MeshInstance3D.new()
@onready var jack := OfficePlug.new()
@onready var timer := Timer.new()


func _ready() -> void:
	transform = phone.transform
	proxy.solid = false
	receiver = phone.find_child("Handset", true, false) as MeshInstance3D
	cord = phone.find_child("Coil", true, false) as MeshInstance3D
	extended = phone.find_child("Extended", true, false) as MeshInstance3D
	var body := _target("Receiver", Vector3(-0.052, 0.073, 0), Vector3(0.054, 0.037, 0.216))
	hook = OfficeControl.make(body, "Handset", "Lift", "Replace", false)
	hook.models = [receiver]
	jack.name = "PhonePlug"
	add_child(jack)
	jack.top_level = true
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
	add_child(timer)
	timer.one_shot = true
	timer.timeout.connect(_timed_out)
	popup.finished.connect(_hang_up)
	jack.attach(Vector3(-1.478, 0.007, 0.64))
	jack.moved.connect(_wire)
	_wire()
	_refresh()
	if first_call:
		_next = first_call
		timer.start(call_after)


## Start an incoming call. It replaces one that waits to be tried again. Returns false while
## another call rings or is being answered.
func ring(dialogue: DialogueScript) -> bool:
	if not dialogue or calling or _talking:
		return false
	calling = dialogue
	timer.start(PATIENCE)
	_refresh()
	return true


func _timed_out() -> void:
	if not calling:
		ring(_next)
		return
	_next = calling
	calling = null
	timer.start(call_after)
	_refresh()


func _answer() -> void:
	var dialogue := calling
	calling = null
	timer.stop()
	_talking = dialogue.id
	_refresh()
	if not popup.play(dialogue):
		_hang_up(dialogue.id, false)


## The receiver goes back when the conversation ends.
func _hang_up(dialogue: StringName, _completed: bool) -> void:
	if not _talking or dialogue != _talking:
		return
	_talking = &""
	hook.state.on = false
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
	if ringing and hook.state.on:
		_answer()
	else:
		_refresh()


func _refresh() -> void:
	var up: bool = hook.state.on
	receiver.position = LIFT if up else Vector3.ZERO
	hook.get_parent_node_3d().position = Vector3(-0.052, 0.073, 0) + receiver.position
	cord.visible = not up
	extended.visible = up
	jack.connect_power(line.state.on)
	_update_line(up and line.state.on and not _talking)


func update_lead() -> void:
	_wire()


func _wire() -> void:
	var start := to_global(Vector3(-0.05, 0.0022, -0.3))
	var points := PackedVector3Array([
		start, Vector3(-1.47, 0.733, start.z), Vector3(-1.488, 0.716, start.z),
		Vector3(-1.488, 0.14, start.z), Vector3(-1.479, 0.11, start.z),
		Vector3(-1.479, 0.005, start.z + 0.04)])
	var end := jack.to_global(Vector3.BACK * 0.014)
	points.append_array(OfficeLead.flex(jack.guide, end, jack.length))
	lead.mesh = OfficeLead.tube(points, 0.002)


func _update_line(connected: bool) -> void:
	for key in keys:
		key.state.disabled = not connected
	var rings: bool = calling != null and line.state.on and not hook.state.on
	hook.actions[0].label = "Answer" if rings else "Lift"
	if rings and not ringing:
		audio.volume_db = RING_DB
		audio.stream = _ring_sound
		audio.play()
	ringing = rings
	if rings:
		return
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
	audio.volume_db = TONE_DB
	audio.stream = tone
	audio.play()


## The British double ring from an electronic ringer: two warbles, then two seconds of quiet.
static func _warble() -> AudioStreamWAV:
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = RATE
	sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = 3 * RATE
	var samples := PackedByteArray()
	samples.resize(2 * sound.loop_end)
	var burst := roundi(0.4 * RATE)
	var phase := 0.0
	for i in burst:
		var pitch := 1050.0 if floori(i * 25.0 / RATE) % 2 else 1350.0
		phase += TAU * pitch / RATE
		var gain := minf(1.0, mini(i, burst - i) / 80.0)
		var value := roundi((sin(phase) + 0.25 * sin(3 * phase)) * 14000 * gain)
		samples.encode_s16(2 * i, value)
		samples.encode_s16(2 * (i + roundi(0.6 * RATE)), value)
	sound.data = samples
	return sound
