extends SceneTree
## Plays cassettes in the portable player and reads books, through real input. Run by cargo dev
## test. Pass --keep-pictures in a small window to save .local/media_*.png.

const FILE := "user://media_check.cfg"
const PLAYER := "Clutter/CassettePlayer"
const BOOK := "Furnishings/Book4_9"
const STAND := Vector3(0.55, 1.35, 1.0)
var failures := 0
var room: Node
var player: Player
var actor: Interactor
var inventory: Inventory
var works: TapePlayer
var slot: ItemSlot


func check(passed: bool, context: String) -> void:
	if not passed:
		failures += 1
		push_error(context)


func _initialize() -> void:
	DirAccess.remove_absolute(FILE)
	room = (load("res://rooms/office/office.tscn") as PackedScene).instantiate()
	(room.get_node("Menu") as SettingsMenu).path = FILE
	root.add_child(room)
	await process_frame
	player = room.get_node("Player")
	player.set_physics_process(false)
	actor = player.interactor
	inventory = room.get_node("Inventory")
	works = room.get_node(PLAYER + "/Works")
	await ticks(5)
	slot = works.slot
	check_texts()
	await check_insert()
	await check_play()
	await check_carried()
	await check_save()
	await check_end()
	await check_room_book()
	await check_window_book()
	DirAccess.remove_absolute(FILE)
	room.queue_free()
	# The audio server lets go of playing sounds a little later, in real time.
	await create_timer(0.3).timeout
	print("MEDIA_READY" if failures == 0 else "MEDIA_FAILED")
	quit(int(failures > 0))


## Nothing may be lost or run over the edge when a text is divided into pages.
func check_texts() -> void:
	var folder := "res://resources/definitions/books/"
	for file in ResourceLoader.list_directory(folder):
		var text := load(folder + file) as BookText
		check(text.validate().is_empty(), "%s: %s" % [file, text.validate()])
		var said := ""
		for page in BookReader.flow(text).slice(2):
			var used := -BookReader.GAP
			for block: Dictionary in page:
				used += BookReader.height_of(block.words, block.size) + BookReader.GAP
				said += block.words
			check(used <= BookReader.AREA.y, "%s overflows a page" % file)
		var whole := ""
		for section in text.sections:
			whole += section.title + section.text
		check(bare(said) == bare(whole), "%s lost words between pages" % file)
	var long := BookText.new()
	long.title = "Long"
	long.sections = [{"title": "One", "text": "word ".repeat(3000)}]
	var count := BookReader.flow(long).size()
	check(count > 8 and count < 40, "One long paragraph made %d pages" % count)


func bare(words: String) -> String:
	return words.replace(" ", "").replace("\n", "")


func check_insert() -> void:
	var tape := item("Clutter/Cassette")
	check(labels(item(PLAYER)) == ["Choose a tape"], "Empty player: %s" % [labels(item(PLAYER))])
	inventory.move(tape, "inventory")
	look(STAND, item(PLAYER).get_parent_node_3d().global_position)
	inventory.hand(tape)
	await ticks(25)
	check(actor.fit != null and actor.fit.label.begins_with("Insert"), "No place for the tape: %s"
			% actor.describe())
	await tap(KEY_SPACE)
	check(slot.content == tape, "Space did not insert the tape")
	check(not tape.get_parent_node_3d().visible and slot.shown != null,
			"The loaded tape is not shown in the player")
	await picture("loaded")
	var other := item("Clutter/CassetteLove")
	check(not slot.insert(other), "Two tapes went in")


func check_play() -> void:
	var tape := item("Clutter/Cassette")
	for part: Array in [["Window", "Take out " + tape.title], ["Rewind", "Rewind tape"],
			["Play", "Play tape"]]:
		await aim_at(part[0])
		check(actor.point == part[0] and offered() == [part[1]],
				"The %s offers %s at %s" % [part[0], offered(), actor.point])
	await tap(KEY_Q)
	check(actor.selected == 0, "Q still changes the choice")
	await tap(KEY_SPACE)
	await ticks(20)
	check(works.audio.playing and tape.state.wound > 0.1, "Space did not start the tape")
	check(works.audio.stream == TapePlayer.recording(tape).pieces[0], "Wrong piece")
	await tap(KEY_SPACE)
	await ticks(3)
	var at: float = tape.state.wound
	check(not works.audio.playing and at > 0, "Space did not stop the tape")
	# A running tape comes out too, and into the hand.
	await tap(KEY_SPACE)
	await ticks(5)
	at = tape.state.wound
	await aim_at("Window")
	check(offered() == ["Take out " + tape.title], "A running tape cannot be taken out")
	at = tape.state.wound
	# A slow click must not count as dragging the tape that comes out.
	await click(30)
	check(not slot.content and not works.audio.playing, "The running tape did not come out")
	check(actor.target == tape and actor.active != null, "The tape did not stay in the hand")
	await ticks(25)
	check(actor.fit != null, "The player does not take the tape back")
	await click()
	check(slot.content == tape and absf(tape.state.wound - at) < 0.2, "The tape lost its place")
	# With another tape in hand the two change places.
	var other := item("Clutter/CassetteLove")
	inventory.move(other, "inventory")
	inventory.hand(other)
	await ticks(25)
	check(actor.fit != null and actor.fit.label == "Swap for " + tape.title, "No swap offered: %s"
			% actor.describe())
	await tap(KEY_SPACE)
	await ticks(5)
	check(slot.content == other and actor.target == tape and actor.active != null,
			"The tapes did not change places")
	await ticks(25)
	await tap(KEY_SPACE)
	actor.cancel("Checked")
	check(slot.content == tape, "The first tape did not go back")
	await ticks(3)
	actor.cancel("Checked")
	# The second piece follows the first after a gap.
	var first: float = TapePlayer.recording(tape).pieces[0].get_length()
	tape.state.wound = first + 0.1
	act(item(PLAYER), &"tape_play")
	await ticks(10)
	check(not works.audio.playing, "No gap between two pieces")
	tape.state.wound = first + TapeRecording.GAP
	await ticks(5)
	check(works.audio.stream == TapePlayer.recording(tape).pieces[1] and works.audio.playing,
			"The second piece did not follow")


func aim_at(part: String) -> void:
	var marker := item(PLAYER).get_parent().get_node(part) as TouchPart
	look(STAND, marker.global_position)
	await ticks(5)


## What the use key does on what is aimed at.
func offered() -> Array:
	return actor.choices.map(func(action: InteractionAction) -> String: return action.label)


## It keeps playing in a pocket and can be worked from the inventory window.
func check_carried() -> void:
	inventory.move(item(PLAYER), "inventory")
	look(Vector3(-0.4, 1.6, 0.4), Vector3(-1, 1.2, 0.2))
	await ticks(5)
	check(works.audio.playing, "The music stopped in the inventory")
	check(works.audio.global_position.distance_to(player.eyes.global_position) < 0.6,
			"The music does not follow the player")
	inventory.move(item(BOOK), "inventory")
	inventory.browse()
	var stop := button("Stop tape")
	check(stop != null, "The window cannot stop the tape")
	await picture("window")
	if stop:
		stop.pressed.emit()
	await ticks(3)
	check(not paused and not works.audio.playing, "The window did not stop the tape")


func check_save() -> void:
	var save := room.get_node("RoomSave") as OfficeSave
	var store := save.create_store("fixture_%d" % Time.get_ticks_usec(), true)
	var tape := item("Clutter/Cassette")
	act(item(PLAYER), &"tape_play")
	await ticks(5)
	var at: float = tape.state.wound
	var saved := save.save_room(store)
	check(saved.has("generation"), "Save failed %s" % saved)
	act(item(PLAYER), &"tape_stop")
	act(item(PLAYER), &"slot_take")
	slot.insert(item("Clutter/CassetteLove"))
	check(tape.state.location == "inventory", "A tape from a carried player left the inventory")
	tape.state.wound = 1.0
	var loaded := save.load_room(store, saved.get("generation", ""))
	check(not loaded.has("error"), "Load failed %s" % loaded)
	check(slot.content == tape and is_equal_approx(tape.state.wound, at), "Wrong tape or place")
	check(item("Clutter/CassetteLove").state.location == "world", "The other tape stayed in")
	await ticks(5)
	check(works.audio.playing, "The saved tape does not play on")
	store.retire(saved.get("generation", ""))


## At the end it stops. Playing again winds back first.
func check_end() -> void:
	var tape := item("Clutter/Cassette")
	tape.state.wound = TapePlayer.recording(tape).length() - 0.05
	await ticks(20)
	check(not item(PLAYER).state.on and not works.audio.playing, "No stop at the end")
	act(item(PLAYER), &"tape_play")
	await ticks(5)
	check(works.winding and not works.audio.playing, "The tape did not wind back")
	tape.state.wound = 1.0
	await ticks(20)
	check(works.audio.playing and not works.winding, "No music after winding back")
	act(item(PLAYER), &"tape_stop")
	act(item(PLAYER), &"tape_rewind")
	tape.state.wound = 1.0
	await ticks(20)
	check(tape.state.wound == 0.0 and not item(PLAYER).state.on, "Rewinding did not end")


## In normal look the use key opens a book where it lies.
func check_room_book() -> void:
	var book := item(BOOK)
	check(book.title == "Chess for Beginners", "Wrong title: " + book.title)
	check("Read" not in labels(item("Furnishings/Book4_1")), "A book without text can be read")
	inventory.move(book, "inventory")
	look(Vector3(0, 1.5, 0.6), Vector3(0, 1.0, -0.4))
	inventory.hand(book)
	actor.cancel("Checked")
	var body := book.get_parent() as RigidBody3D
	body.freeze = true
	look(player.eyes.global_position,
			body.global_transform * HeldUse.boxes_of(body)[0].get_center())
	await ticks(5)
	check(actor.target == book and actor.key, "No orange ring over a book that can be read")
	await tap(KEY_SPACE)
	var reader := inventory.reader
	check(reader.visible and paused, "Space did not open the book")
	await picture("title")
	await press(KEY_RIGHT)
	check(reader.left == 2 and book.state.page == 2, "The page did not turn")
	await picture("pages")
	await press(KEY_LEFT)
	await press(KEY_LEFT)
	check(reader.left == 0, "The first page was passed")
	for i in reader.pages.size():
		await press(KEY_SPACE)
	var last := reader.left
	check(last + 2 >= reader.pages.size() and last < reader.pages.size(), "Wrong last page")
	await press(KEY_ESCAPE)
	check(not reader.visible and not paused, "Escape did not close the book")
	check(not inventory.picker.visible, "A book in the room opened the inventory")
	await click()
	check(reader.visible and reader.left == last, "A click did not open the book at its page")
	reader.close()
	await ticks(3)
	await tap(KEY_ALT)
	await ticks(5)
	check(actor.pointing and actor.target == book and actor.key, "The book is not orange: %s"
			% actor.describe())
	check(offered()[0] == "Read", "A click on the orange book would %s" % [offered()])
	await click()
	check(reader.visible, "A click with the free pointer did not open the book")
	reader.close()
	actor.cancel("Checked")
	await ticks(3)
	await click(2, Vector2(20, 0))
	check(not reader.visible and not actor.active, "Dragging the book opened it")
	await tap(KEY_ALT)


## A carried book is read from the inventory window, and closing it goes back there.
func check_window_book() -> void:
	inventory.move(item(BOOK), "inventory")
	inventory.browse()
	var read := button("Read")
	check(read != null, "The window cannot open a book")
	if not read:
		return
	read.pressed.emit()
	var reader := inventory.reader
	check(reader.visible and paused and not inventory.picker.visible, "Nothing to read")
	reader.go_to(0)
	await process_frame
	(reader.sides[1].get_child(2) as Button).pressed.emit()
	check(reader.left >= 2, "The contents lead nowhere")
	await press(KEY_ESCAPE)
	check(not reader.visible and inventory.picker.visible and paused, "The window did not return")
	await press(KEY_ESCAPE)
	check(not paused and not inventory.picker.visible, "The inventory did not close")


func labels(thing: Interactable) -> Array:
	var found := []
	for action in thing.actions:
		if Inventory.CARRIED in action.tags and action.matches(thing.state):
			found.append(action.label)
	return found


func button(text: String) -> Button:
	for found: Button in inventory.picker.list.find_children("*", "Button", true, false):
		if found.text == text:
			return found
	return null


func act(thing: Interactable, id: StringName) -> void:
	for action in thing.actions:
		if action.id == id and action.matches(thing.state):
			thing.commit(action, {})
			return
	check(false, "%s does not offer %s" % [thing.title, id])


func item(path: String) -> Interactable:
	return room.get_node(path + "/Interactable") as Interactable


func look(from: Vector3, at: Vector3) -> void:
	player.eyes.global_position = from
	player.eyes.look_at(at)


func send(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(key: Key) -> void:
	send(key, true)
	await ticks(2)
	send(key, false)
	await ticks(3)


## For windows that pause play.
func press(key: Key) -> void:
	send(key, true)
	await process_frame
	send(key, false)
	await process_frame


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func picture(title: String) -> void:
	if "--keep-pictures" in OS.get_cmdline_user_args():
		for i in 30:
			await process_frame
		root.get_texture().get_image().save_png("res://.local/media_%s.png" % title)


## A left click, held for some ticks, in the middle of the view or at the free pointer.
func click(held := 2, moved := Vector2.ZERO) -> void:
	var middle := root.get_visible_rect().size / 2
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = middle + (Vector2.ZERO if down else moved)
		root.push_input(event, true)
		await ticks(held if down else 3)
		if down and moved:
			var motion := InputEventMouseMotion.new()
			motion.position = middle + moved
			root.push_input(motion, true)
			await ticks(5)
			check(actor.active and actor.active.mode == InteractionAction.Mode.MOVE,
					"Pulling does not move it")
