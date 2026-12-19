extends SceneTree

var failures: int = 0

func check(condition: bool, context: String) -> void:
	if not condition:
		failures += 1
		push_error(context)

func is_source(path: String) -> bool:
	return path.get_extension().to_lower() in ["gd", "tscn", "tres", "res", "scn", "glb", "gltf"]

func scan(folder: String) -> void:
	if FileAccess.file_exists(folder.path_join(".gdignore")):
		return
	for entry: String in DirAccess.get_directories_at(folder):
		if not entry.begins_with("."):
			scan(folder.path_join(entry))
	for entry: String in DirAccess.get_files_at(folder):
		var path := folder.path_join(entry)
		if not is_source(path):
			continue
		var resource := load(path)
		check(resource != null, path)
		if resource is GDScript:
			check(resource.can_instantiate() or resource.is_abstract(), path)
		if resource is PackedScene:
			var instance: Node = resource.instantiate()
			check(instance != null, path)
			if instance:
				instance.free()
		if entry.begins_with("test_") and resource is GDScript:
			var suite: Object = resource.new()
			suite.call("run", check)

func _initialize() -> void:
	check(is_source("a.b.tres") and is_source("scene.tscn"), "Missed native resources")
	check(not is_source("scene.tscn.tmp") and not is_source("a.glb.import"), "Scanned metadata")
	scan("res://")
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	var main := scene.instantiate()
	check(main is Node3D, "Expected a 3D entry scene")
	main.free()
	print("CHECKS_COMPLETE failures=", failures)
	quit(int(failures > 0))
