extends SceneTree
## Boots one frozen computer, the home office one or any built system, and uses it through its real
## keyboard and mouse, twice. The image is frozen, so a file written in the first start must be gone
## in the second. Run by cargo dev vm.

const DESKTOP_TIME := 90.0
var machine: VirtualMachine
var heard: Dictionary[String, String] = {}


func _attach(with_modem := false) -> Modem:
	machine = VirtualMachine.new()
	machine.reported.connect(func(words: PackedStringArray) -> void:
		heard[words[0]] = words[1] if words.size() > 1 else ""
		print("GUEST ", " ".join(words))
	)
	root.add_child(machine)
	var modem: Modem = null
	if with_modem:
		modem = Modem.new()
		modem.machine = machine
		root.add_child(modem)
	return modem


## Start the guest and wait until the desktop reports ready.
func boot(with_modem := false, on_machine := Callable()) -> Modem:
	var modem := _attach(with_modem)
	if on_machine.is_valid():
		on_machine.call(machine)
	await process_frame
	machine.start()
	if not await reach(func() -> bool: return heard.has("desktop"), DESKTOP_TIME, "desktop"):
		return null
	return modem


func _initialize() -> void:
	_attach()
	await process_frame
	# With -- --second, only the start with disks in the drives.
	var rounds := [1] if "--second" in OS.get_cmdline_user_args() else [0, 1]
	for round_number: int in rounds:
		print("STAGE boot %d" % (round_number + 1))
		heard.clear()
		if not round_number:
			machine.set_media("cd", 1)
		else:
			machine.set_media("cd", 2)
			machine.set_media("floppy", 2)
		machine.start()
		if not await reach(func() -> bool: return heard.has("desktop"), DESKTOP_TIME, "desktop"):
			return
		if not heard.has("isolated"):
			stop("the guest is not isolated")
			return
		if heard.get("boots") != "1":
			stop("the computer did not start from the frozen image")
			return
		if not round_number and not await check_media():
			return
		if not await settle():
			return
		if not round_number:
			await keep_picture()
			await measure()
		await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
		if not await settle():
			return
		if round_number:
			# The desktop program can crash, and the window of a disk can then start before it.
			await type_text("killall -9 pcmanfm; pcmanfm /media/Floppy &")
			if not await settle():
				return
			await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
			if not await settle():
				return
		# The guest switches off only if every key, the clock and the fresh disk are right.
		if round_number:
			# The images must be mounted as file systems, with plain files in them.
			await type_text("grep -q 'sr0 /media/CD-ROM iso9660' /proc/mounts && "
					+ "grep -q 'fd0 /media/Floppy vfat' /proc/mounts && "
					+ "test ! -L /media/CD-ROM/.id && grep -q cd2 /media/CD-ROM/.id && "
					+ "grep -q floppy2 /media/Floppy/.id && "
					# GRUB names the kernel it read from the hard disk.
					+ "grep -q BOOT_IMAGE /proc/cmdline && "
					+ "test ! -e \"$HOME/note\" && [ $(date +%Y) = 2002 ] && echo off > /run/power")
		else:
			await type_text("echo 'It is here' > note; sync; ls -l note")
		await create_timer(1).timeout
		if not round_number:
			machine.shut_down()
		if not await reach(
				func() -> bool: return machine.state == VirtualMachine.State.OFF, 30, "shutdown"):
			return
		if not round_number and not refuses_seal():
			stop("a frozen computer accepted a save")
			return
	print("HOME_READY")
	quit()


func check_media() -> bool:
	var counted := 0
	for drive: String in ["cd", "floppy"]:
		for number: int in [1, 2]:
			var expected := drive + str(number)
			print("STAGE read ", expected)
			var before := counted
			machine.set_media(drive, number)
			var read := func() -> bool: return heard.get("mounted") == expected
			if not await reach(read, 15, expected):
				return false
			# The sounds of the drives follow these.
			var active := func() -> bool:
				return machine.floppy_motor if drive == "floppy" else machine.cd_reads > before
			if not await reach(active, 3, "activity of " + expected):
				return false
			counted = machine.cd_reads
			heard.erase("removed")
			machine.set_media(drive, 0)
			var empty := func() -> bool: return heard.get("removed") == "no_" + drive
			if not await reach(empty, 8, "remove " + expected):
				return false
	print("STAGE unreadable disc")
	machine.set_media("cd", 99)
	machine.set_media("floppy", 1)
	# Requests are handled in order, so a working floppy shows that the computer survived the disc.
	if not await reach(
			func() -> bool: return heard.get("mounted") == "floppy1", 15, "floppy after a bad disc"):
		return false
	machine.set_media("cd", 0)
	machine.set_media("floppy", 0)
	# The motor must stop again, or the drive would grind for ever.
	if not await reach(func() -> bool: return not machine.floppy_motor, 10, "floppy motor stop"):
		return false
	return true


## Windows that are still loading take the keyboard when they open. The drives are as slow as real
## ones, so wait until the hard disk has been quiet for a while.
func settle() -> bool:
	var seen := {"disk": -1, "since": 0, "began": Time.get_ticks_msec(), "asked": false}
	return await reach(
			func() -> bool:
				if machine.disk != seen.disk:
					seen.disk = machine.disk
					seen.since = Time.get_ticks_msec()
				if not seen.asked and Time.get_ticks_msec() - seen.began > 20000:
					seen.asked = true
					_show_session()
				return not seen.asked and Time.get_ticks_msec() - seen.since > 2500,
			60, "quiet hard disk")


## Keep the desktop for a person to look at, and return the captured image.
func keep_picture(path := "res://.local/desktop.png") -> Image:
	# Without a window, only a new texture can be read back.
	machine.texture = null
	while machine.texture == null and machine.is_on():
		machine.point(Vector2i(1000, 600 + machine.frames % 2))
		await process_frame
	if not machine.texture:
		return null
	var shot := machine.texture.get_image()
	shot.save_png(path)
	return shot


## A frozen computer has no changes for a world save to seal.
func refuses_seal() -> bool:
	var provider := preload("res://tests/vm/checkpoint.gd").new()
	var folder := OS.get_environment("DARKVM_HOME")
	if folder.is_empty():
		folder = ProjectSettings.globalize_path(machine.images)
	provider.invoke(["--images", folder, "seal"])
	return "keeps no changes" in str(provider.last.get("error"))


func reach(done: Callable, seconds: float, stage: String) -> bool:
	var began := Time.get_ticks_msec()
	while not done.call():
		if machine.state == VirtualMachine.State.FAILED:
			stop("%s: %s" % [stage, machine.describe()])
			return false
		if Time.get_ticks_msec() - began > seconds * 1000:
			stop("%s not reached in %d s: %s" % [stage, seconds, machine.describe()])
			return false
		await process_frame
	print("STAGE %s after %.1f s" % [stage, (Time.get_ticks_msec() - began) / 1000.0])
	return true


func stop(reason: String) -> void:
	print("HOME_FAILED ", reason)
	machine.cut_power()
	quit(1)


## Time from moving the mouse until the moved pointer arrives in a picture.
func measure() -> void:
	var times: Array[float] = []
	for i in 20:
		await create_timer(0.3).timeout
		var before := machine.frames
		var began := Time.get_ticks_usec()
		machine.point(Vector2i(500 + i * 10, 300))
		while machine.frames == before and Time.get_ticks_usec() - began < 1000000:
			await process_frame
		times.append((Time.get_ticks_usec() - began) / 1000.0)
	times.sort()
	var start := machine.frames
	for i in 120:
		machine.point(Vector2i(300 + i * 3, 300 + i))
		await create_timer(1.0 / 60).timeout
	print("DELAY median %.0f ms, worst %.0f ms, %d pictures in two seconds of movement"
			% [times[10], times[19], machine.frames - start])


func press(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = down
	machine.press_key(event)
	await create_timer(0.02).timeout


func type_key(key: Key, held: Array[Key] = []) -> void:
	for modifier in held:
		await press(modifier, true)
	await press(key, true)
	await press(key, false)
	for modifier in held:
		await press(modifier, false)


## Type on a UK keyboard, as the player does.
func type_text(text: String) -> void:
	const SHIFTED := {
		"!": KEY_1, "\"": KEY_2, "$": KEY_4, "%": KEY_5, "&": KEY_7, "(": KEY_9, ")": KEY_0,
		"+": KEY_EQUAL, ">": KEY_PERIOD, "*": KEY_8, ":": KEY_SEMICOLON,
		"_": KEY_MINUS, "|": KEY_SECTION, "?": KEY_SLASH,
	}
	for letter in text:
		var shifted: Variant = SHIFTED.get(letter)
		if shifted != null:
			await type_key(shifted, [KEY_SHIFT])
		elif letter != letter.to_lower():
			await type_key(letter.unicode_at(0) as Key, [KEY_SHIFT])
		else:
			await type_key(letter.to_upper().unicode_at(0) as Key)
	await type_key(KEY_ENTER)


## Leave a picture of what the desktop says about itself, for a disk that never goes quiet.
func _show_session() -> void:
	await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
	await create_timer(4).timeout
	await type_text("clear; grep ended /var/log/session.log | tail -n 5; ps | grep pcman; "
			+ "grep ext4 /proc/mounts; sleep 4; find / -xdev -mmin -1 2>/dev/null | tail -n 15")
	await create_timer(6).timeout
	await keep_picture()
