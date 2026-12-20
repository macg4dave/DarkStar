extends Node3D
## Props placed in clutter.tscn, plus the wall items, stapler, bin and cars that need code.

const CAR := preload("res://assets/office/office_1990s_family_sedan.glb")
const STAPLER := preload("res://assets/office/vintage_stapler.glb")
const DESK := 0.73

@export var bin: Node3D
@onready var calculator := DeskCalculator.new()


func _ready() -> void:
	_walls()
	_stationery()
	calculator.fit(get_node("Calculator") as LooseProp)
	_bin()
	_street()


func _walls() -> void:
	var board := _original(preload("models/noticeboard.glb"))
	board.name = "Noticeboard"
	board.rotation.y = PI / 2
	board.position = Vector3(-1.499, 1.325, -1.16)
	var notes := _original(preload("models/pinned.glb"))
	notes.position.z = 0.0122
	board.add_child(notes)
	add_child(board)
	var planner := OfficeProp.new()
	planner.name = "Calendar"
	planner.model = preload("models/calendar.glb")
	planner.position = Vector3(-1.494, 1.32, -0.51)
	planner.rotation_degrees = Vector3(0, 90, -2)
	add_child(planner)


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
	item.actions.insert(1, press)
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
	body.position = at
	body.rotation_degrees.y = angle
	body.add_child(visual)
	add_child(body)
