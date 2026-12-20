@tool
class_name OfficeProp
extends Node3D
## A model in the room. Original models get their named finishes. From a set such as
## stationery, part picks one item and moves it onto this node, resting on its base.

@export var part := "":
	set(value):
		part = value
		rebuild()
## Size in metres to stretch the first mesh of a download to. Zero keeps the model as it is.
@export var fitted := Vector3.ZERO:
	set(value):
		fitted = value
		rebuild()
## Turn in degrees that lays a fitted download down.
@export var laid := Vector3.ZERO:
	set(value):
		laid = value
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
## How long the model keeps its detail with distance. Below 1 it is background: it is simplified
## sooner and casts no shadow.
@export_range(0, 1) var detail := 1.0:
	set(value):
		detail = value
		rebuild()
## Last, so that a scene sets everything else before the model is built.
@export var model: PackedScene:
	set(value):
		model = value
		rebuild()
var content: Node3D


## A model made by code. Piece picks one item from a set. A downloaded one keeps its own materials.
static func of(scene: PackedScene, piece := "", downloaded := false) -> OfficeProp:
	var prop := OfficeProp.new()
	prop.part = piece
	prop.finished = not downloaded
	prop.model = scene
	return prop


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
	elif fitted:
		content = _fit(source)
		source.free()
	add_child(content)
	for mesh: VisualInstance3D in content.find_children("*", "VisualInstance3D", true,
			false) + ([content] if content is VisualInstance3D else []):
		mesh.layers = layers
		if mesh is MeshInstance3D:
			(mesh as MeshInstance3D).set_instance_shader_parameter("age", age)
			if detail < 1.0:
				(mesh as MeshInstance3D).lod_bias = detail
				(mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if finished:
		Finish.dress(self)
	elif sways:
		Finish.sway(self)


func _fit(source: Node) -> MeshInstance3D:
	var found := source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var whole := MeshInstance3D.new()
	whole.mesh = found.mesh
	whole.rotation_degrees = laid
	whole.scale = fitted / whole.get_aabb().size
	var bounds := whole.transform * whole.get_aabb()
	whole.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	return whole
