class_name DevLaunch
extends SceneTree


func _initialize() -> void:
	if (
			not OS.is_debug_build() or OS.has_feature("release")
			or OS.get_environment("DARKSTAR_SESSION").length() != 64
	):
		print("DEBUG_DISABLED")
		quit(1)
		return
	var host: CanvasLayer = load("res://tests/dev/host.gd").new()
	root.add_child(host)
