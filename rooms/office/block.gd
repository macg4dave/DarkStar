@tool
class_name LayoutBlock
extends StaticBody3D
## A box whose origin is the centre of its base. Stands in for art, forms the walls,
## or, when not shown, is the collider for a finished model.

## Area lights bend their shadow map, so light leaks past the long faces of a plain box.
const SHADOW_STEP := 0.12

@export var size := Vector3.ONE:
	set(value):
		size = value
		(shape.shape as BoxShape3D).size = value
		var box := mesh.mesh as BoxMesh
		box.size = value
		box.subdivide_width = int(value.x / SHADOW_STEP)
		box.subdivide_height = int(value.y / SHADOW_STEP)
		box.subdivide_depth = int(value.z / SHADOW_STEP)
		shape.position.y = value.y / 2
		mesh.position.y = value.y / 2
@export var color := Color.GRAY:
	set(value):
		color = value
		material.albedo_color = value
@export var glow := 0.0:
	set(value):
		glow = value
		material.emission_enabled = value > 0
		material.emission = color
		material.emission_energy_multiplier = value
## Name of a material in finish.gd. Empty keeps the plain colour.
@export var finish := "":
	set(value):
		finish = value
		mesh.material_override = Finish.named(value) if value else material
@export var solid := true:
	set(value):
		solid = value
		shape.disabled = not value
@export var shown := true:
	set(value):
		shown = value
		mesh.visible = value
var shape := CollisionShape3D.new()
var mesh := MeshInstance3D.new()
var material := StandardMaterial3D.new()


func _init() -> void:
	shape.shape = BoxShape3D.new()
	mesh.mesh = BoxMesh.new()
	material.roughness = 0.8
	mesh.material_override = material
	add_child(shape)
	add_child(mesh)


## Show a finished model instead of the plain box.
func fit(model: PackedScene, angle := 0.0) -> OfficeProp:
	shown = false
	var prop := OfficeProp.of(model)
	prop.rotation.y = angle
	add_child(prop)
	return prop


## Give up this place to a loose thing that stands where the box stood. Give it a model and add it.
func loosen(title: String, weight: float) -> LooseProp:
	shown = false
	solid = false
	var body := LooseProp.new()
	body.name = name
	body.title = title
	body.mass = weight
	body.transform = transform
	return body
