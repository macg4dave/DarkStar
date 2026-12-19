extends Node

signal requested
var station: String
var pipe: FileAccess
var task := Thread.new()
var pid := 0
var texture: ImageTexture
var material := StandardMaterial3D.new()
var panel := TextureRect.new()
var screen: Interactable
var buttons := 0
var details := {}
var waiting := false
var next_frame := 0
var closing := false


func setup(id: String, target: Interactable) -> void:
	station = id
	screen = target
	screen.activity.connect(activity)
	screen.routed.connect(route)
	var quad := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.54, 0.31)
	quad.mesh = mesh
	quad.position = Vector3(0, 0.04, 0.081)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.BLACK
	quad.material_override = material
	screen.add_child(quad)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	panel.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.hide()
	add_child(panel)


func activity(action: InteractionAction, phase: String, _elapsed: float) -> void:
	if action.id != &"operate" or phase == "updated":
		return
	panel.visible = phase == "started"
	if panel.visible:
		start()
	else:
		buttons = 0
		send({"op": "release"})


func start() -> void:
	if pid:
		return
	var path := ProjectSettings.globalize_path("res://tools/vm/target/release/darkvm.exe")
	var process := OS.execute_with_pipe(path, [station])
	if process.is_empty():
		details.error = "Build darkvm first"
		return
	pipe = process.stdio
	pid = process.pid
	details = {"state": "starting"}
	closing = false
	waiting = false
	task.start(receive.bind(pipe))


func receive(channel: FileAccess) -> void:
	while channel.is_open():
		var line := channel.get_line()
		if line.is_empty():
			print("EOF ", channel.get_error())
			break
		var packet: Variant = JSON.parse_string(line)
		if not packet is Dictionary:
			print("BAD ", line.left(60))
			break
		if packet.has("w"):
			var size := int(packet.w) * int(packet.h) * 3
			var rgb := PackedByteArray()
			while rgb.size() < size:
				var part := channel.get_buffer(mini(65536, size - rgb.size()))
				if part.is_empty():
					break
				rgb.append_array(part)
			if rgb.size() != size:
				print("SHORT ", rgb.size(), "/", size)
				break
			update_frame.call_deferred(int(packet.w), int(packet.h), rgb)
		else:
			report.call_deferred(packet)


func report(packet: Dictionary) -> void:
	details.merge(packet, true)
	if packet.has("pid"):
		details.state = "running"
	if packet.has("guest"):
		details[packet.guest] = true
	if packet.get("door") == true and not closing:
		requested.emit()


func update_frame(w: int, h: int, rgb: PackedByteArray) -> void:
	var start_us := Time.get_ticks_usec()
	var image := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, rgb)
	if texture and texture.get_size() == Vector2(w, h):
		texture.update(image)
	else:
		texture = ImageTexture.create_from_image(image)
		panel.texture = texture
		material.albedo_texture = texture
		screen.surface_size = Vector2(w, h)
		var scale_factor := minf(0.54 / w, 0.31 / h)
		(screen.get_child(screen.get_child_count() - 1).mesh as QuadMesh).size = Vector2(w,
				h) * scale_factor
	details.upload_us = Time.get_ticks_usec() - start_us
	details.resolution = [w, h]
	waiting = false


func send(message: Dictionary) -> void:
	if pid and not closing:
		pipe.store_line(JSON.stringify(message))


func _process(_delta: float) -> void:
	material.albedo_color = Color.WHITE if screen.state.on and pid else Color.BLACK
	if not pid:
		return
	if not task.is_alive():
		task.wait_to_finish()
		pipe.close()
		pid = 0
		details.state = "stopped"
		panel.texture = null
		texture = null
		return
	if not waiting and screen.state.on and Time.get_ticks_msec() >= next_frame:
		var camera := get_viewport().get_camera_3d()
		if panel.visible or camera.is_position_in_frustum(screen.global_position):
			waiting = true
			send({"op": "frame"})
			next_frame = Time.get_ticks_msec() + (30 if panel.visible else 500)


func stop() -> void:
	send({"op": "off"})
	closing = true


func _exit_tree() -> void:
	stop()
	if task.is_started():
		task.wait_to_finish()


func route(event: InputEvent) -> void:
	if event is InputEventKey and not event.echo:
		var codes := {KEY_SHIFT: 0xffe1, KEY_CTRL: 0xffe3, KEY_ALT: 0xffe9, KEY_TAB: 0xff09,
			KEY_ENTER: 0xff0d, KEY_BACKSPACE: 0xff08, KEY_DELETE: 0xffff, KEY_LEFT: 0xff51,
			KEY_UP: 0xff52, KEY_RIGHT: 0xff53, KEY_DOWN: 0xff54, KEY_HOME: 0xff50, KEY_END: 0xff57}
		var key: int = codes.get(event.keycode, event.keycode)
		if key >= 65 and key <= 90:
			key += 32
		if key > 0 and key <= 65535:
			send({"op": "key", "code": key, "down": event.pressed})
	elif event is InputEventMouse:
		var size := screen.surface_size
		var ratio := minf(panel.size.x / size.x, panel.size.y / size.y)
		if ratio <= 0:
			return
		var pos: Vector2 = (event.position * panel.size / size
				- (panel.size - size * ratio) / 2) / ratio
		if event is InputEventMouseButton:
			var mask: int = {1: 1, 2: 4, 3: 2, 4: 8, 5: 16}.get(event.button_index, 0)
			buttons = buttons | mask if event.pressed else buttons & ~mask
		send({"op": "pointer", "x": clampi(int(pos.x), 0, int(size.x) - 1),
			"y": clampi(int(pos.y), 0, int(size.y) - 1), "buttons": buttons})
