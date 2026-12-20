extends Node3D
## Placement uses metres from the bottom of each item. Each loose item owns its collision.

const CAR := preload("res://assets/office/office_1990s_family_sedan.glb")
const TRAYS := preload("res://assets/office/office_letter_tray_stack.glb")
const HEADSET := preload("res://assets/office/office_studio_headphones.glb")
const ENVELOPE := preload("res://assets/office/office_paper_envelope.glb")
const CLIP := preload("res://assets/office/office_steel_paper_clip.glb")
const CLAMP := preload("res://assets/office/office_black_binder_clip.glb")
const CELL := preload("res://assets/office/office_aa_battery.glb")
const JOURNAL := preload("res://assets/office/office_composition_notebook.glb")
const STAPLER := preload("res://assets/office/vintage_stapler.glb")
const DESK := 0.73
## Sheets that other things lie on.
const UNDER: Array[String] = ["Bill", "Printout", "Receipt", "Letter", "OpenedPost"]
const FLAT := Vector3(-90, 0, 0)

@export var bin: Node3D
@onready var calculator := DeskCalculator.new()


func _ready() -> void:
	_walls()
	_paperwork()
	_stationery()
	_drawers()
	_bin()
	_street()
	_spread()


func _walls() -> void:
	var board := _original(preload("models/noticeboard.glb"))
	board.rotation.y = PI / 2
	board.position = Vector3(-1.499, 1.325, -1.16)
	var notes := _original(preload("models/pinned.glb"))
	notes.position.z = 0.0122
	board.add_child(notes)
	add_child(board)
	var planner := OfficeProp.new()
	planner.model = preload("models/calendar.glb")
	planner.position = Vector3(-1.494, 1.32, -0.51)
	planner.rotation_degrees = Vector3(0, 90, -2)
	add_child(planner)


func _paperwork() -> void:
	_place("Bill", _page("Bill"), Vector3(-1.005, DESK, -0.782), 83, 0.005)
	_place("Printout", _page("Printout"), Vector3(-0.862, DESK, -0.437), 97, 0.005)
	_place("Receipt", _page("Receipt"), Vector3(-1.02, DESK, -1.4), 64, 0.002)
	_place("Letter", _page("Letter"), Vector3(-1.0, 0.325, -0.58), 92, 0.005)
	_place("OpenedPost", _page("Post1"), Vector3(-1.318, DESK, -0.568), 9, 0.02)
	_place("Post", _page("Post0"), Vector3(1.34, 1.1755, -0.545), 4, 0.02)
	_place("Envelope", _fitted(ENVELOPE, Vector3(0.18, 0.137, 0.006), FLAT),
			Vector3(-0.812, DESK + 0.002, -0.471), 74, 0.014)
	_place("Sums", _original(preload("models/folded_note.glb")),
			Vector3(-0.804, 0.739, -0.47), 101, 0.008)
	_place("Guide", _original(preload("models/manual.glb")),
			Vector3(-1.235, 0.55, 1.68), 13, 0.19)
	_place("Notebook", _fitted(JOURNAL, Vector3(0.16, 0.223, 0.021), FLAT),
			Vector3(-1.25, 0.563, 1.67), -7, 0.31)
	_place("Magazine", _original(preload("models/magazine.glb")),
			Vector3(-1.25, 0.585, 1.67), 108, 0.2)
	_place("Directory", _original(preload("models/directory.glb")),
			Vector3(1.344, 1.54, -0.76), -84, 0.38)
	_place("Headphones", _fitted(HEADSET, Vector3(0.179, 0.192, 0.068), FLAT),
			Vector3(1.344, 1.57, -0.76), -72, 0.21)
	_place("LetterTrays", _fitted(TRAYS, Vector3(0.25, 0.19, 0.30)),
			Vector3(1.342, 1.9, -0.412), -90, 0.8)
	_place("Disc", _written(preload("models/disc.glb"), "photos", "hand", Vector3(0, 0.0021, -0.0265)),
			Vector3(-0.807, 0.748, -0.47), 86, 0.016)


func _stationery() -> void:
	var tool := STAPLER.instantiate() as Node3D
	for part: String in ["vintage_stapler_staple_single", "vintage_stapler_staples"]:
		tool.find_child(part, true, false).free()
	tool.position.y = 0.0128
	var stand := Node3D.new()
	stand.add_child(tool)
	_place("Stapler", stand, Vector3(-1.34, DESK, -0.445), -8, 0.38)
	var press := InteractionAction.new()
	press.id = &"press_stapler"
	press.category = &"interaction"
	press.label = "Press stapler"
	var item := get_node("Stapler/Interactable") as Interactable
	item.actions.append(press)
	var top := tool.find_child("vintage_stapler_top", true, false) as Node3D
	item.changed.connect(func(action: InteractionAction, _decision: Dictionary) -> void:
		if action == press:
			var tween := top.create_tween()
			tween.tween_property(top, "rotation:z", 0.083, 0.09)
			tween.tween_property(top, "rotation:z", 0.0, 0.14))
	_place("PaperClip", _fitted(CLIP, Vector3(0.011, 0.034, 0.003), FLAT),
			Vector3(-0.93, DESK + 0.0015, -0.475), 40, 0.004)
	_place("BinderClip", _fitted(CLAMP, Vector3(0.034, 0.034, 0.029)),
			Vector3(-0.945, DESK, -0.565), -28, 0.012)
	var pencil := OfficeProp.new()
	pencil.finished = false
	pencil.part = "stationery_supplies_pencil_old"
	pencil.model = preload("res://assets/office/stationery.glb")
	_place("PencilStub", pencil, Vector3(-0.765, DESK, -1.685), 36, 0.009)
	_place("RubberBand", _original(preload("models/band.glb")),
			Vector3(-0.951, DESK + 0.0015, -0.446), -28, 0.003)


func _drawers() -> void:
	_place("AddressBook", _original(preload("models/address_book.glb")),
			Vector3(-0.89, 0.325, -0.59), 94, 0.105)
	_place("WeeklyPlanner", _original(preload("models/paperwork.glb")),
			Vector3(-1.23, 0.418, 0.045), 87, 0.018)
	var label := Vector3(0, 0.0045, 0.0125)
	_place("FloppyDisk", _written(preload("models/floppy.glb"), "letters", "hand", label),
			Vector3(-1.052, DESK + 0.003, -0.747), 79, 0.024)
	_place("SpareFloppy", _written(preload("models/floppy.glb"), "old stuff", "cursive", label),
			Vector3(-1.03, DESK + 0.0065, -0.822), 101, 0.024)
	for i in 2:
		_place("Battery%d" % i, _fitted(CELL, Vector3(0.0145, 0.0505, 0.0145), FLAT),
				Vector3(-0.88 - i * 0.025, 0.525, -0.692), 4 - 9 * i, 0.023)
	_place("Calculator", _original(preload("models/calculator.glb")),
			Vector3(-1.059, 0.525, -0.65), 87, 0.13)
	calculator.fit(get_node("Calculator") as LooseProp)
	_place("SpareDisc", _written(preload("models/disc.glb"), "backup 3", "marker",
			Vector3(0, 0.0021, -0.0265)), Vector3(-0.775, 0.747, -0.69), 108, 0.016)


func _bin() -> void:
	for layer in 3:
		for i in 4:
			var angle := (i + 0.5 * layer) * PI / 2
			var at := bin.position + Vector3(cos(angle) * 0.055, 0.008 + layer * 0.066,
					sin(angle) * 0.055)
			var ball := OfficeProp.new()
			ball.part = "Ball%d" % ((i + layer) % 3)
			ball.model = preload("models/scrap.glb")
			_place("Scrap%d" % (i + layer * 4), ball, at, 47 * i + 80 * layer, 0.009)

	# One missed.
	var stray := OfficeProp.new()
	stray.part = "Ball1"
	stray.model = preload("models/scrap.glb")
	_place("Scrap12", stray, bin.position + Vector3(0.21, 0, 0.16), 20, 0.009)


func _street() -> void:
	_park(-1.7, PI / 2, Color.WHITE)
	_park(8.9, PI / 2 + 0.03, Color(0.5, 0.62, 0.95))


## A car by the far kerb. The tint repaints a copy of its material.
func _park(x: float, angle: float, tint: Color) -> void:
	var car := _fitted(CAR, Vector3(1.75, 1.42, 4.42))
	car.position = Vector3(x, -2.795, -10.21)
	car.rotation.y = angle
	var shell := car.get_child(0) as MeshInstance3D
	shell.layers = 4
	if tint != Color.WHITE:
		for i in shell.mesh.get_surface_count():
			var paint := shell.mesh.surface_get_material(i).duplicate() as BaseMaterial3D
			paint.albedo_color *= tint
			shell.set_surface_override_material(i, paint)
	add_child(car)


func _original(model: PackedScene) -> OfficeProp:
	var prop := OfficeProp.new()
	prop.model = model
	return prop


## Collision boxes are thicker than paper, so a sheet under something would be pushed through the
## desk. Loose things and the sheets below them ignore each other.
func _spread() -> void:
	for id in UNDER:
		var sheet := get_node(id) as LooseProp
		for other: LooseProp in owner.find_children("*", "LooseProp", true, false):
			if other != sheet:
				sheet.add_collision_exception_with(other)


func _page(id: String) -> OfficeProp:
	var prop := OfficeProp.new()
	prop.part = id
	prop.model = preload("models/letters.glb")
	return prop


## A disk with something written on its label.
func _written(model: PackedScene, words: String, hand: String, at: Vector3) -> Node3D:
	var prop := _original(model)
	var label := Finish.lettering(words, hand, 0.0125, "sticker", 0.058)
	label.basis = Basis(Vector3.RIGHT, -PI / 2) * Basis(Vector3.BACK, 0.04) * label.basis
	label.position = at
	prop.add_child(label)
	return prop


func _fitted(model: PackedScene, size: Vector3, angle := Vector3.ZERO) -> Node3D:
	var source := model.instantiate()
	var original := source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var part := MeshInstance3D.new()
	part.mesh = original.mesh
	source.free()
	part.rotation_degrees = angle
	part.scale = size / part.get_aabb().size
	var bounds := part.transform * part.get_aabb()
	part.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	var holder := Node3D.new()
	holder.add_child(part)
	return holder


func _place(id: String, visual: Node3D, at: Vector3, angle: float, weight: float) -> void:
	var body := LooseProp.new()
	body.name = id
	body.title = OfficeControl.words(id)
	body.mass = weight
	if id in UNDER:
		body.thinnest = 0.002
	body.position = at
	body.rotation_degrees.y = angle
	body.add_child(visual)
	add_child(body)
