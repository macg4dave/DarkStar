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

## Samples a second of the steady hums, which have no high notes.
const RATE := 12000

@export var player: Player
@export var pc: DeskComputer
@export var clock: Node3D
@export var drives: MediaDrives
var fan: AudioStreamPlayer3D
var rain: AudioStreamPlayer3D
## How far the curtains and the window are open.
var drawn := 1.0
var ajar := 0.0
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
	fan = Synth.speaker(self, _loop(_hum(85, 0.27)), pc.tower.global_position, -30, 1.5)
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
	Synth.speaker(self, _loop(_hum(50, 0.08)), Vector3(0, 2, 0), -41, 1.5).play()
	rain = Synth.speaker(self, _rain(), Vector3(0, 1.6, -2.2), -27, 1.5)
	rain.name = "Rain"
	var curtains := get_parent().get_node("Curtains")
	var casement: OfficeCasement = get_parent().get_node("Window").casement
	curtains.opening_changed.connect(func(open: float) -> void: _muffle(open, ajar))
	casement.swung.connect(func(open: float) -> void: _muffle(drawn, open))
	_muffle(curtains.opening, casement.fraction())
	rain.play()


func _muffle(curtains: float, window: float) -> void:
	drawn = curtains
	ajar = window
	rain.volume_db = lerpf(-35, -27, drawn) + lerpf(0, 7, ajar)


## Filtered air and short, irregular impacts on the outside of the window.
func _rain() -> AudioStreamWAV:
	var samples := _hum(33, 0.0)
	var impulse := 0.0
	for i in samples.size():
		if random.randf() < 0.003:
			impulse = random.randf_range(0.08, 0.38)
		impulse *= 0.965
		samples[i] += 0.5 * impulse * random.randf_range(-1, 1)
	return _loop(samples)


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
	if Inventory.CARRIED in action.tags:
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
		elif (body as LooseProp).sheet or id.begins_with("Sheet") \
				or id in ["Envelope", "Sums", "Guide", "Pad", "Notebook"]:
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
	elif body is OfficeCasement:
		_once(CREAK, at, -19, 1.25)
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


func _once(stream: AudioStream, at: Vector3, db: float, pitch := 1.0) -> void:
	Synth.once(self, stream, at, db, pitch * random.randf_range(0.96, 1.04), 1.5)


func _loop(samples: PackedFloat32Array) -> AudioStreamWAV:
	return Synth.wave(samples, true, RATE)


func _hum(hz: int, motor: float) -> PackedFloat32Array:
	var samples := Synth.silence(4, RATE)
	var air := 0.0
	for i in samples.size():
		var phase := TAU * i / RATE
		air = lerpf(air, random.randf_range(-1, 1), 0.08)
		var tone := sin(phase * hz) + 0.28 * sin(phase * hz * 2)
		var wind := air * (1.0 + sin(phase * 0.25) * 0.25)
		var edge := minf(1.0, mini(i, samples.size() - i) / 80.0)
		samples[i] = 0.56 * edge * (wind + motor * tone)
	return samples
