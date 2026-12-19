class_name DevWorld
extends RefCounted

const PREFABS := {"box": preload("box.tscn"),
	"monitor": preload("res://prefabs/demo/objects/monitor.tscn")}
const ID := ["target", "text"]
var tree: SceneTree
var temporary := {}


func _init(bus: DevCommands, runtime: SceneTree) -> void:
	tree = runtime
	bus.register("find", "Search path, class, group, script or ID",
			[["term", "text", "*"], ["offset", "int", "0"]], "nodes", "world", false, find_nodes)
	bus.register("inspect", "Read node fields or selected property",
			[ID, ["field", "text", "summary"]], "properties", "world", false, inspect_node)
	bus.register("spawn", "Create temporary prefab", [["kind", "box|monitor"], ID], "path", "world",
			true, spawn)
	bus.register("remove", "Delete temporary entity", [ID], "id", "world", true, remove,
			"temporary")
	bus.register("transform", "Set local transform",
			[ID, ["field", "position|rotation_degrees|scale"], ["xyz", "vec3"]], "vector", "world",
			true, transform_node, "temporary")
	bus.register("look", "Turn toward world position", [ID, ["point", "vec3"]], "rotation", "world",
			true, look, "temporary")
	bus.register("set", "Change runtime flag",
			[ID, ["field", "visible|enabled"], ["value", "bool"]], "flag", "world", true, set_flag,
			"temporary subtree")


func nodes() -> Array:
	var scene := tree.current_scene
	return [scene] + scene.find_children("*", "", true, false) if scene else []


func resolve(id: String) -> Node:
	if temporary.has(id) and is_instance_valid(temporary[id]):
		return temporary[id]
	for node: Node in nodes():
		if (
				str(node.get_path()) == id or (node.has_meta("entity_id")
						and str(node.get_meta("entity_id")) == id)
		):
			return node
	return null


func describe(node: Node) -> Dictionary:
	var script: Script = node.get_script()
	return {"path": str(node.get_path()), "type": node.get_class(),
		"id": node.get_meta("entity_id", ""),
		"script": script.resource_path if script else "", "groups": node.get_groups()}


func find_nodes(term: String, offset: int) -> Array:
	var rows := []
	for node: Node in nodes():
		var row := describe(node)
		if term == "*" or JSON.stringify(row.values()).containsn(term):
			if offset > 0:
				offset -= 1
			else:
				rows.append(row)
				if rows.size() == 16:
					break
	return rows


func inspect_node(id: String, field: String) -> Dictionary:
	var n := resolve(id)
	if not n:
		return DevCommands.fail("Unknown target " + id)
	var row := describe(n)
	row.merge({"processing": n.is_processing(), "can_process": n.can_process(), "children": [],
		"resources": {}})
	for child: Node in n.get_children().slice(0, 16):
		row.children.append(describe(child))
	if n is Node3D:
		row.merge({"position": n.global_position, "rotation": n.global_rotation_degrees,
			"scale": n.scale, "visible": n.is_visible_in_tree()})
	if n is VisualInstance3D:
		row.bounds = n.global_transform * n.get_aabb()
	if n is CollisionObject3D:
		row.merge({"layer": n.collision_layer, "mask": n.collision_mask})
	if n is AnimationPlayer:
		row.animation = n.current_animation
	if field == "signals":
		var links := []
		for sig in n.get_signal_list():
			for link in n.get_signal_connection_list(sig.name):
				links.append([sig.name, str(link.callable)])
				if links.size() == 24:
					return {"signals": links}
		return {"signals": links}
	for prop in n.get_property_list():
		if (
				prop.type == TYPE_OBJECT and prop.hint == PROPERTY_HINT_RESOURCE_TYPE
				and prop.usage & PROPERTY_USAGE_STORAGE
		):
			var resource: Variant = n.get(prop.name)
			if resource is Resource:
				row.resources[prop.name] = resource.resource_path
		if (
				field == prop.name and prop.type in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2,
					TYPE_VECTOR3, TYPE_STRING_NAME, TYPE_STRING, TYPE_TRANSFORM3D]
		):
			return {field: n.get(field)}
	if field == "summary":
		return row
	return {field: row[field]} if row.has(field) else DevCommands.fail("Unsupported field")


func spawn(kind: String, id: String) -> Variant:
	if (
			not tree.current_scene is Node3D or not id.is_valid_ascii_identifier() or resolve(id)
			or temporary.size() >= 64
	):
		return DevCommands.fail("Need 3D scene and unused identifier, max 64")
	var node: Node = PREFABS[kind].instantiate()
	node.name = id
	node.set_meta("entity_id", id)
	tree.current_scene.add_child(node, true)
	temporary[id] = node
	return str(node.get_path())


func remove(id: String) -> Variant:
	if not temporary.has(id):
		return DevCommands.fail("Temporary ID required")
	if is_instance_valid(temporary[id]):
		temporary[id].free()
	temporary.erase(id)
	return id


func clear() -> void:
	for id: String in temporary.keys():
		remove(id)


func transform_node(id: String, field: String, value: Vector3) -> Variant:
	if not temporary.has(id) or not is_instance_valid(temporary[id]):
		return DevCommands.fail("Temporary ID required")
	if (
			field == "scale" and (value[value.min_axis_index()] < 0.01
					or value[value.max_axis_index()] > 100)
	):
		return DevCommands.fail("Scale outside 0.01..100")
	temporary[id].set(field, value)
	return value


func set_flag(id: String, field: String, value: bool) -> Variant:
	var node := resolve(id)
	if node:
		for root: Node in temporary.values():
			if is_instance_valid(root) and (root == node or root.is_ancestor_of(node)):
				if field == "enabled":
					node.process_mode = (
							Node.PROCESS_MODE_INHERIT if value else Node.PROCESS_MODE_DISABLED
					)
				elif node is Node3D:
					node.visible = value
				else:
					return DevCommands.fail("Expected 3D node")
				return value
	return DevCommands.fail("Temporary subtree required")


func look(id: String, point: Vector3) -> Variant:
	var node := temporary.get(id) as Node3D
	if not is_instance_valid(node):
		return DevCommands.fail("Temporary ID required")
	var direction := point - node.global_position
	if direction.cross(Vector3.UP).is_zero_approx():
		return DevCommands.fail("Target must have horizontal separation")
	node.look_at(point)
	return node.rotation_degrees
