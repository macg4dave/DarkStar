class_name PackageCheck
extends SceneTree
## Runs inside an exported copy of the game. Starts the computer from the packaged files and goes
## online, so every bundled program and image is used. Run by cargo dev package.

const LIMIT := 150.0
var passed := false


func _initialize() -> void:
	var machine := VirtualMachine.new()
	machine.reported.connect(func(words: PackedStringArray) -> void:
		print("GUEST ", " ".join(words))
		if words[0] == "desktop":
			machine.dial(1)
		elif words[0] == "modem" and words.size() > 1 and words[1] == "connected":
			passed = true
			print("PACKAGE_READY")
			quit()
	)
	machine.changed.connect(func() -> void:
		# Quitting cuts the power, so a passed check ends with the computer off.
		if not passed and not machine.is_on():
			push_error("The computer stopped: %s" % machine.describe())
			quit(1)
	)
	root.add_child(machine)
	await process_frame
	machine.start()
	await create_timer(LIMIT).timeout
	push_error("The computer was not online in time: %s" % machine.describe())
	quit(1)
