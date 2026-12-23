extends "office_check.gd"
## Collects everything loose and writes with held pens through real input. Run by cargo dev test.
## Pass --keep-pictures in a small window to save .local/writing_*.png.

const STAND := Vector3(0.75, 1.5, 1.02)
var board: WritingSurface
var pad: WritingSurface


func _initialize() -> void:
	await open()
	board = room.get_node("Clutter/Wipeboard/Face")
	pad = room.get_node("Corner/Pad/Page")
	await ticks(5)
	check_collectable()
	await check_collecting()
	await check_marker()
	await check_mouse()
	await check_pad()
	await check_all_paper_writable()
	await check_save()
	await check_wiper()
	await check_return()
	await check_inventory_writing()
	await close()


## Big and useful things, plugs and furniture stay in the room.
func check_collectable() -> void:
	for thing: Interactable in get_nodes_in_group("interactable"):
		if thing.get_parent() is LooseProp:
			check(inventory.kinds.has(thing), thing.title + " cannot be collected")
	for path: String in ["Equipment/Picture", "Equipment/Calendar", "Equipment/Clock"]:
		check(inventory.kinds.has(item(path)), path + " cannot be collected")
	for path: String in ["Equipment/Monitor", "Equipment/Wipeboard", "Equipment/Noticeboard",
			"Electrics/RadioPlug", "Furnishings/RollingChair"]:
		check(not inventory.kinds.has(item(path)), path + " must stay in the room")


func check_collecting() -> void:
	look(Vector3(0.3, 1.6, 0.5), Vector3(0.3, 1.4, -1.0))
	for path: String in ["Corner/Mug", "Furnishings/Plant", "Furnishings/Bin",
			"Equipment/Picture"]:
		var thing := item(path)
		var body := thing.get_parent() as RigidBody3D
		var layer := body.collision_layer
		for action in thing.available(&""):
			if action.id == &"store":
				thing.commit(action, {})
		check(thing.state.location == "inventory" and not body.visible and body.freeze,
				path + " was not stored")
		await ticks(2)
		inventory.hand(thing)
		check(actor.target == thing and actor.active != null, path + " did not come into the hand")
		check(body.visible and not body.freeze and body.collision_layer == layer,
				path + " came back changed")
		actor.cancel("Checked")
		await ticks(2)
		inventory.move(thing, "inventory")
	var wall_picture := room.get_node("Layout/Walls/Picture") as Node3D
	check(not wall_picture.visible, "The picture hangs on the wall and lies in the inventory")


func check_marker() -> void:
	var marker := item("Clutter/Marker1")
	inventory.move(marker, "inventory")
	var middle := board.global_position
	look(STAND, middle + Vector3(0, 0.05, -0.2))
	inventory.hand(marker)
	await ticks(40)
	check(actor.hand.fit != null and actor.hand.fit.label == "Write", "The board takes no marker: %s"
			% actor.describe())
	check(not board.image, "Hovering left a mark")
	check(bare(marker), "The cap is still on")
	send(KEY_SPACE, true)
	for i in 60:
		look(STAND, middle + Vector3(0, 0.05 + sin(i * 0.3) * 0.06, -0.2 + i * 0.004))
		await physics_frame
	send(KEY_SPACE, false)
	await ticks(2)
	check(actor.active != null and actor.target == marker, "Writing let go of the marker")
	check(inked(board) > 500, "Space wrote %d dots" % inked(board))
	var tip := marker.get_parent_node_3d().global_transform * Vector3(0.0305, 0.0086, 0)
	var off := board.to_local(tip).z
	check(absf(off) < 0.02, "The marker is %.3f m off the board" % off)
	await picture("board")
	# Beside the board the marker writes nothing, and the same key puts it down.
	var sofar := inked(board)
	look(STAND, middle + Vector3(0, 0.5, 0.1))
	await ticks(15)
	check(actor.hand.fit == null and not bare(marker), "The wall takes a marker")
	await tap(KEY_SPACE)
	check(actor.active == null and inked(board) == sofar, "The marker wrote on the wall")


func check_mouse() -> void:
	var marker := item("Clutter/Marker2")
	inventory.move(marker, "inventory")
	var middle := board.global_position
	look(STAND, middle)
	inventory.hand(marker)
	await tap(KEY_ALT)
	var sofar := inked(board)
	aim(middle + Vector3(0, -0.1, -0.15))
	await ticks(20)
	button(middle + Vector3(0, -0.1, -0.15), true)
	for i in 30:
		aim(middle + Vector3(0, -0.1, -0.15 + i * 0.01))
		await physics_frame
	button(middle + Vector3(0, -0.1, 0.14), false)
	await ticks(3)
	check(inked(board) > sofar + 500, "The mouse did not write")
	check(actor.active != null, "Letting go of the button dropped the marker")
	await tap(KEY_ALT)
	actor.cancel("Checked")


func check_pad() -> void:
	var marker := item("Clutter/Marker1")
	var pen := item("Corner/Pen1")
	var spot := pad.global_transform * Vector3(-0.05, -0.12, 0)
	look(spot + Vector3(0.35, 0.6, 0.1), spot)
	inventory.move(marker, "inventory")
	inventory.hand(marker)
	await ticks(10)
	check(not actor.hand.fits.any(_on_pad), "The notepad takes a marker")
	actor.cancel("Checked")
	inventory.move(marker, "inventory")
	inventory.move(pen, "inventory")
	inventory.hand(pen)
	await ticks(40)
	check(actor.hand.fit != null and actor.hand.fit.label == "Write", "The notepad takes no pen: %s"
			% actor.describe())
	var across := pad.global_basis.x
	send(KEY_SPACE, true)
	for i in 50:
		look(spot + Vector3(0.35, 0.6, 0.1), spot + across * i * 0.0015)
		await physics_frame
	send(KEY_SPACE, false)
	await ticks(5)
	check(inked(pad) > 100, "The pen wrote %d dots" % inked(pad))
	await picture("pad")
	actor.cancel("Checked")
	inventory.move(pen, "inventory")


## Every paper object in the room has paper material and accepts pens (both in-world and carried).
func check_all_paper_writable() -> void:
	var pen := item("Corner/Pen1")
	var marker := item("Clutter/Marker1")
	var paper_paths: Array[String] = [
		"Corner/Pad", "Corner/Sticky", "Furnishings/DrawerNotes",
		"Furnishings/DrawerPaper0", "Furnishings/DrawerPaper1",
		"Clutter/Bill", "Clutter/Letter", "Clutter/Printout",
		"Clutter/Receipt", "Clutter/OpenedPost", "Clutter/Post",
		"Clutter/Envelope", "Clutter/Sums", "Clutter/WeeklyPlanner",
		"Clutter/Notebook", "Clutter/AddressBook", "Clutter/Magazine",
		"Equipment/Calendar",
	]
	for path: String in paper_paths:
		var node := room.get_node(path)
		var surface := node.get_node_or_null("Page") as WritingSurface
		check(surface != null, path + " has no WritingSurface")
		if not surface:
			continue
		check(&"pen" in surface.tools, path + " does not accept pens")
		check(not (&"marker" in surface.tools), path + " should not accept board markers")
		if node is LooseProp:
			var spec := node.get_meta(&"material_spec") as MaterialSpec
			check(spec != null and spec.id == &"paper",
					path + " does not use paper MaterialSpec")
	# Write with a real held pen onto a curved PaperSheet (Clutter/Bill) on the desk.
	var bill := room.get_node("Clutter/Bill") as LooseProp
	var bill_page := bill.get_node("Page") as WritingSurface
	var spot := bill_page.global_position
	look(spot + Vector3(0.35, 0.55, 0.1), spot)
	inventory.move(pen, "inventory")
	inventory.hand(pen)
	await ticks(40)
	check(actor.hand.fit != null and actor.hand.fit.label == "Write",
			"Bill takes no pen: %s" % actor.describe())
	var across := bill_page.global_basis.x
	send(KEY_SPACE, true)
	for i in 40:
		look(spot + Vector3(0.35, 0.55, 0.1), spot + across * (i - 20) * 0.0015)
		await physics_frame
	send(KEY_SPACE, false)
	await ticks(5)
	check(inked(bill_page) > 50, "Pen wrote %d dots on Bill" % inked(bill_page))
	actor.cancel("Checked")
	inventory.move(pen, "inventory")
	# Carried pen pairs with carried Letter in inventory.
	var letter_item := item("Clutter/Letter")
	inventory.move(letter_item, "inventory")
	check(ItemPair.between(self, pen, letter_item) != null,
			"Carried pen does not pair with carried Letter")
	check(ItemPair.between(self, marker, letter_item) == null,
			"Carried marker should not pair with carried Letter")


func _on_pad(use: HeldUse) -> bool:
	return use.label == "Write" and use.at.is_equal_approx(pad.global_transform)


func check_save() -> void:
	var save := room.get_node("RoomSave") as OfficeSave
	var store := save.create_store("fixture_%d" % Time.get_ticks_usec(), true)
	var before := inked(board)
	var page := inked(pad)
	var saved := save.save_room(store)
	check(saved.has("generation"), "Save failed %s" % saved)
	board.image.fill(Color.TRANSPARENT)
	pad.image.fill(Color.TRANSPARENT)
	var loaded := save.load_room(store, saved.get("generation", ""))
	check(not loaded.has("error"), "Load failed %s" % loaded)
	check(inked(board) == before and inked(pad) == page, "The writing was not restored")
	check(item("Corner/Mug").state.location == "inventory", "The mug left the inventory")
	store.retire(saved.get("generation", ""))
	await ticks(2)


func check_wiper() -> void:
	var wiper := item("Clutter/BoardWiper")
	inventory.move(wiper, "inventory")
	var middle := board.global_position
	look(STAND, middle)
	inventory.hand(wiper)
	await ticks(30)
	check(actor.hand.fit != null and actor.hand.fit.label == "Wipe", "The board takes no wiper")
	var before := inked(board)
	send(KEY_SPACE, true)
	for row in 7:
		for i in 40:
			look(STAND, middle + Vector3(0, 0.15 - row * 0.04, -0.28 + i * 0.013))
			await physics_frame
		if row == 2:
			await picture("wiped")
	send(KEY_SPACE, false)
	await ticks(5)
	check(inked(board) < floori(before / 10.0), "The wiper left %d of %d dots" % [inked(board), before])
	actor.cancel("Checked")


## A tool let go at the board goes back to the tray, and does not fall behind the side table.
func check_return() -> void:
	for id: String in ["Marker0", "Marker1", "Marker2", "BoardWiper"]:
		var tool := item("Clutter/" + id)
		for across: float in [-0.3, 0.0, 0.3]:
			inventory.move(tool, "inventory")
			look(STAND, board.global_position + Vector3(0, 0, across))
			inventory.hand(tool)
			await ticks(30)
			check(actor.hand.fit != null, tool.title + " is not at the board")
			actor.cancel("Checked")
			await ticks(60)
			var spot := board.to_local(tool.global_position)
			check(absf(spot.x) < 0.28 and spot.y < -0.22 and spot.y > -0.27,
					"%s is not in the tray but at %s" % [tool.title, spot])
			look(STAND, tool.global_position)
			await ticks(3)
			check(actor.target == tool, "%s lies in the tray out of reach of a click, behind %s"
					% [tool.title, actor.entity])


## A carried pen dragged onto a carried notepad writes directly on the real 3D notepad via ItemPair.
func check_inventory_writing() -> void:
	var pen := item("Corner/Pen1")
	var pad_item := item("Corner/Pad")
	inventory.move(pad_item, "inventory")
	inventory.move(pen, "inventory")
	check(ItemPair.between(self, pen, pad_item) != null
			and ItemPair.between(self, pad_item, pen) != null,
			"Carried pen and notepad do not pair in both directions")
	var before := inked(pad)
	await press(KEY_I)
	check(inventory.picker.visible and inventory.picker.selected_item == pen,
			"Inventory did not pre-select the pen")
	check(choice("Write on " + pad_item.title) == null,
			"Inventory should not spoil pen-on-notepad combination")
	(inventory.picker.main[pad_item] as ItemCard).combined.emit(pen, pad_item)
	await frames(2)
	check(inventory.inspector.visible and inventory.inspector.writing_surface == pad
			and inventory.inspector.item == pad_item and paused and not inventory.picker.visible,
			"Dragging pen onto notepad did not open the real 3D notepad for writing")
	pad.stroke_uv(Vector2(0.2, 0.25), Vector2(0.8, 0.75), pen.get_meta(&"tool") as WritingTool)
	check(inked(pad) > before + 20, "Writing on the 3D notepad left no ink")
	await press(KEY_ESCAPE)
	await frames(2)
	check(not inventory.inspector.visible and inventory.picker.visible and paused
			and inventory.picker.selected_item == pad_item,
			"Closing 3D notepad writing did not return to inventory focused on the notepad")
	await press(KEY_ESCAPE)
	check(not paused and not inventory.picker.visible, "Escape did not close inventory")


func inked(surface: WritingSurface) -> int:
	if not surface.image:
		return 0
	var data := surface.image.get_data()
	var count := 0
	for i in range(3, data.size(), 4):
		count += int(data[i] > 0)
	return count


func bare(marker: Interactable) -> bool:
	return (marker.get_parent().find_child("Open", true, false) as Node3D).visible
