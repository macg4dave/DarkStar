extends RefCounted

const STEP := 0.05
## The player radius, with a little comfort.
const BODY := 0.22


func world(node: Node3D, root: Node) -> Transform3D:
	var frame := node.transform
	var parent := node.get_parent()
	while parent != root:
		frame = (parent as Node3D).transform * frame
		parent = parent.get_parent()
	return frame


func cell(x: float, z: float) -> Vector2i:
	return Vector2i(roundi(x / STEP), roundi(z / STEP))


func run(check: Callable) -> void:
	var entry: String = ProjectSettings.get_setting("application/run/main_scene")
	check.call(entry == "res://rooms/office/office.tscn", "Play must open the office")
	var root := (load(entry) as PackedScene).instantiate()
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(-34, -44, 69, 89)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	var room := AABB(Vector3(-1.5, 0, -2), Vector3(3, 2.4, 4)).grow(0.001)
	var blocks := 0
	for block: LayoutBlock in root.find_children("*", "LayoutBlock", true, false):
		var box := world(block, root) * AABB(Vector3(-block.size.x / 2, 0, -block.size.z / 2),
				block.size)
		if block.get_parent().name not in [&"Shell", &"Door", &"Window", &"Outside"]:
			check.call(room.encloses(box), "%s/%s leaves the room"
					% [block.get_parent().name, block.name])
			blocks += 1
		if not block.solid or box.end.y < 0.01 or box.position.y > Player.STAND:
			continue
		var lo := cell(box.position.x - BODY, box.position.z - BODY)
		var hi := cell(box.end.x + BODY, box.end.z + BODY)
		grid.fill_solid_region(Rect2i(lo, hi - lo + Vector2i.ONE).intersection(grid.region))
	check.call(blocks > 50, "Furniture missing")
	var props := 0
	for prop: OfficeProp in root.find_children("*", "OfficeProp", true, false):
		if not prop.finished:
			continue
		props += 1
		var bottom := INF
		for mesh: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
			bottom = minf(bottom, (world(mesh, prop) * mesh.get_aabb()).position.y)
			for surface in mesh.mesh.get_surface_count():
				check.call(mesh.get_surface_override_material(surface) != null,
						"%s has an unfinished surface %d" % [prop.name, surface])
		if is_equal_approx(snappedf(prop.position.y, 0.01), 0.73):
			check.call(absf(bottom) < 0.004, "%s floats or sinks by %.4f m" % [prop.name, bottom])
	check.call(props > 10, "Finished models missing")
	var start := (root.get_node("Player") as Node3D).position
	var door := cell(start.x, start.z)
	check.call(not grid.is_point_solid(door), "Player starts inside something")
	check.call(grid.is_point_solid(cell(-1.1, -1)), "Desk must block walking")
	var places := {"shelf": cell(0.9, -0.7), "window": cell(0.6, -1.5), "printer": cell(-0.7, 0.1),
		"boxes": cell(-0.7, 1.5), "chair": cell(0.35, -1.1)}
	for place: String in places:
		check.call(not grid.get_id_path(door, places[place]).is_empty(),
				"Cannot reach the " + place)
	computer(root, check)
	root.free()


## The computer prefab must line up with the monitor and tower models that it follows.
func computer(root: Node, check: Callable) -> void:
	var desk := root.get_node("Computer") as DeskComputer
	var corner := root.get_node("Corner")
	var screen := DeskComputer._surface(corner.get_node("Monitor") as Node3D, "screen")
	check.call(screen.size() == 2, "The monitor has no screen")
	for title: String in ["led_green", "led_amber"]:
		check.call(DeskComputer._surface(corner.get_node("Tower") as Node3D, title).size() == 2,
				"The tower has no " + title)
	var glass := (screen[0] as MeshInstance3D).mesh.surface_get_arrays(screen[1])[
			Mesh.ARRAY_VERTEX] as PackedVector3Array
	var box := AABB(glass[0], Vector3.ZERO)
	for corner_point in glass:
		box = box.expand(corner_point)
	var body := desk.get_node("Monitor/Screen") as Node3D
	check.call(body.position.distance_to(box.get_center()) < 0.03,
			"The screen body is not on the glass")
	var ids := {}
	for item: Interactable in desk.find_children("*", "Interactable", true, false):
		ids[item.entity_id] = true
		check.call(not item.actions.is_empty(), item.entity_id + " has no actions")
	check.call(ids.size() == 3, "The computer needs a screen and two power buttons")
	var system := (desk.get_node("Machine") as VirtualMachine).images.get_file()
	check.call(FileAccess.file_exists("res://tools/vm/systems/%s/system.json" % system),
			"The office boots %s, which is not a system in tools/vm/systems" % system)
