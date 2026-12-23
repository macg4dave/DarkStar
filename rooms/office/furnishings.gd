extends Node3D
## Replace layout volumes with finished models, retaining solid proxies where appropriate.

const CARTONS := preload("models/cartons.glb")
const BOX := preload("res://assets/office/cardboard_box_01.glb")
const PLANT := preload("res://assets/office/potted_plant_01.glb")
const TABLE := preload("res://assets/office/side_table_01.glb")
const CLOCK := preload("res://assets/office/wall_clock.glb")
const QUARTER := PI / 2
## Which carton stands in each place.
const STORED := {"Cabinet/BoxLow": "Printer", "Cabinet/BoxHigh": "Books",
		"Contents/Storage": "Archive"}
@export var layout: Node3D
@export var seat: Camera3D
@export var ceiling: Light3D
@export var player: Player
var handle: OfficeProp
var hands: Array[Node3D] = []


func _ready() -> void:
	_chair()
	var floor_block := layout.get_node_or_null("Floor")
	if floor_block:
		floor_block.set_meta(&"material_spec", MaterialSpec.preset(&"carpet"))
	_block("Door/Leaf").fit(preload("models/panel_door.glb"))
	_block("Door/Leaf").add_child(OfficeProp.of(preload("models/strike.glb")))
	_block("Door/Handle").fit(preload("models/lever.glb"), PI)
	var lever := _block("Door/Handle")
	lever.solid = true
	handle = lever.get_child(-1) as OfficeProp
	handle.position.x = -0.045
	var door := OfficeControl.press(lever, "Door", "Try handle")
	door.actions[0].feedback = "Locked"
	door.changed.connect(_try_door)
	_pendant()
	_block("Pendant/Cord").shown = false
	_block("Cabinet/Printer").fit(preload("models/inkjet.glb"), QUARTER).age = 0.05
	_block("Cabinet/Paper").shown = false
	_block("Cabinet/Case").fit(preload("models/filing.glb"), QUARTER)
	_desk()
	_drawers()
	_side_table()
	OfficeBookshelf.new(layout, self).fill()
	_decor()
	_storage()


func _chair() -> void:
	var chair := RigidBody3D.new()
	chair.name = "RollingChair"
	chair.transform = (layout.get_node("Chair") as Node3D).transform
	chair.mass = 12.0
	chair.axis_lock_linear_y = true
	chair.lock_rotation = true
	chair.linear_damp = 4.0
	var grip := ChairHandle.new()
	grip.name = "Handle"
	grip.player = player
	for part: LayoutBlock in layout.get_node("Chair").get_children():
		part.shown = false
		part.solid = false
		var shape := CollisionShape3D.new()
		shape.name = &"Cushion" if part.name == &"Seat" else part.name
		shape.shape = part.shape.shape
		shape.position = part.position + part.shape.position
		if part.name == &"Back":
			grip.back = shape
		chair.add_child(shape)
	var prop := OfficeProp.of(preload("models/swivel.glb"))
	prop.rotation.y = -QUARTER
	chair.add_child(prop)
	Finish.unbaked(prop)
	grip.upper = prop.find_child("Swivel", true, false) as Node3D
	grip.seat = Camera3D.new()
	grip.seat.position = Vector3(0, seat.position.y, 0)
	grip.seat.rotation = seat.rotation
	chair.add_child(grip.seat)
	grip.setup(chair)
	chair.add_child(grip)
	add_child(chair)


func _try_door(_action: InteractionAction, _decision: Dictionary) -> void:
	var tween := create_tween()
	tween.tween_property(handle, "rotation:z", -0.3, 0.12)
	tween.tween_property(handle, "rotation:z", 0.0, 0.18)


func _block(path: String) -> LayoutBlock:
	return layout.get_node(path) as LayoutBlock


func _pendant() -> void:
	var block := _block("Pendant/Shade")
	var shade := block.fit(preload("models/pendant.glb"))
	# The shade diffuses the bulb. Exclude its own geometry from the point light.
	shade.layers = 8
	var meshes: Array[MeshInstance3D] = []
	for id: String in ["Hanging", "Glass"]:
		meshes.append(shade.content.find_child(id, true, false) as MeshInstance3D)
		Finish.lit_by(meshes[-1], ceiling)
	# The shade blocks the bulb's light, so it leaves a ring on the ceiling and a pool below. The
	# light sits inside the glass, which must let it through.
	meshes[1].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var grip := OfficePendant.new()
	# The top of the cord, in the model, where it leaves the ceiling rose.
	grip.setup(block, Vector3(0, 0.386, 0), meshes, ceiling, block.to_global(Vector3(0, 0.1, 0)),
			Vector3(0.34, 0.2, 0.34))


## Unified compound wood collider for the desk, aligned 1:1 with desk.glb so objects cannot
## clip through thin seams, the misaligned back panel, or behind the drawer pedestal.
func _desk() -> void:
	var top := _block("Desk/Top")
	var wood := MaterialSpec.preset(&"wood")
	top.physics_material_override = wood.physics_material()
	top.set_meta(&"material_spec", wood)
	for part: String in ["Desk/SideFar", "Desk/SideNear", "Desk/Back", "Desk/Drawers"]:
		_block(part).solid = false
	# Side panels (flush with outer desk ends at local z = +-0.6875, full height 0..0.705).
	ItemShape.add_box(top, Vector3(0.76, 0.705, 0.025), Vector3(-0.005, -0.3525, -0.6875))
	ItemShape.add_box(top, Vector3(0.76, 0.705, 0.025), Vector3(-0.005, -0.3525, 0.6875))
	# Back modesty panel aligned to desk.glb (world x = -1.41, local x = -0.33).
	ItemShape.add_box(top, Vector3(0.024, 0.36, 1.35), Vector3(-0.33, -0.185, 0.0))
	# Drawer pedestal divider, floor-sealed plinth, and full-height rear backstop.
	ItemShape.add_box(top, Vector3(0.66, 0.605, 0.020), Vector3(-0.02, -0.3025, 0.256))
	ItemShape.add_box(top, Vector3(0.66, 0.10, 0.41), Vector3(-0.02, -0.655, 0.47))
	ItemShape.add_box(top, Vector3(0.024, 0.705, 0.41), Vector3(-0.33, -0.3525, 0.47))


func _drawers() -> void:
	var cabinet := _block("Cabinet/Case")
	cabinet.solid = false
	var wood := MaterialSpec.preset(&"wood")
	cabinet.physics_material_override = wood.physics_material()
	cabinet.set_meta(&"material_spec", wood)
	for side: float in [-0.242, 0.242]:
		ItemShape.add_box(cabinet, Vector3(0.44, 0.6, 0.016), Vector3(-0.01, 0.3, side))
	for height: float in [0.008, 0.592]:
		ItemShape.add_box(cabinet, Vector3(0.44, 0.016, 0.468), Vector3(-0.01, height, 0))
	ItemShape.add_box(cabinet, Vector3(0.016, 0.568, 0.468), Vector3(-0.222, 0.3, 0))
	for i in 3:
		var tray := OfficeDrawer.new()
		tray.name = "DeskDrawer%d" % i
		tray.variation = i * 0.37
		tray.fit(Vector3(-0.759, 0.6 - i * 0.2, -0.58), Vector3.ONE)
		if i == 0:
			_compartments(tray)
		add_child(tray)
		var file := OfficeDrawer.new()
		file.name = "FileDrawer%d" % i
		file.variation = 1.3 + i * 0.41
		file.fit(Vector3(-1.03, 0.488 - i * 0.188, 0.05), Vector3(0.68, 0.94, 1.2))
		add_child(file)
	var notes := LooseProp.new()
	notes.name = "DrawerNotes"
	notes.definition = preload("res://resources/definitions/props/sticky_notes.tres")
	notes.position = Vector3(-0.9, 0.5241, -0.58)
	notes.add_child(OfficeProp.of(preload("res://assets/office/notepads.glb"),
			"office_notepads_sticky_stack", true))
	add_child(notes)
	# Two blank A4 sheets in the cabinet drawer under the printer (FileDrawer1, clear of WeeklyPlanner).
	for i in 2:
		var sheet := LooseProp.make("DrawerPaper%d" % i, "Printer paper", 0.005,
				Transform3D(Basis(Vector3.UP, 0.025 * (i - 0.5)),
						Vector3(-1.23, 0.2292 + i * 0.0022, 0.05)))
		sheet.sheet = true
		sheet.add_child(PaperSheet.make_visual(Finish.named("paper"), null, 0.004, 100 + i))
		add_child(sheet)
		(sheet.get_node("Interactable") as Interactable).set_meta(&"blank_paper", true)


## Free places between what lies in the top drawer: one for a CD and two for floppies or less.
func _compartments(tray: OfficeDrawer) -> void:
	var spot := StorageSpot.new()
	spot.name = "Compartments"
	spot.id = "desk_drawer_top"
	spot.title = "Top desk drawer"
	spot.places = [Vector3(-0.086, -0.0758, 0.103), Vector3(-0.196, -0.0758, 0.103),
			Vector3(-0.063, -0.0758, -0.11)]
	spot.sizes = [Vector3(0.125, 0.05, 0.125), Vector3(0.095, 0.05, 0.1),
			Vector3(0.095, 0.05, 0.1)]
	spot.carrier = tray
	spot.opened = func() -> bool: return tray.item.state.on
	tray.add_child(spot)
	# The front closes the drawer and the inside takes things.
	var put := InteractionAction.make(&"put_away", "Put something in", {"on": true}, &"Inside")
	put.tags = PackedStringArray(["storage"])
	TouchPart.add(tray.item, put.point, AABB(Vector3(-0.6, -0.1, -0.17), Vector3(0.57, 0.17, 0.34)))
	tray.item.actions.append(put)
	tray.item.changed.connect(func(action: InteractionAction, _decision: Dictionary) -> void:
		if action == put:
			spot.ask())


## Three open shelves on four legs. Things stand on each of them.
func _side_table() -> void:
	var block := _block("Side/Table")
	block.shown = false
	block.solid = false
	var wood := MaterialSpec.preset(&"wood")
	block.physics_material_override = wood.physics_material()
	block.set_meta(&"material_spec", wood)
	var table := TABLE.instantiate() as Node3D
	table.rotation.y = QUARTER
	block.add_child(table)
	# Floor-sealed lower shelf plus reinforced middle and top shelves at exact visual heights.
	ItemShape.add_box(block, Vector3(0.45, 0.05, 0.55), Vector3(0, 0.025, 0))
	for top: float in [0.35, 0.548]:
		ItemShape.add_box(block, Vector3(0.45, 0.028, 0.55), Vector3(0, top - 0.014, 0))
	for x: float in [-0.2, 0.2]:
		for z: float in [-0.25, 0.25]:
			ItemShape.add_box(block, Vector3(0.045, 0.54, 0.045), Vector3(x, 0.27, z))


## Most discs stand on edge against the side of the shelf, the last four lie beside them. The
## physics cannot hold up all eighteen in one pile.
func _rack() -> void:
	var foot := _block("Contents/Discs").position
	var upright := Basis(Vector3.RIGHT, QUARTER) * Basis(Vector3.UP, -QUARTER)
	for i in 18:
		var disc := get_node("Case%d" % i) as LooseProp
		if i < 14:
			disc.transform = Transform3D(upright,
					Vector3(foot.x, foot.y + 0.0625, -0.2815 - i * 0.0102))
		else:
			disc.position = Vector3(foot.x, foot.y + (i - 14) * 0.0102, -0.525)
			disc.rotate_y([0.05, -0.04, 0.11, -0.02][i - 14])


## Turn each part of a stacked model into its own loose thing.
func _split(path: String, model: PackedScene, title: String, weight: float) -> void:
	var block := _block(path)
	block.shown = false
	block.solid = false
	var stack := OfficeProp.of(model)
	var turned := Transform3D(Basis(Vector3.UP, -QUARTER), block.position)
	for part: MeshInstance3D in stack.find_children("*", "MeshInstance3D", true, false):
		var bounds := part.transform * part.get_aabb()
		var base := bounds.get_center()
		base.y = bounds.position.y
		var body := LooseProp.make(part.name, title, weight,
				turned * Transform3D(Basis.IDENTITY, base))
		part.get_parent().remove_child(part)
		part.owner = null
		part.position -= base
		body.add_child(part)
		add_child(body)
	stack.free()


func _storage() -> void:
	var cartons := CARTONS.instantiate()
	for path: String in STORED:
		var place := _block(path)
		var stored := place.loosen("Cardboard box", 2.0)
		stored.wear(cartons.find_child(STORED[path] as String, true, false), place.size)
		add_child(stored)
		Finish.dress(stored)
	cartons.free()
	var block := _block("Contents/TopBox")
	var body := block.loosen("Cardboard box", 2.0)
	var carton := BOX.instantiate() as Node3D
	carton.scale = block.size / Vector3(0.387, 0.3418, 0.5159)
	carton.position = Vector3(-0.001, 0.0068, -0.03285) * carton.scale
	body.add_child(carton)
	add_child(body)
	var bin := _block("Cabinet/Bin").loosen("Wastebasket", 0.65)
	bin.hollow = 0.12
	bin.add_child(OfficeProp.of(preload("models/waste.glb")))
	add_child(bin)
	var board := _block("Cabinet/IroningBoard").fit(preload("models/ironing.glb"))
	# It leans back until its top rests on the wall.
	board.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(4.5))
			* Basis(Vector3.UP, PI), Vector3(-0.12, 0.0043, 1.8505))


func _decor() -> void:
	_split("Contents/Discs", preload("models/media.glb"), "Disc case", 0.09)
	_rack()
	_split("Contents/Software", preload("models/software.glb"), "Software box", 0.35)
	_block("Walls/Picture").fit(preload("models/frame.glb"), QUARTER)
	_block("Walls/Seascape").fit(preload("models/seascape.glb"), QUARTER)
	var frame := _block("Contents/Picture").loosen("Picture frame", 0.3)
	# It leans on the back of the shelf.
	frame.position = Vector3(1.4383, 1.5416, -0.95)
	frame.rotation_degrees.z = -12
	var picture := OfficeProp.of(preload("models/photo_frame.glb"))
	picture.rotation.y = -QUARTER
	frame.add_child(picture)
	add_child(frame)
	var clock := _block("Walls/Clock")
	clock.shown = false
	var face := CLOCK.instantiate() as Node3D
	face.rotation.y = -QUARTER
	face.scale = Vector3.ONE * 0.81
	face.position = Vector3(0.014, 0.13, 0)
	clock.add_child(face)
	for hand: String in ["second", "minute", "hours"]:
		hands.append(face.find_child("wall_clock_" + hand + "_hand", true, false) as Node3D)
	var tick := Timer.new()
	tick.timeout.connect(_tick)
	face.add_child(tick)
	tick.start(1.0)
	var plant := _block("Contents/Plant").loosen("Potted plant", 1.2)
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
