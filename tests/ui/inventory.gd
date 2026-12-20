extends SceneTree
## Checks that the player can tell what everything is and where it goes: the quick bar, the
## inventory window, names, the cassette deck, and rules that hold for every interactive object.
## Run by cargo dev test. Pass --keep-pictures in a small window to save .local/inventory_*.png.

const FILE := "user://inventory_check.cfg"
var failures := 0
var room: Node
var player: Player
var actor: Interactor
var inventory: Inventory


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
	await ticks(5)
	check_rules()
	await check_bar()
	await check_window()
	await check_aside()
	await check_deck()
	DirAccess.remove_absolute(FILE)
	room.queue_free()
	# The audio server lets go of playing sounds a little later, in real time.
	await create_timer(0.3).timeout
	print("INVENTORY_READY" if failures == 0 else "INVENTORY_FAILED")
	quit(int(failures > 0))


## What .agents/skills/add-interaction asks of every object, as far as a machine can tell.
func check_rules() -> void:
	for thing: Interactable in get_nodes_in_group("interactable"):
		var id := thing.entity_id
		check(not thing.title.strip_edges().is_empty(), id + " has no name to show")
		check("_" not in thing.title, "%s shows an internal name: %s" % [id, thing.title])
		for action in thing.actions:
			check(not action.label.is_empty(), "%s: %s has no label" % [id, action.id])
			if action.point:
				check(thing.points.any(func(marker: Marker3D) -> bool:
					return marker.name == action.point),
						"%s: nothing to aim at for %s" % [id, action.label])
	for thing in inventory.kinds:
		var uses := HeldUse.gather(self, thing)
		for use in uses:
			check(not use.place.is_empty(), "%s: no name for where to %s" % [thing.title, use.label])
		var purpose := (thing.has_meta(&"tool") or thing.has_meta(&"recording")
				or inventory.kinds[thing] in ["CD", "Floppy", "Cassette"])
		check(not purpose or not HeldUse.places(uses).is_empty(),
				thing.title + " should be usable on something, but nothing takes it")
	for path: String in ["Clutter/Cassette", "Clutter/CassetteLove", "Clutter/CassetteWave"]:
		var places := HeldUse.places(HeldUse.gather(self, item(path)))
		check("Cassette player" in places and "Cassette deck" in places,
				"A machine that looks as if it plays tapes refuses one: %s" % places)


func check_bar() -> void:
	var bar := inventory.bar
	var floppy := item("Clutter/FloppyDisk")
	var tape := item("Clutter/Cassette")
	var mug := item("Corner/Mug")
	for thing: Interactable in [floppy, tape, mug]:
		inventory.move(thing, "inventory")
	await frames(2)
	check(bar.visible and bar.items == [floppy, tape, mug] and bar.slots[2].visible
			and not bar.slots[3].visible, "The bar does not show what is carried")
	look(Vector3(-0.2, 1.5, 0.2), Vector3(0.6, 1.2, 0.2))
	await tap(KEY_2)
	check(actor.in_hand() == tape, "2 did not take the second item: %s" % actor.describe())
	await frames(3)
	check(bar.items[1] == tape, "The item in hand lost its number")
	check(tape.title in bar.words.text and "Cassette deck" in bar.words.text and bar.words.visible,
			"The bar does not say what is in hand: " + bar.words.text)
	await picture("hand")
	await tap(KEY_1)
	check(actor.in_hand() == floppy and tape.state.location == "inventory",
			"1 did not change the item in hand")
	await tap(KEY_1)
	check(not actor.in_hand() and floppy.state.location == "inventory", "1 did not put it back")
	await frames(3)
	check(not bar.words.visible and bar.items == [floppy, tape, mug], "The numbers changed")
	await tap(KEY_9)
	check(not actor.in_hand(), "An empty number did something")


func check_window() -> void:
	var floppy := item("Clutter/FloppyDisk")
	var picker := inventory.picker
	await press(KEY_I)
	check(picker.visible and paused, "I did not open the inventory")
	check(picker.main.size() == 3, "Not everything is listed")
	await press(KEY_I)
	check(not picker.visible and not paused, "I did not close the inventory")
	var front := room.get_node("Computer/Tower") as Node3D
	look(Vector3(-0.35, 1.5, -1.3), front.to_global(Vector3(0, 0.28, 0.2)))
	await press(KEY_I)
	await picture("window")
	var into := button("Put in Floppy drive")
	check(into != null, "The window cannot put the floppy in the drive beside the player")
	if into:
		into.pressed.emit()
	check(floppy.state.location == "drive", "The floppy did not go in")
	await ticks(40)
	(room.get_node("Drives") as MediaDrives).refresh()
	inventory.move(floppy, "inventory")


## The item in hand must not hide the place it goes to.
func check_aside() -> void:
	var floppy := item("Clutter/FloppyDisk")
	inventory.hand(floppy)
	await ticks(60)
	check(actor.fit != null and actor.fit.place == "Floppy drive", "Not aimed at the drive")
	var eyes := player.eyes
	var middle := floppy.get_parent_node_3d().global_position
	var off := eyes.unproject_position(middle).distance_to(root.get_visible_rect().size / 2)
	check(off > root.get_visible_rect().size.y * 0.08, "The floppy covers the drive: %d" % off)
	await picture("aside")
	actor.store_held()


## The big radio plays tapes like the small player, as it looks as if it does.
func check_deck() -> void:
	var tape := item("Clutter/Cassette")
	var things := room.get_node("Appliances") as OfficeAppliances
	var deck := room.get_node("Equipment/Radio") as Node3D
	var works := deck.get_node("Works") as TapePlayer
	things.power.commit(things.power.available(&"")[0], {})
	check(things.audio.playing, "The radio is off")
	var from := deck.global_position + Vector3(-0.65, 0.4, 0.1)
	look(from, (deck.get_node("Window") as Node3D).global_position)
	inventory.hand(tape)
	await ticks(60)
	check(actor.fit != null and actor.fit.place == "Cassette deck", "The bay takes no tape: %s"
			% actor.describe())
	await picture("deck")
	await tap(KEY_SPACE)
	check(works.slot.content == tape, "The tape did not go in")
	look(from, (deck.get_node("Play") as Node3D).global_position)
	await ticks(5)
	await tap(KEY_SPACE)
	await ticks(10)
	check(works.audio.playing and not things.audio.playing, "The tape does not replace the radio")
	await picture("playing")
	var outlet := item("Electrics/SpareRightOutlet")
	outlet.commit(outlet.available(&"")[0], {})
	await ticks(5)
	check(not works.audio.playing, "The deck plays without power")
	outlet.commit(outlet.available(&"")[0], {})
	await ticks(5)
	check(works.audio.playing, "The tape did not go on with the power back")
	look(from, (things.power.get_parent_node_3d()).global_position)
	await ticks(5)
	check(actor.target == things.power, "The radio switch is out of reach: %s" % actor.describe())
	await tap(KEY_SPACE)
	await ticks(5)
	check(things.audio.playing and not works.audio.playing, "The radio does not stop the tape")
	look(from, (deck.get_node("Window") as Node3D).global_position)
	await ticks(5)
	await tap(KEY_SPACE)
	await ticks(5)
	check(actor.in_hand() == tape and not works.slot.content, "The tape did not come out")
	actor.store_held()


func item(path: String) -> Interactable:
	return room.get_node(path + "/Interactable") as Interactable


func button(text: String) -> Button:
	for found: Button in inventory.picker.list.find_children("*", "Button", true, false):
		if found.text == text:
			return found
	return null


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


func frames(count: int) -> void:
	for i in count:
		await process_frame


func picture(title: String) -> void:
	if "--keep-pictures" in OS.get_cmdline_user_args():
		for i in 30:
			await process_frame
		root.get_texture().get_image().save_png("res://.local/inventory_%s.png" % title)
