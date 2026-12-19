extends RefCounted
## Pictures inside models must not need converting at every start. See tools/pack_textures.gd.

const FOLDER := "res://assets/office/"


func run(check: Callable) -> void:
	var count := 0
	for file in DirAccess.get_files_at(FOLDER):
		if file.get_extension() != "glb":
			continue
		var model := (load(FOLDER + file) as PackedScene).instantiate()
		for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			for i in part.mesh.get_surface_count():
				var material := part.mesh.surface_get_material(i) as BaseMaterial3D
				for slot in BaseMaterial3D.TEXTURE_MAX if material else 0:
					var texture := material.get_texture(slot) as PortableCompressedTexture2D
					if texture:
						count += 1
						check.call(texture.get_compression_mode()
								== PortableCompressedTexture2D.COMPRESSION_MODE_BPTC,
								"%s converts its pictures at every start" % file)
		model.free()
	check.call(count > 50, "Found only %d pictures in models" % count)
