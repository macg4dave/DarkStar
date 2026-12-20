extends Node3D

## Collision-only targets for capabilities absent from the office. Use its player and camera.
const TEST_LAYER := 4
var registry := ContentRegistry.new()
var player: Interactor
var camera: Camera3D
var events := 0
var cursor := Vector2.ZERO
var samples := 0


func _ready() -> void:
	var errors := registry.discover("res://tests/content")
	if errors:
		push_error(str(errors))
		return
	var walker := get_parent().get_node("Player") as Player
	walker.set_physics_process(false)
	walker.set_process_unhandled_input(false)
	camera = walker.eyes
	camera.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.05, 0))
	camera.fov = 75
	player = walker.interactor
	player.pointer_only = false
	player.mask = TEST_LAYER
	var timer: Timer = get_parent().get_node("Telephone").timer
	timer.stop()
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
	make("switch", Vector3(1.9, 1, 0), Vector3(0.12, 0.16, 0.08), ["press", "off"],
			{"on": false})
	make("ground", Vector3(0, -0.05, 0), Vector3(8, 0.1, 8), [], {})
	make("parcel", Vector3(1.3, 0.17, 1), Vector3.ONE * 0.34, ["carry", "examine"], {})
	make("document", Vector3(0, 0.8, 1.6), Vector3(0.3, 0.42, 0.02), ["read", "examine"],
			{"read": false, "text": "Test note • Drawer 01"})
	for i in 2:
		var screen := make("screen%d" % i, Vector3(-2, 0.98, -0.33 + i * 0.66),
				Vector3(0.59, 0.44, 0.16), ["operate", "off", "power"], {"on": true}, "monitor")
		screen.routed.connect(route.bind(screen))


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
	body.collision_layer = TEST_LAYER
	body.collision_mask = TEST_LAYER
	if ids.is_empty():
		add_child(body)
		return null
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


func fixture(key: String) -> bool:
	match key:
		"block":
			make("wall", Vector3(0, 1, -1), Vector3.ONE, [], {})
		"clear":
			$Wall.queue_free()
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
			camera.global_position.z = 1.2
		"hundred", "thousand":
			var count := 100 if key == "hundred" else 1000
			while samples < count:
				var at := Vector3(samples % 40 - 20, 1, -4 - floorf(samples / 40.0))
				make("sample%d" % samples, at, Vector3.ONE * 0.25, ["examine"], {})
				samples += 1
	return true
