class_name OfficeAppliances
extends Node3D
## The radio on the side table and the floor lamp. Both run from whatever outlet they are in.

## Programmes and where each sits on the dial. They carry on while nobody listens.
const STATIONS: Array[AudioStream] = [
	preload("res://assets/office/radio_bossa.ogg"),
	preload("res://assets/office/radio_cruiser.mp3"),
]
const RADIO_AT := Vector3(1.345, 0.5485, 1.02)
## The download is a large portable. This makes it a small one.
const RADIO_SCALE := 0.7
const LAMP_AT := Vector3(1.27, 0, 1.6)
## Middle of the cassette bay, on the front of the radio.
const BAY := Vector3(0.06, 0.0775, 0.0685)

@export var electrics: OfficeElectrics
@export var light: Light3D
var radio: OfficeProp
var standing: OfficeProp
var power: Interactable
var tuning: Interactable
@onready var audio := AudioStreamPlayer3D.new()
@onready var _led := MeshInstance3D.new()


func _ready() -> void:
	_radio()
	_lamp()
	electrics.refreshed.connect(_refresh)
	_refresh()


func _radio() -> void:
	radio = OfficeProp.new()
	radio.name = "Radio"
	radio.finished = false
	radio.model = preload("res://assets/office/boombox.glb")
	radio.position = RADIO_AT
	radio.rotation.y = -PI / 2
	radio.content.scale = Vector3.ONE * RADIO_SCALE
	add_child(radio)
	_movable(radio)
	# The slide switch at the left, and the dial. The keys below belong to the cassette deck.
	power = OfficeControl.make(_button("RadioPower", Vector3(-0.08, 0.135, 0.067),
			Vector3(0.07, 0.03, 0.03)), "Radio", "Switch on", "Switch off", false)
	tuning = OfficeControl.press(_button("RadioTuning", Vector3(0, 0.168, 0.067),
			Vector3(0.235, 0.028, 0.03)), "Radio", "Change station")
	tuning.state.station = 0
	power.changed.connect(_switched)
	tuning.changed.connect(_tune)
	for item: Interactable in [power, tuning]:
		item.restored.connect(_refresh)
	var lens := SphereMesh.new()
	lens.radius = 0.002
	lens.height = 0.004
	_led.mesh = lens
	_led.position = Vector3(0.027, 0, 0.008)
	power.get_parent().add_child(_led)
	# The download carries a maker's name. Labels in this room are generic.
	var badge := MeshInstance3D.new()
	var plate := BoxMesh.new()
	plate.size = Vector3(0.02, 0.0095, 0.001)
	badge.mesh = plate
	badge.material_override = Finish.named("casing_dark")
	badge.position = Vector3(-0.097, 0.1106, 0.0686)
	radio.add_child(badge)
	_tape_bay()
	audio.name = "Programme"
	audio.position = radio.to_global(Vector3(0, 0.09, 0.08))
	audio.volume_db = -17
	audio.max_db = -12
	audio.unit_size = 1.2
	# A small speaker in a plastic case.
	audio.attenuation_filter_cutoff_hz = 3800
	add_child(audio)
	for stream in STATIONS:
		stream.set("loop", true)


## The download has a cassette painted in its bay. Cover it with an empty one, two spindles on a
## dark plate. The tape that is put in lies in front.
func _tape_bay() -> void:
	var back := MeshInstance3D.new()
	var plate := BoxMesh.new()
	plate.size = Vector3(0.106, 0.073, 0.001)
	back.mesh = plate
	back.material_override = Finish.named("casing_dark")
	back.position = BAY
	radio.add_child(back)
	for side: int in [-1, 1]:
		var spindle := MeshInstance3D.new()
		var wheel := CylinderMesh.new()
		wheel.top_radius = 0.0045
		wheel.bottom_radius = 0.0045
		wheel.height = 0.005
		spindle.mesh = wheel
		spindle.material_override = Finish.named("pages")
		spindle.rotation.x = PI / 2
		spindle.position = BAY + Vector3(0.0213 * side, 0, 0.002)
		radio.add_child(spindle)


## The cassette deck drowns out the radio, so one stops the other.
func silence() -> void:
	power.state.on = false
	_refresh()


func _lamp() -> void:
	standing = OfficeProp.new()
	standing.name = "FloorLamp"
	standing.model = preload("models/floor_lamp.glb")
	standing.position = LAMP_AT
	standing.rotation.y = -PI / 2
	add_child(standing)
	_movable(standing)
	for mesh: MeshInstance3D in standing.find_children("*", "MeshInstance3D", true, false):
		if mesh.name == &"Inner":
			# The bulb stands where the light comes from.
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Finish.lit_by(mesh, light)
	light.position = LAMP_AT + Vector3.UP * 1.43
	electrics.add_switch("FloorLampSwitch", "Floor lamp",
			standing.to_global(Vector3(0, 1.08, 0.027)), standing.rotation.y, false)


## Baked bounce would stay behind when the thing is moved.
func _movable(prop: OfficeProp) -> void:
	for mesh: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


func _button(id: String, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = id
	body.transform = radio.transform * Transform3D(Basis.IDENTITY, at)
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	hit.shape = box
	body.add_child(hit)
	add_child(body)
	return body


func _tune(_action: InteractionAction, _decision: Dictionary) -> void:
	tuning.state.station = (int(tuning.state.station) + 1) % STATIONS.size()
	_refresh()


func _switched(_action: InteractionAction, _decision: Dictionary) -> void:
	_refresh()


func _refresh() -> void:
	light.visible = electrics.is_on("FloorLampSwitch") and electrics.live("FloorLamp")
	var playing: bool = power.state.on and electrics.live("Radio")
	_led.material_override = Finish.named("led_green" if playing else "led_off")
	if not playing:
		audio.stop()
		return
	var programme := STATIONS[clampi(int(tuning.state.station), 0, STATIONS.size() - 1)]
	if audio.playing and audio.stream == programme:
		return
	audio.stream = programme
	audio.play(fmod(Time.get_ticks_msec() / 1000.0, programme.get_length()))
