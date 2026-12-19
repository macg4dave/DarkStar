extends Node2D

var world: DevWorld
var overlays := {"ids": false, "bounds": false, "ray": false}
var last_ray := PackedVector3Array()


func setup(bus: DevCommands, source: DevWorld) -> void:
	world = source
	var point := ["point", "vec3"]
	bus.register("distance", "Between two origins", [world.ID, ["other", "text"]], "meters",
			"space", false, distance)
	bus.register("bounds", "World visual AABB", [world.ID], "AABB", "space", false, bounds)
	bus.register("overlap", "Check proposed axis-aligned box", [point, ["size", "vec3", "1,1,1"]],
			"clear and blockers", "space", false, overlap)
	bus.register("ray", "Test line of sight", [point, ["end", "vec3"]], "clear or hit", "space",
			false, ray)
	bus.register("route", "Check navigation reachability", [point, ["end", "vec3"]], "path summary",
			"space", false, route)
	bus.register("overlay", "Toggle projected diagnostics",
			[["kind", "ids|bounds|ray"], ["on", "bool"]], "flags", "space", true, overlay)
	set_process(false)


func distance(a: String, b: String) -> Variant:
	var first := world.resolve(a) as Node3D
	var second := world.resolve(b) as Node3D
	if not first or not second:
		return DevCommands.fail("Two 3D targets required")
	return first.global_position.distance_to(second.global_position)


func bounds(id: String) -> Variant:
	var node := world.resolve(id) as Node3D
	if not node:
		return DevCommands.fail("Unknown 3D target")
	var box := AABB()
	for visual: Node in [node] + node.find_children("*", "VisualInstance3D", true, false):
		if visual is VisualInstance3D:
			var part: AABB = visual.global_transform * visual.get_aabb()
			box = box.merge(part) if box.has_surface() else part
	return (
			{"origin": box.position, "size": box.size} if box.has_surface()
			else DevCommands.fail("No visual bounds")
	)


func overlap(point: Vector3, size: Vector3) -> Dictionary:
	if size[size.min_axis_index()] <= 0 or size[size.max_axis_index()] > 1000:
		return DevCommands.fail("Dimensions must be positive and <=1000")
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = BoxShape3D.new()
	query.shape.size = size
	query.transform = Transform3D(Basis.IDENTITY, point)
	query.collide_with_areas = true
	var hits := []
	for hit in get_viewport().find_world_3d().direct_space_state.intersect_shape(query, 12):
		hits.append(str(hit.collider.get_path()))
	return {"clear": hits.is_empty(), "blockers": hits, "position": point}


func ray(point: Vector3, end: Vector3) -> Dictionary:
	if point == end:
		return DevCommands.fail("Distinct endpoints required")
	var query := PhysicsRayQueryParameters3D.create(point, end)
	query.hit_from_inside = true
	var hit := get_viewport().find_world_3d().direct_space_state.intersect_ray(query)
	last_ray = PackedVector3Array([point, hit.get("position", end)])
	return (
			{"clear": true} if hit.is_empty()
			else {"clear": false, "hit": str(hit.collider.get_path()), "position": hit.position}
	)


func route(point: Vector3, end: Vector3) -> Dictionary:
	var map := get_viewport().find_world_3d().navigation_map
	if (
			NavigationServer3D.map_get_iteration_id(map) == 0
			or NavigationServer3D.map_get_regions(map).is_empty()
	):
		return DevCommands.fail("No synchronized navigation regions")
	var path := NavigationServer3D.map_get_path(map, point, end, true)
	if path.is_empty():
		return DevCommands.fail("No path")
	return {"reachable": path[0].distance_to(point) < 0.1 and path[-1].distance_to(end) < 0.1,
		"start": path[0], "end": path[-1], "points": path.size()}


func overlay(kind: String, on: bool) -> Dictionary:
	overlays[kind] = on
	set_process(true in overlays.values())
	queue_redraw()
	return overlays


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	if overlays.ray and last_ray.size() == 2:
		line(camera, last_ray[0], last_ray[1])
	for n: Node in world.nodes().slice(0, 256):
		if overlays.ids and n is Node3D and not camera.is_position_behind(n.global_position):
			draw_string(ThemeDB.fallback_font, camera.unproject_position(n.global_position),
					str(n.get_meta("entity_id", n.name)))
		if overlays.bounds and n is MeshInstance3D:
			var box: AABB = n.global_transform * n.get_aabb()
			for i in 8:
				for bit: int in [1, 2, 4]:
					if not i & bit:
						line(camera, box.get_endpoint(i), box.get_endpoint(i | bit))


func line(camera: Camera3D, a: Vector3, b: Vector3) -> void:
	if not camera.is_position_behind(a) and not camera.is_position_behind(b):
		draw_line(camera.unproject_position(a), camera.unproject_position(b), Color.CYAN, 2)
