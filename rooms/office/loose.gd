class_name LooseProp
extends RigidBody3D
## Makes the OfficeProp named Model below it a thing to pick up, knock over and drop. The shape
## comes from the model. Nothing moves until something touches it.

## Wall thickness of a cup, inside its outer radius.
const WALL := 0.006
const STAVES := 12

@export var title: String
## Outer radius of a cup standing at the origin. Zero makes a plain box.
@export var hollow := 0.0
@export var upright := false
## The shape is at least this thick, or it could fall through the desk. Sheets that other things lie
## on need less, or they cover what is on top of them from the pointer.
@export var thinnest := 0.006
@export var slips := false


func _ready() -> void:
	collision_layer = PropHandle.LOOSE
	collision_mask = PropHandle.FIXED | PropHandle.LOOSE
	continuous_cd = true
	angular_damp = 1.5
	var box := _bounds()
	if hollow:
		_cup(box)
	else:
		var size := box.size.max(Vector3.ONE * thinnest)
		# Thicken upwards only, or paper would float above the desk.
		_add_box(box.get_center() + Vector3(0, (size.y - box.size.y) / 2, 0), size)
	var item := Interactable.new()
	item.name = "Interactable"
	item.entity_id = "office_" + String(name).to_snake_case()
	item.definition_id = "office_loose"
	item.title = title
	item.reach = 2.0
	item.actions = [preload("res://gameplay/interaction/pick_up.tres")]
	add_child(item)
	var handle := PropHandle.new()
	handle.name = "Handle"
	handle.upright = upright
	handle.slips = slips
	add_child(handle)
	sleeping = true


func _bounds() -> AABB:
	var box := AABB()
	var into := global_transform.affine_inverse()
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		# Baked bounce would stay behind when the thing is moved. It still receives bounced light.
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		var part := into * mesh.global_transform * mesh.get_aabb()
		box = box.merge(part) if box.has_volume() else part
	return box


## A floor and a ring of staves, so things can stand inside.
func _cup(box: AABB) -> void:
	# Jolt merges the contacts of the many parts of a body unless it reports them. Merged, they
	# leave a cup with a handle standing at a slant.
	contact_monitor = true
	max_contacts_reported = 8
	var height := box.size.y
	var base := CylinderShape3D.new()
	base.radius = hollow
	base.height = WALL
	_add(base, Transform3D(Basis.IDENTITY, Vector3(0, WALL / 2, 0)))
	var width := 2 * hollow * tan(PI / STAVES)
	for i in STAVES:
		var turned := Basis(Vector3.UP, TAU * i / STAVES)
		var at := turned * Vector3(0, height / 2, hollow - WALL / 2)
		_add_box(at, Vector3(width, height, WALL), turned)
	var spare := box.end.x - hollow
	if spare > 0.01:
		_add_box(Vector3(hollow + spare / 2, height / 2, 0), Vector3(spare, height * 0.6, 0.014))


func _add_box(at: Vector3, size: Vector3, turned := Basis.IDENTITY) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	_add(shape, Transform3D(turned, at))


func _add(shape: Shape3D, at: Transform3D) -> void:
	var node := CollisionShape3D.new()
	node.shape = shape
	node.transform = at
	add_child(node)
