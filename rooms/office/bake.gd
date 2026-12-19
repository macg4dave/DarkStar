extends SceneTree
## Rebuild the bounced-light data after walls or large furniture change. Needs a graphics card:
## godot --path . --script rooms/office/bake.gd

const ROOM := "res://rooms/office/office.tscn"
const DATA := "res://rooms/office/bounce.res"

func _initialize() -> void:
	var room := (load(ROOM) as PackedScene).instantiate()
	root.add_child(room)
	for i in 10:
		await process_frame
	var bounce := room.get_node("Lighting/Bounce") as VoxelGI
	bounce.data = null
	bounce.bake(room)
	var error := ResourceSaver.save(bounce.data, DATA, ResourceSaver.FLAG_COMPRESS) if bounce.data else ERR_CANT_CREATE
	print("BAKED " if error == OK else "BAKE_FAILED ", error)
	quit(int(error != OK))
