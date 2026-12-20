class_name ItemShape
extends RefCounted
## The solid shape and size of things: the boxes they collide with, how big they are, and whether
## they fit somewhere.


## Give a body a solid shape. Returns its node for those that change it later.
static func add(to: Node, form: Shape3D, at := Transform3D.IDENTITY) -> CollisionShape3D:
	var hit := CollisionShape3D.new()
	hit.shape = form
	hit.transform = at
	to.add_child(hit)
	return hit


static func add_box(to: Node, size: Vector3, at := Vector3.ZERO,
		turned := Basis.IDENTITY) -> CollisionShape3D:
	var form := BoxShape3D.new()
	form.size = size
	return add(to, form, Transform3D(turned, at))


## The collision boxes of a body that are in use now.
static func boxes(body: CollisionObject3D) -> Array[AABB]:
	var found: Array[AABB] = []
	for hit: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
		if hit.shape and not hit.disabled:
			found.append(hit.transform * hit.shape.get_debug_mesh().get_aabb())
	return found


## One box around all of these.
static func join(parts: Array[AABB]) -> AABB:
	var whole := AABB()
	for part in parts:
		whole = whole.merge(part) if whole.has_surface() else part
	return whole


## The box around every mesh below a node, measured from that node.
static func seen(root: Node3D) -> AABB:
	var parts: Array[AABB] = []
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var pose := mesh.transform
		var parent := mesh.get_parent()
		while parent != root:
			if parent is Node3D:
				pose = (parent as Node3D).transform * pose
			parent = parent.get_parent()
		parts.append(pose * mesh.get_aabb())
	return join(parts)


## Whether a body would touch nothing on these layers if it stood there.
static func clear(prop: PhysicsBody3D, pose: Transform3D,
		layers := PropHandle.FIXED | PropHandle.LOOSE) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = layers
	query.exclude = [prop.get_rid()]
	for hit: CollisionShape3D in prop.find_children("*", "CollisionShape3D", false, false):
		query.shape = hit.shape
		query.transform = pose * hit.transform
		if prop.get_world_3d().direct_space_state.intersect_shape(query, 1):
			return false
	return true
