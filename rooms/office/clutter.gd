extends Node3D
## Props placed in clutter.tscn, plus the wall items, stapler, bin and cars that need code.

const CAR := preload("res://assets/office/office_1990s_family_sedan.glb")
const STAPLER := preload("res://assets/office/vintage_stapler.glb")
const PENS := preload("models/marker.glb")
const SCRAP := preload("models/scrap.glb")
const WALKMAN := preload("res://assets/office/portable_cassette_player.glb")
const MARKERS: Array[PropDefinition] = [
	preload("res://resources/definitions/props/marker_black.tres"),
	preload("res://resources/definitions/props/marker_red.tres"),
	preload("res://resources/definitions/props/marker_blue.tres"),
]
## The cassettes on the side table: name, what it is, handwriting on the label, place and angle.
const TAPES: Array[Array] = [
	["Cassette", preload("res://resources/definitions/props/tape_piano.tres"), "Bach, piano",
			Vector3(1.15, 0.5485, 1.125), -104.0],
	["CassetteLove", preload("res://resources/definitions/props/tape_love_song.tres"),
			"Love Song", Vector3(1.155, 0.5485, 1.215), -86.0],
	["CassetteWave", preload("res://resources/definitions/props/tape_mystery_wave.tres"),
			"Mystery Wave", Vector3(1.157, 0.5604, 1.217), -95.0],
]
const DESK := 0.73
## The wipe board, hung over the side table.
const BOARD := Vector3(1.499, 1.17, 1.02)

@export var bin: Node3D
@onready var calculator := DeskCalculator.new()


func _ready() -> void:
	_walls()
	_stationery()
	calculator.fit(get_node("Calculator") as LooseProp)
	_bin()
	_side()
	_street()


func _walls() -> void:
	var board := OfficeProp.of(preload("models/noticeboard.glb"))
	board.name = "Noticeboard"
	board.rotation.y = PI / 2
	board.position = Vector3(-1.499, 1.325, -1.16)
	var notes := OfficeProp.of(preload("models/pinned.glb"))
	notes.position.z = 0.0122
	board.add_child(notes)
	add_child(board)
	var planner := OfficeProp.of(preload("models/calendar.glb"))
	planner.name = "Calendar"
	planner.position = Vector3(-1.494, 1.32, -0.51)
	planner.rotation_degrees = Vector3(0, 90, -2)
	add_child(planner)


## The wipe board with its pens, and what has collected on the side table.
func _side() -> void:
	var board := OfficeProp.of(preload("models/wipeboard.glb"))
	board.name = "Wipeboard"
	board.position = BOARD
	board.rotation.y = -PI / 2
	add_child(board)
	# End to end, so that none lies behind another.
	var pens := [Vector3(-0.206, 0.0007, 0.029), Vector3(-0.072, 0.0007, 0.033),
			Vector3(0.062, 0.0007, 0.03)]
	for i in 3:
		var pen := Node3D.new()
		var capped := OfficeProp.of(PENS, "Marker%d" % i)
		capped.name = "Model"
		pen.add_child(capped)
		var bare := OfficeProp.of(PENS, "Open%d" % i)
		bare.name = "Open"
		# Each part is centred on its own length, so line the barrels up again.
		bare.position = Vector3(-0.015, 0.0004, 0)
		bare.visible = false
		pen.add_child(bare)
		_place("Marker%d" % i, pen, board.transform * (pens[i] as Vector3), 90, 0.015, MARKERS[i])
	_place("BoardWiper", OfficeProp.of(PENS, "Wiper"), board.transform * Vector3(0.204, 0.0007, 0.041),
			90, 0.04,
			preload("res://resources/definitions/props/board_wiper.tres"))
	var basket := LooseProp.new()
	basket.name = "Basket"
	basket.title = "Basket"
	basket.mass = 0.5
	basket.tray = 0.012
	basket.position = Vector3(1.23, 0.0512, 1.03)
	basket.rotation_degrees.y = 87
	basket.add_child(OfficeProp.of(preload("res://assets/office/wicker_basket_01.glb"), "", true))
	add_child(basket)
	var player := _lying(["portable_cassette_player", "portable_cassette_player_lid"])
	_place("CassettePlayer", player, Vector3(1.165, 0.5485, 1.0), -72, 0.28)
	# The window in the lid is painted solid in the download.
	var lid := player.get_child(1) as MeshInstance3D
	var glass := lid.mesh.surface_get_material(1).duplicate() as BaseMaterial3D
	glass.albedo_color.a = 0.35
	lid.set_surface_override_material(1, glass)
	var works := TapePlayer.new()
	works.name = "Works"
	# Behind the window, measured in the model from the middle of its lid.
	works.position = player.get_meta(&"base") + Vector3(-0.001, 0.0078, -0.0187)
	works.window = AABB(Vector3(-0.021, 0, -0.062), Vector3(0.07, 0.05, 0.104))
	works.play_key = AABB(Vector3(-0.056, 0, -0.033), Vector3(0.034, 0.05, 0.1))
	works.rewind_key = AABB(Vector3(-0.056, 0, -0.07), Vector3(0.034, 0.05, 0.036))
	get_node("CassettePlayer").add_child(works)
	for row in TAPES:
		var tape := _lying(["portable_cassette_player_casette"])
		var words := Finish.lettering(row[2], "hand", 0.009, "ink", 0.058)
		# Reads towards the edge that says which side is up.
		words.basis = Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP) * words.basis
		words.position = Vector3(0.0168, 0.01195, 0)
		var sticker := Finish.block(Vector3(0.0135, 0.0002, 0.066), "pages")
		sticker.position = Vector3(0.0168, 0.01178, 0)
		tape.add_child(sticker)
		tape.add_child(words)
		_place(row[0], tape, row[3], row[4], 0.04, row[1])


## Parts of the cassette player together on their back, resting on this node.
func _lying(parts: Array[String]) -> Node3D:
	var source := WALKMAN.instantiate()
	var holder := Node3D.new()
	var down := Basis(Vector3.RIGHT, -PI / 2)
	for id in parts:
		var part := MeshInstance3D.new()
		part.mesh = (source.find_child(id, true, false) as MeshInstance3D).mesh
		part.basis = down
		holder.add_child(part)
	source.free()
	var bounds := ItemShape.seen(holder)
	var base := bounds.get_center()
	base.y = bounds.position.y
	for part: Node3D in holder.get_children():
		part.position -= base
	holder.set_meta(&"base", -base)
	return holder


func _stationery() -> void:
	var tool := STAPLER.instantiate() as Node3D
	for part: String in ["vintage_stapler_staple_single", "vintage_stapler_staples"]:
		tool.find_child(part, true, false).free()
	tool.position.y = 0.0128
	var stand := Node3D.new()
	stand.add_child(tool)
	_place("Stapler", stand, Vector3(-1.34, DESK, -0.445), -8, 0.38)
	var press := InteractionAction.make(&"press_stapler", "Press stapler")
	var item := get_node("Stapler/Interactable") as Interactable
	item.actions.insert(1, press)
	item.drag_action = item.actions[0]
	var top := tool.find_child("vintage_stapler_top", true, false) as Node3D
	item.changed.connect(func(action: InteractionAction, _decision: Dictionary) -> void:
		if action == press:
			var tween := top.create_tween()
			tween.tween_property(top, "rotation:z", 0.083, 0.09)
			tween.tween_property(top, "rotation:z", 0.0, 0.14))


func _bin() -> void:
	for layer in 3:
		for i in 4:
			var angle := (i + 0.5 * layer) * PI / 2
			var at := bin.position + Vector3(cos(angle) * 0.055, 0.008 + layer * 0.066,
					sin(angle) * 0.055)
			var ball := OfficeProp.of(SCRAP, "Ball%d" % ((i + layer) % 3))
			_place("Scrap%d" % (i + layer * 4), ball, at, 47 * i + 80 * layer, 0.009, null, &"paper")

	# One missed.
	_place("Scrap12", OfficeProp.of(SCRAP, "Ball1"), bin.position + Vector3(0.21, 0, 0.16), 20, 0.009,
			null, &"paper")


func _street() -> void:
	_park(-1.7, PI / 2, Color.WHITE)
	_park(8.9, PI / 2 + 0.03, Color(0.5, 0.62, 0.95))


## A car by the far kerb. The tint repaints a copy of its material.
func _park(x: float, angle: float, tint: Color) -> void:
	var car := OfficeProp.new()
	car.finished = false
	car.fitted = Vector3(1.75, 1.42, 4.42)
	car.layers = 4
	car.model = CAR
	car.position = Vector3(x, -2.795, -10.21)
	car.rotation.y = angle
	var shell := car.content as MeshInstance3D
	if tint != Color.WHITE:
		for i in shell.mesh.get_surface_count():
			var paint := shell.mesh.surface_get_material(i).duplicate() as BaseMaterial3D
			paint.albedo_color *= tint
			shell.set_surface_override_material(i, paint)
	add_child(car)


func _place(id: String, visual: Node3D, at: Vector3, angle: float, weight: float,
		definition: PropDefinition = null, material_kind := &"") -> void:
	var body := LooseProp.make(id, OfficeControl.words(id), weight,
			Transform3D(Basis(Vector3.UP, deg_to_rad(angle)), at), definition)
	if material_kind != &"":
		body.material_id = material_kind
	body.add_child(visual)
	add_child(body)
