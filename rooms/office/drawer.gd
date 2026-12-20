class_name OfficeDrawer
extends AnimatableBody3D
## The tray runs along world X. The open top and interior remain free for loose objects.

const SPEED := 0.42
var item: Interactable
var closed: Vector3
var extension: float
## Moves the wear marks, so that the drawers do not look copied.
var variation := 0.0


func fit(at: Vector3, dimensions: Vector3) -> void:
	position = at
	closed = at
	extension = 0.46 * dimensions.x
	var prop := OfficeProp.new()
	prop.model = preload("res://rooms/office/models/drawer.glb")
	prop.rotation.y = PI / 2
	prop.scale = Vector3(dimensions.z, dimensions.y, dimensions.x)
	add_child(prop)
	for part: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		part.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		part.set_instance_shader_parameter("variation", variation)
		part.set_instance_shader_parameter("handled", Vector4(0, 0.04, 0.0095, 0.1))
	_panel(Vector3.ZERO, Vector3(0.019, 0.193, 0.401), dimensions)
	_panel(Vector3(-0.31, -0.082, 0), Vector3(0.6, 0.012, 0.362), dimensions)
	_panel(Vector3(-0.604, 0, 0), Vector3(0.012, 0.153, 0.338), dimensions)
	for side: float in [-0.175, 0.175]:
		_panel(Vector3(-0.31, 0, side), Vector3(0.6, 0.153, 0.012), dimensions)
	item = OfficeControl.make(self, "Drawer", "Open", "Close", false)
	item.changed.connect(_slide)
	item.restored.connect(_restore)
	set_physics_process(false)


func _panel(at: Vector3, size: Vector3, dimensions: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size * dimensions
	var part := CollisionShape3D.new()
	part.shape = shape
	part.position = at * dimensions
	add_child(part)


func _slide(_action: InteractionAction, _decision: Dictionary) -> void:
	set_physics_process(true)


func _restore() -> void:
	set_physics_process(false)
	position = closed + Vector3.RIGHT * clampf(position.x - closed.x, 0.0, extension)


func _physics_process(delta: float) -> void:
	var target := closed + Vector3.RIGHT * (extension if item.state.on else 0.0)
	var next := position.move_toward(target, SPEED * delta)
	if test_move(global_transform, next - position, null, 0.0002):
		item.state.on = not item.state.on
		set_physics_process(false)
		return
	position = next
	if next == target:
		set_physics_process(false)
