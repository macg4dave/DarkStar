extends "office_check.gd"
## Checks that the player can tell what everything is and where it goes: the quick bar, the
## inventory window, names, the cassette deck, and rules that hold for every interactive object.
## Run by cargo dev test. Pass --keep-pictures in a small window to save .local/inventory_*.png.


func _initialize() -> void:
	await open()
	await ticks(5)
	check_rules()
	await check_bar()
	await check_window()
	await check_aside()
	await check_deck()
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
	var into := choice("Put in Floppy drive")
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
	await ticks(5)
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
