extends SceneTree
## Stands where a person could stand and tries to take everything loose with the real pointer.
## Finds things that can be seen but not picked up. Run by cargo dev test.

const FILE := "user://reach_check.cfg"
const STANDING := 1.62
const CROUCHED := 0.87
## Standing places tried for each thing, nearest first.
const PLACES := 8
var failures := 0
var room: Node
var player: Player
var actor: Interactor
var inventory: Inventory
var spots: Array[Vector3] = []
## What was in the way of each thing that could not be reached.
var why: Dictionary[Interactable, Dictionary] = {}
var taken := 0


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
	await ticks(30)
	_find_spots()
	check(spots.size() > 10, "Only %d places to stand" % spots.size())
	for id: String in ["Marker0", "Marker1", "Marker2", "BoardWiper", "Disc", "SpareDisc",
			"FloppyDisk", "SpareFloppy", "CassettePlayer", "Cassette"]:
		var thing := room.get_node("Clutter/%s/Interactable" % id) as Interactable
		if thing:
			check_easy(thing)
	var left: Array[Interactable] = []
	for thing: Interactable in inventory.kinds.keys():
		if thing.state.get("location", "world") == "world":
			left.append(thing)
	left = await clear(left)
	# The drawers are opened one at a time, because an open one covers those below it.
	for drawer: Interactable in get_nodes_in_group("interactable"):
		if left and drawer.get_parent() is OfficeDrawer:
			await slide(drawer)
			left = await clear(left)
			await slide(drawer)
	for thing in left:
		check(false, "%s can never be taken: %s" % [thing.title, why[thing]])
	check(taken > 100, "Only %d things were taken" % taken)
	DirAccess.remove_absolute(FILE)
	room.queue_free()
	# The audio server lets go of playing sounds a little later, in real time.
	await create_timer(0.3).timeout
	print("REACH_READY" if failures == 0 else "REACH_FAILED")
	quit(int(failures > 0))


## Free floor, as wide as the player.
func _find_spots() -> void:
	var space := player.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = player.capsule
	query.collision_mask = player.collision_mask
	query.exclude = [player.get_rid()]
	for x in range(-14, 15, 2):
		for z in range(-20, 21, 2):
			var at := Vector3(x * 0.1, 0.02, z * 0.1)
			query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * player.STAND / 2)
			if space.intersect_shape(query, 1).is_empty():
				spots.append(at)


## Take what can be taken, over and over, since what lies under or behind something is free once
## that has gone. Returns what is left.
func clear(left: Array[Interactable]) -> Array[Interactable]:
	while left:
		var rest: Array[Interactable] = []
		for thing in left:
			if not await take(thing):
				rest.append(thing)
		if rest.size() == left.size():
			break
		left = rest
	return left


func slide(drawer: Interactable) -> void:
	for action in drawer.available(&""):
		if action.mode == InteractionAction.Mode.INSTANT:
			drawer.commit(action, {})
			break
	await ticks(90)


## Things the player needs must be what a click on their middle takes, from most places around.
func check_easy(thing: Interactable) -> void:
	var middle := samples(thing.get_parent_node_3d())[0]
	var good := 0
	var blockers := {}
	for spot in nearest(middle):
		player.eyes.global_position = Vector3(spot.x, STANDING, spot.z)
		var found := aimed(middle)
		good += int(found == thing)
		if found != thing:
			blockers[found.title if found else actor.probe.reason] = true
	check(good >= PLACES * 0.75, "%s is hard to click, from %d of %d places, because of %s"
			% [thing.title, good, PLACES, blockers.keys()])


func nearest(middle: Vector3) -> Array[Vector3]:
	spots.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.distance_squared_to(middle) < b.distance_squared_to(middle))
	return spots.slice(0, PLACES)


func aimed(mark: Vector3) -> Interactable:
	player.eyes.look_at(mark)
	return actor.probe.scan(player.eyes, -player.eyes.global_basis.z, null, actor.distance,
			actor.mask)


## Click it and turn away with it in hand, as someone does. False when nothing but it is in the way.
func take(thing: Interactable) -> bool:
	var body := thing.get_parent_node_3d()
	var marks := samples(body)
	var best := 0
	var eyes := Vector3.ZERO
	var target := Vector3.ZERO
	var blockers := {}
	for spot in nearest(marks[0]):
		for height: float in [STANDING, CROUCHED]:
			player.eyes.global_position = Vector3(spot.x, height, spot.z)
			var hits: Array[Vector3] = []
			for mark in marks:
				var found := aimed(mark)
				if found == thing:
					hits.append(mark)
				else:
					var name := found.title if found else actor.probe.reason
					blockers[name] = blockers.get(name, 0) + 1
			if hits.size() > best:
				best = hits.size()
				eyes = player.eyes.global_position
				target = hits[0]
	if best == 0:
		why[thing] = blockers
		return false
	player.eyes.global_position = eyes
	player.eyes.look_at(target)
	await point(true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = player.eyes.unproject_position(target)
	# Where a click would read or operate it, the wheel reaches Pick up.
	for turn in actor.choices.size():
		if actor.choices[actor.selected].mode == InteractionAction.Mode.MOVE:
			break
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		wheel.position = click.position
		wheel.pressed = true
		root.push_input(wheel, true)
		await ticks(2)
	for down: bool in [true, false]:
		click.pressed = down
		root.push_input(click, true)
		await ticks(2)
	if actor.in_hand() != thing:
		check(false, "%s cannot be picked up: %s" % [thing.title, actor.describe()])
		actor.cancel("Checked")
		paused = false
		await point(false)
		inventory.move(thing, "inventory")
		return true
	for i in 30:
		player.eyes.rotate_y(0.02)
		await physics_frame
	var off := body.global_position.distance_to(player.eyes.global_position)
	check(actor.in_hand() == thing, "%s slipped out of the hand, %.1f m away: %s"
			% [thing.title, off, actor.message])
	actor.cancel("Checked")
	await point(false)
	inventory.move(thing, "inventory")
	await ticks(2)
	taken += 1
	return true


## The middle of what is drawn, places along its longest side and places near its corners.
func samples(body: Node3D) -> Array[Vector3]:
	var box := AABB()
	for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		if mesh.is_visible_in_tree():
			var part := (body.global_transform.affine_inverse() * mesh.global_transform
					* mesh.get_aabb())
			box = box.merge(part) if box.has_volume() else part
	var along := Vector3.ZERO
	along[box.get_longest_axis_index()] = box.get_longest_axis_size()
	var marks: Array[Vector3] = []
	for part: float in [0.0, -0.3, 0.3, -0.15, 0.15]:
		marks.append(body.global_transform * (box.get_center() + along * part))
	for x: float in [-0.42, 0.42]:
		for z: float in [-0.42, 0.42]:
			marks.append(body.global_transform * (box.get_center()
					+ box.size * Vector3(x, 0.45, z)))
	return marks


func point(on: bool) -> void:
	if actor.pointer_on == on:
		return
	for down: bool in [true, false]:
		if down:
			Input.action_press("interaction_pointer")
		else:
			Input.action_release("interaction_pointer")
		await ticks(2)


func ticks(count: int) -> void:
	for i in count:
		await physics_frame
