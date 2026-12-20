class_name InteractionProbe
extends RefCounted

var point: StringName
var reason := ""
var hit_position: Vector3
var rays := 0
var exclude: Array[RID] = []


## Look along forward, a unit vector, for the nearest usable item.
func scan(
	camera: Camera3D, forward: Vector3, previous: Interactable, distance: float, mask: int
) -> Interactable:
	rays = 0
	point = &""
	reason = "No hit"
	var start := camera.global_position
	hit_position = start + forward * distance
	var space := camera.get_world_3d().direct_space_state
	var best: Interactable
	var score := INF
	var limit := distance
	var direct := false
	for offset: Vector2 in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var end := start + forward * distance + camera.global_basis * Vector3(offset.x, offset.y,
				0) * distance * 0.022
		var query := PhysicsRayQueryParameters3D.create(start, end, mask, exclude)
		query.hit_from_inside = true
		var hit := space.intersect_ray(query)
		rays += 1
		if hit.is_empty():
			continue
		var depth := start.distance_to(hit.position)
		if offset == Vector2.ZERO:
			limit = depth + 0.025
			reason = "Blocked"
			hit_position = hit.position
		var item := hit.collider.get_node_or_null("Interactable") as Interactable
		if (
				not item or item.is_queued_for_deletion() or hit.collider.is_queued_for_deletion()
				or depth > limit
		):
			continue
		if depth > item.reach:
			reason = "Out of reach"
			continue
		var candidate := depth + (0.0 if offset == Vector2.ZERO else 0.06)
		# Keeping the previous target must not outweigh what is in the middle now.
		if item == previous and not direct:
			candidate -= 0.035
		if candidate >= score:
			continue
		score = candidate
		best = item
		hit_position = hit.position
		direct = direct or offset == Vector2.ZERO
	if best:
		reason = ""
		var nearest := INF
		for marker in best.points:
			var gap := marker.global_position.distance_to(hit_position)
			if marker is TouchPart:
				gap = (marker as TouchPart).away(hit_position)
				if gap > TouchPart.MARGIN:
					continue
			if gap < nearest:
				point = marker.name
				nearest = gap
	return best
