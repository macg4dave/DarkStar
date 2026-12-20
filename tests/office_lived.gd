extends SceneTree
## godot --headless --path . --script tests/office_lived.gd

var room: Node
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _switch_pointer() -> void:
	for down: bool in [true, false]:
		if down:
			Input.action_press("interaction_pointer")
		else:
			Input.action_release("interaction_pointer")
		await physics_frame
		await physics_frame


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _use(path: String, index := 0, part := &"") -> void:
	var item := room.get_node(path + "/Interactable") as Interactable
	var choices := item.available(part)
	_check(choices.size() > index, "Action not available on " + path)
	if choices.size() > index:
		item.commit(choices[index], {})


func _click_button(button: Button) -> void:
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.position = button.get_global_rect().get_center()
	_check(root.get_visible_rect().has_point(mouse.position), "Button off screen")
	for down: bool in [true, false]:
		mouse.pressed = down
		root.push_input(mouse, true)
	await physics_frame
	await process_frame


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
	_use("Furnishings/RollingChair", 0, &"Lever")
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
	var sound := room.get_node("Sound")
	var voices := sound.get_child_count()
	_use("Electrics/Inkjet/Sheet0")
	_check(sound.get_child_count() == voices + 1, "A printed sheet makes no sound")
	_check(not printer.feed.available(&"").is_empty(), "The printer stopped after one sheet")
	printer.set_sheet_count(OfficePrinter.MOST)
	printer.supply(true)
	_check(printer.feed.available(&"").is_empty(), "An empty printer offers another sheet")
	printer.set_sheet_count(1)
	printer.supply(true)
	print("STAGE drives")
	var drives := save.drives
	var disc := room.get_node("Clutter/Disc/Interactable") as Interactable
	var floppy := room.get_node("Clutter/FloppyDisk/Interactable") as Interactable
	for item: Interactable in drives.numbers:
		var at := item.get_parent_node_3d().global_position
		_check(at.y > 0.72 and at.y < 0.76, "%s off desk %s" % [item.title, at])
	_check(not drives.insert(disc, "CD"), "Loaded a closed tray")
	_check(not drives.insert(disc, "Floppy"), "Wrong drive accepted CD")
	var camera := save.player.interactor.camera
	var original := camera.global_transform
	save.player.set_physics_process(false)
	camera.global_position = Vector3(-0.22, 1.51, -1.05)
	camera.look_at(drives.eject.global_position)
	Input.action_press("interact")
	await physics_frame
	Input.action_release("interact")
	_check(drives.eject.state.open, "The use key did not open the tray")
	for i in 40:
		await physics_frame
	_use("Drives/Eject")
	for i in 40:
		await physics_frame
	await _switch_pointer()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	var spare := room.get_node("Clutter/SpareDisc/Interactable") as Interactable
	camera.look_at(floppy.global_position)
	for medium: Interactable in [spare, floppy]:
		click.position = camera.unproject_position(medium.global_position)
		if medium == spare:
			var hover := InputEventMouseMotion.new()
			hover.position = click.position
			root.push_input(hover, true)
			await physics_frame
			await process_frame
			_check(drives.inventory.bar.store.visible, "No action to store a CD")
			await _click_button(drives.inventory.bar.store)
			_check(spare.state.location == "inventory", "Action bar missed CD")
			continue
		click.pressed = true
		root.push_input(click, true)
		await physics_frame
		click.position += Vector2(2, 1)
		click.pressed = false
		root.push_input(click, true)
		await physics_frame
		_check(medium.state.location == "inventory", "Single click missed " + medium.title)
	if failed:
		quit(1)
		return
	await _click_button(drives.inventory.bar.browse)
	_check(drives.inventory.picker.visible and paused, "Inventory button did not open")
	if not drives.inventory.picker.visible:
		quit(1)
		return
	var listing := drives.inventory.picker.list
	_check(listing.get_child_count() == 4, "Expected two collected items")
	_check((listing.get_child(1) as Button).text == "Take out " + spare.title, "Missing CD")
	_check((listing.get_child(2) as Button).text == "Take out " + floppy.title, "Missing floppy")
	await _click_button(listing.get_child(-1) as Button)
	_check(not paused, "Closing inventory did not resume")
	_use("Drives/Floppy")
	_check(drives.inventory.picker.visible and drives.inventory.picker.list.get_child_count() == 3, "Unfiltered inventory")
	_check((drives.inventory.picker.list.get_child(1) as Button).text == "Insert Floppy 1", "Wrong disk")
	(drives.inventory.picker.list.get_child(1) as Button).pressed.emit()
	_check(floppy.state.location == "drive" and not paused, "Floppy did not load")
	for i in 22:
		await physics_frame
	var second := room.get_node("Clutter/SpareFloppy/Interactable") as Interactable
	click.position = camera.unproject_position(second.global_position)
	click.pressed = true
	root.push_input(click, true)
	await physics_frame
	var drag_to_bar := InputEventMouseMotion.new()
	drag_to_bar.position = drives.inventory.bar.browse.get_global_rect().get_center()
	root.push_input(drag_to_bar, true)
	await physics_frame
	click.position = drag_to_bar.position
	click.pressed = false
	root.push_input(click, true)
	await physics_frame
	_check(second.state.location == "inventory", "Dropping onto the bar missed the floppy")
	_check(not paused and not drives.inventory.picker.visible, "Drop also opened inventory")
	camera.look_at(drives.eject.global_position)
	click.position = camera.unproject_position(drives.eject.global_position)
	for down: bool in [true, false]:
		click.pressed = down
		root.push_input(click, true)
	for i in 40:
		await physics_frame
	_check(drives.tray.visible, "Button did not open tray")
	camera.look_at(drives.to_global(Vector3(-0.52, 0.2, 0.25)))
	click.position = camera.unproject_position(disc.global_position)
	click.pressed = true
	root.push_input(click, true)
	await physics_frame
	var drag := InputEventMouseMotion.new()
	drag.position = camera.unproject_position(drives.tray.global_position)
	root.push_input(drag, true)
	await physics_frame
	_check(save.player.interactor.active != null, "Could not grab CD")
	click.pressed = false
	click.position = camera.unproject_position(drives.tray.global_position)
	root.push_input(click, true)
	await physics_frame
	await _switch_pointer()
	camera.global_transform = original
	save.player.set_physics_process(true)
	_check(disc.state.location == "drive", "Direct CD drop missed tray")
	for i in 40:
		await physics_frame
	_check(not drives.eject.state.open and not disc.get_parent_node_3d().visible, "Tray open")
	_check(pc.machine.media_number("cd") == 1, "Closed tray did not attach CD")
	_check(pc.machine.media_number("floppy") == 1, "Floppy did not attach")
	print("STAGE snapshot")
	_check(disc.state.has("contact"), "Dragging left no handling mark")
	pc.machine.state = VirtualMachine.State.RUNNING
	pc.machine.reported.emit(PackedStringArray(["mounted", "cd2"]))
	_check(not disc.state.has("mounted"), "A mismatched mount marked the disc")
	pc.machine.reported.emit(PackedStringArray(["mounted", "cd1"]))
	_check(disc.state.get("mounted", false), "The loaded disc lost its mount report")
	pc.machine.state = VirtualMachine.State.OFF
	var notes := room.get_node("Furnishings/DrawerNotes") as LooseProp
	var note_at := notes.position
	var jack := room.get_node("Electrics/MonitorPlug") as OfficePlug
	var plug_at := jack.global_position
	var speaker := room.get_node("Equipment/SpeakerFar") as RigidBody3D
	var speaker_at := speaker.global_position
	var saved := save.save_room()
	_check(saved.has("generation"), "Save failed %s" % saved)
	if failed:
		quit(1)
		return
	speaker.global_position += Vector3.UP * 0.1
	_use("Drives/Floppy")
	for i in 22:
		await physics_frame
	var hand := save.player.interactor
	_check(floppy.state.location == "world" and hand.target == floppy and hand.active != null,
			"The ejected floppy is not in the hand")
	hand.cancel("Checked")
	drives.inventory.move(floppy, "inventory")
	_check(pc.machine.media_number("floppy") == 0, "Floppy still attached")
	_use("Drives/Floppy")
	var escape := InputEventAction.new()
	escape.action = &"menu"
	escape.pressed = true
	root.push_input(escape)
	_check(not paused and not drives.inventory.picker.visible, "Inventory did not cancel")
	_use("Electrics/MonitorPlug")
	_use("Electrics/CeilingSwitch")
	_use("Furnishings/DeskDrawer0")
	for i in 80:
		await physics_frame
	var loaded := save.load_room()
	var speaker_model := room.get_node("Corner/SpeakerFar") as Node3D
	_check(speaker.global_position.distance_to(speaker_at) < 0.002, "Speaker was not restored")
	_check(speaker_model.global_position.distance_to(speaker_at) < 0.002, "Speaker model detached")
	_check(disc.state.get("mounted", false) and disc.state.has("contact"), "Lost media history")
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
	await physics_frame
	_check(disc.state.location == "world" and hand.target == disc, "CD not taken from tray")
	hand.cancel("Checked")
	drives.inventory.move(disc, "inventory")
	var slot: Interactable = room.get_node("Drives/Disc/Interactable")
	_check(slot.available(&"Lip")[0].label == "Close tray", "The front of the tray does not push")
	slot.commit(slot.available(&"Lip")[0], {})
	for i in 40:
		await physics_frame
	_check(not room.get_node("Drives/Eject/Interactable").state.open, "Pushing did not close the tray")
	_check(slot.available(&"Lip").size() == 1, "A closed tray can still be pushed")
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
	var rising := disk._idle
	Engine.time_scale = 20
	paused = true
	await create_timer(DiskSound.SPIN_UP * 1.5).timeout
	_check(disk._idle == rising, "The disk reached full speed in a paused game")
	paused = false
	await create_timer(DiskSound.SPIN_UP * 1.5).timeout
	_check(disk._idle != rising, "The disk never reached full speed")
	Engine.time_scale = 1
	pc.machine.state = VirtualMachine.State.OFF
	pc.machine.changed.emit()
	_check(made == [0, 0, 1, DiskSound.MOST], "Disk sounds do not follow the disk: %s" % [made])
	print("STAGE drive sounds")
	var media := room.get_node("Sound/Media") as MediaSound
	var moves: Array[String] = []
	drives.tray_moved.connect(func(opening: bool) -> void: moves.append("tray %s" % opening))
	drives.floppy_moved.connect(func(inside: bool) -> void: moves.append("floppy %s" % inside))
	if not drives.eject.state.open:
		_use("Drives/Eject")
		await create_timer(0.7).timeout
	pc.machine.cd_reads = 4
	pc.machine.floppy_motor = true
	await create_timer(0.1).timeout
	_check(media.cd_reads == 0 and media.floppy_reads == 0, "A dead drive made reading sounds")
	pc.machine.floppy_motor = false
	pc.machine.state = VirtualMachine.State.RUNNING
	pc.machine.changed.emit()
	moves.clear()
	_check(drives.insert(disc, "CD"), "Tray refused the disc")
	await create_timer(0.7).timeout
	_check(media.turning and media.cd_reads == 0, "A new disc did not spin up quietly")
	var knocks := disk.seeks
	pc.machine.cd_reads += 9
	await create_timer(0.1).timeout
	_check(media.cd_reads == 1 and media.floppy_reads == 0, "Reading the CD made no sound")
	pc.machine.floppy_motor = true
	await create_timer(0.1).timeout
	_check(media.floppy_reads == 1 and media.cd_reads == 1, "Reading the floppy made no sound")
	pc.machine.floppy_motor = false
	_check(disk.seeks == knocks, "A removable drive moved the hard disk")
	_use("Drives/Eject")
	await create_timer(0.1).timeout
	_check(not media.turning, "The disc still turns in an open tray")
	await create_timer(0.7).timeout
	_use("Drives/Floppy")
	await create_timer(0.4).timeout
	_check(moves == ["tray false", "tray true", "floppy false"], "Drive movements: %s" % [moves])
	pc.machine.state = VirtualMachine.State.OFF
	pc.machine.changed.emit()
	room.queue_free()
	# The audio server lets go of playing sounds a little later.
	await create_timer(0.3).timeout
	print("FAILED" if failed else "LIVED OFFICE OK")
	quit(int(failed))
