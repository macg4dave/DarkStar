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
## Physical material preset name (paper, cardboard, wood, plastic, ceramic, metal, rubber, fabric)
## or an explicit MaterialSpec override.
@export var material_id: StringName = &""
@export var material: MaterialSpec
## What it says, for a book that can be opened and read.
@export var text: BookText


## Build a loose prop with its identity, title, weight and placement.
static func make(id: String, title_text: String, weight: float, at := Transform3D.IDENTITY,
		def: PropDefinition = null) -> LooseProp:
	var body := LooseProp.new()
	body.definition = def
	body.name = id
	body.title = title_text
	body.mass = weight
	body.transform = at
	return body


func _ready() -> void:
	if definition:
		title = definition.title
		mass = definition.mass
	var spec := _resolve_material()
	collision_layer = PropHandle.LOOSE
	collision_mask = PropHandle.FIXED | PropHandle.LOOSE
	continuous_cd = true
	linear_damp = spec.linear_damp
	angular_damp = spec.angular_damp
	physics_material_override = spec.physics_material()
	set_meta(&"material_spec", spec)
	Finish.unbaked(self)
	var box := ItemShape.seen(self)
	if hollow:
		_cup(box)
	elif tray:
		_tray(box)
	elif ItemShape.adopt_hulls(self, self) > 0:
		contact_monitor = true
		max_contacts_reported = 8
	else:
		var size := box.size.max(Vector3.ONE * thinnest)
		if sheet:
			size.y = 0.001
			PaperSheet.attach(self, box.size.x * box.size.z, String(name).hash())
		# Thicken upwards only, or paper would float above the desk.
		ItemShape.add_box(self, size, box.get_center() + Vector3(0, (size.y - box.size.y) / 2, 0))
	if balance_height > 0.0 and center_of_mass_mode != RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM:
		center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		center_of_mass = Vector3(box.get_center().x, box.position.y + box.size.y * balance_height,
				box.get_center().z)
	var item := Interactable.make("office_" + String(name).to_snake_case(), "office_loose", title)
	item.reach = 2.0
	item.actions = [
		preload("res://gameplay/interaction/pick_up.tres"),
	]
	item.add_to_group(&"storable")
	item.set_meta(&"kind", String(definition.kind) if definition else "")
	if definition and definition.tool:
		item.set_meta(&"tool", definition.tool)
	if definition and definition.recording:
		item.set_meta(&"recording", definition.recording)
	if text:
		item.set_meta(&"text", text)
		Inventory.add_carried(item, &"read", "Read")
		item.drag_action = item.actions[0]
	if find_children("*", "WritingSurface", false, false).is_empty() and (spec.id == &"paper" or sheet):
		WritingSurface.attach_paper(self, box, sheet)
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
	ContactAudio.attach(self, spec.acoustic_class)
	Inventory.offer(item)
	# Placing a body wakes it, so it can only be put to rest once it is in place.
	get_tree().physics_frame.connect(set_sleeping.bind(true), CONNECT_ONE_SHOT)


func _resolve_material() -> MaterialSpec:
	if material:
		return material
	if material_id != &"":
		return MaterialSpec.preset(material_id)
	if sheet:
		return MaterialSpec.preset(&"paper")
	if definition:
		return definition.physical_material()
	if hollow > 0.0:
		return MaterialSpec.preset(&"ceramic")
	return MaterialSpec.preset(&"plastic")


func _used(action: InteractionAction, _decision: Dictionary, item: Interactable) -> void:
	if action.id == &"store":
		_remember(item)


func _remember(item: Interactable) -> void:
	if not item.state.has("origin"):
		item.state.origin = [global_position.x, global_position.y, global_position.z]


func _touch(at: Vector3, item: Interactable) -> void:
	_remember(item)
	var local := to_local(at)
	item.state.contact = [local.x, local.y, local.z]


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
	ItemShape.add(self, base, Transform3D(Basis.IDENTITY, Vector3(0, WALL / 2, 0)))
	var width := 2 * hollow * tan(PI / STAVES)
	for i in STAVES:
		var turned := Basis(Vector3.UP, TAU * i / STAVES)
		var at := turned * Vector3(0, height / 2, hollow - WALL / 2)
		ItemShape.add_box(self, Vector3(width, height, WALL), at, turned)
	var spare := box.end.x - hollow
	if spare > 0.01:
		ItemShape.add_box(self, Vector3(spare, height * 0.6, 0.014),
				Vector3(hollow + spare / 2, height / 2, 0))


func _tray(box: AABB) -> void:
	contact_monitor = true
	max_contacts_reported = 8
	var middle := box.get_center()
	ItemShape.add_box(self, Vector3(box.size.x, tray, box.size.z),
			Vector3(middle.x, box.position.y + tray / 2, middle.z))
	for side: float in [-0.5, 0.5]:
		ItemShape.add_box(self, Vector3(tray, box.size.y, box.size.z),
				middle + Vector3(side * (box.size.x - tray), 0, 0))
		ItemShape.add_box(self, Vector3(box.size.x, box.size.y, tray),
				middle + Vector3(0, 0, side * (box.size.z - tray)))


## Look like a copy of this part, stretched to a size.
func wear(part: MeshInstance3D, size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = part.mesh
	var bounds := mesh.get_aabb()
	size.z -= 0.001
	mesh.scale = size / bounds.size
	mesh.position = mesh.basis * -bounds.get_center()
	mesh.position.y = -bounds.position.y * mesh.scale.y
	add_child(mesh)
