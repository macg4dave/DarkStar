class_name VirtualMachine
extends Node
## One real computer, run by the darkvm service. Owns the process, its picture and its input.
## See docs/computers.md for the message format.

## The power state changed.
signal changed
## The computer started again without losing power.
signal restarted
## A new picture arrived. light is its average colour.
signal drawn(light: Color)
## A fixed status line from the guest, such as "desktop".
signal reported(words: PackedStringArray)
## A program in the guest printed a page. It only comes after take_page.
signal printed(page: PrintedPage)

enum State {
	OFF,
	STARTING,
	RUNNING,
	STOPPING,
	FAILED,
}

const SERVICE := "res://tools/vm/target/release/darkvm.exe"
const SPECIAL := {
	KEY_SHIFT: 0xffe1, KEY_CTRL: 0xffe3, KEY_ALT: 0xffe9, KEY_CAPSLOCK: 0xffe5,
	KEY_ESCAPE: 0xff1b, KEY_TAB: 0xff09, KEY_ENTER: 0xff0d, KEY_KP_ENTER: 0xff0d,
	KEY_BACKSPACE: 0xff08,
	KEY_INSERT: 0xff63, KEY_DELETE: 0xffff, KEY_HOME: 0xff50, KEY_END: 0xff57,
	KEY_PAGEUP: 0xff55, KEY_PAGEDOWN: 0xff56,
	KEY_LEFT: 0xff51, KEY_UP: 0xff52, KEY_RIGHT: 0xff53, KEY_DOWN: 0xff54,
	KEY_KP_ADD: 0x2b, KEY_KP_SUBTRACT: 0x2d, KEY_KP_MULTIPLY: 0x2a, KEY_KP_DIVIDE: 0x2f,
	KEY_KP_PERIOD: 0x2e,
	# Godot names physical keys after the US layout. These two sit elsewhere on a UK keyboard.
	KEY_BACKSLASH: 0x23, KEY_SECTION: 0x5c,
}
const BUTTONS := {
	MOUSE_BUTTON_LEFT: 1, MOUSE_BUTTON_MIDDLE: 2, MOUSE_BUTTON_RIGHT: 4,
	MOUSE_BUTTON_WHEEL_UP: 8, MOUSE_BUTTON_WHEEL_DOWN: 16,
}

## Name of the computer inside its image folder.
@export var station := "home"
## Folder with the disk images, made by cargo dev image. DARKVM_HOME replaces it in checks.
@export_dir var images := "res://.local/images/continuity"

var state := State.OFF
var texture: ImageTexture
## Hard disk reads and writes so far.
var disk := 0
## CD reads so far.
var cd_reads := 0
## Whether the guest runs the floppy motor, as it does for every access.
var floppy_motor := false
## Packets sent and received over the telephone line so far.
var sent := 0
var received := 0
## Pictures received since the start.
var frames := 0
## Shortest time between pictures, in milliseconds. Negative stops them.
var interval := 0
var _error := ""
var _pipe: FileAccess
var _reader := Thread.new()
var _waiting := false
## The reset button was pressed, and the service has not ended yet.
var _restarting := false
var _next := 0
var _buttons := 0
var _media: Dictionary[String, int] = {}


func _process(_delta: float) -> void:
	if not _reader.is_started():
		return
	if not _waiting and interval >= 0 and Time.get_ticks_msec() >= _next:
		_waiting = true
		_next = Time.get_ticks_msec() + interval
		_send({"op": "frame"})


func _exit_tree() -> void:
	cut_power()
	_finish()


## Where a file outside the game pack is on this PC. cargo dev package puts them in the computer
## folder beside the program, because Windows cannot run or open anything inside the pack.
static func host_path(source: String, packaged: String,
		exported := not OS.has_feature("editor")) -> String:
	if exported:
		return OS.get_executable_path().get_base_dir().path_join("computer").path_join(packaged)
	return ProjectSettings.globalize_path(source)


func is_on() -> bool:
	return state != State.OFF and state != State.FAILED


## Zero ejects. A physical disk left in a drive survives a guest power cycle.
func set_media(drive: String, number: int) -> void:
	if _media.get(drive, 0) == number:
		return
	_media[drive] = number
	if state == State.RUNNING:
		_send({"op": "media", "drive": drive, "number": number})


## Ask the modem to call a set of sites, such as 1 for web1. Zero hangs up.
func dial(number: int) -> void:
	if state == State.RUNNING:
		_send({"op": "call", "number": number})


## The printer in the room can take one page. Until then pages wait in the computer.
func take_page() -> void:
	if state == State.RUNNING:
		_send({"op": "paper"})


func media_number(drive: String) -> int:
	return _media.get(drive, 0)


func start() -> void:
	if is_on():
		return
	_error = ""
	disk = 0
	cd_reads = 0
	floppy_motor = false
	sent = 0
	received = 0
	frames = 0
	_buttons = 0
	_waiting = false
	var folder := OS.get_environment("DARKVM_HOME")
	if folder.is_empty():
		folder = host_path(images, "images/" + images.get_file())
	var process := OS.execute_with_pipe(host_path(SERVICE, SERVICE.get_file()),
			["--images", folder, station])
	if process.is_empty():
		_fail("the darkvm service is missing. Build tools/vm")
		return
	_pipe = process.stdio
	_reader.start(_follow.bind(_pipe))
	_enter(State.STARTING)


## Forget a failure, as switching off a broken computer does.
func clear() -> void:
	if state == State.FAILED:
		_enter(State.OFF)


## Press the power button of a running computer, so it closes its files and switches itself off.
func shut_down() -> void:
	if is_on():
		_send({"op": "shutdown"})
		_enter(State.STOPPING)


## Start again at once, as the reset button does. Unsaved work in the guest is lost.
## The service starts anew, because the boot loader hangs after a warm reset under WHPX. Until then
## the computer counts as on, so its lights and fan carry on.
func reset() -> void:
	if not is_on():
		return
	_restarting = true
	restarted.emit()
	_send({"op": "off"})
	if state == State.STOPPING:
		_enter(State.RUNNING)


## Switch off at once. Unsaved work in the guest is lost.
func cut_power() -> void:
	if is_on():
		_send({"op": "off"})
		_enter(State.STOPPING)


func press_key(event: InputEventKey) -> void:
	if event.echo:
		return
	var key := event.physical_keycode if event.physical_keycode else event.keycode
	var code: int = SPECIAL.get(key, 0)
	if key >= KEY_A and key <= KEY_Z:
		code = key + 32
	elif key >= KEY_F1 and key <= KEY_F12:
		code = 0xffbe + key - KEY_F1
	elif key >= KEY_KP_0 and key <= KEY_KP_9:
		code = KEY_0 + key - KEY_KP_0
	elif not code and key >= KEY_SPACE and key <= KEY_ASCIITILDE:
		code = key
	if code:
		_send({"op": "key", "code": code, "down": event.pressed})


## Move the guest pointer to a place on its display, pressing or releasing a button if given.
func point(place: Vector2i, event: InputEventMouseButton = null) -> void:
	if event:
		var mask: int = BUTTONS.get(event.button_index, 0)
		_buttons = _buttons | mask if event.pressed else _buttons & ~mask
	_send({"op": "pointer", "x": maxi(0, place.x), "y": maxi(0, place.y), "buttons": _buttons})


## Let go of every key and button.
func release() -> void:
	_buttons = 0
	_send({"op": "release"})


func describe() -> Dictionary:
	return {
		"state": State.find_key(state), "station": station, "frames": frames, "disk": disk,
		"cd_reads": cd_reads, "floppy_motor": floppy_motor, "error": _error,
	}


func _send(message: Dictionary) -> void:
	if _pipe:
		_pipe.store_line(JSON.stringify(message))
		_pipe.flush()


func _enter(next: State) -> void:
	if state != next:
		state = next
		changed.emit()


func _fail(reason: String) -> void:
	_error = reason
	push_error("Computer %s: %s" % [station, reason])
	_enter(State.FAILED)


## Runs after everything the service sent, unless the node left the tree first.
func _finish() -> void:
	if not _reader.is_started():
		return
	var switched_off: bool = _reader.wait_to_finish()
	_pipe = null
	texture = null
	var again := _restarting and state != State.STOPPING and _error.is_empty()
	_restarting = false
	if again:
		state = State.OFF
		start()
	elif state == State.STOPPING or (switched_off and _error.is_empty()):
		_enter(State.OFF)
	else:
		_fail(_error if _error else "the service ended without a reason")


func _report(packet: Dictionary) -> void:
	if packet.has("error"):
		_error = str(packet.error)
	if packet.has("unreadable"):
		push_warning("Computer %s cannot read %s" % [station, packet.unreadable])
	if packet.has("disk") and packet.disk is float:
		disk = int(packet.disk)
	if packet.get("cd") is float:
		cd_reads = int(packet.cd)
	if packet.get("floppy") is bool:
		floppy_motor = packet.floppy
	if packet.get("sent") is float:
		sent = int(packet.sent)
	if packet.get("received") is float:
		received = int(packet.received)
	if packet.has("pid") and state == State.STARTING:
		_enter(State.RUNNING)
		for drive: String in _media:
			if _media[drive]:
				_send({"op": "media", "drive": drive, "number": _media[drive]})
	if packet.has("unprintable"):
		push_warning("Computer %s cannot print: %s" % [station, packet.unprintable])
	if packet.has("no_answer"):
		push_warning("Computer %s cannot go online: %s" % [station, packet.no_answer])
	if packet.get("guest") is String:
		reported.emit((packet.guest as String).trim_prefix("ATRIUM_TEST ").split(" "))


func _show(image: Image, light: Color) -> void:
	_waiting = false
	frames += 1
	if texture and texture.get_size() == Vector2(image.get_size()):
		texture.update(image)
	else:
		texture = ImageTexture.create_from_image(image)
	drawn.emit(light)


## Runs on its own thread. The end is queued like every reply, so the last picture or error is
## handled before it.
func _follow(pipe: FileAccess) -> bool:
	var switched_off := _read(pipe)
	_finish.call_deferred()
	return switched_off


## Read replies until the service ends. Returns whether the guest switched itself off.
func _read(pipe: FileAccess) -> bool:
	while true:
		var line := pipe.get_line()
		if line.is_empty():
			return false
		var packet: Variant = JSON.parse_string(line)
		if not packet is Dictionary:
			_report.call_deferred({"error": "unreadable reply"})
			return false
		if packet.has("stopped"):
			return true
		if packet.has("paper"):
			var dots := _dots(pipe, Vector2i(packet.paper[0], packet.paper[1]))
			if not dots:
				return false
			_print.call_deferred(PrintedPage.of(dots, packet.words))
			continue
		if not packet.has("w"):
			_report.call_deferred(packet)
			continue
		var image := _dots(pipe, Vector2i(packet.w, packet.h))
		if not image:
			return false
		# Prepare the picture here, so that the main thread only uploads it.
		image.convert(Image.FORMAT_RGBA8)
		image.generate_mipmaps()
		var last := image.get_data().slice(image.get_mipmap_offset(image.get_mipmap_count()))
		_show.call_deferred(image, Color8(last[0], last[1], last[2]))
	return false


## Read a picture of this size, or nothing when the service ends first.
func _dots(pipe: FileAccess, size: Vector2i) -> Image:
	var pixels := PackedByteArray()
	while pixels.size() < size.x * size.y * 3:
		var part := pipe.get_buffer(size.x * size.y * 3 - pixels.size())
		if part.is_empty():
			return null
		pixels.append_array(part)
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGB8, pixels)


func _print(page: PrintedPage) -> void:
	printed.emit(page)
