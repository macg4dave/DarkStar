class_name NpcStage
extends Node3D

# Connects one loaded region to the NPC service: bodies, navigation, line of sight and clock.
const REVIEW := 0.5
const HYSTERESIS := 2.0
const MONITORS := ["full", "reduced", "abstract", "decide_us", "sense_us", "step_us", "move_us"]
var service: NpcService
var site: NpcSite
var root: Node3D
var focus: Node3D
var radius := 16.0
var budget := 24
var running := true
var rate := 1.0
var bodies: Dictionary[String, NpcBody] = {}
var ready_to_walk := false
var move_us := 0
var _region: NavigationRegion3D
var _carry := 0.0
var _review := 0.0


# The region scene must already be in the tree and the site added to the service.
func setup(owner_service: NpcService, map: NpcSite, scene: Node3D) -> String:
	service = owner_service
	site = map
	root = scene
	for item: Interactable in root.find_children("*", "Interactable", true, false):
		if not service.devices.bind(item, site.region):
			return "Cannot bind " + item.entity_id
	_region = NavigationRegion3D.new()
	add_child(_region)
	if not bake():
		return "Navigation mesh is empty"
	service.stage = self
	service.load_places(site.region, true)
	for key: String in MONITORS:
		if not Performance.has_custom_monitor("npc/" + key):
			Performance.add_custom_monitor("npc/" + key, measure.bind(key))
	return ""


# Doors are handled by the route graph, so they must not cut the mesh.
func bake() -> bool:
	var doors := {}
	for link in service.routes.links:
		var item := service.devices.live(link.door) if link.door else null
		if item and item.get_parent() is CollisionObject3D:
			doors[item.get_parent()] = item.get_parent().collision_layer
			item.get_parent().collision_layer = 0
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = 1
	mesh.cell_size = 0.1
	mesh.cell_height = 0.1
	mesh.agent_radius = 0.3
	mesh.agent_height = 1.8
	mesh.agent_max_climb = 0.2
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, root)
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	for body: CollisionObject3D in doors:
		body.collision_layer = doors[body]
	NavigationServer3D.map_set_cell_size(get_world_3d().navigation_map, mesh.cell_size)
	NavigationServer3D.map_set_cell_height(get_world_3d().navigation_map, mesh.cell_height)
	_region.navigation_mesh = mesh
	return mesh.get_polygon_count() > 0


func measure(key: String) -> int:
	if key == "move_us":
		return move_us
	return service.costs[key.trim_suffix("_us")] if key.ends_with("_us") else service.summary()[key]


func _exit_tree() -> void:
	if not service or service.stage != self:
		return
	service.devices.capture()
	service.load_places(site.region, false)
	service.devices.unbind_all()
	service.stage = null
	for key: String in MONITORS:
		if Performance.has_custom_monitor("npc/" + key):
			Performance.remove_custom_monitor("npc/" + key)


func _physics_process(delta: float) -> void:
	if not service:
		return
	if not ready_to_walk:
		ready_to_walk = NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map) > 0 \
			and not NavigationServer3D.map_get_path(get_world_3d().navigation_map, _any_point(),
					_any_point(), true).is_empty()
	if running:
		_carry += delta * 1000.0 * rate
		var whole := int(_carry)
		_carry -= whole
		if whole and service.advance(whole) != OK and not service.scope.clock.paused:
			push_error("NPC clock stopped at %d" % service.now())
			running = false
	_review -= delta
	if _review <= 0:
		_review = REVIEW
		review()
	for body: NpcBody in bodies.values():
		move_us += body.cost_us
		body.cost_us = 0


func _any_point() -> Vector3:
	return _region.navigation_mesh.get_vertices()[0]


# Nearest NPCs get bodies, within a radius and a budget.
func review() -> void:
	if not ready_to_walk or service.skipping:
		return
	var camera := get_viewport().get_camera_3d()
	var centre := (
			focus.global_position if focus else camera.global_position if camera else Vector3.ZERO
	)
	var ranked := []
	for place: String in service.loaded:
		for id: String in service.occupants(place):
			var metres := service.position_of(id).distance_to(centre) - (HYSTERESIS
					if bodies.has(id) else 0.0)
			ranked.append([metres, id])
	ranked.sort()
	for i in ranked.size():
		var wanted := (
				NpcState.Detail.FULL if i < budget and ranked[i][0] <= radius
				else NpcState.Detail.REDUCED
		)
		if service.npcs[ranked[i][1]].detail != wanted:
			service.set_detail(ranked[i][1], wanted)

# Interface used by NpcService


func spawn(npc: NpcState) -> void:
	var body := NpcBody.new()
	body.setup(npc.id, service.registry.get_definition(npc.appearance) as NpcAppearance,
			npc.archetype.walk_speed * rate)
	add_child(body)
	body.global_position = NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map,
			npc.position)
	body.arrived.connect(func(success: bool) -> void: service.arrived(body.entity_id, success))
	bodies[npc.id] = body


func despawn(id: String) -> void:
	if bodies.has(id):
		bodies[id].queue_free()
		remove_child(bodies[id])
		bodies.erase(id)


func locate(id: String) -> Vector3:
	# Bodies are direct children of an untransformed stage, so this also holds while leaving the
	# tree.
	return service.npcs[id].position if bodies[id].seated else bodies[id].position


func facing(id: String) -> Vector3:
	return bodies[id].global_basis.z if bodies.has(id) else Vector3.BACK


func walk(id: String, point: Vector3) -> bool:
	if not bodies.has(id):
		return false
	if bodies[id].seated:
		bodies[id].global_position = service.npcs[id].position
	bodies[id].walk(point)
	return true


func halt(id: String) -> void:
	if bodies.has(id):
		if bodies[id].seated:
			bodies[id].global_position = service.npcs[id].position
			bodies[id].seated = false
		bodies[id].halt()


func pose(id: String, posture: String, spot: Dictionary) -> void:
	if bodies.has(id) and spot:
		bodies[id].settle(spot.pose, spot.facing, posture)


func clear_view(id: String, from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	if bodies.has(id):
		query.exclude = [bodies[id].get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	# The target's own collider does not hide it.
	return hit.is_empty() or hit.position.distance_to(to) < 0.6


func inspect(id: String) -> Dictionary:
	return bodies[id].inspect() if bodies.has(id) else {}
