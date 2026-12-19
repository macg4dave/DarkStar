extends "res://tests/vm/home.gd"
## With each drive open and empty, insert media and copy its visible entries in PCManFM.
## The terminal checks the copies in the disposable guest. No refresh or reopening.

var pictures := "--keep-pictures" in OS.get_cmdline_user_args()


func _initialize() -> void:
	machine = VirtualMachine.new()
	machine.reported.connect(func(words: PackedStringArray) -> void:
		heard[words[0]] = words[1] if words.size() > 1 else ""
		print("GUEST ", " ".join(words)))
	root.add_child(machine)
	await process_frame
	machine.start()
	if not await reach(func() -> bool: return heard.has("desktop"), DESKTOP_TIME, "desktop"):
		return
	# The start-up notice takes the focus when it opens, so typing must wait for it.
	if not await reach_notice():
		return
	await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
	await settle()
	await type_text("pcmanfm /media/CD-ROM")
	await settle()
	if not await copy_visible("cd", "/home/operator"):
		return
	await navigate("/media/Floppy")
	if not await copy_visible("floppy", "/home/operator/Documents"):
		return
	await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
	await settle()
	await type_text("test ! -L ID.TXT && grep -q cd1 ID.TXT && "
			+ "grep -q floppy1 Documents/ID.TXT && echo off > /run/power")
	if await reach(func() -> bool: return not machine.is_on(), 15, "both visible disk IDs"):
		print("MEDIA_GUI_READY")
		quit()


func navigate(path: String) -> void:
	await type_key(KEY_L, [KEY_CTRL])
	await type_text(path)
	await settle()


func copy_visible(drive: String, destination: String) -> bool:
	print("STAGE insert into open ", drive)
	machine.set_media(drive, 1)
	var mounted := func() -> bool: return heard.get("mounted") == drive + "1"
	if not await reach(mounted, 10, drive):
		return false
	await settle()
	if pictures:
		await shot(drive)
	await type_key(KEY_A, [KEY_CTRL])
	await type_key(KEY_C, [KEY_CTRL])
	await navigate(destination)
	await type_key(KEY_V, [KEY_CTRL])
	await settle()
	if pictures:
		await shot(drive + "_copy")
	return true


func shot(label: String) -> void:
	machine.texture = null
	machine.point(Vector2i(850 + label.length() * 10, 590))
	if await reach(func() -> bool: return machine.texture != null, 3, "frame"):
		machine.texture.get_image().save_png("res://.local/media_" + label + ".png")


## Wait until the guest has drawn nothing new for a second.
func settle() -> void:
	var began := Time.get_ticks_msec()
	var changed := began
	var frames := machine.frames
	while Time.get_ticks_msec() - changed < 1000 and Time.get_ticks_msec() - began < 9000:
		await process_frame
		if machine.frames != frames:
			frames = machine.frames
			changed = Time.get_ticks_msec()


## Wait for the white notice over the dark wallpaper.
func reach_notice() -> bool:
	const INSIDE := Vector2i(740, 498)
	var began := Time.get_ticks_msec()
	while Time.get_ticks_msec() - began < 20000:
		# Without a window, only a new texture can be read back.
		machine.texture = null
		machine.point(Vector2i(900, 590 + machine.frames % 2))
		if not await reach(func() -> bool: return machine.texture != null, 3, "frame"):
			return false
		if machine.texture.get_image().get_pixelv(INSIDE).get_luminance() > 0.8:
			return true
	stop("no start-up notice")
	return false
