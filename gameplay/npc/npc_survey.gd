class_name NpcSurvey
extends RefCounted


# Reads activity spots and devices out of a region scene. Works off-tree, so unloaded regions can be
# simulated.
static func frame(node: Node3D, root: Node3D) -> Transform3D:
	var result := node.transform
	var parent := node.get_parent()
	while node != root and parent is Node3D:
		result = parent.transform * result
		if parent == root:
			break
		parent = parent.get_parent()
	return result


static func slug(node: Node, root: Node) -> String:
	return "_".join(Array(str(root.get_path_to(node)).split("/")).map(
			func(part: String) -> String: return part.to_snake_case()))


static func scan(root: Node3D, site: NpcSite, routes: NpcRoutes) -> Dictionary:
	var found := {"spots": {}, "devices": {}, "errors": PackedStringArray()}
	for body: Node in root.find_children("*", "Node3D", true, false):
		if body is Interactable:
			var at := frame(body, root).origin
			found.devices[body.entity_id] = {"place": routes.locate(at, site.region),
				"position": at, "region": site.region,
				"definition": body.definition_id,
				"actions": body.actions.map(
						func(a: InteractionAction) -> String: return String(a.id)),
				"normal": site.observable.get(body.definition_id, {})}
		for profile in site.profiles:
			if body.scene_file_path != profile.prefab:
				continue
			if not body.has_node(profile.marker):
				found.errors.append("%s lacks marker %s" % [body.name, profile.marker])
				continue
			var pose := frame(body, root)
			var approach: Vector3 = pose * profile.approach
			var item := body.find_child("Interactable", true, false) as Interactable
			var place := routes.locate(approach, site.region)
			if place == "" or (profile.needs and not item):
				found.errors.append("%s is outside every place or has no device" % body.name)
				continue
			found.spots[slug(body, root)] = {"place": place, "position": approach,
				"pose": pose * profile.pose,
				"facing": pose.basis.get_euler().y + deg_to_rad(profile.facing_degrees),
				"capabilities": Array(profile.capabilities),
				"capacity": profile.capacity,
				"slots": Array(profile.slots).map(
						func(v: Vector3) -> Vector3: return pose.basis * v),
				"device": item.entity_id if item else "", "needs": profile.needs}
	return found
