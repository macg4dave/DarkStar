extends SceneTree
## Talks through a pop-up in the test room with real input events. Run by cargo dev test.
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
	room = (load("res://tests/interaction/room.tscn") as PackedScene).instantiate()
	root.add_child(room)
	await process_frame
	popup = room.get("popup")
	actor = room.get("player")
	demo = load("res://tests/content/dialogue_demo.tres")
	popup.replied.connect(
			func(_dialogue: StringName, reply: StringName) -> void: replies.append(reply))
	popup.finished.connect(
			func(_dialogue: StringName, completed: bool) -> void: endings.append(completed))
	await check_object()
	await check_leaving()
	await check_waiting()
	room.queue_free()
	await process_frame
	print("DIALOGUE_READY" if failures == 0 else "DIALOGUE_FAILED")
	quit(int(failures > 0))


func check_object() -> void:
	await use("Intercom")
	check(await reach(func() -> bool: return popup.visible), "Using the object opened nothing")
	if not popup.visible:
		return
	check(paused and popup.speaker.text == "Test speaker", "Expected a pause and the speaker")
	check(popup.buttons.size() == 1 and popup.buttons[0].text == "Continue", "Expected Continue")
	check(not popup.play(demo), "The same conversation was accepted twice")
	await press(KEY_ENTER)
	check(popup.index == 1 and popup.buttons.size() == 3, "Expected three replies")
	if "--keep-pictures" in OS.get_cmdline_user_args():
		for i in 20:
			await process_frame
		root.get_texture().get_image().save_png("res://.local/dialogue.png")
	await press(KEY_DOWN)
	await press(KEY_ENTER)
	check(replies == [&"second"], "Wrong reply: %s" % [replies])
	check(popup.speaker.text == "Other speaker" and popup.buttons[0].text == "Close",
			"Expected the second answer")
	await press(KEY_ENTER)
	check(not popup.visible and not paused and endings == [true], "Expected a normal end")
	check(root.gui_get_focus_owner() == null, "The pop-up kept the keyboard")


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
	await use("Screen0")
	check(await reach(func() -> bool: return actor.captured), "The screen was not used")
	popup.play(demo)
	await press(KEY_ENTER)
	check(actor.captured and not popup.visible, "Interrupted someone at a computer")
	await press(KEY_ESCAPE)
	check(await reach(func() -> bool: return popup.visible), "Never opened after the computer")
	await press(KEY_ESCAPE)
	check(not popup.visible and not paused, "Did not close")


func use(title: String) -> void:
	var item := room.get_node(title + "/Interactable") as Interactable
	(room.get_node("Camera") as Camera3D).look_at(item.global_position)
	check(await reach(func() -> bool: return actor.target == item), title + " is not in reach")
	await press(KEY_E)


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
