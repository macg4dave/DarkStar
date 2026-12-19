class_name OfficeLead
extends RefCounted


static func flex(start: Vector3, end: Vector3, length: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	var sag := sqrt(maxf(0.0, length * length - start.distance_squared_to(end))) * 0.45
	for i in 13:
		var t := i / 12.0
		var point := start.lerp(end, t)
		point.y = maxf(0.004, point.y - sag * 4.0 * t * (1.0 - t))
		points.append(point)
	return points


static func tube(points: PackedVector3Array, radius := 0.003) -> ImmediateMesh:
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var axis := a.direction_to(b)
		var u := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.UP).normalized()
		for j in 8:
			var n := u.rotated(axis, TAU * j / 8)
			var m := u.rotated(axis, TAU * (j + 1) / 8)
			for k: int in [0, 1, 2, 2, 1, 3]:
				var normal := n if k % 2 == 0 else m
				mesh.surface_set_normal(normal)
				mesh.surface_add_vertex((a if k < 2 else b) + normal * radius)
	mesh.surface_end()
	return mesh
