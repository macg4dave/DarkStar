extends SceneTree
## Boots the home office computer and uses it through its real keyboard and mouse, twice, so that
## a file written before a clean shutdown must still be there after it. Run by cargo dev vm.

const DESKTOP_TIME := 90.0
var machine: VirtualMachine
var heard := {}

func _initialize() -> void:
	machine = VirtualMachine.new()
	machine.reported.connect(func(words: PackedStringArray) -> void:
		heard[words[0]] = words[1] if words.size() > 1 else ""
		print("GUEST ", " ".join(words))
	)
	root.add_child(machine)
	await process_frame
	var boots := 0
	for round_number in 2:
		print("STAGE boot %d" % (round_number + 1))
		heard.clear()
		machine.start()
		if not await reach(func() -> bool: return heard.has("desktop"), DESKTOP_TIME, "desktop"):
			return
		if not heard.has("isolated"):
			stop("the guest is not isolated")
			return
		if round_number and int(heard.boots) != boots + 1:
			stop("the disk did not survive the shutdown")
			return
		boots = int(heard.boots)
		await create_timer(5).timeout
		if not round_number:
			await measure()
		await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
		await create_timer(3).timeout
		# The guest switches off only if every key, the clock and the saved file are right.
		if round_number:
			await type_text("test -s \"$HOME/note\" && [ $(date +%Y) = 2002 ] && echo off > /run/power")
		else:
			await type_text("echo 'It is here' > note; sync; ls -l note")
		await create_timer(1).timeout
		if not round_number:
			machine.shut_down()
		if not await reach(func() -> bool: return machine.state == VirtualMachine.State.OFF, 30, "shutdown"):
			return
		if not round_number and not save_and_restore():
			stop("the disk could not be saved and restored")
			return
	print("HOME_READY")
	quit()

## Seal the disks as a world save does, then go back to that save.
func save_and_restore() -> bool:
	var provider := preload("res://tests/vm/checkpoint.gd").new()
	var refs: Dictionary = provider.invoke(["seal"])
	print("STAGE saved ", refs.has("checkpoint"))
	return refs.has("checkpoint") and provider.invoke(["restore", refs.checkpoint]).has("checkpoint")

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
	print("DELAY median %.0f ms, worst %.0f ms, %d pictures in two seconds of movement" % [times[10], times[19], machine.frames - start])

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
		"\"": KEY_2, "$": KEY_4, "%": KEY_5, "&": KEY_7, "(": KEY_9, ")": KEY_0,
		"+": KEY_EQUAL, ">": KEY_PERIOD,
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
