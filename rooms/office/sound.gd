extends Node3D
## The player hears sounds at the originating object, including the disk of the real machine.

const STEP := [
	preload("res://assets/office/office_footstep_carpet_000.ogg"),
	preload("res://assets/office/office_footstep_carpet_001.ogg"),
	preload("res://assets/office/office_footstep_carpet_002.ogg"),
]
const ON := preload("res://assets/office/office_switch_001.ogg")
const OFF := preload("res://assets/office/office_switch_002.ogg")
const KEY := preload("res://assets/office/office_click_001.ogg")
const CREAK := preload("res://assets/office/office_creak1.ogg")
const CLOTH := preload("res://assets/office/office_cloth1.ogg")
const PAGE := preload("res://assets/office/office_book_flip1.ogg")
const BOOK := preload("res://assets/office/office_book_place1.ogg")
const CLICK := preload("res://assets/office/office_metal_click.ogg")
const LATCH := preload("res://assets/office/office_metal_latch.ogg")
const WOOD := preload("res://assets/office/office_impact_wood_light_001.ogg")
const CERAMIC := preload("res://assets/office/office_impact_glass_light_000.ogg")
const SOFT := preload("res://assets/office/office_impact_soft_medium_002.ogg")

@export var player: Player
@export var pc: DeskComputer
@export var clock: Node3D
@export var drives: MediaDrives
var fan: AudioStreamPlayer3D
var rain: AudioStreamPlayer3D
var previous: Vector3
var walked := 0.0
var step := 0
var random := RandomNumberGenerator.new()


func _ready() -> void:
	previous = player.position
	for item: Interactable in get_tree().get_nodes_in_group("interactable"):
		_listen(item)
	# Printed sheets arrive later.
	get_tree().node_added.connect(_listen)
	var ticks := Timer.new()
	add_child(ticks)
	ticks.timeout.connect(_tick)
	ticks.start(1)
	fan = _source(_hum(85, 0.27), pc.tower.global_position, -30)
	var disk := DiskSound.new()
	disk.name = "Disk"
	disk.machine = pc.machine
	disk.position = pc.tower.global_position
	add_child(disk)
	var media := MediaSound.new()
	media.name = "Media"
	media.drives = drives
	add_child(media)
	pc.machine.changed.connect(_power)
	_power()
	_source(_hum(50, 0.08), Vector3(0, 2, 0), -41).play()
	rain = _source(_rain(), Vector3(0, 1.6, -2.2), -27)
	rain.name = "Rain"
	var curtains := get_parent().get_node("Curtains")
	curtains.opening_changed.connect(_muffle)
	_muffle(curtains.opening)
	rain.play()


func _muffle(fraction: float) -> void:
	rain.volume_db = lerpf(-35, -27, fraction)


## Filtered air and short, irregular impacts on the outside of the window.
func _rain() -> AudioStreamWAV:
	var stream := _hum(33, 0.0)
	var data := stream.data
	var impulse := 0.0
	for i in stream.loop_end:
		if random.randf() < 0.003:
			impulse = random.randf_range(0.08, 0.38)
		impulse *= 0.965
		var tap := impulse * random.randf_range(-1, 1)
		var sample := data.decode_s16(i * 2) + roundi(tap * 16000)
		data.encode_s16(i * 2, clampi(sample, -32768, 32767))
	stream.data = data
	return stream


func _listen(node: Node) -> void:
	var item := node as Interactable
	if item and get_parent().is_ancestor_of(item) and not item.changed.is_connected(_changed):
		item.changed.connect(_changed.bind(item))


func _physics_process(_delta: float) -> void:
	var moved := player.position - previous
	previous = player.position
	if player.is_on_floor():
		walked += Vector2(moved.x, moved.z).length()
	if walked > 0.61:
		walked = 0
		_once(STEP[step], player.position, -16 if player.height > 1.4 else -23)
		step = (step + 1) % STEP.size()


func _tick() -> void:
	_once(KEY, clock.global_position, -33, 1.45)


func _power() -> void:
	if pc.machine.is_on() and not fan.playing:
		fan.play()
	elif not pc.machine.is_on():
		fan.stop()


func _changed(action: InteractionAction, _decision: Dictionary, item: Interactable) -> void:
	# Books and things that hold an item or play a tape make their own sounds.
	if action.id == &"inspect" or Inventory.CARRIED in action.tags:
		return
	var body := item.get_parent_node_3d()
	var at := item.global_position
	var id := String(body.name)
	if "removable_media" in action.tags:
		# The drives make their own sounds. Only the button clicks.
		if item == drives.eject:
			_once(CLICK, at, -24, 1.3)
	elif action.id == &"press_stapler":
		_once(LATCH, at, -14, 1.4)
	elif body is LooseProp:
		var sound := SOFT
		if id == "Mug":
			sound = CERAMIC
		elif id.begins_with("Book"):
			sound = BOOK
		elif id.begins_with("Sheet") or id in ["Envelope", "Sums", "Guide", "Pad", "Notebook"]:
			sound = PAGE
		elif action.point:
			sound = KEY
		_once(sound, at, -19)
	elif body is OfficeDrawer:
		_once(WOOD, at, -16, 0.84)
	elif body is OfficePlug or body is DeskLamp:
		_once(CLICK, at, -18)
	elif id.ends_with("Curtain"):
		_once(CLOTH, at, -16)
	elif id == "RollingChair":
		_once(CREAK, at, -22)
	elif id == "Handle":
		_once(LATCH, at, -14)
	elif id == "PaperFeed":
		_once(PAGE, at, -12, 0.65)
	elif id.begins_with("PhoneKey") or action.mode == InteractionAction.Mode.FOCUS:
		return
	else:
		_once(ON if item.state.get("on", false) else OFF, at, -18)


func _source(stream: AudioStream, at: Vector3, db: float) -> AudioStreamPlayer3D:
	var speaker := AudioStreamPlayer3D.new()
	speaker.stream = stream
	speaker.position = at
	speaker.volume_db = db
	speaker.max_db = db + 4
	speaker.unit_size = 1.5
	add_child(speaker)
	return speaker


func _once(stream: AudioStream, at: Vector3, db: float, pitch := 1.0) -> void:
	var speaker := _source(stream, at, db)
	speaker.pitch_scale = pitch * random.randf_range(0.96, 1.04)
	speaker.finished.connect(speaker.queue_free)
	speaker.play()


func _hum(hz: int, motor: float) -> AudioStreamWAV:
	var sound := AudioStreamWAV.new()
	sound.mix_rate = 12000
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = sound.mix_rate * 4
	var data := PackedByteArray()
	data.resize(sound.loop_end * 2)
	var air := 0.0
	for i in sound.loop_end:
		var phase := TAU * i / sound.mix_rate
		air = lerpf(air, random.randf_range(-1, 1), 0.08)
		var tone := sin(phase * hz) + 0.28 * sin(phase * hz * 2)
		var wind := air * (1.0 + sin(phase * 0.25) * 0.25)
		var edge := minf(1.0, mini(i, sound.loop_end - i) / 80.0)
		data.encode_s16(i * 2, roundi((wind + motor * tone) * 18000 * edge))
	sound.data = data
	return sound
