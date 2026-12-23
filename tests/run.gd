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


func check_script(path: String) -> bool:
	var resource := load(path)
	check(resource != null, path)
	if resource is GDScript:
		check(resource.can_instantiate() or resource.is_abstract(), path)
		return true
	check(false, "Expected GDScript: " + path)
	return false


func scan_scripts(folder: String) -> int:
	if FileAccess.file_exists(folder.path_join(".gdignore")):
		return 0
	var count := 0
	for entry: String in DirAccess.get_directories_at(folder):
		if not entry.begins_with("."):
			count += scan_scripts(folder.path_join(entry))
	for entry: String in DirAccess.get_files_at(folder):
		if entry.get_extension().to_lower() == "gd":
			check_script(folder.path_join(entry))
			count += 1
	return count


func _initialize() -> void:
	check(is_source("a.b.tres") and is_source("scene.tscn"), "Missed native resources")
	check(not is_source("scene.tscn.tmp") and not is_source("a.glb.import"), "Scanned metadata")
	var selected := OS.get_cmdline_user_args()
	if not selected.is_empty() and selected[0] == "--syntax":
		var count := 0
		if selected.size() > 1:
			for i in range(1, selected.size()):
				check_script(selected[i])
				count += 1
		else:
			count = scan_scripts("res://")
		print(("SYNTAX_OK count=%d" % count) if failures == 0 else ("SYNTAX_FAILED failures=%d" % failures))
		quit(int(failures > 0))
		return
	if not selected.is_empty():
		for name in selected:
			var path := "res://tests/test_%s.gd" % name
			if not name.is_valid_ascii_identifier() or not ResourceLoader.exists(path):
				check(false, "Unknown suite " + name)
				continue
			var suite: RefCounted = load(path).new()
			suite.call("run", check)
		print("CHECKS_COMPLETE failures=", failures)
		quit(int(failures > 0))
		return
	scan("res://")
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	var main := scene.instantiate()
	check(main is Node3D, "Expected a 3D entry scene")
	main.free()
	print("CHECKS_COMPLETE failures=", failures)
	quit(int(failures > 0))
