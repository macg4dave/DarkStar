class_name LooseProp
extends RigidBody3D
## Makes the OfficeProp named Model below it a thing to pick up, knock over and drop. The shape
## comes from the model. Nothing moves until something touches it.

## Wall thickness of a cup, inside its outer radius.
const WALL := 0.006
const STAVES := 12

## What this is. Gives the title, weight and storage kind.
@export var definition: PropDefinition
@export var title: String
## Outer radius of a cup standing at the origin. Zero makes a plain box.
@export var hollow := 0.0
## Wall thickness of an open box such as a basket, so things can lie inside. Zero makes it solid.
@export var tray := 0.0
## Fraction of the height above the base. Zero uses the collider mass distribution.
@export_range(0, 1) var balance_height := 0.0
@export var upright := false
## The shape is at least this thick, or it could fall through the desk. Sheets that other things lie
## on need less, or they cover what is on top of them from the pointer.
@export var thinnest := 0.006
## Flat paper supports things on its face, below the curled corners of its mesh.
@export var sheet := false
@export var draw_up := false
## What it says, for a book that can be opened and read.
@export var text: BookText


func _ready() -> void:
	if definition:
		title = definition.title
		mass = definition.mass
	collision_layer = PropHandle.LOOSE
	collision_mask = PropHandle.FIXED | PropHandle.LOOSE
	continuous_cd = true
	angular_damp = 1.5
	var box := _bounds()
	if hollow:
		_cup(box)
	elif tray:
		_tray(box)
	else:
		var size := box.size.max(Vector3.ONE * thinnest)
		if sheet:
			size.y = 0.001
		# Thicken upwards only, or paper would float above the desk.
		_add_box(box.get_center() + Vector3(0, (size.y - box.size.y) / 2, 0), size)
	var item := Interactable.new()
	item.name = "Interactable"
	item.entity_id = "office_" + String(name).to_snake_case()
	item.definition_id = "office_loose"
	item.title = title
	item.reach = 2.0
	item.actions = [
		preload("res://gameplay/interaction/pick_up.tres"),
		preload("res://gameplay/interaction/inspect.tres"),
	]
	item.add_to_group(&"storable")
	item.set_meta(&"kind", String(definition.kind) if definition else "")
	if definition and definition.tool:
		item.set_meta(&"tool", definition.tool)
	if definition and definition.recording:
		item.set_meta(&"recording", definition.recording)
	if text:
		item.set_meta(&"text", text)
		var read := InteractionAction.new()
		read.id = &"read"
		read.category = &"interaction"
		read.label = "Read"
		read.tags = PackedStringArray([Inventory.CARRIED])
		item.actions.insert(1, read)
	for page: WritingSurface in find_children("*", "WritingSurface", false, false):
		page.belong(item)
	item.changed.connect(_used.bind(item))
	add_child(item)
	var handle := PropHandle.new()
	handle.name = "Handle"
	handle.upright = upright
	handle.draw_up = draw_up
	handle.taken.connect(_touch.bind(item))
	add_child(handle)
	Inventory.offer(item)
	# Placing a body wakes it, so it can only be put to rest once it is in place.
	get_tree().physics_frame.connect(_rest, CONNECT_ONE_SHOT)


func _rest() -> void:
	sleeping = true


func _used(action: InteractionAction, _decision: Dictionary, item: Interactable) -> void:
	if action.id == &"inspect" and not get_tree().paused:
		var preview := preload("inspection.gd").new()
		add_child(preview)
		preview.show_item(item)
	elif action.id == &"store":
		_remember(item)


func _remember(item: Interactable) -> void:
	if not item.state.has("origin"):
		item.state.origin = [global_position.x, global_position.y, global_position.z]


func _touch(at: Vector3, item: Interactable) -> void:
	_remember(item)
	var local := to_local(at)
	item.state.contact = [local.x, local.y, local.z]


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
	# The pen holder has a weighted base. Its thin collision staves otherwise
	# put most of the simulated mass up the walls beside the pens.
	if balance_height > 0:
		center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		center_of_mass = Vector3.UP * height * balance_height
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


func _tray(box: AABB) -> void:
	contact_monitor = true
	max_contacts_reported = 8
	var middle := box.get_center()
	_add_box(Vector3(middle.x, box.position.y + tray / 2, middle.z),
			Vector3(box.size.x, tray, box.size.z))
	for side: float in [-0.5, 0.5]:
		_add_box(middle + Vector3(side * (box.size.x - tray), 0, 0),
				Vector3(tray, box.size.y, box.size.z))
		_add_box(middle + Vector3(0, 0, side * (box.size.z - tray)),
				Vector3(box.size.x, box.size.y, tray))


func _add_box(at: Vector3, size: Vector3, turned := Basis.IDENTITY) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	_add(shape, Transform3D(turned, at))


func _add(shape: Shape3D, at: Transform3D) -> void:
	var node := CollisionShape3D.new()
	node.shape = shape
	node.transform = at
	add_child(node)
