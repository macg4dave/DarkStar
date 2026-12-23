extends "office_check.gd"
## Checks that the player can tell what everything is and where it goes: the quick bar, the
## inventory window, names, the cassette deck, and rules that hold for every interactive object.
## Run by cargo dev test. Pass --keep-pictures in a small window to save .local/inventory_*.png.


func _initialize() -> void:
	await open()
	await ticks(5)
	await run_stages([
		check_rules,
		check_bar,
		check_window,
		check_aside,
		check_combine,
		check_examine,
		check_deck,
	])
	await close()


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
	check(tape.title in bar.words.text and bar.words.visible,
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
	picker.select(floppy)
	await frames(2)
	await picture("window")
	var into := choice("Put in Floppy drive")
	check(into != null, "The window cannot put the floppy in the drive beside the player")
	if into:
		into.pressed.emit()
	check(floppy.state.location == "drive", "The floppy did not go in")
	await ticks(40)
	(room.get_node("Drives") as MediaDrives).refresh()
	inventory.move(floppy, "inventory")


## Two carried items are combined by dragging them together, with no spoiler buttons or hints.
func check_combine() -> void:
	var tape_player := item("Clutter/CassettePlayer")
	var tape := item("Clutter/Cassette")
	var mug := item("Corner/Mug")
	var works := room.get_node("Clutter/CassettePlayer/Works") as TapePlayer
	inventory.move(tape_player, "inventory")
	inventory.move(tape, "inventory")
	await press(KEY_I)
	check(inventory.picker.selected_item == tape, "Most recently added item was not pre-selected")
	check(choice("Put in Cassette player") == null, "Inventory should not spoil carried combinations")
	await picture("combine")
	# Dragging incompatible items does nothing and stays in the inventory.
	(inventory.picker.main[mug] as ItemCard).combined.emit(tape, mug)
	check(works.slot.content == null and inventory.picker.visible,
			"Incompatible drag should leave inventory open")
	# Dragging the tape onto the cassette player loads it and focuses the player.
	(inventory.picker.main[tape_player] as ItemCard).combined.emit(tape, tape_player)
	await frames(2)
	check(works.slot.content == tape and inventory.picker.visible and paused
			and inventory.picker.selected_item == tape_player,
			"Dragging tape onto cassette player did not load and focus the player")
	var play := choice("Play tape")
	check(play != null, "Play tape did not appear after loading in inventory")
	if play:
		play.pressed.emit()
	await ticks(8)
	check(works.audio.playing, "Cassette player did not play after loading in inventory")
	await press(KEY_I)
	inventory.picker.select(tape_player)
	var stop := choice("Stop tape")
	check(stop != null, "Stop tape did not appear while playing in inventory")
	if stop:
		stop.pressed.emit()
	await ticks(3)
	await press(KEY_I)
	inventory.picker.select(tape_player)
	var take_out := choice("Take out " + tape.title)
	check(take_out != null, "Take out tape missing in inventory")
	if take_out:
		take_out.pressed.emit()
	await ticks(3)
	check(works.slot.content == null and tape.state.location == "inventory",
			"Taking tape out of carried player did not return it to inventory")
	inventory.move(tape_player, "world")


## Examine Mode opens directly on E without the free pointer, and also from the inventory.
func check_examine() -> void:
	var mug := item("Corner/Mug")
	inventory.move(mug, "world")
	var mug_body := mug.get_parent_node_3d()
	look(mug_body.global_position + Vector3(0.45, 0.35, 0.45), mug_body.global_position)
	await ticks(5)
	check(not actor.pointer.on and actor.target == mug, "Not looking at mug in normal view")
	await press(KEY_E)
	var inspector := inventory.inspector
	check(paused and inspector.visible and inspector.item == mug,
			"E did not open Examine Mode on the aimed item")
	var take := inspector.button_named("Add to inventory")
	check(take != null, "Examine Mode missing Add to inventory button")
	if take:
		take.pressed.emit()
	check(mug.state.location == "inventory", "Add to inventory from Examine Mode failed")
	await press(KEY_E)
	check(not paused and not inspector.visible, "E did not close Examine Mode")
	# Examine a readable book from inventory, open BookReader, and return cleanly.
	var book := item("Furnishings/Book4_9")
	inventory.move(book, "inventory")
	await press(KEY_I)
	var examine_btn := choice("Examine")
	check(examine_btn != null, "Inventory missing Examine button")
	inventory.picker.resume()
	inspector.open(book, true)
	var read_btn := inspector.button_named("Read")
	check(read_btn != null, "Examine Mode missing Read button on a book")
	if read_btn:
		read_btn.pressed.emit()
	check(inventory.reader.visible and paused, "Read in Examine Mode did not open BookReader")
	await press(KEY_ESCAPE)
	check(not inventory.reader.visible and inspector.visible and paused,
			"Closing book did not return to Examine Mode")
	await press(KEY_ESCAPE)
	check(not inspector.visible and inventory.picker.visible and paused,
			"Closing Examine Mode did not return to inventory")
	await press(KEY_ESCAPE)
	check(not paused and not inventory.picker.visible, "Escape did not close inventory")
	await ticks(2)
	inventory.move(book, "world")


## The item in hand must not hide the place it goes to.
func check_aside() -> void:
	var floppy := item("Clutter/FloppyDisk")
	inventory.hand(floppy)
	await ticks(60)
	check(actor.hand.fit != null and actor.hand.fit.place == "Floppy drive", "Not aimed at the drive")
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
	act(things.power)
	check(things.audio.playing, "The radio is off")
	var from := deck.global_position + Vector3(-0.65, 0.4, 0.1)
	look(from, (deck.get_node("Window") as Node3D).global_position)
	inventory.hand(tape)
	await ticks(60)
	check(actor.hand.fit != null and actor.hand.fit.place == "Cassette deck", "The bay takes no tape: %s"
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
	act(outlet)
	await frames(2)
	check(not works.audio.playing, "The deck plays without power")
	act(outlet)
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
