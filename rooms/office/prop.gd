@tool
class_name OfficeProp
extends Node3D
## A model in the room. Original models get their named finishes. From a set such as
## stationery, part picks one item and moves it onto this node, resting on its base.

@export var model: PackedScene:
	set(value):
		model = value
		rebuild()
@export var part := "":
	set(value):
		part = value
		rebuild()
## Off for downloaded models, which bring their own materials.
@export var finished := true:
	set(value):
		finished = value
		rebuild()
## Render layer, so lights can be limited to the street or ignore their own shade.
@export_flags_3d_render var layers := 1:
	set(value):
		layers = value
		rebuild()
## How far the plastic has yellowed.
@export_range(0, 1) var age := 0.35:
	set(value):
		age = value
		rebuild()
## Plants outside, moved by the breeze. Use with finished off.
@export var sways := false:
	set(value):
		sways = value
		rebuild()
var content: Node3D


func rebuild() -> void:
	if content:
		remove_child(content)
		content.queue_free()
		content = null
	if not model:
		return
	var source := model.instantiate() as Node3D
	content = source
	if part:
		var picked := source.find_child(part, true, false) as MeshInstance3D
		if not picked:
			push_error("No part named " + part)
			source.free()
			content = null
			return
		content = MeshInstance3D.new()
		(content as MeshInstance3D).mesh = picked.mesh
		var box := picked.mesh.get_aabb()
		content.position = -Vector3(box.get_center().x, box.position.y, box.get_center().z)
		source.free()
	add_child(content)
	for mesh: VisualInstance3D in content.find_children("*", "VisualInstance3D", true,
			false) + ([content] if content is VisualInstance3D else []):
		mesh.layers = layers
		if mesh is MeshInstance3D:
			(mesh as MeshInstance3D).set_instance_shader_parameter("age", age)
	if finished:
		Finish.dress(self)
	elif sways:
		Finish.sway(self)
