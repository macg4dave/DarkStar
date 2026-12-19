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
	print("STAGE bake")
	bounce.data = null
	bounce.bake(room)
	if bounce.data:
		# A new bake starts from defaults. Without interior, sky light soaks through the walls.
		bounce.data.interior = true
		# Carry light further across the room, and lift samples off surfaces that light themselves.
		bounce.data.propagation = 0.75
		bounce.data.normal_bias = 1.0
	var error := (
			ResourceSaver.save(bounce.data, DATA, ResourceSaver.FLAG_COMPRESS) if bounce.data
			else ERR_CANT_CREATE
	)
	print("BAKED" if error == OK else "BAKE_FAILED %s" % error_string(error))
	quit(int(error != OK))
