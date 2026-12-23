extends "ui/office_check.gd"
## godot --headless --path . --script tests/office_storage.gd
## How the office keeps its objects: where they start, the shared inventory, the drawer and saves.

## Deepest that two things may start inside each other, in metres.
const TOUCH := 0.0005
## Things that may still be awake shortly after loading: the chair and what lies in moving drawers.
const RESTLESS := 12


func _boxes(body: Node) -> Array[CollisionShape3D]:
	var found: Array[CollisionShape3D] = []
	for node: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
		if node.shape is BoxShape3D and not node.disabled:
			found.append(node)
	return found


## How far two boxes reach into each other, by separating axes. Zero or less means apart.
func _depth(a: CollisionShape3D, b: CollisionShape3D) -> float:
	var one := a.global_transform.orthonormalized()
	var two := b.global_transform.orthonormalized()
	var half := (a.shape as BoxShape3D).size / 2
	var other := (b.shape as BoxShape3D).size / 2
	var axes: Array[Vector3] = []
	for i in 3:
		axes.append(one.basis[i])
		axes.append(two.basis[i])
		for j in 3:
			var across := one.basis[i].cross(two.basis[j])
			if across.length() > 0.001:
				axes.append(across.normalized())
	var least := INF
	for axis in axes:
		var reach := 0.0
		for i in 3:
			reach += absf(axis.dot(one.basis[i])) * half[i]
			reach += absf(axis.dot(two.basis[i])) * other[i]
		least = minf(least, reach - absf(axis.dot(two.origin - one.origin)))
	return least


## Crumpled paper and the pens in their cup are meant to be packed together.
func _overlaps() -> void:
	var bodies := room.find_children("*", "RigidBody3D", true, false).filter(
			func(body: Node) -> bool:
				var id := String(body.name)
				return not id.begins_with("Scrap") and not id.begins_with("Pen"))
	check(bodies.size() > 100, "Only %d objects to compare" % bodies.size())
	for i in bodies.size():
		for j in range(i + 1, bodies.size()):
			for a in _boxes(bodies[i]):
				for b in _boxes(bodies[j]):
					var depth := _depth(a, b)
					check(depth < TOUCH, "%s starts %.1f mm inside %s" % [bodies[i].name,
							depth * 1000, bodies[j].name])


func _initialize() -> void:
	print("STAGE load")
	await open(true)
	_overlaps()
	print("STAGE rest")
	await ticks(5)
	var awake: Array[String] = []
	for body: RigidBody3D in room.find_children("*", "RigidBody3D", true, false):
		if not body.sleeping and not body.freeze:
			awake.append(body.name)
	check(awake.size() <= RESTLESS, "%d objects woke at the start: %s" % [awake.size(), awake])
	await ticks(60)
	print("STAGE drawer")
	var spot: StorageSpot = inventory.spots["desk_drawer_top"]
	var drawer := spot.carrier as OfficeDrawer
	var closed := drawer.position.x
	for action in drawer.item.available(&""):
		check(action.id != &"put_away", "A closed drawer takes things")
	act(drawer.item, &"open")
	await ticks(90)
	check(drawer.position.x > closed + 0.4, "The drawer opened to %.3f" % drawer.position.x)
	var disc := item("Clutter/Disc")
	var clip := item("Clutter/BinderClip")
	var book := item("Clutter/AddressBook")
	for thing: Interactable in [disc, clip, book]:
		act(thing, &"store")
		check(thing.state.location == "inventory", thing.title + " was not stored")
		check(not thing.get_parent_node_3d().visible, thing.title + " is still in the room")
	act(drawer.item, &"put_away")
	var rows := inventory.picker.main
	check(paused and rows.keys() == [clip, disc], "The drawer should offer the disc and the clip")
	rows[disc].pressed.emit()
	check(not paused and disc.state.location == "storage", "The disc did not go in the drawer")
	check(spot.vacancy(book) == -1, "The address book fits a place that is too small")
	check(not inventory.put(clip, spot, int(disc.state.place)), "Two things share one place")
	var body := disc.get_parent() as RigidBody3D
	var seat := drawer.to_local(body.global_position)
	act(drawer.item, &"close")
	await ticks(90)
	check(absf(drawer.position.x - closed) < 0.001, "What it holds stopped the drawer")
	check(drawer.to_local(body.global_position).distance_to(seat) < 0.001, "The disc was left behind")
	print("STAGE save")
	var save := room.get_node("RoomSave") as OfficeSave
	var store := save.create_store("fixture_%d" % Time.get_ticks_usec(), true)
	var bin := item("Furnishings/Bin").get_parent() as RigidBody3D
	var stood := bin.position
	var saved := save.save_room(store)
	check(saved.has("generation"), "Save failed %s" % saved)
	inventory.move(disc, "inventory")
	check(spot.held.is_empty(), "The place was not freed")
	var loaded := save.load_room(store, saved.get("generation", ""))
	check(not loaded.has("error"), "Load failed %s" % loaded)
	var place := int(disc.state.get("place", -1))
	check(disc.state.location == "storage" and spot.held.get(place) == disc,
			"The disc is not back in the drawer")
	check(clip.state.location == "inventory", "The clip is not back in the inventory")
	print("STAGE older save")
	# As written before the bin existed and before small things had a location.
	store.world.records.erase("office_bin")
	store.world.records["office_binder_clip"].parts.interaction.data.erase("location")
	var older := store.save("older")
	bin.position += Vector3.UP * 0.3
	loaded = save.load_room(store, older.get("generation", ""))
	check(not loaded.has("error"), "An older save was refused: %s" % loaded)
	check(bin.position.distance_to(stood) < 0.02, "The new bin is not where it starts")
	check(clip.state.location == "world", "The clip has no location")
	check((clip.get_parent() as Node3D).visible, "The clip did not come back to the room")
	print("STAGE hands")
	act(drawer.item, &"open")
	await ticks(90)
	var handle := disc.get_node("../Handle") as PropHandle
	var pick := disc.actions.filter(func(action: InteractionAction) -> bool:
		return action.mode == InteractionAction.Mode.MOVE)[0] as InteractionAction
	handle.take(body.global_position)
	check(disc.state.location == "world" and not body.freeze, "The disc cannot be taken")
	check(spot.held.is_empty(), "The taken disc still fills its place")
	handle.let_go()
	body.global_position += Vector3(0.01, 0.02, 0.01)
	disc.commit(pick, {})
	check(disc.state.location == "storage", "Letting go over the drawer missed the place")
	inventory.move(disc, "inventory")
	var saved_player := save.player
	saved_player.position = Vector3(0.6, 0, 0.6)
	await ticks(2)
	check(inventory.take_out(disc), "No room to take the disc out in an empty room")
	check(disc.state.location == "world" and body.visible and not body.freeze, "Disc not in hand")
	await ticks(90)
	check(body.position.y < 0.2 and body.position.y > -0.01, "The disc ended at %s" % body.position)
	check(inventory.matching() == [book], "Only the address book should still be carried")
	store.retire(saved.get("generation", ""))
	store.retire(older.get("generation", ""))
	await close()
