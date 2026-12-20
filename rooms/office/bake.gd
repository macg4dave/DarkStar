extends SceneTree
## Rebuild the bounced-light data after walls or large furniture change. Needs a graphics card:
## godot --path . --script rooms/office/bake.gd

const ROOM := "res://rooms/office/office.tscn"
const DATA := "res://rooms/office/bounce.res"


func _initialize() -> void:
	print("STAGE load")
	var scene := load(ROOM) as PackedScene
	var room := scene.instantiate() if scene else null
	var bounce := room.get_node_or_null("Lighting/Bounce") as VoxelGI if room else null
	if not bounce:
		print("BAKE_FAILED no room or no Bounce node")
		quit(1)
		return
	root.add_child(room)
	for i in 10:
		await process_frame
	print("STAGE colours %d" % _show_colours(room))
	print("STAGE bake")
	bounce.data = null
	bounce.bake(room)
	if bounce.data:
		# A new bake starts from defaults. Without interior, sky light soaks through the walls.
		bounce.data.interior = true
		# Carry light further across the room, and lift samples off surfaces that light themselves.
		bounce.data.energy = 1.1
		bounce.data.propagation = 0.7
		bounce.data.normal_bias = 1.0
	var error := (
			ResourceSaver.save(bounce.data, DATA, ResourceSaver.FLAG_COMPRESS) if bounce.data
			else ERR_CANT_CREATE
	)
	print("BAKED" if error == OK else "BAKE_FAILED %s" % error_string(error))
	quit(int(error != OK))


## The baker reads colours only from standard materials. Stand in for every shader with its average
## colour, or the walls, carpet and wood would bounce light that does not match them.
func _show_colours(room: Node) -> int:
	var made: Dictionary[Material, StandardMaterial3D] = {}
	for mesh: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		if mesh.material_override is ShaderMaterial:
			mesh.material_override = _plain(mesh.material_override as ShaderMaterial, made)
			continue
		for i in mesh.mesh.get_surface_count() if mesh.mesh else 0:
			var finish := mesh.get_active_material(i) as ShaderMaterial
			if finish:
				mesh.set_surface_override_material(i, _plain(finish, made))
	return made.size()


func _plain(finish: ShaderMaterial, made: Dictionary[Material, StandardMaterial3D]) -> Material:
	if made.has(finish):
		return made[finish]
	var plain := StandardMaterial3D.new()
	var tint: Variant = finish.get_shader_parameter("tint")
	plain.albedo_color = tint if tint is Color else Color(0.05, 0.05, 0.05)
	var picture := finish.get_shader_parameter("color_map") as Texture2D
	if picture:
		var image := picture.get_image()
		image.decompress()
		image.convert(Image.FORMAT_RGBA8)
		image.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
		plain.albedo_color *= image.get_pixel(0, 0)
	made[finish] = plain
	return plain
