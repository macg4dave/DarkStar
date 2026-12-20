extends SceneTree
## Uses the office with the use key alone and checks what is highlighted. Run by cargo dev test.
## Pass --keep-pictures in a small window to save .local/action_*.png.

const FILE := "user://action_check.cfg"
const Style := InteractionHighlight.Style
var failures := 0
var room: Node
var player: Player
var actor: Interactor
var glow: InteractionHighlight
var inventory: Inventory
var drives: MediaDrives


func check(passed: bool, context: String) -> void:
	if not passed:
		failures += 1
		push_error(context)


func _initialize() -> void:
	DirAccess.remove_absolute(FILE)
	room = (load("res://rooms/office/office.tscn") as PackedScene).instantiate()
	(room.get_node("Menu") as SettingsMenu).path = FILE
	root.add_child(room)
	await process_frame
	player = room.get_node("Player")
	player.set_physics_process(false)
	actor = player.interactor
	glow = player.find_children("*", "InteractionHighlight", true, false)[0]
	inventory = room.get_node("Inventory")
	drives = room.get_node("Drives")
	await ticks(5)
	await check_look()
	await check_pointer()
	await check_carry()
	await check_media()
	await check_drawer()
	await check_plug()
	await check_dropped()
	await check_hook()
	DirAccess.remove_absolute(FILE)
	room.queue_free()
	# The audio server lets go of playing sounds a little later, in real time.
	await create_timer(0.3).timeout
	print("ACTION_READY" if failures == 0 else "ACTION_FAILED")
	quit(int(failures > 0))


func check_look() -> void:
	var lamp := item("Electrics/CeilingSwitch")
	look(lamp.global_position + lamp.global_basis.z * 1.2, lamp.global_position)
	await ticks(4)
	var was: bool = lamp.state.on
	check(actor.target == lamp, "The switch was not found: %s" % actor.describe())
	check(not actor.choices.is_empty(), "The crosshair has no ring over the switch")
	check(glow.shown.is_empty(), "Looking around marks objects: %s" % glow.shown)
	check(lamp.state.on == was, "Looking alone used the switch")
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
	check(glow.shown.get(mug) == Style.AIMED, "The mug under the pointer does not stand out")
	var marked := 0
	for mesh: MeshInstance3D in mug.get_parent().find_children("*", "MeshInstance3D", true, false):
		marked += int(mesh.material_overlay != null)
	check(marked > 0, "The mug has no outline")
	for thing in glow.shown:
		check(not thing.available(thing.points[0].name if thing.points else &"").is_empty(),
				"%s is marked but does nothing" % thing.title)
	for path: String in ["Furnishings/RollingChair", "Computer/Tower/Power", "Drives/Eject",
			"Equipment/Keyboard", "Clutter/Disc"]:
		check(glow.shown.has(item(path)), path + " can be touched but is not marked")
	for path: String in ["Layout/Door/Handle", "Equipment/Wipeboard",
			"Electrics/Inkjet/OutputSheet"]:
		check(not glow.shown.has(item(path)), path + " is marked but cannot be touched from here")
	check(eyes == player.eyes.global_position, "The view moved")
	await picture("touch")
	await point(false)
	await ticks(4)
	await frames(3)
	check(glow.shown.is_empty(), "The marks outlast the pointer")


func check_carry() -> void:
	var mug := item("Corner/Mug")
	var keyboard := item("Equipment/Keyboard")
	look(keyboard.global_position + Vector3(0.3, 0.7, 0.2), keyboard.global_position)
	await ticks(4)
	await frames(3)
	check(actor.target == keyboard and actor.movable, "No ring over what can be moved")
	check(glow.shown.is_empty(), "The crosshair marks the keyboard itself")
	await picture("crosshair")
	await tap(KEY_SPACE)
	check(actor.active == null, "Space picked something up without the free pointer")
	look(Vector3(-0.35, 1.5, -1.0), mug.global_position)
	await ticks(4)
	check(actor.target == mug and actor.movable and actor.choices.all(
			func(choice: InteractionAction) -> bool:
				return choice.mode != InteractionAction.Mode.MOVE),
			"The mug is offered to the use key: %s" % actor.describe())
	await point(true)
	await ticks(4)
	await tap(KEY_SPACE)
	await point(false)
	await ticks(3)
	await frames(3)
	check(actor.active != null and actor.target == mug, "Space did not pick up the mug")
	check(actor.fits.is_empty(), "A mug fits nowhere special")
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
	check(disc.state.location == "inventory", "Space did not collect the CD")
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
	check(actor.fit != null, "The drive was not aimed at")
	await frames(3)
	check(glow.shown == {disc: Style.FIT}, "The CD in hand does not show that it fits")
	await picture("drive")
	await tap(KEY_SPACE)
	check(drives.eject.state.open and actor.active != null, "The tray must open, CD in hand")
	await ticks(50)
	check(labels() == ["Insert CD 1"], "The open tray takes the CD: %s" % [labels()])
	await tap(KEY_SPACE)
	check(disc.state.location == "drive", "Space did not insert the CD: %s" % disc.state)
	await ticks(50)


func check_drawer() -> void:
	var clip := item("Clutter/SpareFloppy")
	var drawer := item("Furnishings/DeskDrawer0")
	var spot: StorageSpot = inventory.spots["desk_drawer_top"]
	inventory.move(clip, "inventory")
	look(Vector3(0.1, 1.5, -0.3), spot.to_global(spot.places[1]))
	inventory.hand(clip)
	await ticks(15)
	check(actor.fit == null, "A closed drawer takes things")
	check(labels() == ["Insert " + clip.title], "The floppy drive is not marked: %s" % [labels()])
	var slot := drives.slots["Floppy"] as Interactable
	look(Vector3(-0.4, 1.35, -0.95), slot.global_position + Vector3(0, -0.12, 0.1))
	await ticks(30)
	await picture("floppy")
	look(Vector3(0.1, 1.5, -0.3), spot.to_global(spot.places[1]))
	await ticks(15)
	drawer.commit(drawer.available(&"")[0], {})
	await ticks(90)
	look(spot.to_global(spot.places[1]) + Vector3(0.5, 0.8, 0.1), spot.to_global(spot.places[1]))
	await ticks(15)
	check(actor.fit != null and actor.fit.label == "Put away", "The open drawer takes nothing")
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
		pulled.commit(pulled.available(&"")[0], {})
	look(Vector3(0.7, 1.0, 0.35), body.global_position)
	await ticks(60)
	actor.hold(plug)
	await ticks(5)
	var open: Array[String] = []
	for id in board.frames:
		if board.can_take(id, body):
			open.append(id)
	check(open.size() > 1 and actor.fits.size() == open.size(), "Free outlets are not all framed")
	var other := ""
	for id in open:
		if id != body.outlet() and board.frames[id].origin.x > 1.0:
			other = id
	check(other != "", "No second outlet by the door: %s" % [open])
	look(Vector3(0.7, 1.0, 0.35), board.frames[other].origin)
	await ticks(40)
	await picture("plug")
	check(actor.fit != null, "The outlet was not aimed at: %s" % actor.describe())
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
		plug.commit(plug.available(&"")[0], {})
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
	for point: Vector3 in lead.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		nearest = minf(nearest, (lead.global_transform * point).distance_to(plug.global_position))
	check(nearest < 0.045, "The lead of %s is %.2f m away from it" % [plug.name, nearest])


func check_hook() -> void:
	var board := item("Equipment/Wipeboard")
	var body := board.get_parent_node_3d()
	var home := body.global_transform
	look(home.origin + Vector3(-1.1, 0.1, 0), home.origin)
	await ticks(4)
	actor.hold(board)
	# Set it back as if it had been carried off.
	body.global_position += Vector3(-0.6, -0.5, -0.5)
	await ticks(4)
	check(labels() == ["Hang up"], "The empty hook is not framed: %s" % [labels()])
	await picture("hook")
	check(actor.fit != null, "The hook was not aimed at")
	await tap(KEY_SPACE)
	check(body.global_transform.is_equal_approx(home), "Space did not hang it up")


func labels() -> Array:
	return actor.fits.map(func(use: HeldUse) -> String: return use.label)


func item(path: String) -> Interactable:
	return room.get_node(path + "/Interactable") as Interactable


func look(from: Vector3, at: Vector3) -> void:
	player.eyes.global_position = from
	player.eyes.look_at(at)


func move_to(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	root.push_input(event, true)


func send(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func press(key: Key) -> void:
	send(key, true)
	await process_frame
	send(key, false)
	await process_frame


func tap(key: Key) -> void:
	send(key, true)
	await ticks(2)
	send(key, false)
	await ticks(3)


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func frames(count: int) -> void:
	for i in count:
		await process_frame


func picture(title: String) -> void:
	if "--keep-pictures" in OS.get_cmdline_user_args():
		for i in 30:
			await process_frame
		root.get_texture().get_image().save_png("res://.local/action_%s.png" % title)


func point(on: bool) -> void:
	if actor.pointer_on != on:
		await tap(KEY_ALT)
