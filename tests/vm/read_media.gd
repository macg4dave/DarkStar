extends "res://tests/vm/home.gd"
## Insert each example disk and open all its files from the window that appears, one after another.
## Run by cargo dev vm. Pass --keep-pictures for screenshots.

## Files that the player should see on each disk.
const FILES := {"cd1": 2, "cd2": 2, "floppy1": 1, "floppy2": 2}

var pictures := "--keep-pictures" in OS.get_cmdline_user_args()
var shots := 0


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
	await type_key(KEY_ENTER)
	await rest()
	for id: String in FILES:
		if not await open_files(id):
			return
	await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
	await rest()
	# The session log names every file opened. The disks must still be in their drives.
	await type_text("cd /var/log; [ $(grep -c 'mousepad.*media' session.log) = %d ] && "
			% FILES.values().reduce(func(sum: int, count: int) -> int: return sum + count)
			+ "grep -q cd2 /media/CD-ROM/.id && grep -q floppy2 /media/Floppy/.id && "
			+ "! umount /media/Floppy && umount /media/CD-ROM")
	if not await reach(func() -> bool: return heard.get("eject") == "cd", 15, "every file"):
		return
	machine.cut_power()
	await reach(func() -> bool: return not machine.is_on(), 8, "off")
	print("MEDIA_READY")
	quit()


func open_files(id: String) -> bool:
	machine.set_media(id.rstrip("0123456789"), int(id))
	if not await reach(func() -> bool: return heard.get("mounted") == id, 10, id):
		return false
	await rest()
	for number: int in FILES[id]:
		# The file manager selects a little after the key, so leave the pauses a person would.
		await type_key(KEY_HOME)
		await create_timer(0.3).timeout
		for step in number:
			await type_key(KEY_RIGHT)
			await create_timer(0.3).timeout
		await type_key(KEY_ENTER)
		await rest()
		await shot("%s_%d" % [id, number + 1])
		await type_key(KEY_F4, [KEY_ALT])
		await rest()
	await type_key(KEY_F4, [KEY_ALT])
	await rest()
	return true


func shot(label: String) -> void:
	if not pictures:
		return
	machine.texture = null
	# Only a pointer in a new place makes the guest draw.
	shots += 1
	machine.point(Vector2i(850 + shots % 10 * 10, 720))
	if await reach(func() -> bool: return machine.texture != null, 3, "frame"):
		machine.texture.get_image().save_png("res://.local/media_" + label + ".png")


## Wait until the guest has drawn and read nothing new for two seconds.
func rest() -> void:
	var began := Time.get_ticks_msec()
	var changed := began
	var seen := [0, 0, 0]
	while Time.get_ticks_msec() - changed < 2000 and Time.get_ticks_msec() - began < 25000:
		await process_frame
		var now := [machine.frames, machine.disk, machine.cd_reads]
		if now != seen or machine.floppy_motor:
			seen = now
			changed = Time.get_ticks_msec()


## Wait for the white notice over the dark wallpaper. It opens in the middle or in the corner, and
## this place is inside it either way.
func reach_notice() -> bool:
	const INSIDE := Vector2i(500, 270)
	var began := Time.get_ticks_msec()
	while Time.get_ticks_msec() - began < 20000:
		# Without a window, only a new texture can be read back.
		machine.texture = null
		shots += 1
		machine.point(Vector2i(900, 590 + shots % 2))
		if not await reach(func() -> bool: return machine.texture != null, 3, "frame"):
			return false
		if machine.texture.get_image().get_pixelv(INSIDE).get_luminance() > 0.95:
			return true
	stop("no start-up notice")
	return false
