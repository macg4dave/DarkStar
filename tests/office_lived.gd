extends "ui/office_check.gd"
## godot --headless --path . --script tests/office_lived.gd
## One evening in the office. Each stage goes on from the last.

var save: OfficeSave
var drives: MediaDrives
var machine: VirtualMachine
var disc: Interactable
var floppy: Interactable
var view: Transform3D
var printed: Interactable


func _initialize() -> void:
	print("STAGE load")
	await open(true)
	# Where things were put, before physics can move them.
	var placed := _places(room.get_node("Furnishings").get_children())
	save = room.get_node("RoomSave")
	save.development = true
	save.campaign = "fixture_%d" % Time.get_ticks_usec()
	drives = save.drives
	machine = (room.get_node("Computer") as DeskComputer).machine
	disc = item("Clutter/Disc")
	floppy = item("Clutter/FloppyDisk")
	check(save.load_room().has("error"), "Unexpected initial save")
	machine.state = VirtualMachine.State.RUNNING
	check(save.save_room().has("error"), "Saved a running guest")
	machine.state = VirtualMachine.State.OFF
	await ticks(95)
	_still(placed)
	for stage: Callable in [_calculator, _printer, _prints, _tray, _pick_up, _browse, _drop, _snapshot,
			_take_disc, _shelves, _disk_sounds, _drive_sounds]:
		print("STAGE ", stage.get_method().trim_prefix("_"))
		await stage.call()
		if failures:
			break
	await close()


## Where each loose thing of a list lies.
func _places(things: Array[Node]) -> Dictionary[LooseProp, Vector3]:
	var found: Dictionary[LooseProp, Vector3] = {}
	for body in things:
		if body is LooseProp:
			var prop: LooseProp = body
			found[prop] = prop.position
	return found


func _still(placed: Dictionary[LooseProp, Vector3]) -> void:
	check(not placed.is_empty(), "Nothing to watch")
	for body in placed:
		check(body.position.distance_to(placed[body]) < 0.01,
				"%s moved from %s to %s" % [body.name, placed[body], body.position])


func _use(path: String, part := &"") -> void:
	act(item(path), &"", part)


## Click a button, or drag from a place in the view to it.
func _press(btn: Button, from := Vector2.INF) -> void:
	if from.is_finite():
		mouse(from, true)
		await physics_frame
		move_to(from + Vector2(24, 0))
		await physics_frame
		await process_frame
	# The bar makes room for what is picked up, so only now is the button where it stays.
	var at := btn.get_global_rect().get_center()
	check(root.get_visible_rect().has_point(at), "Button off screen")
	if from.is_finite():
		move_to(at)
		await physics_frame
	else:
		mouse(at, true)
	mouse(at, false)
	await physics_frame
	await process_frame


func _drag(from: Vector2, to: Vector2) -> void:
	mouse(from, true)
	if from != to:
		await physics_frame
		move_to(to)
		await physics_frame
	mouse(to, false)
	await physics_frame


func _seen(at: Vector3) -> Vector2:
	return player.eyes.unproject_position(at)


func _calculator() -> void:
	var calc := item("Clutter/Calculator")
	for digit: String in ["2", "+", "3", "="]:
		act(calc, &"", StringName("Button%d" % DeskCalculator.KEYS.find(digit)))
	check(float(calc.state.display) == 5, "Calculator total")


func _printer() -> void:
	var printer := room.get_node("Electrics/Inkjet") as OfficePrinter
	check(printer.feed.available(&"").is_empty(), "Printer feeds while off")
	_use("Electrics/PrinterPower")
	check(printer.paper_count() == 0, "Printer should start empty")
	check(printer.feed.available(&"").is_empty(), "Printer feeds with no paper loaded")
	# Load the two blank sheets from the drawer under the printer into the rear feeder.
	var drawer_p0 := item("Furnishings/DrawerPaper0")
	var drawer_p1 := item("Furnishings/DrawerPaper1")
	check(not printer.held_uses(drawer_p0).is_empty(), "Held blank paper cannot load into feeder")
	printer.load_paper(drawer_p0)
	printer.load_paper(drawer_p1)
	check(printer.paper_count() == 2, "Loaded paper count mismatch")
	_use("Electrics/Inkjet/PrinterCover")
	check(not printer.feed.available(&"").is_empty(), "Printer refuses to feed with lid raised")
	_use("Electrics/Inkjet/PrinterCover")
	_use("Electrics/Inkjet/PaperFeed")
	_use("Furnishings/DeskDrawer0")
	_use("Electrics/MonitorPlug")
	_use("Electrics/CeilingSwitch")
	_use("Furnishings/RollingChair", &"Lever")
	var chair := room.get_node("Furnishings/RollingChair") as RigidBody3D
	var grip := chair.get_node("Handle") as ChairHandle
	grip.turn(0.28)
	check(grip.swivel > 0.2 and grip.height > 0.06, "Chair adjustment")
	var before := chair.position
	grip.take(before)
	grip.follow(before, Vector3.RIGHT, 0.2, 0.016)
	await ticks(115)
	check(chair.position.x > before.x + 0.05, "Chair did not roll")
	await _printed(printer)
	check(printer.paper_count() == 1, "Printing did not consume a loaded sheet")
	check(printer.pages.size() == 1, "Output did not land in tray as a loose sheet")
	var plays := Synth.play_count
	var sheet_handle := printer.pages[0].get_node("Handle") as PropHandle
	sheet_handle.take(printer.pages[0].global_position)
	sheet_handle.let_go()
	check(Synth.play_count > plays, "A printed sheet makes no sound")
	check(not printer.feed.available(&"").is_empty(), "The printer stopped after one sheet")
	printer.set_sheet_count(OfficePrinter.MOST)
	var carried := printer.pages[1]
	inventory.move(carried.get_node("Interactable") as Interactable, "inventory")
	var held := printer.pages[0]
	inventory.give(held.get_node("Interactable") as Interactable)
	var lying := printer.pages[2]
	printer.supply(true)
	_use("Electrics/Inkjet/PaperFeed")
	await _printed(printer)
	await ticks(2)
	check(printer.pages.size() == OfficePrinter.MOST and not is_instance_valid(lying),
			"The printer ran out of paper")
	check(carried in printer.pages and held in printer.pages,
			"A sheet that the player has made way for a new one")
	player.interactor.cancel("Checked")
	printer.set_sheet_count(1)
	printer.supply(true)


func _printed(printer: OfficePrinter) -> void:
	check(await wait_until(func() -> bool: return not printer.working(), 1200),
			"The printer never finished")


## A page from the computer comes out strip by strip, keeps moving its head with the lid open,
## and emerges as a curved document sheet with paper physics.
func _prints() -> void:
	var printer := room.get_node("Electrics/Inkjet") as OfficePrinter
	var img := Image.create_empty(1240, 1754, false, Image.FORMAT_RGB8)
	img.fill(Color.WHITE)
	img.fill_rect(Rect2i(200, 160, 800, 120), Color.DARK_BLUE)
	var made := PrintedPage.of(img, "Dear  reader,\nthis is A TEST")
	check(made.inked.count(1) in [3, 4], "%d strips have ink" % made.inked.count(1))
	check(made.says("this is a test") and not made.says("a letter") and not made.says(" "),
			"The words of a page cannot be told")
	var noise := PackedByteArray()
	var random := RandomNumberGenerator.new()
	noise.resize(1240 * 1754 * 3)
	for i in range(0, noise.size() - 4, 4):
		noise.encode_u32(i, random.randi())
	var busy := PrintedPage.of(
			Image.create_from_data(1240, 1754, false, Image.FORMAT_RGB8, noise), "")
	check(PrintedPage.valid(busy.packed) and PrintedPage.unpack(busy.packed, "") != null,
			"A page of noise cannot be saved")
	var before := printer.pages.size()
	# With 0 sheets loaded, the job queues without starting until paper is loaded.
	check(printer.paper_count() == 0, "Expected empty feeder before print test")
	machine.printed.emit(made)
	await ticks(10)
	check(not printer.page.visible, "Printer started printing without loaded paper")
	# Load two blank sheets so both pages can print back-to-back.
	printer.feed.state.paper = 2
	var began := Engine.get_physics_frames()
	printer.supply(true)
	check(printer.working() and save.save_room().has("error"), "Saved half a page")
	await ticks(100)
	_use("Electrics/Inkjet/PrinterCover")
	check(printer.head != null, "Printer has no moving printhead carriage")
	var reveal := printer.page.get_surface_override_material(0) as ShaderMaterial
	check(reveal != null and float(reveal.get_shader_parameter("progress")) < 1.0,
			"Print was not progressively revealed past the printhead")
	var head_was := printer.head.position.x
	var head_moved := false
	for i in 80:
		await physics_frame
		if absf(printer.head.position.x - head_was) > 0.02:
			head_moved = true
			break
	check(head_moved, "Printhead did not move with the lid open")
	_use("Electrics/Inkjet/PrinterCover")
	await _printed(printer)
	var took := float(Engine.get_physics_frames() - began) / float(Engine.physics_ticks_per_second)
	check(took > made.inked.count(1) * OfficePrinter.CROSS + 4.0, "Printed in %.1f s" % took)
	await ticks(4)
	check(printer.pages.size() == before + 1 and printer.paper_count() == 1,
			"The printed page did not land in the tray or consume loaded paper")
	# Printing a second page right away stacks on top without waiting for the first to be taken.
	var blank := Image.create_empty(1240, 1754, false, Image.FORMAT_RGB8)
	blank.fill(Color.WHITE)
	var second := PrintedPage.of(blank, "Page two")
	machine.printed.emit(second)
	await _printed(printer)
	await ticks(4)
	check(printer.pages.size() == before + 2 and printer.paper_count() == 0,
			"Second page jammed waiting for first page")
	printed = printer.pages[-2].get_node("Interactable")
	var sheet_body := printed.get_parent() as LooseProp
	var sheet_mesh := sheet_body.get_node_or_null("SheetMesh") as MeshInstance3D
	check(printed.title == "Printed page" and sheet_body.sheet
			and sheet_body.has_node("PaperSheet") and sheet_mesh != null
			and sheet_mesh.get_surface_override_material(0) is StandardMaterial3D,
			"The page came out blank or without the reworked paper system")
	inventory.inspector.open(printed, false)
	check((inventory.inspector.pivot.basis * Vector3.RIGHT).is_equal_approx(Vector3.UP),
			"An inspected page is not upright")
	inventory.inspector.close()
	await ticks(2)
	check(not paused, "Inspecting a page did not end")
	drives.inventory.move(printed, "inventory")


func _tray() -> void:
	for medium: Interactable in drives.numbers:
		var at := medium.get_parent_node_3d().global_position
		check(at.y > 0.72 and at.y < 0.76, "%s off desk %s" % [medium.title, at])
	check(not drives.insert(disc, "CD"), "Loaded a closed tray")
	check(not drives.insert(disc, "Floppy"), "Wrong drive accepted CD")
	view = player.eyes.global_transform
	player.set_physics_process(false)
	look(Vector3(-0.22, 1.51, -1.05), drives.eject.global_position)
	await tap(KEY_SPACE)
	check(drives.eject.state.open, "The use key did not open the tray")
	await ticks(40)
	_use("Drives/Eject")
	await ticks(40)


## The free pointer picks things up, and they go into the inventory.
func _pick_up() -> void:
	await point(true)
	player.eyes.look_at(floppy.global_position)
	var spare := item("Clutter/SpareDisc")
	move_to(_seen(spare.global_position))
	await physics_frame
	await process_frame
	check(inventory.bar.store.visible, "No action to store a CD")
	await _press(inventory.bar.store)
	check(spare.state.location == "inventory", "Action bar missed CD")
	var at := _seen(floppy.global_position)
	# Tapping a loose item in Free Pointer mode opens Examine Mode; pressing Space picks it up.
	mouse(at, true)
	await physics_frame
	mouse(at + Vector2(2, 1), false)
	await physics_frame
	check(inventory.inspector.visible and inventory.inspector.item == floppy,
			"Single click did not open Examine Mode on floppy")
	inventory.inspector.close()
	await physics_frame
	move_to(at)
	await physics_frame
	await tap(KEY_SPACE)
	check(actor.in_hand() == floppy, "Space did not pick up the floppy")
	await tap(KEY_Q)
	check(floppy.state.location == "inventory", "The key did not put it away")


func _browse() -> void:
	var picker := inventory.picker
	await _press(inventory.bar.browse)
	check(picker.visible and paused, "Inventory button did not open")
	if failures:
		return
	check(picker.main.keys() == [item("Clutter/SpareDisc"), floppy, printed],
			"Expected the CD, the floppy and the page, not %s" % [picker.main.keys()])
	await _press(picker.list.get_child(-1) as Button)
	check(not paused, "Closing inventory did not resume")
	_use("Drives/Floppy")
	check(picker.visible and picker.main.keys() == [floppy], "Unfiltered inventory")
	picker.main[floppy].pressed.emit()
	check(floppy.state.location == "drive" and not paused, "Floppy did not load")
	await ticks(22)


## Drag a floppy to the bar, and a CD into the open tray.
func _drop() -> void:
	var second := item("Clutter/SpareFloppy")
	await _press(inventory.bar.browse, _seen(second.global_position))
	check(second.state.location == "inventory", "Dropping onto the bar missed the floppy")
	check(not paused and not inventory.picker.visible, "Drop also opened inventory")
	player.eyes.look_at(drives.eject.global_position)
	var eject := _seen(drives.eject.global_position)
	await _drag(eject, eject)
	await ticks(39)
	check(drives.tray.visible, "Button did not open tray")
	player.eyes.look_at(drives.to_global(Vector3(-0.52, 0.2, 0.25)))
	await _drag(_seen(disc.global_position), _seen(drives.tray.global_position))
	check(disc.state.location == "drive", "Direct CD drop missed tray")
	await point(false)
	player.eyes.global_transform = view
	player.set_physics_process(true)
	await ticks(40)
	check(not drives.eject.state.open and not disc.get_parent_node_3d().visible, "Tray open")
	check(machine.media_number("cd") == 1, "Closed tray did not attach CD")
	check(machine.media_number("floppy") == 1, "Floppy did not attach")


func _snapshot() -> void:
	check(disc.state.has("contact"), "Dragging left no handling mark")
	machine.state = VirtualMachine.State.RUNNING
	machine.reported.emit(PackedStringArray(["mounted", "cd2"]))
	check(not disc.state.has("mounted"), "A mismatched mount marked the disc")
	machine.reported.emit(PackedStringArray(["mounted", "cd1"]))
	check(disc.state.get("mounted", false), "The loaded disc lost its mount report")
	machine.state = VirtualMachine.State.OFF
	var notes := room.get_node("Furnishings/DrawerNotes") as LooseProp
	var note_at := notes.position
	var jack := room.get_node("Electrics/MonitorPlug") as OfficePlug
	var plug_at := jack.global_position
	var speaker := room.get_node("Equipment/SpeakerFar") as RigidBody3D
	var speaker_at := speaker.global_position
	var casement := (room.get_node("Window") as OfficeWindow).casement
	act(casement.item)
	check(save.save_room().has("error"), "Saved a window on the move")
	await ticks(100)
	var saved := save.save_room()
	check(saved.has("generation"), "Save failed %s" % saved)
	if failures:
		return
	speaker.global_position += Vector3.UP * 0.1
	act(casement.item)
	await ticks(100)
	await _disturb()
	var loaded := save.load_room()
	var speaker_model := room.get_node("Corner/SpeakerFar") as Node3D
	check(speaker.global_position.distance_to(speaker_at) < 0.002, "Speaker was not restored")
	check(speaker_model.global_position.distance_to(speaker_at) < 0.002, "Speaker model detached")
	check(disc.state.get("mounted", false) and disc.state.has("contact"), "Lost media history")
	check(floppy.state.location == "drive", "Lost loaded floppy")
	check(machine.media_number("floppy") == 1, "Restore did not reattach floppy")
	check(loaded.has("generation"), "Load failed %s" % loaded)
	check(casement.fraction() > 0.99, "The window was loaded at %s" % casement.fraction())
	var sheet_mesh := printed.get_parent().get_node_or_null("SheetMesh") as MeshInstance3D
	check(sheet_mesh != null and sheet_mesh.get_surface_override_material(0) is StandardMaterial3D
			and printed.title == "Printed page", "The print was lost on load")
	check(PrintedPage.valid(printed.state.print) and "TEST" in printed.state.words,
			"The words of the page were lost on load")
	await ticks(4)
	check(notes.position.distance_to(note_at) < 0.015,
			"Notes moved from %s to %s" % [note_at, notes.position])
	var pc := room.get_node("Computer") as DeskComputer
	check(not pc.monitor_supply and not jack.freeze, "Plug state lost")
	check(jack.global_position.distance_to(plug_at) < 0.03, "Plug moved on load")
	check((room.get_node("Lighting/Ceiling") as Light3D).visible, "Switch lost on load")


## Change what the save holds, so that loading has something to put back.
func _disturb() -> void:
	_use("Drives/Floppy")
	await ticks(22)
	check(floppy.state.location == "world" and actor.target == floppy and actor.active != null,
			"The ejected floppy is not in the hand")
	actor.cancel("Checked")
	inventory.move(floppy, "inventory")
	check(machine.media_number("floppy") == 0, "Floppy still attached")
	_use("Drives/Floppy")
	check(inventory.picker.visible, "The empty drive did not ask for a floppy")
	await press(KEY_ESCAPE)
	check(not paused and not inventory.picker.visible, "Inventory did not cancel")
	_use("Electrics/MonitorPlug")
	_use("Electrics/CeilingSwitch")
	_use("Furnishings/DeskDrawer0")
	await ticks(80)


func _take_disc() -> void:
	_use("Drives/Eject")
	await ticks(40)
	check(machine.media_number("cd") == 0, "Open tray still attached")
	check(disc.get_parent_node_3d().visible, "Loaded CD missing from open tray")
	_use("Drives/Disc")
	await physics_frame
	check(disc.state.location == "world" and actor.target == disc, "CD not taken from tray")
	actor.cancel("Checked")
	inventory.move(disc, "inventory")
	var slot := item("Drives/Disc")
	check(slot.available(&"Lip")[0].label == "Close tray", "The front of the tray does not push")
	act(slot, &"", &"Lip")
	await ticks(40)
	check(not item("Drives/Eject").state.open, "Pushing did not close the tray")
	check(slot.available(&"Lip").size() == 1, "A closed tray can still be pushed")


func _shelves() -> void:
	var things: Array[Node] = []
	for id: String in ["Book3_8", "Book4_5", "Book4_9", "Plant", "Picture", "Case0", "Case17",
			"Pack1"]:
		things.append(room.get_node("Furnishings/" + id))
	var rested := _places(things)
	for body in rested:
		body.sleeping = false
	await ticks(90)
	_still(rested)


func _disk_sounds() -> void:
	var disk := room.get_node("Sound/Disk") as DiskSound
	var made: Array[int] = []
	machine.disk += 5
	await create_timer(0.4).timeout
	made.append(disk.seeks)
	_switch(VirtualMachine.State.RUNNING)
	for operations: int in [0, 1, 400]:
		var sofar := disk.seeks
		machine.disk += operations
		await create_timer(0.4).timeout
		made.append(disk.seeks - sofar)
	var rising := disk._idle
	Engine.time_scale = 20
	paused = true
	await create_timer(DiskSound.SPIN_UP * 1.5).timeout
	check(disk._idle == rising, "The disk reached full speed in a paused game")
	paused = false
	await create_timer(DiskSound.SPIN_UP * 1.5).timeout
	check(disk._idle != rising, "The disk never reached full speed")
	Engine.time_scale = 1
	_switch(VirtualMachine.State.OFF)
	check(made == [0, 0, 1, DiskSound.MOST], "Disk sounds do not follow the disk: %s" % [made])


func _drive_sounds() -> void:
	var disk := room.get_node("Sound/Disk") as DiskSound
	var media := room.get_node("Sound/Media") as MediaSound
	var moves: Array[String] = []
	drives.tray_moved.connect(func(opening: bool) -> void: moves.append("tray %s" % opening))
	drives.floppy_moved.connect(func(inside: bool) -> void: moves.append("floppy %s" % inside))
	if not drives.eject.state.open:
		_use("Drives/Eject")
		await create_timer(0.7).timeout
	machine.cd_reads = 4
	machine.floppy_motor = true
	await create_timer(0.1).timeout
	check(media.cd_reads == 0 and media.floppy_reads == 0, "A dead drive made reading sounds")
	machine.floppy_motor = false
	_switch(VirtualMachine.State.RUNNING)
	moves.clear()
	check(drives.insert(disc, "CD"), "Tray refused the disc")
	await create_timer(0.7).timeout
	check(media.turning and media.cd_reads == 0, "A new disc did not spin up quietly")
	var knocks := disk.seeks
	machine.cd_reads += 9
	await create_timer(0.1).timeout
	check(media.cd_reads == 1 and media.floppy_reads == 0, "Reading the CD made no sound")
	machine.floppy_motor = true
	await create_timer(0.1).timeout
	check(media.floppy_reads == 1 and media.cd_reads == 1, "Reading the floppy made no sound")
	machine.floppy_motor = false
	check(disk.seeks == knocks, "A removable drive moved the hard disk")
	_use("Drives/Eject")
	await create_timer(0.1).timeout
	check(not media.turning, "The disc still turns in an open tray")
	await create_timer(0.7).timeout
	_use("Drives/Floppy")
	await create_timer(0.4).timeout
	check(moves == ["tray false", "tray true", "floppy false"], "Drive movements: %s" % [moves])
	_switch(VirtualMachine.State.OFF)


func _switch(state: VirtualMachine.State) -> void:
	machine.state = state
	machine.changed.emit()
