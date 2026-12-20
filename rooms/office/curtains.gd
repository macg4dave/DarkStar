extends Node3D
## Gather both panels towards the ends of the rail, keeping their outside edges fixed.

signal opening_changed(fraction: float)

@export var window_model: OfficeProp
@export var dusk: Light3D
var panels: Array[MeshInstance3D] = []
var targets: Array[StaticBody3D] = []
var opening := 1.0
var daylight: float
var motion: Tween


func _ready() -> void:
	daylight = dusk.light_energy
	var rain := ShaderMaterial.new()
	rain.shader = preload("rain.gdshader")
	for pane: MeshInstance3D in window_model.find_children("*", "MeshInstance3D", true, false):
		for i in pane.mesh.get_surface_count():
			if pane.mesh.surface_get_material(i).resource_name == "glass":
				pane.set_surface_override_material(i, rain)
	for side: int in [-1, 1]:
		var mesh := window_model.find_child("Curtain%d" % side, true, false) as MeshInstance3D
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		panels.append(mesh)
		# A slight draught at the sill. Keep the header against the rail.
		var drift := mesh.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
		drift.set_ease(Tween.EASE_IN_OUT)
		drift.tween_method(_sway.bind(mesh), 0.0, 0.007, 3.9 + 0.45 * side)
		drift.tween_method(_sway.bind(mesh), 0.007, 0.0, 4.2 + 0.34 * side)
		var body := StaticBody3D.new()
		body.collision_layer = PropHandle.LOOSE
		body.collision_mask = 0
		body.name = "LeftCurtain" if side < 0 else "RightCurtain"
		var hit := CollisionShape3D.new()
		hit.shape = BoxShape3D.new()
		body.add_child(hit)
		add_child(body)
		targets.append(body)
		var item := OfficeControl.make(body, "Curtains", "Open", "Close", true)
		item.models = [mesh]
		item.changed.connect(_move.bind(item))
		item.restored.connect(_restore.bind(item))
	_set_opening(1.0)


func _sway(angle: float, mesh: MeshInstance3D) -> void:
	mesh.rotation.x = -angle
	mesh.position.z = 2.165 * sin(angle)


func _restore(item: Interactable) -> void:
	if motion:
		motion.kill()
	_set_opening(float(item.state.on))


func _move(_action: InteractionAction, _decision: Dictionary, item: Interactable) -> void:
	for target in targets:
		(target.get_node("Interactable") as Interactable).state.on = item.state.on
	if motion:
		motion.kill()
	motion = create_tween().set_trans(Tween.TRANS_SINE)
	motion.tween_method(_set_opening, opening, float(item.state.on), 0.7)


func _set_opening(value: float) -> void:
	opening = value
	opening_changed.emit(value)
	dusk.light_energy = daylight * lerpf(0.16, 1.0, value)
	var stretch := lerpf(2.6, 1.0, value)
	var width := stretch * 0.36
	for i in 2:
		var side := 2 * i - 1
		panels[i].scale.x = stretch
		panels[i].position.x = side * 0.93 * (1.0 - stretch)
		targets[i].position = Vector3(side * (0.93 - width * 0.5), 1.45, -1.92)
		var hit := targets[i].get_child(0) as CollisionShape3D
		(hit.shape as BoxShape3D).size = Vector3(width, 1.43, 0.046)
