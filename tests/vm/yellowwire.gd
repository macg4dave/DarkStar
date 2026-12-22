extends "res://tests/vm/home.gd"
## Opens YellowWire from its desktop icon, which dials by itself, then searches and downloads as the
## player does. The download must carry packets over the line, for the lamps of the modem.
## Saves .local/yellowwire_desktop, _offline, _found and _later.png. Run by cargo dev vm.

const YELLOW := Color8(255, 204, 0)
## Places in the window, from its top left corner.
const INPUT := Vector2i(250, 66)
const FIRST_FILE := Vector2i(100, 120)
const DOWNLOAD := Vector2i(63, 303)
## The stripe at the top of the window, which is how the test finds it.
const STRIPE := 300
## The headings of the results, which must outlast a click on a row.
const HEADINGS := Rect2i(10, 91, 680, 17)
## The part of the desktop that holds the icons.
const ICONS := Rect2i(0, 0, 130, 740)


func _initialize() -> void:
	machine = VirtualMachine.new()
	machine.reported.connect(func(words: PackedStringArray) -> void:
		heard[words[0]] = words[1] if words.size() > 1 else ""
		print("GUEST ", " ".join(words)))
	root.add_child(machine)
	var modem := Modem.new()
	modem.machine = machine
	root.add_child(modem)
	await process_frame
	machine.start()
	if not await reach(func() -> bool: return heard.has("desktop"), DESKTOP_TIME, "desktop"):
		return
	if not await settle():
		return
	var icon := _yellow(await _picture("desktop"), ICONS)
	if not icon.has_area():
		stop("no yellow icon on the desktop")
		return
	await _click(icon.get_center())
	await _click(icon.get_center())
	if not await settle():
		return
	var offline := await _picture("offline")
	var window := _window(offline)
	if window == Vector2i(-1, -1):
		stop("the icon did not open the window")
		return
	# Nothing else dials, so the call shows that YellowWire did.
	if not await reach(func() -> bool: return heard.get("modem") == "connected", 60, "online"):
		return
	await create_timer(2).timeout
	var received := machine.received
	await _click(window + INPUT)
	await type_text("brittany spears mp3 exe")
	await create_timer(1).timeout
	await _click(window + FIRST_FILE)
	await _click(window + DOWNLOAD)
	await create_timer(2).timeout
	var found := await _picture("found")
	var headings := Rect2i(window + HEADINGS.position, HEADINGS.size)
	if offline.get_region(headings).get_data() != found.get_region(headings).get_data():
		stop("the headings went when a row was chosen")
		return
	var before := _count(found)
	var after := before
	var start := Time.get_ticks_msec()
	while after < before + 100 and Time.get_ticks_msec() - start < 60000:
		await create_timer(2).timeout
		after = _count(await _picture("later"))
	print("YELLOW %d dots, then %d" % [before, after])
	if after < before + 100:
		stop("the progress bar did not grow")
		return
	print("YELLOW %d packets received" % (machine.received - received))
	if machine.received < received + 10:
		stop("the download carried nothing over the line")
		return
	machine.shut_down()
	if not await reach(
			func() -> bool: return machine.state == VirtualMachine.State.OFF, 30, "shutdown"):
		return
	print("YELLOWWIRE_READY")
	quit()


func _picture(id: String) -> Image:
	await keep_picture()
	var path := "res://.local/yellowwire_%s.png" % id
	DirAccess.rename_absolute("res://.local/desktop.png", path)
	return Image.load_from_file(path)


func _click(at: Vector2i) -> void:
	machine.point(at)
	await create_timer(0.1).timeout
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		machine.point(at, event)
		await create_timer(0.08).timeout


## The smallest area that holds everything yellow in a part of the screen.
func _yellow(picture: Image, part: Rect2i) -> Rect2i:
	var found := Rect2i()
	for y in range(part.position.y, part.end.y):
		for x in range(part.position.x, part.end.x):
			if _is_yellow(picture.get_pixel(x, y)):
				var dot := Rect2i(x, y, 1, 1)
				found = found.merge(dot) if found.has_area() else dot
	return found


## The top left corner of the window, where a long yellow line starts.
func _window(picture: Image) -> Vector2i:
	for y in picture.get_height():
		var run := 0
		for x in picture.get_width():
			run = run + 1 if _is_yellow(picture.get_pixel(x, y)) else 0
			if run == STRIPE:
				return Vector2i(x - STRIPE + 1, y)
	return Vector2i(-1, -1)


func _count(picture: Image) -> int:
	var count := 0
	for y in picture.get_height():
		for x in picture.get_width():
			count += int(_is_yellow(picture.get_pixel(x, y)))
	return count


## The screen of the computer rounds its colours.
func _is_yellow(color: Color) -> bool:
	return (absf(color.r - YELLOW.r) < 0.04 and absf(color.g - YELLOW.g) < 0.04
			and absf(color.b - YELLOW.b) < 0.04)
