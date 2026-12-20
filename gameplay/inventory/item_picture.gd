class_name ItemPicture
extends SubViewport
## A small picture of an item, taken from its own model, for the quick bar and the inventory window.

const PIXELS := 160

var item: Interactable
var _model: Node3D
var _camera := Camera3D.new()


static func of(thing: Interactable) -> ItemPicture:
	var made := ItemPicture.new()
	made.item = thing
	return made


## A copy of what a body looks like, also while the body itself is hidden. Measured from the body.
static func shape_of(body: Node3D) -> Node3D:
	var copy := Node3D.new()
	_copy(body, body.global_transform.affine_inverse(), copy)
	return copy


static func _copy(node: Node, back: Transform3D, into: Node3D) -> void:
	for child in node.get_children():
		if child is Node3D and not (child as Node3D).visible:
			continue
		var mesh := child as MeshInstance3D
		if mesh and mesh.mesh:
			var twin := MeshInstance3D.new()
			twin.mesh = mesh.mesh
			twin.transform = back * mesh.global_transform
			for i in mesh.mesh.get_surface_count():
				twin.set_surface_override_material(i, mesh.get_active_material(i))
			into.add_child(twin)
		_copy(child, back, into)


func _ready() -> void:
	size = Vector2i.ONE * PIXELS
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_4X
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.position.z = 3
	add_child(_camera)
	for side: int in [-1, 1]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-40, -35 * side, 0)
		light.light_energy = 1.3 if side == 1 else 0.6
		add_child(light)
	take()


## Take it again, as after something was written on the item.
func take() -> void:
	if _model:
		_model.free()
	var body := item.get_parent_node_3d()
	_model = shape_of(body)
	var box := AABB()
	for mesh: MeshInstance3D in _model.get_children():
		var part := mesh.transform * mesh.get_aabb()
		box = box.merge(part) if box.has_surface() else part
	# Flat things are seen from above with the long side across, and others a little from the side.
	var yaw := PI / 2 if box.size.z > box.size.x * 1.2 else 0.0
	var flat := box.size.y < maxf(box.size.x, box.size.z) * 0.5
	var turned := Basis(Vector3.RIGHT, 1.15 if flat else 0.35) * Basis(Vector3.UP,
			yaw + (0.0 if flat else 0.5))
	_model.transform = Transform3D(turned, -(turned * box.get_center()))
	add_child(_model)
	var seen := Transform3D(turned) * AABB(-box.size / 2, box.size)
	_camera.size = maxf(0.01, maxf(seen.size.x, seen.size.y) * 1.08)
	render_target_update_mode = SubViewport.UPDATE_ONCE
