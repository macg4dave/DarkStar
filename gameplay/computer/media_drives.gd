class_name MediaDrives
extends Node3D
## Physical drives on the beige desktop tower. Each medium has a single location.

## The CD tray started to open or close.
signal tray_moved(opening: bool)
## A floppy started to enter or leave its slot.
signal floppy_moved(inserting: bool)

const CD := "CD"
const FLOPPY := "Floppy"
const TRAVEL := 0.139
## Seconds the tray takes to open or close.
const TRAY_TIME := 0.45

@export var machine: VirtualMachine
@export var inventory: Inventory
@export var tower: Node3D
@export var discs: Array[NodePath]
@export var floppies: Array[NodePath]

var numbers: Dictionary[Interactable, int] = {}
var slots: Dictionary[String, Interactable] = {}
var eject: Interactable
var tray: MeshInstance3D
var tray_shape: CollisionShape3D
var motion: Tween
## Closes the tray by pushing it, because an open tray hides its button from above.
var push := InteractionAction.new()
## Pushes the floppy out with the button of its drive.
var release := InteractionAction.new()


func _ready() -> void:
	add_to_group(HeldUse.GROUP)
	global_transform = tower.global_transform
	_register(discs, CD)
	_register(floppies, FLOPPY)
	slots[CD] = _control("Disc", "CD drive", 0.384, 0.148, 0.028)
	slots[FLOPPY] = _control("Floppy", "Floppy drive", 0.278, 0.148, 0.056)
	eject = _control("Eject", "CD button", 0.361, 0.034, 0.019)
	# The button at the right of the CD drive, not the whole strip below the tray.
	eject.get_parent_node_3d().position.x = 0.056
	TouchPart.add(eject, &"Button", AABB(Vector3(-0.017, -0.0095, -0.006),
			Vector3(0.034, 0.019, 0.012)))
	release.id = &"drive_floppy_release"
	release.category = &"interaction"
	release.tags = PackedStringArray(["removable_media"])
	release.when = {"loaded": true}
	release.point = &"Button"
	TouchPart.add(slots[FLOPPY], release.point,
			AABB(Vector3(0.021, -0.02, -0.006), Vector3(0.031, 0.026, 0.012)))
	slots[FLOPPY].actions.append(release)
	push.id = &"drive_disc_push"
	push.category = &"interaction"
	push.label = "Close tray"
	push.tags = PackedStringArray(["removable_media"])
	push.when = {"open": true}
	push.point = &"Lip"
	# The front of the open tray, where a finger pushes it.
	TouchPart.add(slots[CD], push.point, AABB(Vector3(-0.07, -0.03, 0.1), Vector3(0.14, 0.05, 0.05)))
	slots[CD].actions.append(push)
	eject.state.open = false
	eject.changed.connect(_toggle)
	for kind: String in slots:
		slots[kind].changed.connect(_use.bind(kind))
	_make_tray()
	machine.reported.connect(_reported)
	refresh()


## The guest may open the tray, but only to give back a disc it has.
func _eject_requested() -> void:
	if machine.is_on() and machine.media_number("cd") and not eject.state.open:
		_toggle(null, {})


## Record only a mount report matching a medium physically attached to this guest.
func _reported(words: PackedStringArray) -> void:
	if words == PackedStringArray(["eject", "cd"]):
		_eject_requested()
		return
	if words.size() != 2 or words[0] != "mounted" or not machine.is_on():
		return
	for kind: String in slots:
		var drive := kind.to_lower()
		var number := machine.media_number(drive)
		if number == 0 or words[1] != drive + str(number):
			continue
		for item: Interactable in inventory.matching(kind, "drive"):
			if numbers[item] == number:
				item.state.mounted = true


func _exit_tree() -> void:
	if moving():
		motion.kill()


func refresh() -> void:
	var opened: bool = eject.state.open
	_slide(TRAVEL if opened else 0.0)
	tray_shape.global_transform = tray.global_transform
	tray_shape.disabled = not opened
	eject.actions[0].label = "Close tray" if opened else "Open tray"
	slots[CD].state.open = opened
	for kind: String in slots:
		var loaded := inventory.matching(kind, "drive")
		var number := 0
		if loaded and (kind == FLOPPY or not opened):
			number = numbers[loaded[0]]
		machine.set_media(kind.to_lower(), number)
		var label := "Choose from inventory"
		if kind == CD and not opened:
			label = "Open tray"
		elif loaded:
			label = "Take out " + loaded[0].title
		slots[kind].actions[0].label = label
		if kind == FLOPPY:
			slots[kind].state.loaded = not loaded.is_empty()
			release.label = "Eject " + loaded[0].title if loaded else "Eject"


func moving() -> bool:
	return motion != null and motion.is_running()


func insert(item: Interactable, kind: String) -> bool:
	if moving() or inventory.kinds.get(item) != kind or inventory.matching(kind, "drive"):
		return false
	if kind == CD and not eject.state.open:
		return false
	inventory.move(item, "drive")
	if kind == CD:
		refresh()
		_toggle(null, {})
	else:
		_feed(item, true)
	return true


## Put a medium in from the inventory, opening the tray for it first.
func _load(item: Interactable, kind: String) -> void:
	if kind == CD and not eject.state.open:
		_toggle(null, {})
		await motion.finished
		await get_tree().physics_frame
	insert(item, kind)


func _selected(item: Interactable) -> void:
	insert(item, inventory.kinds[item])


func _register(paths: Array[NodePath], kind: String) -> void:
	for i in paths.size():
		var item := get_node(paths[i]).get_node("Interactable") as Interactable
		item.title = "%s %d" % ["Floppy disk" if kind == FLOPPY else kind, i + 1]
		numbers[item] = i + 1


func _control(id: String, title: String, height: float, width: float, depth: float) -> Interactable:
	var body := StaticBody3D.new()
	body.name = id
	body.position = Vector3(0, height, 0.223)
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, depth, 0.012)
	shape.shape = box
	body.add_child(shape)
	var item := Interactable.new()
	item.name = "Interactable"
	item.entity_id = "drive_" + id.to_snake_case()
	item.definition_id = "removable_drive"
	item.title = title
	item.reach = 2.0
	var action := InteractionAction.new()
	action.id = StringName(item.entity_id)
	action.category = &"interaction"
	action.tags = PackedStringArray(["removable_media"])
	item.actions = [action]
	body.add_child(item)
	return item


func _make_tray() -> void:
	tray = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.132, 0.009, TRAVEL)
	var plastic := StandardMaterial3D.new()
	plastic.albedo_color = Color("454440")
	box.material = plastic
	tray.mesh = box
	add_child(tray)
	var lip := MeshInstance3D.new()
	var face := BoxMesh.new()
	face.size = Vector3(0.132, 0.013, 0.004)
	var beige := StandardMaterial3D.new()
	beige.albedo_color = Color("d3cdb9")
	face.material = beige
	lip.mesh = face
	lip.position.z = TRAVEL / 2
	tray.add_child(lip)
	tray_shape = CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box.size
	tray_shape.shape = shape
	slots[CD].get_parent().add_child(tray_shape)


func _slide(offset: float) -> void:
	tray.position = Vector3(0, 0.38, 0.218 + offset - TRAVEL / 2)
	tray.visible = offset > 0
	var loaded := inventory.matching(CD, "drive")
	if loaded:
		var body := loaded[0].get_parent() as RigidBody3D
		body.global_transform = tray.global_transform.translated_local(Vector3.UP * 0.005)
		body.visible = tray.visible


func follow_tower() -> void:
	if not moving() and eject.state.open:
		_slide(TRAVEL)


func _toggle(_action: InteractionAction, _decision: Dictionary) -> void:
	if moving():
		return
	eject.state.open = not eject.state.open
	if eject.state.open:
		machine.set_media("cd", 0)
	tray_shape.disabled = true
	tray_moved.emit(eject.state.open)
	var start := 0.0 if eject.state.open else TRAVEL
	motion = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.tween_method(_slide, start, TRAVEL - start, TRAY_TIME)
	motion.finished.connect(refresh)


func _use(action: InteractionAction, decision: Dictionary, kind: String) -> void:
	if moving():
		return
	if action == push or (kind == CD and not eject.state.open):
		_toggle(action, decision)
		return
	var loaded := inventory.matching(kind, "drive")
	if loaded:
		if kind == FLOPPY:
			machine.set_media("floppy", 0)
			_feed(loaded[0], false)
			return
		inventory.give(loaded[0])
		refresh()
	else:
		inventory.picker.choose(slots[kind].title, inventory.matching(kind), "Insert", _selected)


## The drive for the medium in hand. A closed tray has to be opened first.
func held_uses(item: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	var kind: String = inventory.kinds.get(item, "")
	if moving() or not numbers.has(item) or inventory.matching(kind, "drive"):
		return found
	var body := slots[kind].get_parent() as StaticBody3D
	var use := HeldUse.make("Insert " + item.title, body.global_transform, HeldUse.boxes_of(body),
			insert.bind(item, kind))
	use.named(slots[kind].title, _load.bind(item, kind))
	if kind == CD and not eject.state.open:
		use.label = "Open tray"
		use.act = _toggle.bind(null, {})
		use.keeps = true
	found.append(use)
	return found


func _feed(item: Interactable, inserting: bool) -> void:
	var body := item.get_parent() as RigidBody3D
	var inside := to_global(Vector3(0, 0.2795, 0.166))
	var outside := to_global(Vector3(0, 0.2795, 0.259))
	body.global_basis = global_basis
	body.global_position = outside if inserting else inside
	body.show()
	floppy_moved.emit(inserting)
	motion = create_tween().set_trans(Tween.TRANS_SINE)
	motion.tween_property(body, "global_position", inside if inserting else outside, 0.25)
	motion.tween_callback(func() -> void:
		body.hide()
		if not inserting:
			inventory.give(item)
		refresh())
