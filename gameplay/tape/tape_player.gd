class_name TapePlayer
extends Node3D
## Makes the loose thing it is in play cassettes. Add it below a LooseProp, at the middle of the
## tape compartment's floor, with Y towards the lid. A tape is any storable thing whose definition
## has a recording. Each tape remembers where it was stopped, as a real one does.

const KIND := "Cassette"
## Where the inventory says a loaded tape is.
const DECK := "deck"
## Seconds of tape wound back in each second.
const WIND := 180.0
const CLICK := preload("res://assets/office/office_metal_click.ogg")
const LATCH := preload("res://assets/office/office_metal_latch.ogg")

@export var volume_db := -15.0
var item: Interactable
var inventory: Inventory
var audio := AudioStreamPlayer3D.new()
var winding := false
var _motor := AudioStreamPlayer3D.new()
var shown: Node3D
var _tape: Interactable
## Start playing once the tape is wound back.
var _then_play := false


func _ready() -> void:
	add_to_group(HeldUse.GROUP)
	item = get_node("../Interactable")
	item.state.merge({"on": false, "loaded": false})
	_offer(&"tape_play", "Play tape", {"loaded": true, "on": false})
	_offer(&"tape_stop", "Stop tape", {"on": true})
	_offer(&"tape_insert", "Choose a tape", {"loaded": false})
	_offer(&"tape_rewind", "Rewind tape", {"loaded": true, "on": false})
	_offer(&"tape_eject", "Take out tape", {"loaded": true, "on": false})
	item.changed.connect(_used)
	item.restored.connect(_restored)
	audio.name = "Music"
	audio.volume_db = volume_db
	audio.max_db = volume_db + 4
	audio.unit_size = 1.0
	# A very small speaker.
	audio.attenuation_filter_cutoff_hz = 3800
	add_child(audio)
	_motor.stream = _whirr()
	_motor.volume_db = -30
	_motor.max_db = -26
	add_child(_motor)
	_find.call_deferred()


func _find() -> void:
	inventory = get_tree().get_first_node_in_group(Inventory.OWNER) as Inventory
	if inventory:
		inventory.changed.connect(_refresh)
		_refresh()


func _offer(id: StringName, label: String, when: Dictionary) -> void:
	var action := InteractionAction.new()
	action.id = id
	action.category = &"interaction"
	action.label = label
	action.when = when
	action.tags = PackedStringArray(["tape", Inventory.CARRIED])
	# After Pick up and before Inspect, so that the use key works the buttons.
	var place := 1
	while place < item.actions.size() and "tape" in item.actions[place].tags:
		place += 1
	item.actions.insert(place, action)


static func recording(tape: Interactable) -> TapeRecording:
	return tape.get_meta(&"recording") if tape.has_meta(&"recording") else null


func loaded() -> Interactable:
	var found := inventory.matching(KIND, DECK) if inventory else [] as Array[Interactable]
	return found[0] if found else null


func insert(tape: Interactable) -> bool:
	if loaded() or not recording(tape):
		return false
	_sound(LATCH, -16)
	inventory.move(tape, DECK)
	return true


## The compartment, for a tape in hand.
func held_uses(held: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	var body := item.get_parent() as CollisionObject3D
	if loaded() or not recording(held) or not body.is_visible_in_tree():
		return found
	found.append(HeldUse.make("Insert " + held.title, body.global_transform,
			HeldUse.boxes_of(body), insert.bind(held)))
	return found


func _used(action: InteractionAction, _decision: Dictionary) -> void:
	match action.id:
		&"tape_play":
			_sound(CLICK, -20)
			if _tape.state.wound >= recording(_tape).length():
				_then_play = true
				winding = true
			item.state.on = true
		&"tape_stop":
			_sound(CLICK, -20)
			stop()
		&"tape_rewind":
			_sound(CLICK, -20)
			winding = true
			item.state.on = true
		&"tape_eject":
			_sound(LATCH, -16)
			inventory.move(_tape, "inventory")
		&"tape_insert":
			inventory.picker.choose(item.title, inventory.matching(KIND), "Insert", insert)


func stop() -> void:
	item.state.on = false
	winding = false
	_then_play = false


func _restored() -> void:
	winding = false
	_then_play = false
	# Start again from the saved place.
	audio.stop()
	_refresh()


## Follow the saved state, which says what tape is in.
func _refresh() -> void:
	var tape := loaded()
	item.state.loaded = tape != null
	if tape == _tape:
		return
	_tape = tape
	audio.stop()
	audio.stream = null
	if shown:
		shown.queue_free()
		shown = null
	if not tape:
		return
	if not tape.state.has("wound"):
		tape.state.wound = 0.0
	# The tape itself is put away, so show a copy that moves with the player.
	shown = Node3D.new()
	var back := tape.get_parent_node_3d().global_transform.affine_inverse()
	for mesh: MeshInstance3D in tape.get_parent().find_children("*", "MeshInstance3D", true, false):
		var copy := MeshInstance3D.new()
		copy.mesh = mesh.mesh
		copy.material_override = mesh.material_override
		copy.transform = back * mesh.global_transform
		shown.add_child(copy)
	add_child(shown)


func _process(delta: float) -> void:
	var running: bool = item.state.on and _tape != null
	if winding != _motor.playing:
		_motor.playing = winding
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
		at = inventory.player.interactor.camera.global_position + Vector3.DOWN * 0.5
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
