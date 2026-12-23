extends RefCounted

const SCENE := "res://prefabs/demo/environments/suite.tscn"
const STEP := 0.1


## Where a node stands, without a scene tree. Within stops at that node.
static func world(node: Node3D, within: Node = null) -> Transform3D:
	var frame := node.transform
	var parent := node.get_parent()
	while parent is Node3D and parent != within:
		frame = parent.transform * frame
		parent = parent.get_parent()
	return frame


func obstacles(root: Node3D) -> AStarGrid2D:
	# Project the actual colliders onto a grid for a 60 cm diameter, 1.9 m agent.
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(-107, -37, 205, 75)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	for shape: CollisionShape3D in root.find_children("*", "CollisionShape3D", true, false):
		var size: Vector3 = shape.shape.size
		var box := world(shape) * AABB(-size / 2, size)
		if box.end.y < 0.01 or box.position.y > 1.9:
			continue
		var lo := Vector2(box.position.x, box.position.z) - Vector2.ONE * 0.30
		var hi := Vector2(box.end.x, box.end.z) + Vector2.ONE * 0.30
		var area := Rect2i(Vector2i((lo / STEP).ceil()),
				Vector2i((hi / STEP).floor() - (lo / STEP).ceil()) + Vector2i.ONE)
		grid.fill_solid_region(area.intersection(grid.region))
	return grid


func run(check: Callable) -> void:
	var root := (load(SCENE) as PackedScene).instantiate() as Node3D
	var grid := obstacles(root)
	var seats := 0
	var shared: Mesh = null
	for point: Node3D in root.find_children("Use", "Marker3D", true, false):
		seats += 1
		var station := point.get_parent() as Node3D
		var mesh := station.get_node("Desk/Model").find_children("*", "MeshInstance3D", true,
				false)[0] as MeshInstance3D
		if not shared:
			shared = mesh.mesh
		check.call(mesh.mesh == shared, "Duplicated desk mesh")
		check.call(station.has_node("Computer/Network") and station.has_node("Computer/Power"),
				"Missing sockets")
		var desk := station.get_node("Desk/Body/Shape") as CollisionShape3D
		var top: float = world(desk).origin.y + desk.shape.size.y / 2
		for slot: String in ["Keys", "Screen", "Computer", "Mouse"]:
			check.call(is_equal_approx(world(station.get_node(slot)).origin.y, top),
					slot + " floated or sank")
		var approach := station.transform * Vector3(0, 0, 1.48)
		var target := Vector2i(roundi(approach.x / STEP), roundi(approach.z / STEP))
		check.call(not grid.get_id_path(Vector2i(-80, 35), target).is_empty(),
				"Seat unreachable %s" % target)
	check.call(seats == 6, "Expected six workstations")
	check.call(root.find_children("Service", "Marker3D", true, false).size() == 8,
			"Missing server equipment")
	check.call(root.find_children("Hinge", "Marker3D", true, false).size() == 3,
			"Expected three doors")
	check.call(grid.is_point_solid(Vector2i(-50, 20)), "Wall must block walking")
	check.call(not grid.get_id_path(Vector2i(-80, 35), Vector2i(75, 0)).is_empty(),
			"Rooms disconnected")
	grid.fill_solid_region(Rect2i(48, -8, 5, 17))
	check.call(grid.get_id_path(Vector2i(-80, 35), Vector2i(75, 0)).is_empty(),
			"Blocked doorway was bypassed")
	root.free()
