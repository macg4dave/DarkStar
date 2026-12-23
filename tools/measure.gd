extends SceneTree


func measure(node: Node, parent: Transform3D, info: Dictionary) -> void:
	var frame := parent
	if node is Node3D:
		frame *= node.transform
	if node is MeshInstance3D and node.mesh:
		var box: AABB = frame * node.get_aabb()
		info.box = info.box.merge(box) if info.has("box") else box
		for surface: int in node.mesh.get_surface_count():
			var mat: Material = node.get_active_material(surface)
			if mat:
				var label := mat.resource_name if mat.resource_name else mat.get_class()
				if label not in info.materials:
					info.materials.append(label)
				if mat is BaseMaterial3D and mat.albedo_texture:
					info.max_texture = maxi(info.max_texture, mat.albedo_texture.get_width())
			var count: int = node.mesh.surface_get_array_index_len(surface)
			info.triangles += int((count if count > 0
					else node.mesh.surface_get_array_len(surface)) / 3.0)
	if node is Skeleton3D:
		info.bones += node.get_bone_count()
	if node is AnimationPlayer:
		info.animations.append_array(node.get_animation_list())
	for child: Node in node.get_children():
		measure(child, frame, info)


func _initialize() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(
			"res://source_assets/catalogue.json"))
	if not parsed is Array:
		push_error("Cannot parse source_assets/catalogue.json")
		quit(1)
		return
	var rows: Array = parsed
	for row: Dictionary in rows:
		var resource := load("res://" + str(row.path))
		if not resource:
			push_error("Cannot load " + str(row.path))
			quit(1)
			return
		if resource is PackedScene:
			var instance: Node = resource.instantiate()
			var info := {"materials": [], "triangles": 0, "max_texture": 0, "bones": 0,
				"animations": []}
			measure(instance, Transform3D.IDENTITY, info)
			instance.free()
			if not info.has("box") or info.triangles == 0:
				push_error("No geometry in " + row.id)
				quit(1)
				return
			var box: AABB = info.box
			info.erase("box")
			var size: Vector3 = box.size * float(row.scale)
			info.dimensions = [size.x, size.y, size.z]
			var offset: Vector3 = -Vector3(box.get_center().x, box.position.y,
					box.get_center().z) * float(row.scale)
			info.offset = [offset.x, offset.y, offset.z]
			row.merge(info, true)
			row.optimisation = (
					"Godot import LOD"
					if "meshes/generate_lods=true" in FileAccess.get_file_as_string("res://"
							+ str(row.path) + ".import") else "source mesh"
			)
			print(row.id, " ", size, " ", info.triangles, " tris ", info.max_texture)
		row.status = "imported"
	var output := FileAccess.open("res://.local/measured.json", FileAccess.WRITE)
	if not output:
		push_error("Cannot write res://.local/measured.json")
		quit(1)
		return
	output.store_string(JSON.stringify(rows, "  ", true, true) + "\n")
	output.close()
	print("MEASURED")
	quit()
