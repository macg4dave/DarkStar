class_name OfficeLead
extends RefCounted
## Routes and draws flex. Slack hangs in gaps, rests on furniture and lies loosely on the floor.

const SIDES := 10
## How far from a corner the flex starts to turn.
const BEND := 0.03
## Height of the middle of a thin lead lying on each surface.
const FLOOR := 0.004
const CABINET := 0.604
const DESK := 0.734
## Where leads pass between the desk and the wall, clear of the skirting.
const WALL := -1.476
## Just behind the leg of the desk nearest the cabinet, where leads come out onto the floor.
const UNDER := -0.42


## A length of flex between two points. Slack sags, but not below the surface it rests on.
static func flex(start: Vector3, end: Vector3, length: float, rest := FLOOR) -> PackedVector3Array:
	var points := PackedVector3Array()
	var sag := sqrt(maxf(0.0, length * length - start.distance_squared_to(end))) * 0.45
	for i in 13:
		var t := i / 12.0
		var point := start.lerp(end, t)
		point.y = maxf(minf(rest, point.y), point.y - sag * 4.0 * t * (1.0 - t))
		points.append(point)
	return points


## Physically draped flex using the Rust XpbdCable solver with per-node Jolt surface collision.
static func flex_colliding(space: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3,
		length: float, radius := 0.003, segments := 14) -> PackedVector3Array:
	var cable := XpbdCable.new()
	cable.setup(start, end, length, segments, radius)
	var pts := cable.points()
	var sup := PackedFloat32Array()
	sup.resize(pts.size())
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = PropHandle.FIXED | PropHandle.LOOSE
	var grav := Vector3.DOWN * 9.81
	for pass_idx in 6:
		pts = cable.points()
		for i in pts.size():
			var p := pts[i]
			ray.from = Vector3(p.x, maxf(p.y, maxf(start.y, end.y)) + 0.05, p.z)
			ray.to = Vector3(p.x, minf(p.y, minf(start.y, end.y)) - 0.8, p.z)
			var hit := space.intersect_ray(ray)
			sup[i] = (hit.position as Vector3).y if hit else FLOOR - radius
		cable.step(1.0 / 30.0, grav, sup)
	return cable.points()


## Flex a little longer than the gap it crosses.
static func hang(start: Vector3, end: Vector3, slack: float, rest := FLOOR) -> PackedVector3Array:
	return flex(start, end, start.distance_to(end) + slack, rest)


## Flex dropped on a surface: one smooth curve through every point.
static func laid(points: PackedVector3Array) -> PackedVector3Array:
	var path := PackedVector3Array()
	for i in points.size() - 1:
		var before := points[maxi(i - 1, 0)]
		var after := points[mini(i + 2, points.size() - 1)]
		for k in 6:
			path.append(points[i].cubic_interpolate(points[i + 1], before, after, k / 6.0))
	path.append(points[-1])
	return path


## From the floor beside the cabinet, loosely under the desk, up the wall and onto the desk.
## Leads that wander by different amounts do not lie on top of each other.
static func behind_desk(end: Vector3, wander: float) -> PackedVector3Array:
	var out := Vector3(WALL, FLOOR, UNDER)
	var up := Vector3(WALL, FLOOR, end.z)
	var path := PackedVector3Array([Vector3(WALL, FLOOR, 0.28)])
	path.append_array(laid(PackedVector3Array([
		out,
		out.lerp(up, 0.3) + Vector3(wander, 0, 0),
		out.lerp(up, 0.65) + Vector3(wander * 0.45, 0, 0),
		up])))
	path.append(Vector3(WALL, 0.13, end.z))
	path.append_array(hang(Vector3(-1.494, 0.745, end.z), end, 0.04, DESK))
	return path


## One closed skin along the whole path, so bends neither split nor flatten.
static func tube(points: PackedVector3Array, radius := 0.003) -> ArrayMesh:
	var path := rounded(points)
	var places := PackedVector3Array()
	var normals := PackedVector3Array()
	var order := PackedInt32Array()
	var side := Vector3.ZERO
	for i in path.size():
		var ahead := path[maxi(i - 1, 0)].direction_to(path[mini(i + 1, path.size() - 1)])
		if i == 0:
			side = ahead.cross(Vector3.RIGHT if absf(ahead.x) < 0.9 else Vector3.UP)
		# Carry the same side along, so the skin does not twist.
		side = side.slide(ahead).normalized()
		for j in SIDES:
			var normal := side.rotated(ahead, TAU * j / SIDES)
			places.append(path[i] + normal * radius)
			normals.append(normal)
			if i == 0:
				continue
			var here := i * SIDES + j
			var next := i * SIDES + (j + 1) % SIDES
			order.append_array([here, next - SIDES, here - SIDES, here, next, next - SIDES])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = places
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Flex cannot turn sharply. Replace every corner with a short curve.
static func rounded(points: PackedVector3Array) -> PackedVector3Array:
	var path := PackedVector3Array([points[0]])
	for i in range(1, points.size() - 1):
		var at := points[i]
		var back := at.distance_to(points[i - 1])
		var on := at.distance_to(points[i + 1])
		if minf(back, on) < 0.0005:
			continue
		var a := at.move_toward(points[i - 1], minf(BEND, back * 0.45))
		var b := at.move_toward(points[i + 1], minf(BEND, on * 0.45))
		for k in 5:
			var t := k / 4.0
			path.append(a.lerp(at, t).lerp(at.lerp(b, t), t))
	path.append(points[-1])
	return path
