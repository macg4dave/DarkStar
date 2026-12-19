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
	await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
	await create_timer(2).timeout
	await type_text("pcmanfm /mnt/Disks/CD-ROM")
	await create_timer(2).timeout
	await shot("initial")
	machine.set_media("cd", 1)
	await create_timer(2).timeout
	await shot("mounted")
	await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
	await create_timer(2).timeout
	await type_text("tail -16 /var/log/session.log; pidof pcmanfm; dmesg | tail -6")
	await create_timer(0.5).timeout
	await shot("errors")
	machine.cut_power()
	await reach(func() -> bool: return not machine.is_on(), 6, "off")
	quit()


func shot(label: String) -> void:
	machine.texture = null
	machine.point(Vector2i(850 + label.length() * 10, 590))
	if await reach(func() -> bool: return machine.texture != null, 3, "frame"):
		machine.texture.get_image().save_png("res://.local/media_" + label + ".png")
