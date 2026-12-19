class_name OfficeLead
extends RefCounted

const SIDES := 10
## How far from a corner the flex starts to turn.
const BEND := 0.03


static func flex(start: Vector3, end: Vector3, length: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	var sag := sqrt(maxf(0.0, length * length - start.distance_squared_to(end))) * 0.45
	for i in 13:
		var t := i / 12.0
		var point := start.lerp(end, t)
		point.y = maxf(0.004, point.y - sag * 4.0 * t * (1.0 - t))
		points.append(point)
	return points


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
