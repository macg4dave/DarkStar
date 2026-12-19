extends Node3D

const BOX := preload("res://tests/dev/box.tscn")
var registry := ContentRegistry.new()
@onready var player := Interactor.new()
@onready var camera: Camera3D = $Camera
@onready var walker := CharacterBody3D.new()
var popup: DialoguePopup
var events := 0
var cursor := Vector2.ZERO
var samples := 0


func _ready() -> void:
	var errors := registry.discover("res://tests/content")
	if errors:
		push_error(str(errors))
		return
	var capsule := CapsuleShape3D.new()
	capsule.height = 1.3
	capsule.radius = 0.2
	var collider := CollisionShape3D.new()
	collider.shape = capsule
	collider.position.y = 0.66
	walker.add_child(collider)
	add_child(walker)
	player.probe.exclude.append(walker.get_rid())
	camera.add_child(player)
	var hud := preload("res://ui/interaction_prompt.gd").new()
	hud.player = player
	add_child(hud)
	var floor_body := BOX.instantiate() as StaticBody3D
	floor_body.scale = Vector3(12, 0.1, 12)
	floor_body.position.y = -0.05
	add_child(floor_body)
	var door := make("door", Vector3(0, 1.24, -2), Vector3(1.19, 2.47, 0.28),
			["open", "close", "secure", "examine"], {"open": false, "locked": false}, "door")
	motion(door, Vector3.ZERO, Vector3(0, 1.3, 0), Vector3(-0.59, 0, 0))
	var handle := Marker3D.new()
	handle.name = "Handle"
	handle.position = Vector3(0.42, 0, 0.14)
	door.add_child(handle)
	door.points.append(handle)
	var lock := Marker3D.new()
	lock.name = "Lock"
	lock.position = Vector3(0.42, -0.48, 0.14)
	door.add_child(lock)
	door.points.append(lock)
	furnish()


func furnish() -> void:
	var drawer := make("drawer", Vector3(1.6, 0.8, -1.25), Vector3(0.65, 0.25, 0.45),
			["open", "close", "search"], {"open": false, "locked": false, "searched": false})
	motion(drawer, Vector3(0, 0, 0.38))
	var button := make("switch", Vector3(1.9, 1, 0), Vector3(0.12, 0.16, 0.08), ["press", "off"],
			{"on": false})
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(1, 2, 0)
	lamp.visible = false
	add_child(lamp)
	button.changed.connect(
			func(_a: InteractionAction, _d: Dictionary) -> void: lamp.visible = button.state.on)
	button.restored.connect(func() -> void: lamp.visible = button.state.on)
	make("parcel", Vector3(1.3, 0.17, 1), Vector3.ONE * 0.34, ["carry", "examine"], {})
	make("document", Vector3(0, 0.8, 1.6), Vector3(0.3, 0.42, 0.02), ["read", "examine"],
			{"read": false, "text": "Test note • Drawer 01"})
	var desk := preload("res://prefabs/demo/objects/desk.tscn").instantiate() as Node3D
	desk.position = Vector3(-2, 0, 0)
	desk.rotation.y = PI / 2
	var support := BOX.instantiate() as StaticBody3D
	support.position = Vector3(-2, 0.375, 0)
	support.scale = Vector3(0.76, 0.75, 1.44)
	support.get_node("Mesh").visible = false
	add_child(support)
	add_child(desk)
	for i in 2:
		var screen := make("screen%d" % i, Vector3(-2, 0.98, -0.33 + i * 0.66),
				Vector3(0.59, 0.44, 0.16), ["operate", "off", "power"], {"on": true}, "monitor")
		screen.routed.connect(route.bind(screen))
	popup = DialoguePopup.new()
	popup.interactor = player
	add_child(popup)
	var intercom := make("intercom", Vector3(-1.4, 1.1, 1.4), Vector3(0.2, 0.3, 0.06), ["talk"], {})
	var trigger := DialogueTrigger.new()
	trigger.popup = popup
	trigger.dialogue = registry.get_definition(&"dialogue_demo") as DialogueScript
	intercom.get_parent().add_child(trigger)


func route(event: InputEvent, screen: Interactable) -> void:
	if event is InputEventMouse:
		cursor = event.position
	if event is InputEventKey or event is InputEventMouseButton:
		events += 1
	screen.set_meta("preview", "%s  %s  events %d" % [screen.title, cursor, events])


func make(id: String, at: Vector3, size: Vector3, ids: Array, initial: Dictionary,
		model := "") -> Interactable:
	var body: PhysicsBody3D
	if "carry" in ids:
		body = CarryBody.new()
	else:
		body = StaticBody3D.new()
	body.name = id.left(1).to_upper() + id.substr(1)
	body.position = at
	body.rotation.y = atan2(-at.x, -at.z)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	if model:
		var scene := load("res://prefabs/demo/objects/%s.tscn" % model) as PackedScene
		var art := scene.instantiate() as Node3D
		art.position.y = -size.y / 2
		body.add_child(art)
	else:
		var mesh := MeshInstance3D.new()
		var cube := BoxMesh.new()
		cube.size = size
		mesh.mesh = cube
		body.add_child(mesh)
	var item := Interactable.new()
	item.name = "Interactable"
	item.entity_id = id
	item.definition_id = model if model else id
	item.title = id.capitalize()
	item.state = initial
	for key: String in ids:
		item.actions.append(registry.get_definition(key) as InteractionAction)
	body.add_child(item)
	add_child(body)
	return item


func motion(item: Interactable, travel: Vector3, turn := Vector3.ZERO,
		pivot := Vector3.ZERO) -> void:
	var drive := StateMotion.new()
	drive.travel = travel
	drive.turn = turn
	drive.pivot = pivot
	item.get_parent().add_child(drive)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		camera.rotation.y -= event.screen_relative.x * 0.004
		camera.rotation.x = clampf(camera.rotation.x - event.screen_relative.y * 0.004, -1.5, 1.5)


func _physics_process(delta: float) -> void:
	if player.captured or get_viewport().gui_get_focus_owner():
		return
	var movement := Input.get_vector("walk_left", "walk_right", "walk_forward", "walk_back")
	var step := Basis(Vector3.UP, camera.rotation.y) * Vector3(movement.x, 0,
			movement.y) * delta * 1.5
	if not step.is_zero_approx():
		walker.move_and_collide(step)
		camera.position = walker.position + Vector3.UP * 1.05


func fixture(key: String) -> bool:
	match key:
		"screen":
			var click := InputEventMouseButton.new()
			click.position = get_viewport().get_visible_rect().size / 2
			click.button_index = MOUSE_BUTTON_LEFT
			var letter := InputEventKey.new()
			letter.physical_keycode = KEY_Q
			for event: InputEvent in [click, letter]:
				event.pressed = true
				get_viewport().push_input(event, true)
				event.pressed = false
				get_viewport().push_input(event, true)
		"unplug":
			$Screen0/Interactable.state.on = false
		"remove":
			$Screen1.queue_free()
		"small":
			make("token", Vector3(0.032, 1.05, -1.45), Vector3.ONE * 0.03, ["examine"], {})
		"far":
			camera.position.z = 1.2
			walker.position.z = 1.2
		"hundred", "thousand":
			var count := 100 if key == "hundred" else 1000
			while samples < count:
				var at := Vector3(samples % 40 - 20, 1, -4 - floorf(samples / 40.0))
				make("sample%d" % samples, at, Vector3.ONE * 0.25, ["examine"], {})
				samples += 1
	return true
