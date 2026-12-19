@tool
extends EditorScenePostImport
## Stores the pictures inside a model in the format the graphics card reads. The compact format of
## Godot has to be converted at every start, which took most of the time to load the office.

const MODE := PortableCompressedTexture2D.COMPRESSION_MODE_BPTC
var _packed: Dictionary[Texture2D, Texture2D] = {}


func _post_import(scene: Node) -> Object:
	var parts := scene.find_children("*", "MeshInstance3D", true, false)
	if scene is MeshInstance3D:
		parts.append(scene)
	for part: MeshInstance3D in parts:
		for i in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(i) as BaseMaterial3D
			if material:
				_pack_material(material)
	return scene


func _pack_material(material: BaseMaterial3D) -> void:
	for slot in BaseMaterial3D.TEXTURE_MAX:
		var source := material.get_texture(slot)
		if source and not source is PortableCompressedTexture2D:
			material.set_texture(slot, _pack(source, slot == BaseMaterial3D.TEXTURE_NORMAL))


func _pack(source: Texture2D, normal: bool) -> Texture2D:
	if not _packed.has(source):
		var image := source.get_image()
		image.generate_mipmaps(normal)
		var texture := PortableCompressedTexture2D.new()
		texture.create_from_image(image, MODE, normal)
		_packed[source] = texture
	return _packed[source]
