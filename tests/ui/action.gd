extends "office_check.gd"
## Uses the office with the use key alone and checks what is highlighted. Run by cargo dev test.
## Pass --keep-pictures in a small window to save .local/action_*.png.

const Style := InteractionHighlight.Style
var glow: InteractionHighlight
var drives: MediaDrives


func _initialize() -> void:
	await open()
	glow = player.find_children("*", "InteractionHighlight", true, false)[0]
	drives = room.get_node("Drives")
	await ticks(5)
	await run_stages([
		check_look,
		check_pointer,
		check_pointer_controls,
		check_carry,
		check_media,
		check_drawer,
		check_parts,
		check_plug,
		check_dropped,
		check_hook,
	])
	await close()


func check_look() -> void:
	var lamp := item("Electrics/CeilingSwitch")
	look(lamp.global_position + lamp.global_basis.z * 1.2, lamp.global_position)
	await ticks(4)
	var was: bool = lamp.state.on
	check(actor.target == lamp, "The switch was not found: %s" % actor.describe())
	check(actor.key, "The crosshair has no ring over the switch")
	check(glow.shown.is_empty(), "Looking around marks objects: %s" % glow.shown)
	check(lamp.state.on == was, "Looking alone used the switch")
	await click()
	check(lamp.state.on != was, "A click on the orange switch did nothing")
	await click()
	check(lamp.state.on == was, "The second click on the switch did nothing")
	var mug := item("Corner/Mug")
	look(mug.global_position + Vector3(0.2, 0.5, 0.5), mug.global_position)
	await ticks(4)
	await click()
	check(actor.active == null and mug.state.location == "world", "A click took a blue thing")
	look(lamp.global_position + lamp.global_basis.z * 1.2, lamp.global_position)
	await ticks(4)
	await tap(KEY_SPACE)
	check(lamp.state.on != was, "Space did not use the switch")
	await tap(KEY_SPACE)


func check_pointer() -> void:
	var mug := item("Corner/Mug")
	look(Vector3(-0.35, 1.5, -1.0), mug.global_position)
	await point(true)
	await ticks(4)
	await process_frame
	var eyes := player.eyes.global_position
	check(glow.shown.size() > 15, "Only %d things are marked" % glow.shown.size())
	check(glow.shown.get(mug) == Style.POINTED, "The mug under the pointer is not strong blue")
	for thing in glow.shown:
		check(thing == mug or glow.shown[thing] == Style.TOUCH, thing.title + " is not blue")
	var marked := 0
	for mesh: MeshInstance3D in mug.get_parent().find_children("*", "MeshInstance3D", true, false):
		marked += int(mesh.material_overlay != null)
	check(marked > 0, "The mug has no outline")
	for thing in glow.shown:
		check(not thing.available(thing.points[0].name if thing.points else &"").is_empty(),
				"%s is marked but does nothing" % thing.title)
	for path: String in ["Furnishings/RollingChair", "Computer/Tower/Power", "Drives/Eject",
			"Clutter/Stapler", "Clutter/Disc"]:
		check(glow.shown.has(item(path)), path + " can be touched but is not marked")
	for path: String in ["Layout/Door/Handle", "Equipment/Wipeboard", "Equipment/Keyboard"]:
		check(not glow.shown.has(item(path)), path + " is marked but cannot be touched from here")
	check(eyes == player.eyes.global_position, "The view moved")
	await picture("touch")
	await point(false)
	await ticks(4)
	await frames(3)
	check(glow.shown.is_empty(), "The marks outlast the pointer")
	# Only what can be read or operated turns orange.
	var eject := item("Drives/Eject")
	look(eject.global_position + Vector3(0.4, 0.5, 0.5), eject.global_position)
	await point(true)
	await ticks(4)
	await frames(3)
	check(actor.target == eject, "The CD button is not under the pointer")
	check_frame("CD button")
	await point(false)
	await ticks(4)


## Free pointer: context-aware left-click (buttons operate, pick-up-ables examine/drag),
## right-click operates or drags camera, wheel zooms, and screen edges slowly pan the camera.
func check_pointer_controls() -> void:
	var lamp := item("Electrics/CeilingSwitch")
	look(lamp.global_position + lamp.global_basis.z * 1.2, lamp.global_position)
	await point(true)
	await ticks(4)
	var was: bool = lamp.state.on
	await click()
	check(lamp.state.on != was, "Left-click did not operate the switch in Free pointer mode")
	await right_click()
	check(lamp.state.on == was, "Right-click did not toggle the switch back in Free pointer mode")
	# Right-click and drag rotates the camera without triggering the switch.
	var view := root.get_visible_rect().size
	var middle := view / 2.0
	var yaw_drag := player.rotation.y
	mouse(middle, true, MOUSE_BUTTON_RIGHT)
	await ticks(2)
	var motion := InputEventMouseMotion.new()
	motion.position = middle + Vector2(36.0, 0.0)
	motion.relative = Vector2(36.0, 0.0)
	motion.screen_relative = Vector2(36.0, 0.0)
	root.push_input(motion, true)
	await frames(3)
	mouse(middle + Vector2(36.0, 0.0), false, MOUSE_BUTTON_RIGHT)
	await ticks(3)
	check(player.rotation.y < yaw_drag - 0.03,
			"Right-click drag did not rotate camera: %.3f -> %.3f" % [yaw_drag, player.rotation.y])
	check(lamp.state.on == was, "Right-click drag also toggled the switch")
	var base_fov := player.eyes.fov
	wheel(-3)
	await frames(25)
	check(player.eyes.fov < base_fov - 5.0, "Scroll wheel up did not zoom in: %.2f vs %.2f"
			% [player.eyes.fov, base_fov])
	var zoomed := player.eyes.fov
	wheel(2)
	await frames(25)
	check(player.eyes.fov > zoomed + 2.0, "Scroll wheel down did not zoom out: %.2f vs %.2f"
			% [player.eyes.fov, zoomed])
	var yaw_before := player.rotation.y
	var pitch_before := player.eyes.rotation.x
	move_to(Vector2(view.x - 4.0, view.y / 2.0))
	await frames(15)
	check(player.rotation.y < yaw_before - 0.02, "Right edge did not pan camera right: %.3f -> %.3f"
			% [yaw_before, player.rotation.y])
	move_to(Vector2(view.x / 2.0, 4.0))
	await frames(15)
	check(player.eyes.rotation.x > pitch_before + 0.02, "Top edge did not pan camera up: %.3f -> %.3f"
			% [pitch_before, player.eyes.rotation.x])
	await point(false)
	await frames(35)
	check(absf(player.eyes.fov - base_fov) < 0.5, "Exiting Free pointer did not reset zoom: %.2f vs %.2f"
			% [player.eyes.fov, base_fov])
	# Left-click tap on a pick-up-able object in Free pointer mode opens Examine mode.
	var mug := item("Corner/Mug")
	look(mug.global_position + Vector3(0.2, 0.5, 0.5), mug.global_position)
	await point(true)
	await ticks(4)
	await click()
	await process_frame
	check(paused and inventory.inspector.visible and inventory.inspector.item == mug,
			"Left-click tap on pick-up-able mug did not open Examine mode")
	if paused:
		await press(KEY_ESCAPE)
		await ticks(3)
	check(not paused and actor.pointer.on, "Closing Examine mode did not return to Free pointer")
	await point(false)
	await ticks(3)


func check_carry() -> void:
	var mug := item("Corner/Mug")
	var disc := item("Clutter/Disc")
	look(Vector3(-0.3, 1.45, -0.6), disc.global_position)
	await ticks(4)
	await frames(3)
	check(actor.target == disc and actor.movable and not actor.key,
			"A ring over what can only be moved")
	check(glow.shown.is_empty(), "The crosshair marks the CD itself")
	await picture("crosshair")
	await tap(KEY_SPACE)
	check(actor.active == null, "Space picked something up without the free pointer")
	look(Vector3(-0.35, 1.5, -1.0), mug.global_position)
	await ticks(4)
	check(actor.target == mug and actor.movable and not actor.key and actor.choices.is_empty(),
			"The mug is offered to the use key: %s" % actor.describe())
	await point(true)
	await ticks(4)
	await tap(KEY_SPACE)
	await point(false)
	await ticks(3)
	await frames(3)
	check(actor.active != null and actor.target == mug, "Space did not pick up the mug")
	check(actor.hand.fits.is_empty(), "A mug fits nowhere special")
	check(glow.shown.is_empty(), "With the mug in hand other things are still marked")
	await point(true)
	await ticks(10)
	await point(false)
	await ticks(10)
	check(actor.active != null, "Letting go of the pointer dropped the mug: " + actor.message)
	await tap(KEY_SPACE)
	check(actor.active == null, "Space did not put down the mug")


func check_media() -> void:
	var disc := item("Clutter/Disc")
	look(Vector3(-0.3, 1.45, -0.6), disc.global_position)
	await ticks(4)
	check(actor.target == disc, "The CD was not found: %s" % actor.describe())
	check(not actor.can_store(), "The CD can be collected without the free pointer")
	await point(true)
	await ticks(4)
	await tap(KEY_SPACE)
	check(actor.in_hand() == disc, "Space did not pick up the CD")
	await tap(KEY_Q)
	check(disc.state.location == "inventory", "Q did not put the CD away")
	move_to(inventory.bar.browse.get_global_rect().get_center())
	await ticks(3)
	await tap(KEY_SPACE)
	check(inventory.picker.visible and paused, "Space did not press the inventory button")
	check(glow.shown.is_empty(), "Marks stay on behind the inventory")
	await point(false)
	await press(KEY_SPACE)
	check(not paused, "Space did not choose the CD")
	await ticks(4)
	check(actor.target == disc and actor.active != null, "The CD is not in the hand")
	check(labels() == ["Open tray"], "The shut drive should offer its tray: %s" % [labels()])
	var slot := drives.slots["CD"] as Interactable
	look(Vector3(-0.22, 1.4, -1.05), slot.global_position)
	await ticks(20)
	check(actor.hand.fit != null, "The drive was not aimed at")
	await frames(3)
	check(glow.shown.is_empty(), "The CD in hand is marked like the place it goes to")
	await picture("drive")
	await tap(KEY_SPACE)
	check(drives.eject.state.open and actor.active != null, "The tray must open, CD in hand")
	await ticks(50)
	check(labels() == ["Insert CD 1"], "The open tray takes the CD: %s" % [labels()])
	# Aim slightly beside the open tray: magnetic snap should still capture Insert CD 1.
	look(Vector3(-0.22, 1.4, -1.05), slot.global_position + Vector3(0.08, 0.05, 0.0))
	await ticks(15)
	check(actor.hand.fit != null and actor.hand.fit.label == "Insert CD 1",
			"Open CD tray did not magnetically capture nearby CD")
	await tap(KEY_SPACE)
	check(disc.state.location == "drive", "Space did not insert the CD: %s" % disc.state)
	await ticks(50)


## Parts of one thing do different jobs, and one button can be tapped or held.
func check_parts() -> void:
	var drawer := item("Furnishings/DeskDrawer0")
	var seat := item("Furnishings/RollingChair")
	await point(false)
	drawer.state.on = true
	drawer.commit(drawer.actions[0], {})
	await ticks(90)
	var tray := drawer.get_parent_node_3d()
	look(Vector3(0.1, 1.5, -0.3), tray.to_global(Vector3(-0.2, -0.07, 0)))
	await ticks(5)
	check(actor.target == drawer and actor.choices[0].label == "Put something in",
			"Inside the drawer: %s" % actor.describe())
	look(Vector3(0.1, 1.2, -0.3), tray.to_global(Vector3(0.0, 0, 0)))
	await ticks(5)
	check(actor.target == drawer and actor.choices[0].label == "Close", "Front of the drawer: %s"
			% actor.describe())
	await tap(KEY_SPACE)
	await ticks(90)
	check(not drawer.state.on, "The front did not close the drawer")
	var chair := seat.get_parent_node_3d()
	look(chair.to_global(Vector3(-0.3, 1.4, 0.7)), chair.to_global(Vector3(-0.06, 0.51, 0.2)))
	await ticks(5)
	check(actor.target == seat and actor.choices[0].label == "Adjust height", "Edge of the seat: %s"
			% actor.describe())
	look(chair.to_global(Vector3(-0.3, 1.4, 0.7)), chair.to_global(Vector3(0, 0.51, -0.05)))
	await ticks(5)
	check(actor.target == seat and actor.choices[0].label == "Sit", "Middle of the seat")
	var pc := room.get_node("Computer") as DeskComputer
	var tower := pc.tower_item
	tower.state.on = true
	look(tower.global_position + Vector3(0.5, 0.4, 0.5), tower.global_position)
	await ticks(5)
	check(actor.target == tower and actor.long_choice() != null, "The power button cannot be held")
	var done: Array[StringName] = []
	var note := func(action: InteractionAction, _decision: Dictionary) -> void:
		done.append(action.id)
	# Only the input is checked here, so keep the machine out of it.
	var links := tower.changed.get_connections()
	for link: Dictionary in links:
		tower.changed.disconnect(link.callable)
	tower.changed.connect(note)
	await tap(KEY_SPACE)
	check(done == [&"computer_shut_down"], "A tap did %s" % [done])
	done.clear()
	tower.state.on = true
	send(KEY_SPACE, true)
	await ticks(40)
	check(actor.active != null and actor.active.id == &"computer_cut_power", "Holding did nothing")
	send(KEY_SPACE, false)
	await ticks(4)
	check(actor.active == null and done.is_empty(), "Letting go early did %s" % [done])
	tower.changed.disconnect(note)
	for link: Dictionary in links:
		tower.changed.connect(link.callable)
	tower.state.on = false
	await check_computer(pc)


## One orange frame, and no blue one in the same place that hides it.
func check_frame(label: String) -> void:
	var seen := glow._frames.filter(func(frame: MeshInstance3D) -> bool: return frame.visible)
	var orange := seen.filter(func(frame: MeshInstance3D) -> bool:
		return frame.material_override == glow._edges[Style.AIMED])
	check(orange.size() == 1, "%s has %d orange frames" % [label, orange.size()])
	for frame: MeshInstance3D in seen:
		if orange and frame != orange[0]:
			check(not frame.global_transform.is_equal_approx(orange[0].global_transform),
					label + " has a blue frame over the orange one")


## Each button on the front of the computer does its own job.
func check_computer(pc: DeskComputer) -> void:
	var machine := pc.machine
	var tower := pc.tower_item
	var modem := pc.get_node("Modem") as Modem
	var front := pc.get_node("Tower") as Node3D
	var from := front.to_global(Vector3(0.1, 0.5, 0.75))
	var reset := front.to_global(Vector3(0, 0.214, 0.227))
	look(from, reset)
	await ticks(5)
	check(actor.target == tower and actor.choices.is_empty(), "Reset works while off: %s"
			% actor.describe())
	machine.state = VirtualMachine.State.RUNNING
	machine.changed.emit()
	await ticks(15)
	check(actor.choices.size() == 1 and actor.choices[0].label == "Reset", "Reset button: %s"
			% actor.describe())
	await point(true)
	await ticks(10)
	await picture("reset")
	check_frame("Reset")
	await point(false)
	# From above, a ray beside the crosshair reaches the floppy drive first.
	var above := front.global_position + Vector3(0.851, 0.891, 0.055)
	look(above, drives.slots["Floppy"].global_position)
	await ticks(5)
	check(actor.target == drives.slots["Floppy"], "Floppy drive from above: %s" % actor.describe())
	look(above, (tower.get_node("../Reset") as Node3D).global_position)
	await ticks(5)
	check(actor.target == tower and actor.point == &"Reset", "Reset from above: %s"
			% actor.describe())
	modem.connected = true
	var again := [0]
	machine.restarted.connect(func() -> void: again[0] += 1)
	await tap(KEY_SPACE)
	check(again[0] == 1 and machine.state == VirtualMachine.State.RUNNING,
			"The reset button did not restart the computer")
	check(not modem.connected, "The call outlasted a reset")
	look(from, front.to_global(Vector3(0.034, 0.214, 0.227)))
	await ticks(5)
	check(actor.choices[0].label == "Shut down", "Power button: %s" % actor.describe())
	machine.state = VirtualMachine.State.OFF
	machine.changed.emit()
	look(from, front.to_global(Vector3(0.056, 0.361, 0.229)))
	await ticks(5)
	check(actor.target == drives.eject, "CD button: %s" % actor.describe())
	check(actor.point == &"Button", "The CD button has no label beside the crosshair")
	var floppy := item("Clutter/FloppyDisk")
	var before: String = floppy.state.location
	check(drives.insert(floppy, "Floppy"), "The floppy did not go in")
	await ticks(40)
	look(from, front.to_global(Vector3(0.0365, 0.271, 0.229)))
	await ticks(5)
	check(actor.choices and actor.choices[0].label == "Eject " + floppy.title, "Floppy button: %s"
			% actor.describe())
	await tap(KEY_SPACE)
	await ticks(40)
	check(actor.target == floppy and actor.active != null, "The floppy is not in the hand")
	actor.cancel("Checked")
	inventory.move(floppy, before)
	await ticks(4)


func check_drawer() -> void:
	var clip := item("Clutter/SpareFloppy")
	var drawer := item("Furnishings/DeskDrawer0")
	var spot: StorageSpot = inventory.spots["desk_drawer_top"]
	inventory.move(clip, "inventory")
	look(Vector3(0.1, 1.5, -0.3), spot.to_global(spot.places[1]))
	inventory.hand(clip)
	await ticks(15)
	check(actor.hand.fit == null, "A closed drawer takes things")
	check(labels() == ["Insert " + clip.title], "The floppy drive is not marked: %s" % [labels()])
	var slot := drives.slots["Floppy"] as Interactable
	look(Vector3(-0.4, 1.35, -0.95), slot.global_position + Vector3(0, -0.12, 0.1))
	await ticks(30)
	await picture("floppy")
	look(Vector3(0.1, 1.5, -0.3), spot.to_global(spot.places[1]))
	await ticks(15)
	act(drawer)
	await ticks(90)
	look(spot.to_global(spot.places[1]) + Vector3(0.5, 0.8, 0.1), spot.to_global(spot.places[1]))
	await ticks(15)
	check(actor.hand.fit != null and actor.hand.fit.label == "Put away", "The open drawer takes nothing")
	await picture("drawer")
	await tap(KEY_SPACE)
	check(clip.state.location == "storage", "Space did not put it away: %s" % clip.state)
	actor.hold(clip)
	await ticks(5)
	await tap(KEY_Q)
	check(clip.state.location == "inventory", "The next key did not keep what was in hand")


func check_plug() -> void:
	var plug := item("Electrics/RadioPlug")
	var body := plug.get_parent() as OfficePlug
	var board := body.board
	for pulled: Interactable in [plug, item("Electrics/FloorLampPlug")]:
		act(pulled)
	look(Vector3(0.7, 1.0, 0.35), body.global_position)
	await ticks(60)
	actor.hold(plug)
	await ticks(5)
	var free_outlets: Array[String] = []
	for id: String in board.frames:
		if board.can_take(id, body):
			free_outlets.append(id)
	check(free_outlets.size() > 1 and actor.hand.fits.size() == free_outlets.size(),
			"Free outlets are not all framed")
	var other := ""
	for id: String in free_outlets:
		if id != body.outlet() and board.frames[id].origin.x > 1.0:
			other = id
	check(other != "", "No second outlet by the door: %s" % [free_outlets])
	look(Vector3(0.7, 1.0, 0.35), board.frames[other].origin)
	await ticks(40)
	await picture("plug")
	check(actor.hand.fit != null, "The outlet was not aimed at: %s" % actor.describe())
	var electrics := room.get_node("Electrics") as OfficeElectrics
	check_lead(body, electrics.leads["Radio"])
	check_lead(item("Electrics/FloorLampPlug").get_parent(), electrics.leads["FloorLamp"])
	await tap(KEY_SPACE)
	check(body.seated() and body.outlet() == other, "Space did not plug it in: %s" % plug.state)


## The modem and telephone draw their own leads.
func check_dropped() -> void:
	var extras := (room.get_node("Electrics") as OfficeElectrics).accessories
	var phone := room.get_node("Telephone")
	var leads := {"Electrics/Accessories/ModemPlug": extras.wires[0],
		"Electrics/Accessories/SpeakersPlug": extras.wires[1], "Telephone/PhonePlug": phone.lead}
	var lifted := {}
	for path: String in leads:
		var plug := item(path)
		act(plug)
		# Some outlets are almost on the floor.
		plug.get_parent_node_3d().global_position += Vector3(0.05, 0.15, 0)
		lifted[path] = plug.global_position
	await ticks(60)
	await frames(3)
	for path: String in leads:
		check(item(path).global_position.distance_to(lifted[path]) > 0.05, path + " did not fall")
		check_lead(item(path).get_parent(), leads[path])


## The end of a lead stays at its plug.
func check_lead(plug: OfficePlug, lead: MeshInstance3D) -> void:
	var nearest := INF
	for vertex: Vector3 in lead.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		nearest = minf(nearest, (lead.global_transform * vertex).distance_to(plug.global_position))
	check(nearest < 0.045, "The lead of %s is %.2f m away from it" % [plug.name, nearest])


func check_hook() -> void:
	var board := item("Equipment/Calendar")
	var body := board.get_parent() as RigidBody3D
	var home := body.global_transform
	var middle := home * ItemShape.boxes(body)[0].get_center()
	look(middle + Vector3(1.1, 0.1, 0), middle)
	await ticks(4)
	actor.hold(board)
	# Set it back as if it had been carried off.
	body.global_position += Vector3(0.6, -0.4, 0.5)
	await ticks(4)
	check(labels() == ["Hang up"], "The empty hook is not framed: %s" % [labels()])
	await picture("hook")
	check(actor.hand.fit != null, "The hook was not aimed at")
	await tap(KEY_SPACE)
	check(body.global_transform.is_equal_approx(home), "Space did not hang it up")


func labels() -> Array:
	return actor.hand.fits.map(func(use: HeldUse) -> String: return use.label)
