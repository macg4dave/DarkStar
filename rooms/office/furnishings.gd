extends Node3D
## Replace layout volumes with finished models, retaining solid proxies where appropriate.

const BOOKS := preload("res://assets/office/book_encyclopedia_set_01.glb")
const BINDER := preload("res://assets/office/office_office_binder.glb")
const VOLUMES := preload("models/volumes.glb")
const CARTONS := preload("models/cartons.glb")
const BOX := preload("res://assets/office/cardboard_box_01.glb")
const PLANT := preload("res://assets/office/potted_plant_01.glb")
const TABLE := preload("res://assets/office/side_table_01.glb")
const CLOCK := preload("res://assets/office/wall_clock.glb")
const QUARTER := PI / 2
## Board colours of the ring binders.
const BOARDS: Array[Color] = [Color("1b4a7d"), Color("1c1c1e"), Color("7d231f"), Color("27523a"),
		Color("6f7276")]
## Label, colour and lettering of each ring binder, from the left. Labelled over several years.
const BINDERS := [["House", 0, "sans_bold"], ["Bank", 0, "sans_bold"], ["tax 2000", 1, "hand"],
		["tax 2001", 1, "hand"], ["Insurance", 0, "sans_bold"], ["car", 1, "marker"],
		["Computer bits", 3, "cursive"], ["guarantees", 4, "hand"], ["receipts", 4, "hand"],
		["phone + gas", 1, "marker"], ["Recipes", 2, "cursive"]]
## Books from volumes.glb lying in a pile on the floor, from the bottom, with their thickness.
const PILE := {21: 0.021, 22: 0.024, 23: 0.033, 24: 0.019}
## Names of the books in volumes.glb, as on the spines made by VOLUMES in
## source_assets/office/models.py.
const TITLES: Array[String] = ["The Bedside Crossword Book", "First Aid at Home",
		"Atlas of the World", "Wiring a House", "English Dictionary", "The Small Garden",
		"Birds of Field and Hedgerow", "Everyday Cooking", "Photography", "Chess for Beginners",
		"Spreadsheets Explained", "Working with Databases", "Road Atlas 2001",
		"Touch Typing in Ten Hours", "Home Networking", "Practical Electronics",
		"Learning to Program", "Thesaurus", "Painting and Decorating", "The Night Sky",
		"Household Repairs", "Upholstery", "Looking after Your Car", "Inland Waterways",
		"Short Walks"]
## Those that can be read.
const TEXTS: Dictionary[int, BookText] = {
	5: preload("res://resources/definitions/books/small_garden.tres"),
	7: preload("res://resources/definitions/books/everyday_cooking.tres"),
	9: preload("res://resources/definitions/books/chess_for_beginners.tres"),
	13: preload("res://resources/definitions/books/touch_typing.tres"),
	14: preload("res://resources/definitions/books/home_networking.tres"),
	19: preload("res://resources/definitions/books/night_sky.tres"),
}
## Which carton stands in each place.
const STORED := {"Cabinet/BoxLow": "Printer", "Cabinet/BoxHigh": "Books",
		"Contents/Storage": "Archive"}
## Depth and height of every encyclopedia volume.
const SET_SIZE := Vector2(0.19, 0.258)
## Middle of a loaded shelf hangs this much lower. Matches SAG in source_assets/office/models.py.
const SAG := 0.007
## Shelves bowed by books, with the height of their upper face.
const BOWED := {"Board2": 0.82, "Board3": 1.18}
@export var layout: Node3D
@export var seat: Camera3D
@export var ceiling: Light3D
@export var player: Player
var handle: OfficeProp
var hands: Array[Node3D] = []


func _ready() -> void:
	_chair()
	_fit("Door/Leaf", preload("models/panel_door.glb"))
	var strike := OfficeProp.new()
	strike.model = preload("models/strike.glb")
	_block("Door/Leaf").add_child(strike)
	_fit("Door/Handle", preload("models/lever.glb"), PI)
	var lever := _block("Door/Handle")
	lever.solid = true
	handle = lever.get_child(-1) as OfficeProp
	handle.position.x = -0.045
	var door := OfficeControl.press(lever, "Door", "Try handle")
	door.actions[0].feedback = "Locked"
	door.changed.connect(_try_door)
	_pendant()
	_block("Pendant/Cord").shown = false
	_fit("Cabinet/Printer", preload("models/inkjet.glb"), QUARTER).age = 0.05
	_block("Cabinet/Paper").shown = false
	_fit("Cabinet/Case", preload("models/filing.glb"), QUARTER)
	_drawers()
	_side_table()
	_shelf()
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
	var prop := OfficeProp.new()
	prop.model = preload("models/swivel.glb")
	prop.rotation.y = -QUARTER
	chair.add_child(prop)
	for part: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		part.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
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


func _fit(path: String, model: PackedScene, angle := 0.0) -> OfficeProp:
	var block := _block(path)
	block.shown = false
	var prop := OfficeProp.new()
	prop.rotation.y = angle
	prop.model = model
	block.add_child(prop)
	return prop


func _pendant() -> void:
	var shade := _fit("Pendant/Shade", preload("models/pendant.glb"))
	# The shade diffuses the bulb. Exclude its own geometry from the point light.
	shade.layers = 8
	var mesh := shade.content.find_child("Body", true, false) as MeshInstance3D
	Finish.lit_by(mesh, ceiling)


func _drawers() -> void:
	var desk := _block("Desk/Drawers")
	desk.solid = false
	var cabinet := _block("Cabinet/Case")
	cabinet.solid = false
	for side: float in [-0.242, 0.242]:
		_support(cabinet, Vector3(-0.01, 0.3, side), Vector3(0.44, 0.6, 0.016))
	for height: float in [0.008, 0.592]:
		_support(cabinet, Vector3(-0.01, height, 0), Vector3(0.44, 0.016, 0.468))
	_support(cabinet, Vector3(-0.222, 0.3, 0), Vector3(0.016, 0.568, 0.468))
	_support(desk, Vector3(-0.01, 0.01, 0), Vector3(0.66, 0.02, 0.41))
	_support(desk, Vector3(-0.01, 0.3225, -0.214), Vector3(0.66, 0.605, 0.018))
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
	var stack := OfficeProp.new()
	stack.finished = false
	stack.part = "office_notepads_sticky_stack"
	stack.model = preload("res://assets/office/notepads.glb")
	notes.add_child(stack)
	add_child(notes)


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
	var put := InteractionAction.new()
	put.id = &"put_away"
	put.category = &"interaction"
	put.label = "Put something in"
	put.tags = PackedStringArray(["storage"])
	put.when = {"on": true}
	# The front closes the drawer and the inside takes things.
	put.point = &"Inside"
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
	var table := TABLE.instantiate() as Node3D
	table.rotation.y = QUARTER
	block.add_child(table)
	for top: float in [0.05, 0.35, 0.548]:
		_support(block, Vector3(0, top - 0.0105, 0), Vector3(0.45, 0.021, 0.55))
	for x: float in [-0.2, 0.2]:
		for z: float in [-0.25, 0.25]:
			_support(block, Vector3(x, 0.27, z), Vector3(0.045, 0.54, 0.045))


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
		board.finish = "veneer"
		var upright := board.name in [&"Far", &"Near", &"Back"]
		board.mesh.set_instance_shader_parameter("along", Vector3.UP if upright else Vector3.BACK)
		board.mesh.set_instance_shader_parameter("variation", board.get_index() * 0.37)
	_bow()
	var encyclopedia := BOOKS.instantiate()
	var titled := VOLUMES.instantiate()
	var leather := _leather(encyclopedia)
	var boards := _boards()
	for block: LayoutBlock in layout.get_node("Contents").get_children():
		if not block.name.begins_with("Book"):
			continue
		var place := str(block.name).trim_prefix("Book").split("_")
		var index := int(place[1])
		var book := _loose(block, "Book", 0.48)
		match place[0]:
			"1":
				_binder(book, block.size, index, boards)
			"3":
				_encyclopedia(book, block.size, encyclopedia, index, leather)
			var row:
				var number := index if row == "4" else 10 + index
				book.title = TITLES[number]
				book.text = TEXTS.get(number)
				_variant(book, titled.find_child("Volume%02d" % number, true, false), block.size)
				Finish.dress(book)
	_pile(titled)
	encyclopedia.free()
	titled.free()


## Books that never made it onto the shelf, spines towards the room.
func _pile(source: Node) -> void:
	var height := 0.0
	for index: int in PILE:
		var thick: float = PILE[index]
		var book := LooseProp.new()
		book.name = "Pile%d" % index
		book.title = TITLES[index]
		book.text = TEXTS.get(index)
		book.mass = 0.48
		var part := MeshInstance3D.new()
		part.mesh = (source.find_child("Volume%02d" % index, true, false) as MeshInstance3D).mesh
		var bounds := part.get_aabb()
		part.basis = Basis(Vector3.RIGHT, -QUARTER)
		part.position = Vector3(0, thick / 2, bounds.get_center().y)
		book.add_child(part)
		book.position = Vector3(1.35 + sin(index * 2.0) * 0.015, height, -0.07 + cos(index * 3.0) * 0.012)
		book.rotation.y = sin(index * 5.0) * 0.16
		height += thick
		add_child(book)
		Finish.dress(book)


## The set stands in order, all one height and depth, with the spines in line.
func _encyclopedia(book: LooseProp, size: Vector3, source: Node, index: int,
		leather: Material) -> void:
	var volume := source.find_child("book_encyclopedia_set_01_book%02d" % (index + 1), true,
			false) as MeshInstance3D
	var mesh := MeshInstance3D.new()
	mesh.mesh = volume.mesh
	for i in mesh.mesh.get_surface_count():
		if mesh.mesh.surface_get_material(i).resource_name.ends_with("cover"):
			mesh.set_surface_override_material(i, leather)
	book.title = "Encyclopedia, volume %d" % (index + 1)
	book.position.x += (SET_SIZE.x - size.x) / 2
	var bounds := mesh.get_aabb()
	mesh.rotation.y = -QUARTER
	mesh.scale = Vector3(size.z - 0.001, SET_SIZE.y, SET_SIZE.x) / bounds.size
	mesh.position = mesh.basis * -Vector3(bounds.get_center().x, bounds.position.y,
			bounds.get_center().z)
	book.add_child(mesh)
	add_child(book)


## The model came with small pictures. These make the spines readable.
func _leather(source: Node) -> Material:
	var volume := source.find_child("book_encyclopedia_set_01_book01", true, false) as MeshInstance3D
	for i in volume.mesh.get_surface_count():
		var old := volume.mesh.surface_get_material(i) as BaseMaterial3D
		if not old.resource_name.ends_with("cover"):
			continue
		var sharp := old.duplicate() as BaseMaterial3D
		sharp.albedo_texture = preload("res://assets/office/encyclopedia_cover_color.jpg")
		sharp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		return sharp
	return null


func _binder(book: LooseProp, size: Vector3, index: int, boards: Array[ShaderMaterial]) -> void:
	var source := BINDER.instantiate()
	_variant(book, source.find_children("*", "MeshInstance3D", true, false)[0], size)
	source.free()
	book.title = "Ring binder: " + BINDERS[index][0]
	(book.get_child(0) as MeshInstance3D).material_override = boards[BINDERS[index][1]]
	var printed: bool = BINDERS[index][2] == "sans_bold"
	var label := Finish.lettering(BINDERS[index][0] as String, BINDERS[index][2] as String,
			0.017 if printed else 0.023, "ink" if printed or index % 2 else "sticker", 0.112)
	label.name = "Label"
	# The words run down the spine, seldom quite straight.
	label.basis = Basis(Vector3.DOWN, Vector3.BACK, Vector3.LEFT) \
			* Basis(Vector3.BACK, 0.0 if printed else sin(index * 2.3) * 0.05) * label.basis
	label.position = Vector3(-size.x / 2 - 0.0006,
			size.y * 0.61 + (0.0 if printed else sin(index * 4.1) * 0.006), sin(index * 1.7) * 0.002)
	book.add_child(label)


## One material for each colour of binder.
func _boards() -> Array[ShaderMaterial]:
	var model := BINDER.instantiate()
	var part := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var source := part.mesh.surface_get_material(0) as BaseMaterial3D
	var made: Array[ShaderMaterial] = []
	for color in BOARDS:
		var board := ShaderMaterial.new()
		board.shader = preload("cover.gdshader")
		board.set_shader_parameter("color_map", source.albedo_texture)
		board.set_shader_parameter("normal_map", source.normal_texture)
		board.set_shader_parameter("rough_map", source.roughness_texture)
		board.set_shader_parameter("tint", color)
		made.append(board)
	model.free()
	return made


func _bow() -> void:
	var middle: float = _block("Shelf/Board2").position.z
	var span: float = _block("Shelf/Board2").size.z
	for id: String in BOWED:
		var board := _block("Shelf/" + id)
		board.solid = false
		var bent := _fit("Shelf/" + id, preload("models/board.glb"), QUARTER)
		var mesh := bent.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		mesh.material_override = Finish.named("veneer")
		mesh.set_instance_shader_parameter("variation", board.get_index() * 0.37)
		var shape := CollisionShape3D.new()
		shape.shape = mesh.mesh.create_trimesh_shape()
		shape.rotation.y = QUARTER
		board.add_child(shape)
	for block: LayoutBlock in layout.get_node("Contents").get_children():
		if BOWED.values().any(func(top: float) -> bool: return absf(block.position.y - top) < 0.01):
			block.position.y -= SAG * (1.0 - pow(2.0 * (block.position.z - middle) / span, 2))
	# The last book of the upper row has slumped against its neighbour.
	var tired := _block("Contents/Book4_9")
	tired.position += Vector3(0, 0.0027, 0.0464)
	tired.rotation_degrees.x = -12


## Fit a copy of the part to its place on the shelf.
func _variant(body: LooseProp, part: MeshInstance3D, size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = part.mesh
	var bounds := mesh.get_aabb()
	size.z -= 0.001
	mesh.scale = size / bounds.size
	mesh.position = mesh.basis * -bounds.get_center()
	mesh.position.y = -bounds.position.y * mesh.scale.y
	body.add_child(mesh)
	add_child(body)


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
	var stack := OfficeProp.new()
	stack.model = model
	var turned := Transform3D(Basis(Vector3.UP, -QUARTER), block.position)
	for part: MeshInstance3D in stack.find_children("*", "MeshInstance3D", true, false):
		var bounds := part.transform * part.get_aabb()
		var base := bounds.get_center()
		base.y = bounds.position.y
		var body := LooseProp.new()
		body.name = part.name
		body.title = title
		body.mass = weight
		body.transform = turned * Transform3D(Basis.IDENTITY, base)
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
		var stored := _loose(place, "Cardboard box", 2.0)
		_variant(stored, cartons.find_child(STORED[path] as String, true, false), place.size)
		Finish.dress(stored)
	cartons.free()
	var block := _block("Contents/TopBox")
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
	var board := _loose(_block("Cabinet/IroningBoard"), "Ironing board", 4.0)
	# It leans back until its top rests on the wall.
	board.position = Vector3(-0.12, 0.0043, 1.8505)
	board.basis = Basis(Vector3.RIGHT, deg_to_rad(4.5)) * Basis(Vector3.UP, PI)
	var folded := OfficeProp.new()
	folded.model = preload("models/ironing.glb")
	board.add_child(folded)
	add_child(board)


func _decor() -> void:
	_split("Contents/Discs", preload("models/media.glb"), "Disc case", 0.09)
	_rack()
	_split("Contents/Software", preload("models/software.glb"), "Software box", 0.35)
	_fit("Walls/Picture", preload("models/frame.glb"), QUARTER)
	_fit("Walls/Seascape", preload("models/seascape.glb"), QUARTER)
	var frame := _loose(_block("Contents/Picture"), "Picture frame", 0.3)
	# It leans on the back of the shelf.
	frame.position = Vector3(1.4383, 1.5416, -0.95)
	frame.rotation_degrees.z = -12
	var picture := OfficeProp.new()
	picture.model = preload("models/photo_frame.glb")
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
