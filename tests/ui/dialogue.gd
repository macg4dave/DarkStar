extends SceneTree
## Answers the office phone and chooses replies with real input events.
## Pass --keep-pictures in a small window to save .local/dialogue.png.

## Frames to wait for something before calling it failed.
const PATIENCE := 120
var failures := 0
var room: Node3D
var popup: DialoguePopup
var actor: Interactor
var demo: DialogueScript
var replies: Array[StringName] = []
var endings: Array[bool] = []


func check(passed: bool, context: String) -> void:
	if not passed:
		failures += 1
		push_error(context)


func _initialize() -> void:
	var entry: String = ProjectSettings.get_setting("application/run/main_scene")
	room = (load(entry) as PackedScene).instantiate()
	(room.get_node("Menu") as SettingsMenu).path = "user://dialogue_check.cfg"
	root.add_child(room)
	await process_frame
	popup = room.get_node("Dialogue")
	actor = popup.interactor
	demo = room.get_node("Telephone").first_call
	popup.replied.connect(
			func(_dialogue: StringName, reply: StringName) -> void: replies.append(reply))
	popup.finished.connect(
			func(_dialogue: StringName, completed: bool) -> void: endings.append(completed))
	await check_object()
	await check_numbers()
	await check_leaving()
	await check_waiting()
	room.queue_free()
	# The audio server lets go of playing sounds a little later.
	await create_timer(0.3).timeout
	print("DIALOGUE_READY" if failures == 0 else "DIALOGUE_FAILED")
	quit(int(failures > 0))


func check_object() -> void:
	var phone := room.get_node("Telephone")
	check(phone.ring(demo), "The phone could not ring")
	var hook: Interactable = phone.hook
	hook.commit(hook.available(&"")[0], {})
	check(await reach(func() -> bool: return popup.visible), "Using the object opened nothing")
	if not popup.visible:
		return
	check(paused and popup.speaker.text == demo.speaker, "Expected a pause and the speaker")
	check(popup.buttons.size() == 1 and popup.buttons[0].text == "Continue", "Expected Continue")
	check(not popup.play(demo), "The same conversation was accepted twice")
	await press(KEY_ENTER)
	check(popup.index == 1 and popup.buttons.size() == 2, "Expected two replies")
	if "--keep-pictures" in OS.get_cmdline_user_args():
		for i in 20:
			await process_frame
		root.get_texture().get_image().save_png("res://.local/dialogue.png")
	await press(KEY_DOWN)
	await press(KEY_ENTER)
	check(replies == [&"second"], "Wrong reply: %s" % [replies])
	check(popup.index == 3 and popup.buttons[0].text == "Continue",
			"Expected the second answer")
	await press(KEY_ENTER)
	check(popup.buttons[0].text == "Close", "Expected the goodbye")
	await press(KEY_ENTER)
	check(not hook.state.on, "The receiver stayed up")
	check(not popup.visible and not paused and endings == [true], "Expected a normal end")
	check(root.gui_get_focus_owner() == null, "The pop-up kept the keyboard")


func check_numbers() -> void:
	replies.clear()
	check(popup.play(demo), "Could not start shortcut test")
	await press(KEY_1)
	check(popup.index == 0, "Numbers must only select replies")
	await press(KEY_ENTER)
	await press(KEY_9)
	check(popup.index == 1 and replies.is_empty(), "An absent choice changed the line")
	await press(KEY_2)
	check(replies == [&"second"] and popup.index == 3, "2 must select the second reply once")
	await press(KEY_ESCAPE)


func check_leaving() -> void:
	endings.clear()
	check(popup.play(demo) and popup.visible, "A game event must open it at once")
	await press(KEY_ESCAPE)
	check(not popup.visible and not paused and endings == [false], "Escape must leave early")


## A conversation never interrupts another window or someone using a computer.
func check_waiting() -> void:
	paused = true
	check(popup.play(demo) and not popup.play(demo), "Expected one place in the queue")
	for i in 5:
		await process_frame
	check(not popup.visible, "Opened over another window")
	paused = false
	check(await reach(func() -> bool: return popup.visible), "Never opened after the window")
	await press(KEY_ESCAPE)
	var targets := preload("res://tests/interaction/targets.gd").new()
	room.add_child(targets)
	var screen := targets.get_node("Screen0/Interactable") as Interactable
	actor.camera.look_at(screen.global_position)
	check(await reach(func() -> bool: return actor.target == screen), "Screen out of reach")
	await press(KEY_SPACE)
	check(await reach(func() -> bool: return actor.captured), "The screen was not used")
	popup.play(demo)
	await press(KEY_ENTER)
	check(actor.captured and not popup.visible, "Interrupted someone at a computer")
	await press(KEY_ESCAPE)
	check(await reach(func() -> bool: return popup.visible), "Never opened after the computer")
	await press(KEY_ESCAPE)
	check(not popup.visible and not paused, "Did not close")


func reach(done: Callable) -> bool:
	for i in PATIENCE:
		if done.call():
			return true
		await physics_frame
	return false


func press(key: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await physics_frame
		await process_frame
