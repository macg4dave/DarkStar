extends SceneTree
## godot --headless --path . --script tests/office_storage.gd
## How the office keeps its objects: where they start, the shared inventory, the drawer and saves.

## Deepest that two things may start inside each other, in metres.
const TOUCH := 0.0005
## Things that may still be awake shortly after loading: the chair and what lies in moving drawers.
const RESTLESS := 12

var room: Node
var failed := false
var inventory: Inventory


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _item(path: String) -> Interactable:
	return room.get_node(path + "/Interactable") as Interactable


func _act(item: Interactable, id: StringName) -> void:
	for action in item.actions:
		if action.id == id and action.matches(item.state):
			item.commit(action, {})
			return
	_check(false, "%s does not offer %s" % [item.title, id])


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
	_check(bodies.size() > 100, "Only %d objects to compare" % bodies.size())
	for i in bodies.size():
		for j in range(i + 1, bodies.size()):
			for a in _boxes(bodies[i]):
				for b in _boxes(bodies[j]):
					var depth := _depth(a, b)
					_check(depth < TOUCH, "%s starts %.1f mm inside %s" % [bodies[i].name,
							depth * 1000, bodies[j].name])


func _run() -> void:
	print("STAGE load")
	room = preload("res://rooms/office/office.tscn").instantiate()
	root.add_child(room)
	inventory = room.get_node("Inventory") as Inventory
	_overlaps()
	print("STAGE rest")
	await _ticks(5)
	var awake: Array[String] = []
	for body: RigidBody3D in room.find_children("*", "RigidBody3D", true, false):
		if not body.sleeping and not body.freeze:
			awake.append(body.name)
	_check(awake.size() <= RESTLESS, "%d objects woke at the start: %s" % [awake.size(), awake])
	await _ticks(60)
	print("STAGE drawer")
	var spot: StorageSpot = inventory.spots["desk_drawer_top"]
	var drawer := spot.carrier as OfficeDrawer
	var closed := drawer.position.x
	for action in drawer.item.available(&""):
		_check(action.id != &"put_away", "A closed drawer takes things")
	_act(drawer.item, &"open")
	await _ticks(90)
	_check(drawer.position.x > closed + 0.4, "The drawer opened to %.3f" % drawer.position.x)
	var disc := _item("Clutter/Disc")
	var clip := _item("Clutter/BinderClip")
	var book := _item("Clutter/AddressBook")
	for item: Interactable in [disc, clip, book]:
		_act(item, &"store")
		_check(item.state.location == "inventory", item.title + " was not stored")
		_check(not item.get_parent_node_3d().visible, item.title + " is still in the room")
	_act(drawer.item, &"put_away")
	var rows := inventory.picker.list
	_check(paused and rows.get_child_count() == 4, "The drawer should offer the disc and the clip")
	for row: Node in rows.get_children():
		if row is Button and (row as Button).text == "Put away " + disc.title:
			(row as Button).pressed.emit()
			break
	_check(not paused and disc.state.location == "storage", "The disc did not go in the drawer")
	_check(spot.vacancy(book) == -1, "The address book fits a place that is too small")
	_check(not inventory.put(clip, spot, int(disc.state.place)), "Two things share one place")
	var body := disc.get_parent() as RigidBody3D
	var seat := drawer.to_local(body.global_position)
	_act(drawer.item, &"close")
	await _ticks(90)
	_check(absf(drawer.position.x - closed) < 0.001, "What it holds stopped the drawer")
	_check(drawer.to_local(body.global_position).distance_to(seat) < 0.001, "The disc was left behind")
	print("STAGE save")
	var save := room.get_node("RoomSave") as OfficeSave
	var store := save.create_store("fixture_%d" % Time.get_ticks_usec(), true)
	var board := _item("Furnishings/IroningBoard").get_parent() as RigidBody3D
	var stood := board.position
	var saved := save.save_room(store)
	_check(saved.has("generation"), "Save failed %s" % saved)
	inventory.move(disc, "inventory")
	_check(spot.held.is_empty(), "The place was not freed")
	var loaded := save.load_room(store, saved.get("generation", ""))
	_check(not loaded.has("error"), "Load failed %s" % loaded)
	_check(disc.state.location == "storage" and spot.held.get(int(disc.state.get("place", -1))) == disc,
			"The disc is not back in the drawer")
	_check(clip.state.location == "inventory", "The clip is not back in the inventory")
	print("STAGE older save")
	# As written before the ironing board existed and before small things had a location.
	store.world.records.erase("office_ironing_board")
	store.world.records["office_binder_clip"].parts.interaction.data.erase("location")
	var older := store.save("older")
	board.position += Vector3.UP * 0.3
	loaded = save.load_room(store, older.get("generation", ""))
	_check(not loaded.has("error"), "An older save was refused: %s" % loaded)
	_check(board.position.distance_to(stood) < 0.02, "The new board is not where it starts")
	_check(clip.state.location == "world", "The clip has no location")
	_check((clip.get_parent() as Node3D).visible, "The clip did not come back to the room")
	print("STAGE hands")
	_act(drawer.item, &"open")
	await _ticks(90)
	var handle := disc.get_node("../Handle") as PropHandle
	var pick := disc.actions.filter(func(action: InteractionAction) -> bool:
		return action.mode == InteractionAction.Mode.MOVE)[0] as InteractionAction
	handle.take(body.global_position)
	_check(disc.state.location == "world" and not body.freeze, "The disc cannot be taken")
	_check(spot.held.is_empty(), "The taken disc still fills its place")
	handle.let_go()
	body.global_position += Vector3(0.01, 0.02, 0.01)
	disc.commit(pick, {})
	_check(disc.state.location == "storage", "Letting go over the drawer missed the place")
	inventory.move(disc, "inventory")
	var player := save.player
	player.position = Vector3(0.6, 0, 0.6)
	await _ticks(2)
	_check(inventory.take_out(disc), "No room to take the disc out in an empty room")
	_check(disc.state.location == "world" and body.visible and not body.freeze, "Disc not in hand")
	await _ticks(90)
	_check(body.position.y < 0.2 and body.position.y > -0.01, "The disc ended at %s" % body.position)
	_check(inventory.matching() == [book], "Only the address book should still be carried")
	store.retire(saved.get("generation", ""))
	store.retire(older.get("generation", ""))
	room.queue_free()
	await create_timer(0.3).timeout
	print("FAILED" if failed else "OFFICE STORAGE OK")
	quit(int(failed))
