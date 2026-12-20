class_name TapePlayer
extends Node3D
## Makes the loose thing it is in play cassettes. Add it below a LooseProp, at the middle of the
## tape compartment's floor, with Y towards the lid. A tape is any storable thing whose definition
## has a recording. Each tape remembers where it was stopped, as a real one does.

## The play key went down.
signal started

## Seconds of tape wound back in each second.
const WIND := 180.0
const CLICK := preload("res://assets/office/office_metal_click.ogg")
const LATCH := preload("res://assets/office/office_metal_latch.ogg")

@export var volume_db := -15.0
## Highest sound the speaker gives, in hertz. The default is a very small one.
@export var treble := 3800.0
## A big machine takes the tape at its window only.
@export var narrow := false
## Says whether it has power. Without this it always has.
var live: Callable
## Boxes to aim at, measured from the body: the play key, the rewind key and the tape window.
@export var play_key: AABB
@export var rewind_key: AABB
@export var window: AABB
var item: Interactable
var slot := ItemSlot.new()
var audio := AudioStreamPlayer3D.new()
var winding := false
var _motor := AudioStreamPlayer3D.new()
var _tape: Interactable
## Start playing once the tape is wound back.
var _then_play := false


func _ready() -> void:
	item = get_node("../Interactable")
	item.state.merge({"on": false, "loaded": false})
	TouchPart.add(item, &"Play", play_key)
	TouchPart.add(item, &"Rewind", rewind_key)
	TouchPart.add(item, &"Window", window)
	Inventory.add_carried(item, &"tape_play", "Play tape", {"loaded": true, "on": false}, &"Play")
	Inventory.add_carried(item, &"tape_stop", "Stop tape", {"on": true}, &"Play")
	Inventory.add_carried(item, &"tape_rewind", "Rewind tape", {"loaded": true, "on": false},
			&"Rewind")
	slot.name = "Slot"
	slot.id = item.entity_id + "_tape"
	slot.noun = "tape"
	slot.part = &"Window"
	slot.narrow = narrow
	slot.accepts = func(tape: Interactable) -> bool: return recording(tape) != null
	slot.transform = transform
	slot.filled.connect(func(_tape_in: Interactable) -> void: _sound(LATCH, -16))
	slot.emptied.connect(_emptied)
	slot.changed.connect(_load)
	get_parent().add_child.call_deferred(slot)
	item.changed.connect(_used)
	item.restored.connect(_restored)
	audio.name = "Music"
	audio.volume_db = volume_db
	audio.max_db = volume_db + 4
	audio.unit_size = 1.0
	audio.attenuation_filter_cutoff_hz = treble
	add_child(audio)
	_motor.stream = _whirr()
	_motor.volume_db = -30
	_motor.max_db = -26
	add_child(_motor)


static func recording(tape: Interactable) -> TapeRecording:
	return tape.get_meta(&"recording") if tape.has_meta(&"recording") else null


func _used(action: InteractionAction, _decision: Dictionary) -> void:
	match action.id:
		&"tape_play":
			_sound(CLICK, -20)
			if not _powered():
				# After the report that the key was pressed.
				slot.inventory.player.interactor.tell.call_deferred("It has no power")
				return
			started.emit()
			if _tape.state.wound >= recording(_tape).length():
				_then_play = true
				winding = true
			item.state.on = true
		&"tape_stop":
			_sound(CLICK, -20)
			stop()
		&"tape_rewind":
			_sound(CLICK, -20)
			winding = _powered()
			item.state.on = winding


func _powered() -> bool:
	return not live.is_valid() or live.call()


## Taking the tape out of a running player stops it.
func _emptied(_out: Interactable) -> void:
	_sound(LATCH, -16)
	stop()


func stop() -> void:
	item.state.on = false
	winding = false
	_then_play = false


func _restored() -> void:
	# A save from before it could play tapes lacks these.
	item.state.merge({"on": false, "loaded": false})
	winding = false
	_then_play = false
	# Start again from the saved place.
	audio.stop()


func _load() -> void:
	_tape = slot.content
	audio.stop()
	audio.stream = null
	if _tape and not _tape.state.has("wound"):
		_tape.state.wound = 0.0


func _process(delta: float) -> void:
	var running: bool = item.state.on and _tape != null and _powered()
	if (winding and running) != _motor.playing:
		_motor.playing = winding and running
	if not running:
		if audio.playing:
			audio.stop()
		return
	_place_sound()
	if winding:
		audio.stop()
		_wind(delta)
		return
	var spot := recording(_tape).at(_tape.state.wound)
	if spot.is_empty():
		_sound(LATCH, -18)
		stop()
		return
	if spot.silent:
		audio.stop()
	elif audio.stream != spot.piece or not audio.playing:
		audio.stream = spot.piece
		audio.play(spot.into)
	_tape.state.wound += delta


func _wind(delta: float) -> void:
	_tape.state.wound = maxf(0.0, _tape.state.wound - WIND * delta)
	if _tape.state.wound > 0:
		return
	winding = false
	if _then_play:
		_then_play = false
	else:
		_sound(LATCH, -18)
		stop()


## Carried in the inventory, it plays from just below the player's head.
func _place_sound() -> void:
	var at := global_position
	if item.state.get("location", "world") == "inventory":
		at = slot.inventory.player.interactor.camera.global_position + Vector3.DOWN * 0.5
	audio.global_position = at
	_motor.global_position = at


func _sound(stream: AudioStream, db: float) -> void:
	_place_sound()
	var speaker := AudioStreamPlayer3D.new()
	speaker.stream = stream
	speaker.volume_db = db
	speaker.max_db = db + 4
	speaker.pitch_scale = 1.3
	add_child(speaker)
	speaker.global_position = audio.global_position
	speaker.finished.connect(speaker.queue_free)
	speaker.play()


## A small motor and the rustle of tape, for winding back.
static func _whirr() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(DiskSound.RATE)
	var random := RandomNumberGenerator.new()
	random.seed = 3
	var air := 0.0
	for i in samples.size():
		var time := float(i) / DiskSound.RATE
		air = lerpf(air, random.randf_range(-1, 1), 0.3)
		samples[i] = 0.3 * sin(TAU * 310 * time) + 0.15 * sin(TAU * 620 * time) + 0.5 * air
	var sound := DiskSound.wave(samples)
	sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = samples.size()
	return sound
