class_name OfficeWindow
extends Node3D
## The north window. The left half is fixed, with a small light above it that has no handle. The
## right half is the casement. Outside lies a deep sill, where things can be put and seen.

## The turning edge of the casement, in the room.
const HINGE := Vector3(0.553, 0, -2.247)
## The panes of the left half, which nothing passes or reaches through.
const PANES := AABB(Vector3(-0.545, 1.0, -2.168), Vector3(0.515, 1.0, 0.016))
## The sill outside.
const LEDGE := AABB(Vector3(-0.65, 0.935, -2.56), Vector3(1.3, 0.05, 0.36))
## Thickness of the unseen walls round the sill, and their height.
const GUARD := 0.04
const TALL := 1.1

@export var model: OfficeProp
@export var player: Player
var casement: OfficeCasement


func _ready() -> void:
	var rain := _rain()
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var moves := mesh.name == "Casement"
		for i in mesh.mesh.get_surface_count():
			if mesh.mesh.surface_get_material(i).resource_name != "glass":
				continue
			mesh.set_surface_override_material(i, _rain(1.0) if moves else rain)
			if not moves:
				_mirror(mesh.global_transform * _bounds(mesh.mesh, i), rain)
	casement = OfficeCasement.new()
	casement.fit(HINGE, model.find_child("Casement", true, false),
			model.find_child("Stay", true, false))
	add_child(casement)
	_solid("Panes", [PANES])
	_solid("Ledge", [LEDGE])
	_guard()


## A flat mirror follows one plane, so the pane that swings shows the room's reflection probe.
func _rain(shine := 0.0) -> ShaderMaterial:
	var rain := ShaderMaterial.new()
	rain.shader = preload("rain.gdshader")
	rain.set_shader_parameter("shine", shine)
	return rain


func _bounds(mesh: Mesh, surface: int) -> AABB:
	var corners: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
	var bounds := AABB(corners[0], Vector3.ZERO)
	for corner in corners:
		bounds = bounds.expand(corner)
	return bounds


func _mirror(panes: AABB, rain: ShaderMaterial) -> void:
	var mirror := preload("window_mirror.gd").new()
	mirror.setup(panes, rain)
	add_child(mirror)


func _solid(id: String, boxes: Array[AABB]) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = id
	for box in boxes:
		ItemShape.add_box(body, box.size, box.get_center())
	add_child(body)
	return body


## Nothing that is needed later may fall into the street, so unseen walls stand round the sill.
## The player sees and points through them.
func _guard() -> void:
	var low := LEDGE.end.y
	var side := Vector3(GUARD, TALL, LEDGE.size.z - 0.05)
	var body := _solid("Guard", [
		AABB(Vector3(LEDGE.position.x, low, LEDGE.position.z - GUARD / 2),
				Vector3(LEDGE.size.x, TALL, GUARD)),
		AABB(Vector3(LEDGE.position.x - GUARD / 2, low, LEDGE.position.z), side),
		AABB(Vector3(LEDGE.end.x - GUARD / 2, low, LEDGE.position.z), side),
		AABB(Vector3(LEDGE.position.x, low + TALL, LEDGE.position.z),
				Vector3(LEDGE.size.x, GUARD, side.z)),
	])
	player.interactor.probe.exclude.append(body.get_rid())
