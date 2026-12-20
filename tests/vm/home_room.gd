extends SceneTree
## Uses the computer in the home office as the player does: press the power button, lean in, open
## the terminal, type, lean back and shut down. Run by cargo dev vm. Pass --keep-pictures for
## screenshots.

## Places on the desktop: the CD icon, and the eject arrow in the window of a disc.
const ICON := Vector2(60, 30)
const ARROW := Vector2(731, 486)

var pictures := "--keep-pictures" in OS.get_cmdline_user_args()
var room: Node3D
var computer: DeskComputer
var player: Player
var drives: MediaDrives
var heard := {}


func _initialize() -> void:
	room = (load("res://rooms/office/office.tscn") as PackedScene).instantiate()
	root.add_child(room)
	await process_frame
	computer = room.get_node("Computer")
	player = room.get_node("Player")
	drives = (room.get_node("RoomSave") as OfficeSave).drives
	computer.machine.reported.connect(
			func(words: PackedStringArray) -> void:
				heard[words[0]] = words[1] if words.size() > 1 else "")
	var passed := await play()
	print("ROOM_READY" if passed else "ROOM_FAILED %s %s"
			% [computer.describe(), player.interactor.describe()])
	computer.machine.cut_power()
	await until(func() -> bool: return not computer.machine.is_on(), 5)
	room.queue_free()
	# The audio server lets go of playing sounds a little later.
	await create_timer(0.3).timeout
	quit(int(not passed))


func play() -> bool:
	for stage: Callable in [start, use_window, load_floppy, lean_in, type, lean_back,
			close_tray, reset, shut_down, fail_to_start]:
		if not await stage.call():
			return false
	return true


func start() -> bool:
	player.position = Vector3(-0.25, 0, -1.3)
	# Let the body settle on the floor and clear of the chair before aiming from it.
	for i in 30:
		await physics_frame
	print("STAGE off")
	await keep("off")
	if not await load_cd():
		return false
	if not await use(computer.tower_item) or not computer.machine.is_on():
		return failed("the power button did nothing")
	print("STAGE starting")
	if not await until(func() -> bool:
			return computer.machine.texture != null and computer._warmth == 1.0, 30):
		return failed("no picture")
	await create_timer(2).timeout
	await keep("starting")
	if not await until(func() -> bool: return heard.has("desktop"), 90):
		return failed("no desktop")
	if not await settle():
		return failed("the hard disk never rested")
	await keep("desktop")
	if heard.get("mounted") != "cd%d" % loaded_number():
		return failed("the CD from before the start is not mounted")
	return true


func lean_in() -> bool:
	if not await use(computer.screen_item) or not player.interactor.captured:
		return failed("cannot use the screen")
	await create_timer(1).timeout
	if not player.interactor.captured:
		return failed("leaning in lost the screen")
	await keep("seated")
	print("STAGE pointer")
	var size := computer.screen_item.surface_size
	for place: Vector2 in [Vector2(100, 100), Vector2(900, 100), Vector2(512, 384),
		Vector2(100, 700), Vector2(900, 700)]:
		var got := Vector2(computer._touch(on_glass(place / size)))
		if got.distance_to(place) > 3:
			return failed("pointing at %s gave %s" % [place, got])
	return true


func type() -> bool:
	print("STAGE typing")
	await chord([KEY_CTRL, KEY_ALT], KEY_T)
	if not await settle():
		return failed("the hard disk never rested")
	for key: Key in [KEY_L, KEY_S, KEY_SPACE, KEY_MINUS, KEY_L, KEY_ENTER]:
		await chord([], key)
	var move := InputEventMouseMotion.new()
	move.position = on_glass(Vector2(0.6, 0.7))
	root.push_input(move)
	await create_timer(1).timeout
	await keep("typed")
	print("STAGE eject from the desktop")
	for letter in "umount /media/CD-ROM":
		var held := [KEY_SHIFT] if letter != letter.to_lower() else []
		await chord(held, letter.to_upper().unicode_at(0) as Key)
	await chord([], KEY_ENTER)
	if not await until(func() -> bool:
			return drives.eject.state.open and heard.get("removed") == "no_cd", 10):
		return failed("the eject arrow did not open the tray")
	return true


func lean_back() -> bool:
	print("STAGE leaving")
	Input.action_press("interaction_cancel")
	await physics_frame
	await physics_frame
	Input.action_release("interaction_cancel")
	if not await until(
			func() -> bool: return player._place == null, 3) or player.interactor.captured:
		return failed("cannot leave")
	if (
			absf(player.eyes.position.y - 1.62) > 0.01
			or absf(player.eyes.fov - (room.get_node("Menu") as SettingsMenu).settings.fov) > 0.1
	):
		return failed("the view did not return")
	if not await use(computer.monitor_item) or not await until(
			func() -> bool: return computer._warmth == 0.0, 2):
		return failed("the monitor did not switch off")
	await keep("monitor_off")
	await use(computer.monitor_item)
	return true


func close_tray() -> bool:
	print("STAGE closing the tray")
	var lip := drives.slots["CD"].get_node("../Lip") as Node3D
	if not await use(drives.slots["CD"], lip.global_position) or not await until(
			func() -> bool: return not drives.eject.state.open and not drives.moving(), 3):
		return failed("the tray did not close")
	return true


func reset() -> bool:
	print("STAGE reset")
	heard.erase("desktop")
	var button := computer.tower_item.get_node("../Reset") as Node3D
	if not await use(computer.tower_item, button.global_position):
		return failed("cannot press reset")
	if not await until(func() -> bool: return heard.has("desktop"), 90):
		return failed("the computer did not start again after a reset")
	if not await settle():
		return failed("the hard disk never rested")
	return true


func shut_down() -> bool:
	print("STAGE shutting down")
	if not await use(computer.tower_item):
		return failed("cannot shut down")
	if not await until(
			func() -> bool: return computer.machine.state == VirtualMachine.State.OFF, 30):
		return failed("did not shut down")
	return true


func fail_to_start() -> bool:
	print("STAGE fault")
	computer.machine.station = "missing"
	# The runner rejects any logged error, so check this expected one here instead.
	Engine.print_error_messages = false
	await use(computer.tower_item)
	var faulted := await until(
			func() -> bool: return computer.machine.state == VirtualMachine.State.FAILED, 10)
	Engine.print_error_messages = true
	if not faulted or computer.machine.describe().error != "unknown station":
		return failed("a missing computer did not fail")
	await create_timer(2).timeout
	await keep("fault")
	return true


func load_floppy() -> bool:
	print("STAGE office floppy")
	var item := room.get_node("Clutter/FloppyDisk/Interactable") as Interactable
	if not await use(item) or player.interactor.in_hand() != item:
		return failed("cannot pick up floppy with one click")
	player.interactor.store_held()
	var slot := drives.slots["Floppy"]
	if not await use(slot) or not drives.inventory.picker.visible:
		return failed("cannot select floppy from inventory")
	(drives.inventory.picker.main.values()[0] as Button).pressed.emit()
	if not await until(func() -> bool: return heard.get("mounted") == "floppy1", 10):
		return failed("the office floppy did not mount")
	if not await use(slot):
		return false
	if not await until(func() -> bool: return heard.get("removed") == "no_floppy", 5):
		return failed("the office floppy did not eject")
	# The drives take one press at a time, so let the disk finish sliding out.
	if not await until(func() -> bool: return not drives.moving(), 2):
		return failed("the floppy did not stop moving")
	await physics_frame
	if player.interactor.target != item or not player.interactor.active:
		return failed("the ejected floppy is not in the hand")
	player.interactor.cancel("Checked")
	drives.inventory.move(item, "inventory")
	return true


func loaded_number() -> int:
	return drives.numbers[drives.inventory.matching("CD", "drive")[0]]


## The disc opens its own window, also when it was in the drive before the computer started. The
## eject arrow in that window opens the real tray, and pushing the tray in opens the window again.
## Then the icon on the desktop does the same.
func use_window() -> bool:
	var opened := func() -> bool: return drives.eject.state.open and not drives.moving()
	var lip := drives.slots["CD"].get_node("../Lip") as Node3D
	for way: String in ["left in at the start", "put in later", "opened by its icon"]:
		print("STAGE CD window, ", way)
		if not await use(computer.screen_item) or not await until(
				func() -> bool: return player.interactor.captured and player._leaning == 1.0, 3):
			return failed("cannot use the screen")
		if way == "opened by its icon":
			await chord([KEY_ALT], KEY_F4)
			await create_timer(1).timeout
			await click_screen(ICON)
			await click_screen(ICON)
			if not await settle():
				return failed("the hard disk never rested")
		heard.erase("removed")
		await click_screen(ARROW)
		if not await until(opened, 8):
			return failed("a CD %s has no window with an eject arrow" % way)
		Input.action_press("interaction_cancel")
		await physics_frame
		await physics_frame
		Input.action_release("interaction_cancel")
		if not await until(func() -> bool: return player._place == null, 3):
			return failed("cannot leave the screen")
		heard.erase("mounted")
		if not await use(drives.slots["CD"], lip.global_position) or not await until(
				func() -> bool: return heard.has("mounted"), 10):
			return failed("the CD did not mount again")
		if not await settle():
			return failed("the hard disk never rested")
	return true


## Click a place on the picture with the real mouse.
func click_screen(place: Vector2) -> void:
	var at := on_glass(place / computer.screen_item.surface_size)
	var move := InputEventMouseMotion.new()
	move.position = at
	root.push_input(move, true)
	await create_timer(0.05).timeout
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = at
		root.push_input(event, true)
		await create_timer(0.05).timeout


func load_cd() -> bool:
	print("STAGE office CD")
	var disc := room.get_node("Clutter/Disc/Interactable") as Interactable
	if not await use(disc) or player.interactor.in_hand() != disc:
		return failed("cannot pick up the CD with one click")
	player.interactor.store_held()
	if not await use(drives.eject) or not await until(
			func() -> bool: return drives.eject.state.open and not drives.moving(), 3):
		return failed("the tray did not open")
	if not await use(drives.slots["CD"]) or not drives.inventory.picker.visible:
		return failed("cannot select the CD from inventory")
	(drives.inventory.picker.main.values()[0] as Button).pressed.emit()
	var shut_in := func() -> bool:
		return (disc.state.location == "drive" and not drives.eject.state.open
				and not drives.moving())
	if not await until(shut_in, 3):
		return failed("the CD did not go in")
	return true


func failed(reason: String) -> bool:
	print("REASON ", reason)
	return false


## Windows that are still loading take the keyboard when they open, so wait for a quiet hard disk.
func settle() -> bool:
	var seen := {"disk": -1, "since": 0}
	return await until(
			func() -> bool:
				if computer.machine.disk != seen.disk:
					seen.disk = computer.machine.disk
					seen.since = Time.get_ticks_msec()
				return Time.get_ticks_msec() - seen.since > 2500,
			30)


func until(done: Callable, seconds: float) -> bool:
	var began := Time.get_ticks_msec()
	while not done.call():
		if Time.get_ticks_msec() - began > seconds * 1000:
			return false
		await process_frame
	return true


## Opening a window takes the key, so press it only when the pointer is not yet as wanted.
func switch_pointer(on: bool) -> void:
	if player.interactor.pointer.wanted == on:
		return
	for down: bool in [true, false]:
		if down:
			Input.action_press("interaction_pointer")
		else:
			Input.action_release("interaction_pointer")
		await physics_frame
		await physics_frame


## Aim, switch on the free pointer, turn the wheel to a later choice and click the object.
func use(item: Interactable, at := Vector3.INF) -> bool:
	if at == Vector3.INF:
		at = item.global_position
	var eyes := player.eyes.global_position
	var way := at - eyes
	player.rotation = Vector3(0, atan2(-way.x, -way.z), 0)
	player.eyes.rotation = Vector3(atan2(way.y, Vector2(way.x, way.z).length()), 0, 0)
	await switch_pointer(true)
	if not await until(func() -> bool: return player.interactor.target == item, 2):
		return failed("%s is not the target but %s, %s"
				% [item.entity_id, player.interactor.entity, player.interactor.probe.reason])
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = player.eyes.unproject_position(at)
	for down: bool in [true, false]:
		click.pressed = down
		root.push_input(click, true)
	await physics_frame
	await physics_frame
	await switch_pointer(false)
	await physics_frame
	return true


## Window position over a part of the picture, given as 0 to 1.
func on_glass(part: Vector2) -> Vector2:
	var spot := (part - Vector2(0.5, 0.5)) * DeskComputer.SPAN
	var curve := 0.0125 * ((2 * spot.x) ** 2 + (2 * spot.y) ** 2)
	return root.get_camera_3d().unproject_position(
			computer.monitor.global_transform * Vector3(spot.x * 0.334, 0.284 - spot.y * 0.254,
					-0.013 - curve))


func chord(held: Array, key: Key) -> void:
	for code: Key in held:
		await press(code, true)
	await press(key, true)
	await press(key, false)
	for code: Key in held:
		await press(code, false)


func press(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = down
	root.push_input(event)
	await create_timer(0.03).timeout


func keep(title: String) -> void:
	if not pictures or DisplayServer.get_name() == "headless":
		return
	for i in 20:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.local/room_%s.png" % title)
