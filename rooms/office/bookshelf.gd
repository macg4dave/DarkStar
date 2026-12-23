class_name OfficeBookshelf
extends RefCounted
## Fills the bookshelf: titled books, the encyclopedia and ring binders, and the pile beside it.

const BOOKS := preload("res://assets/office/book_encyclopedia_set_01.glb")
const BINDER := preload("res://assets/office/office_office_binder.glb")
const VOLUMES := preload("models/volumes.glb")
const QUARTER := PI / 2
## Board colours of the ring binders.
const BOARDS: Array[Color] = [Color("1b4a7d"), Color("1c1c1e"), Color("7d231f"), Color("27523a"),
		Color("6f7276")]
## Label, colour and lettering of each ring binder, from the left. Labelled over several years.
const BINDERS: Array[Array] = [["House", 0, "sans_bold"], ["Bank", 0, "sans_bold"],
		["tax 2000", 1, "hand"], ["tax 2001", 1, "hand"], ["Insurance", 0, "sans_bold"],
		["car", 1, "marker"], ["Computer bits", 3, "cursive"], ["guarantees", 4, "hand"],
		["receipts", 4, "hand"], ["phone + gas", 1, "marker"], ["Recipes", 2, "cursive"]]
## Books from volumes.glb lying in a pile on the floor, from the bottom, with their thickness.
const PILE: Dictionary[int, float] = {21: 0.021, 22: 0.024, 23: 0.033, 24: 0.019}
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
## Depth and height of every encyclopedia volume.
const SET_SIZE := Vector2(0.19, 0.258)
## Middle of a loaded shelf hangs this much lower. Matches SAG in source_assets/office/models.py.
const SAG := 0.007
## Shelves bowed by books, with the height of their upper face.
const BOWED: Dictionary[String, float] = {"Board2": 0.82, "Board3": 1.18}
var layout: Node3D
## Every book becomes a child of this.
var home: Node3D


func _init(plan: Node3D, room: Node3D) -> void:
	layout = plan
	home = room


func fill() -> void:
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
		var book := block.loosen("Book", 0.48)
		match place[0]:
			"1":
				book.material_id = &"cardboard"
				_binder(book, block.size, index, boards)
			"3":
				book.material_id = &"paper"
				_encyclopedia(book, block.size, encyclopedia, index, leather)
			var row:
				var number := index if row == "4" else 10 + index
				book.title = TITLES[number]
				book.material_id = &"paper"
				book.text = TEXTS.get(number)
				book.wear(titled.find_child("Volume%02d" % number, true, false), block.size)
				home.add_child(book)
				Finish.dress(book)
	_pile(titled)
	encyclopedia.free()
	titled.free()


## Books that never made it onto the shelf, spines towards the room.
func _pile(source: Node) -> void:
	var height := 0.0
	for index: int in PILE:
		var thick: float = PILE[index]
		var book := LooseProp.make("Pile%d" % index, TITLES[index], 0.48, Transform3D(
				Basis(Vector3.UP, sin(index * 5.0) * 0.16),
				Vector3(1.35 + sin(index * 2.0) * 0.015, height, -0.07 + cos(index * 3.0) * 0.012)))
		book.material_id = &"paper"
		book.text = TEXTS.get(index)
		var part := MeshInstance3D.new()
		part.mesh = (source.find_child("Volume%02d" % index, true, false) as MeshInstance3D).mesh
		var bounds := part.get_aabb()
		part.basis = Basis(Vector3.RIGHT, -QUARTER)
		part.position = Vector3(0, thick / 2, bounds.get_center().y)
		book.add_child(part)
		height += thick
		home.add_child(book)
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
	home.add_child(book)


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
	book.wear(source.find_children("*", "MeshInstance3D", true, false)[0], size)
	home.add_child(book)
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
	var middle: float = (layout.get_node("Shelf/Board2") as LayoutBlock).position.z
	var span: float = (layout.get_node("Shelf/Board2") as LayoutBlock).size.z
	for id: String in BOWED:
		var board := (layout.get_node("Shelf/" + id) as LayoutBlock)
		board.solid = false
		var bent := board.fit(preload("models/board.glb"), QUARTER)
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
	var tired := (layout.get_node("Contents/Book4_9") as LayoutBlock)
	tired.position += Vector3(0, 0.0027, 0.0464)
	tired.rotation_degrees.x = -12
