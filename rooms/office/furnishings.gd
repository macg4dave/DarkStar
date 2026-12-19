extends Node3D
## Replace layout volumes with finished models, retaining solid proxies where appropriate.

const BOOKS := preload("res://assets/office/book_encyclopedia_set_01.glb")
const BOX := preload("res://assets/office/cardboard_box_01.glb")
const PLANT := preload("res://assets/office/potted_plant_01.glb")
const CLOCK := preload("res://assets/office/wall_clock.glb")
const QUARTER := PI / 2
@export var layout: Node3D
@export var seat: Camera3D
@export var player: Player
var handle: OfficeProp
var hands: Array[Node3D] = []

func _ready() -> void:
	_fit("Chair/Base", preload("models/swivel.glb"), -QUARTER)
	for part in ["Column", "Seat", "Back"]:
		_block("Chair/" + part).shown = false
	_fit("Door/Leaf", preload("models/panel_door.glb"))
	_fit("Door/Handle", preload("models/lever.glb"), PI)
	var lever := _block("Door/Handle")
	lever.solid = true
	handle = lever.get_child(-1) as OfficeProp
	handle.position.x = -0.045
	var door := OfficeControl.press(lever, "Door", "Try handle")
	door.actions[0].feedback = "Locked"
	door.changed.connect(_try_door)
	for part in ["Seat", "Back"]:
		var chair := OfficeControl.press(_block("Chair/" + part), "Chair", "Sit")
		chair.actions[0].feedback = "Move to stand"
		chair.changed.connect(_sit)
	_fit("Pendant/Shade", preload("models/pendant.glb"))
	_block("Pendant/Cord").shown = false
	_fit("Cabinet/Printer", preload("models/inkjet.glb"), QUARTER)
	_block("Cabinet/Paper").shown = false
	_fit("Cabinet/Case", preload("models/filing.glb"), QUARTER)
	_drawers()
	_shelf()
	_decor()
	_storage()

func _sit(_action: InteractionAction, _decision: Dictionary) -> void:
	player.sit(seat)

func _try_door(_action: InteractionAction, _decision: Dictionary) -> void:
	var tween := create_tween()
	tween.tween_property(handle, "rotation:z", -0.3, 0.12)
	tween.tween_property(handle, "rotation:z", 0.0, 0.18)

func _block(path: String) -> LayoutBlock:
	return layout.get_node(path) as LayoutBlock

func _fit(path: String, model: PackedScene, angle := 0.0) -> void:
	var block := _block(path)
	block.shown = false
	var prop := OfficeProp.new()
	prop.rotation.y = angle
	prop.model = model
	block.add_child(prop)

func _drawers() -> void:
	var desk := _block("Desk/Drawers")
	desk.solid = false
	var cabinet := _block("Cabinet/Case")
	cabinet.solid = false
	for side in [-0.242, 0.242]:
		_support(cabinet, Vector3(-0.01, 0.3, side), Vector3(0.44, 0.6, 0.016))
	for height in [0.008, 0.592]:
		_support(cabinet, Vector3(-0.01, height, 0), Vector3(0.44, 0.016, 0.468))
	_support(cabinet, Vector3(-0.222, 0.3, 0), Vector3(0.016, 0.568, 0.468))
	_support(desk, Vector3(-0.01, 0.01, 0), Vector3(0.66, 0.02, 0.41))
	_support(desk, Vector3(-0.01, 0.3225, -0.214), Vector3(0.66, 0.605, 0.018))
	for i in 3:
		var tray := OfficeDrawer.new()
		tray.name = "DeskDrawer%d" % i
		tray.fit(Vector3(-0.759, 0.6 - i * 0.2, -0.58), Vector3.ONE)
		add_child(tray)
		var file := OfficeDrawer.new()
		file.name = "FileDrawer%d" % i
		file.fit(Vector3(-1.03, 0.488 - i * 0.188, 0.05), Vector3(0.68, 0.94, 1.2))
		add_child(file)
	var notes := LooseProp.new()
	notes.name = "DrawerNotes"
	notes.title = "Sticky notes"
	notes.mass = 0.06
	notes.position = Vector3(-0.9, 0.525, -0.58)
	var stack := OfficeProp.new()
	stack.finished = false
	stack.part = "office_notepads_sticky_stack"
	stack.model = preload("res://assets/office/notepads.glb")
	notes.add_child(stack)
	add_child(notes)

func _support(parent: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = at
	parent.add_child(shape)

func _loose(block: LayoutBlock, title: String, weight: float) -> LooseProp:
	block.shown = false
	block.solid = false
	var body := LooseProp.new()
	body.name = block.name
	body.title = title
	body.mass = weight
	body.transform = block.transform
	return body

func _shelf() -> void:
	for board: LayoutBlock in layout.get_node("Shelf").get_children():
		board.finish = "desk_wood"
	var set_model := BOOKS.instantiate()
	var index := 0
	for block: LayoutBlock in layout.get_node("Contents").get_children():
		if not block.name.begins_with("Book"):
			continue
		var name_in_set := "book_encyclopedia_set_01_book%02d" % (1 + index % 20)
		var source := set_model.find_child(name_in_set, true, false) as MeshInstance3D
		var book := _loose(block, "Book", 0.48)
		var mesh := MeshInstance3D.new()
		mesh.mesh = source.mesh
		var bounds := mesh.get_aabb()
		mesh.rotation.y = -QUARTER
		mesh.scale = Vector3(block.size.z - 0.001, block.size.y, block.size.x) / bounds.size
		mesh.position = mesh.basis * -Vector3(bounds.get_center().x, bounds.position.y,
				bounds.get_center().z)
		book.add_child(mesh)
		add_child(book)
		index += 1
	set_model.free()

func _storage() -> void:
	for path in ["Cabinet/BoxLow", "Cabinet/BoxHigh", "Contents/TopBox", "Contents/Storage"]:
		var block := _block(path)
		var body := _loose(block, "Cardboard box", 2.0)
		var carton := BOX.instantiate() as Node3D
		carton.scale = block.size / Vector3(0.387, 0.3418, 0.5159)
		carton.position = Vector3(-0.001, 0.0068, -0.03285) * carton.scale
		body.add_child(carton)
		add_child(body)
	var bin := _loose(_block("Cabinet/Bin"), "Wastebasket", 0.65)
	bin.hollow = 0.12
	var basket := OfficeProp.new()
	basket.model = preload("models/waste.glb")
	bin.add_child(basket)
	add_child(bin)

func _decor() -> void:
	_fit("Contents/Discs", preload("models/media.glb"), -QUARTER)
	_fit("Contents/Software", preload("models/software.glb"), -QUARTER)
	_fit("Walls/Picture", preload("models/frame.glb"), QUARTER)
	_fit("Contents/Picture", preload("models/frame.glb"), -QUARTER)
	_block("Contents/Picture").get_child(-1).scale = Vector3(0.3, 0.5, 1)
	var clock := _block("Walls/Clock")
	clock.shown = false
	var face := CLOCK.instantiate() as Node3D
	face.rotation.y = -QUARTER
	face.scale = Vector3.ONE * 0.81
	face.position = Vector3(0.014, 0.13, 0)
	clock.add_child(face)
	for hand in ["second", "minute", "hours"]:
		hands.append(face.find_child("wall_clock_" + hand + "_hand", true, false) as Node3D)
	var tick := Timer.new()
	tick.timeout.connect(_tick)
	face.add_child(tick)
	tick.start(1.0)
	var plant := _loose(_block("Contents/Plant"), "Potted plant", 1.2)
	_block("Contents/Leaves").shown = false
	var pot := PLANT.instantiate() as Node3D
	pot.scale = Vector3.ONE * 0.206
	plant.add_child(pot)
	add_child(plant)

func _tick() -> void:
	# Advance from the time modelled on the dial while the office is running.
	hands[0].rotate_z(-TAU / 60)
	hands[1].rotate_z(-TAU / 3600)
	hands[2].rotate_z(-TAU / 43200)
