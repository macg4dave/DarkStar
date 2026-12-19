extends SceneTree
## godot --headless --path . --script tests/office_lived.gd

var room: Node
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _use(path: String, index := 0) -> void:
	var item := room.get_node(path + "/Interactable") as Interactable
	var choices := item.available(&"")
	_check(choices.size() > index, "Action not available on " + path)
	if choices.size() > index:
		item.commit(choices[index], {})


func _run() -> void:
	print("STAGE load")
	room = preload("res://rooms/office/office.tscn").instantiate()
	root.add_child(room)
	# Where things were put, before physics can move them.
	var placed := {}
	for body: Node in room.get_node("Furnishings").get_children():
		if body is LooseProp:
			placed[body] = body.position
	var save := room.get_node("RoomSave") as OfficeSave
	save.development = true
	save.campaign = "fixture_%d" % Time.get_ticks_usec()
	var pc := room.get_node("Computer") as DeskComputer
	_check(save.load_room().has("error"), "Unexpected initial save")
	pc.machine.state = VirtualMachine.State.RUNNING
	_check(save.save_room().has("error"), "Saved a running guest")
	pc.machine.state = VirtualMachine.State.OFF
	for i in 5:
		await physics_frame
	print("STAGE settled")
	for i in 90:
		await physics_frame
	for body: LooseProp in placed:
		_check(body.position.distance_to(placed[body]) < 0.01,
				"%s fell from %s to %s" % [body.name, placed[body], body.position])
	print("STAGE calculator and printer")
	var calc := room.get_node("Clutter/Calculator/Interactable") as Interactable
	for digit: String in ["2", "+", "3", "="]:
		var point := StringName("Button%d" % DeskCalculator.KEYS.find(digit))
		var key := calc.available(point)[0]
		calc.commit(key, {})
	_check(float(calc.state.display) == 5, "Calculator total")
	var printer := room.get_node("Electrics/Inkjet") as OfficePrinter
	_check(printer.feed.available(&"").is_empty(), "Printer feeds while off")
	_use("Electrics/PrinterPower")
	_use("Electrics/Inkjet/PrinterCover")
	_check(printer.feed.available(&"").is_empty(), "Printer feeds with lid raised")
	_use("Electrics/Inkjet/PrinterCover")
	_use("Electrics/Inkjet/PaperFeed")
	_use("Furnishings/DeskDrawer0")
	_use("Electrics/MonitorPlug")
	_use("Electrics/CeilingSwitch")
	_use("Furnishings/RollingChair", 2)
	var chair := room.get_node("Furnishings/RollingChair") as RigidBody3D
	var grip := chair.get_node("Handle") as ChairHandle
	grip.turn(0.28)
	_check(grip.swivel > 0.2 and grip.height > 0.06, "Chair adjustment")
	var before := chair.position
	grip.take(before)
	grip.follow(before, Vector3.RIGHT, 0.2, 0.016)
	for i in 115:
		await physics_frame
	_check(chair.position.x > before.x + 0.05, "Chair did not roll")
	_check(printer.tray.collision_layer != 0, "Paper did not emerge")
	_use("Electrics/Inkjet/OutputSheet")
	_check(printer.pages.size() == 1, "Output not movable")
	print("STAGE drives")
	var drives := save.drives
	var disc := room.get_node("Clutter/Disc/Interactable") as Interactable
	var floppy := room.get_node("Clutter/FloppyDisk/Interactable") as Interactable
	for item: Interactable in drives.inventory.kinds:
		var at := item.get_parent_node_3d().global_position
		_check(at.y > 0.72 and at.y < 0.76, "%s off desk %s" % [item.title, at])
	_check(not drives.insert(disc, "CD"), "Loaded a closed tray")
	_check(not drives.insert(disc, "Floppy"), "Wrong drive accepted CD")
	_use("Clutter/SpareDisc", 1)
	_use("Clutter/FloppyDisk", 1)
	_use("Drives/Floppy")
	_check(drives.picker.visible and drives.picker.list.get_child_count() == 3, "Unfiltered inventory")
	_check((drives.picker.list.get_child(1) as Button).text == "Insert Floppy 1", "Wrong disk")
	(drives.picker.list.get_child(1) as Button).pressed.emit()
	_check(floppy.state.location == "drive" and not paused, "Floppy did not load")
	for i in 22:
		await physics_frame
	var camera := save.player.interactor.camera
	var original := camera.global_transform
	save.player.set_physics_process(false)
	camera.global_position = Vector3(-0.22, 1.51, -1.05)
	camera.look_at(drives.eject.global_position)
	Input.action_press("interact")
	await physics_frame
	Input.action_release("interact")
	for i in 40:
		await physics_frame
	_check(drives.tray.visible, "Button did not open tray")
	camera.look_at(disc.global_position)
	Input.action_press("interaction_pointer")
	await physics_frame
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = camera.unproject_position(disc.global_position)
	click.pressed = true
	root.push_input(click, true)
	await physics_frame
	_check(save.player.interactor.active != null, "Could not grab CD")
	camera.look_at(drives.tray.global_position)
	for i in 55:
		await physics_frame
	click.pressed = false
	click.position = camera.unproject_position(drives.tray.global_position)
	root.push_input(click, true)
	await physics_frame
	Input.action_release("interaction_pointer")
	camera.global_transform = original
	save.player.set_physics_process(true)
	_check(disc.state.location == "drive", "Direct CD drop missed tray")
	for i in 40:
		await physics_frame
	_check(not drives.eject.state.open and not disc.get_parent_node_3d().visible, "Tray open")
	_check(pc.machine.media_number("cd") == 1, "Closed tray did not attach CD")
	_check(pc.machine.media_number("floppy") == 1, "Floppy did not attach")
	print("STAGE snapshot")
	var notes := room.get_node("Furnishings/DrawerNotes") as LooseProp
	var note_at := notes.position
	var jack := room.get_node("Electrics/MonitorPlug") as OfficePlug
	var plug_at := jack.global_position
	var saved := save.save_room()
	_check(saved.has("generation"), "Save failed %s" % saved)
	if failed:
		quit(1)
		return
	_use("Drives/Floppy")
	for i in 22:
		await physics_frame
	_check(floppy.state.location == "inventory", "Eject failed")
	_check(pc.machine.media_number("floppy") == 0, "Floppy still attached")
	_use("Drives/Floppy")
	var escape := InputEventAction.new()
	escape.action = &"menu"
	escape.pressed = true
	root.push_input(escape)
	_check(not paused and not drives.picker.visible, "Inventory did not cancel")
	_use("Electrics/MonitorPlug")
	_use("Electrics/CeilingSwitch")
	_use("Furnishings/DeskDrawer0")
	for i in 80:
		await physics_frame
	var loaded := save.load_room()
	_check(floppy.state.location == "drive", "Lost loaded floppy")
	_check(pc.machine.media_number("floppy") == 1, "Restore did not reattach floppy")
	_check(loaded.has("generation"), "Load failed %s" % loaded)
	for i in 4:
		await physics_frame
	_check(notes.position.distance_to(note_at) < 0.015,
			"Notes moved from %s to %s" % [note_at, notes.position])
	_check(not pc.monitor_supply and not jack.freeze, "Plug state lost")
	_check(jack.global_position.distance_to(plug_at) < 0.03, "Plug moved on load")
	_check((room.get_node("Lighting/Ceiling") as Light3D).visible, "Switch lost on load")
	_use("Drives/Eject")
	for i in 40:
		await physics_frame
	_check(pc.machine.media_number("cd") == 0, "Open tray still attached")
	_check(disc.get_parent_node_3d().visible, "Loaded CD missing from open tray")
	_use("Drives/Disc")
	_check(disc.state.location == "inventory", "CD not taken from tray")
	print("STAGE shelf contents")
	var rested := {}
	for id: String in ["Book3_8", "Book4_5", "Book4_9", "Plant", "Picture", "Case0", "Case17",
		"Pack1"]:
		var body := room.get_node("Furnishings/" + id) as LooseProp
		rested[body] = body.position
		body.sleeping = false
	for i in 90:
		await physics_frame
	for body: LooseProp in rested:
		_check(body.position.distance_to(rested[body]) < 0.01,
				"%s moved from %s to %s" % [body.name, rested[body], body.position])
	print("STAGE disk sounds")
	var disk := room.get_node("Sound/Disk") as DiskSound
	var made: Array[int] = []
	pc.machine.disk += 5
	await create_timer(0.4).timeout
	made.append(disk.seeks)
	pc.machine.state = VirtualMachine.State.RUNNING
	pc.machine.changed.emit()
	for operations: int in [0, 1, 400]:
		var sofar := disk.seeks
		pc.machine.disk += operations
		await create_timer(0.4).timeout
		made.append(disk.seeks - sofar)
	pc.machine.state = VirtualMachine.State.OFF
	pc.machine.changed.emit()
	_check(made == [0, 0, 1, DiskSound.MOST], "Disk sounds do not follow the disk: %s" % [made])
	print("FAILED" if failed else "LIVED OFFICE OK")
	quit(int(failed))
