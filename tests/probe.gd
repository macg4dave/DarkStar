extends Node3D


func _ready() -> void:
	var model := load("res://tests/generated/cube.glb") as PackedScene
	var cube := model.instantiate() as Node3D
	add_child(cube)
	var mesh := cube.find_child("ProbeCube", true, false) as MeshInstance3D
	if mesh == null or not mesh.get_aabb().size.is_equal_approx(Vector3.ONE * 2.0):
		push_error("Expected an imported two-unit cube")
		get_tree().quit(1)
		return
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(3, 2, 4)
	camera.look_at(Vector3.ZERO)
	var light := DirectionalLight3D.new()
	add_child(light)
	light.rotation_degrees = Vector3(-45, 30, 0)
	get_tree().create_timer(45).timeout.connect(get_tree().quit)
	print("IMPORT_OK")


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_SPACE:
		name = "InputConfirmed"
		print("INPUT_OK")
