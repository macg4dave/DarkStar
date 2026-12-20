extends SceneTree
## Moves things on the office desk with the free pointer. Run by cargo dev test.
## Pass --keep-pictures in a small window to save .local/handling_*.png.

const FILE := "user://handling_check.cfg"
const AUDIO_RELEASE_MS := 300
var failures := 0
var player: Player
var corner: Node3D


func check(passed: bool, context: String) -> void:
	if not passed:
		failures += 1
		push_error(context)


func _initialize() -> void:
	DirAccess.remove_absolute(FILE)
	var room := (load("res://rooms/office/office.tscn") as PackedScene).instantiate()
	(room.get_node("Menu") as SettingsMenu).path = FILE
	var began := Time.get_ticks_msec()
	root.add_child(room)
	print("ROOM_MS ", Time.get_ticks_msec() - began)
	await process_frame
	player = room.get_node("Player")
	corner = room.get_node("Corner")
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics",
			"Jolt is off")
	await check_rest()
	place(Vector3(-0.3, 0, -1.2), Vector3(-1.1, 0.8, -1.2))
	await picture("before")
	await point()
	await check_mug()
	await check_inspection()
	await check_cup(Vector3(-1.03, 0.73, -0.86))
	await check_cup(Vector3(-1.36, 0.73, -0.72), true)
	await check_pen()
	await check_lamp(room.get_node("DeskLamp") as DeskLamp)
	await check_speaker()
	await point()
	DirAccess.remove_absolute(FILE)
	room.queue_free()
	# The audio server lets go of playing sounds a little later, in real time. Fixed frames run faster.
	var freed := Time.get_ticks_msec()
	while Time.get_ticks_msec() - freed < AUDIO_RELEASE_MS:
		await process_frame
	print("HANDLING_READY" if failures == 0 else "HANDLING_FAILED")
	quit(int(failures > 0))


## Everything must lie where the scene puts it, also once woken.
func check_rest() -> void:
	var was := {}
	for prop: LooseProp in corner.find_children("*", "LooseProp", true, false):
		was[prop] = prop.global_transform
		prop.sleeping = false
	check(was.size() == 10, "Loose things missing")
	await ticks(180)
	for prop: LooseProp in was:
		var before: Transform3D = was[prop]
		var now := prop.global_transform
		var moved := now.origin.distance_to(before.origin)
		var turned := now.basis.get_rotation_quaternion().angle_to(
				before.basis.get_rotation_quaternion())
		if moved > 0.004 or turned > 0.06:
			print("SETTLED %s by %.4f m %.2f rad at %s rot %s"
					% [prop.name, moved, turned, now.origin, prop.rotation_degrees])
		check(moved < 0.01 and turned < 0.2, "%s does not lie still" % prop.name)


func check_mug() -> void:
	var mug: LooseProp = corner.get_node("Mug")
	var goal := Vector3(-0.965, 0.73, -1.2)
	await click(mug.global_position + Vector3(0, 0.05, 0))
	check(player.interactor.target == mug.get_node("Interactable"),
			"The mug was not picked: %s" % player.interactor.describe())
	aim(goal)
	await arrive(mug, goal)
	check(player.interactor.active != null, "The mug slipped: " + player.interactor.message)
	await picture("mug")
	await click(goal)
	check(player.interactor.active == null, "The mug was not put down")
	await ticks(90)
	var off := Vector2(mug.position.x - goal.x, mug.position.z - goal.z).length()
	check(off < 0.07, "The mug is %.2f m from its place, at %s" % [off, mug.position])
	check(mug.global_basis.y.y > 0.99 and absf(mug.position.y - 0.73) < 0.02,
			"The mug does not stand: %s" % mug.position)


func check_inspection() -> void:
	var mug := corner.get_node("Mug") as LooseProp
	var at := mug.global_position + Vector3.UP * 0.05
	var before := mug.global_transform
	aim(at)
	await ticks(3)
	var wheel := InputEventMouseButton.new()
	wheel.position = player.eyes.unproject_position(at)
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	root.push_input(wheel, true)
	await ticks(2)
	await click(at)
	check(paused and mug.has_node("Inspection"), "Inspection did not open")
	if paused:
		await picture("inspect")
		var escape := InputEventAction.new()
		escape.action = &"menu"
		escape.pressed = true
		root.push_input(escape)
		await ticks(3)
	check(not paused and not mug.has_node("Inspection"), "Inspection did not close")
	check(mug.global_transform.is_equal_approx(before), "Inspection moved the mug")
	check((mug.get_node("Interactable") as Interactable).state.has("contact"), "No grip mark")


## Pens travel with their cup, and a button held down drags.
func check_cup(goal: Vector3, slow := false) -> void:
	var cup: LooseProp = corner.get_node("PenCup")
	place(Vector3(-0.45, 0, -0.75), cup.global_position)
	await ticks(3)
	# Take it by the near wall. A pencil may lean across the middle.
	var near := player.eyes.global_position - cup.global_position
	near.y = 0
	var grab := cup.global_position + near.normalized() * cup.hollow + Vector3(0, 0.03, 0)
	aim(grab)
	await ticks(3)
	button(grab, true)
	await ticks(20)
	check(player.interactor.target == cup.get_node("Interactable") and player.interactor.active,
			"The cup was not picked: %s" % player.interactor.describe())
	if slow:
		var start := cup.global_position
		# Pass in front of the near speaker instead of pulling through it.
		for waypoint: Vector3 in [Vector3(start.x, goal.y, -0.69), goal]:
			for i in 60:
				aim(start.lerp(waypoint, (i + 1) / 60.0))
				await physics_frame
			start = waypoint
	else:
		# The direct path hits the near speaker. Keep pulling against it, then go around.
		aim(goal)
		await ticks(60)
		var speaker := corner.get_node("SpeakerNear") as Node3D
		var local := speaker.to_local(cup.global_position)
		# The cup is round, so measure from its axis to the nearest point of the casing.
		var gap := Vector2(absf(local.x), absf(local.z)) - Vector2(0.0372, 0.0432)
		check(gap.max(Vector2.ZERO).length() > cup.hollow - 0.001, "Cup entered speaker: %s" % local)
		check(cup.position.x < speaker.position.x, "Cup crossed the speaker")
		aim(Vector3(-1.27, 0.73, -0.69))
		await ticks(35)
		aim(Vector3(-1.08, 0.73, -0.69))
		await ticks(40)
		aim(goal)
	await arrive(cup, goal)
	check(cup.position.distance_to(goal) < 0.05, "Cup never reached its destination")
	button(goal, false)
	await ticks(120)
	if not slow:
		await picture("cup")
	check(player.interactor.active == null, "Letting go of the button must put the cup down")
	check(cup.global_basis.y.y > 0.99, "The cup fell over")
	check(cup.position.distance_to(goal) < 0.12, "The cup is at %s" % cup.position)
	for title: String in ["Pencil1", "Pencil2", "Pen1", "Pen2"]:
		var pen: LooseProp = corner.get_node(title)
		check(pen.position.distance_to(cup.position) < 0.16,
				"%s fell out, to %s" % [title, pen.position])


func check_speaker() -> void:
	var model := corner.get_node("SpeakerNear") as Node3D
	var body := corner.get_node("../Equipment/SpeakerNear") as RigidBody3D
	var start := model.global_position
	place(Vector3(-0.45, 0, -0.75), start + Vector3.UP * 0.12)
	await ticks(3)
	var at := start + Vector3.UP * 0.14
	aim(at)
	await ticks(3)
	button(at, true)
	await ticks(12)
	check(player.interactor.target == body.get_node("Interactable"), "Speaker was not picked")
	var end := Vector3(-1.02, 0.73, -0.81)
	aim(end)
	await ticks(75)
	button(end, false)
	await ticks(45)
	check(model.global_position.distance_to(start) > 0.08,
			"Speaker stuck at %s, body at %s" % [model.global_position, body.global_position])
	check(model.global_position.distance_to(body.global_position) < 0.002, "Speaker lost its body")
	check(model.global_position.y > 0.72, "Speaker sank through desk")


func check_pen() -> void:
	var pen: LooseProp = corner.get_node("Pen1")
	# On the way over the notepad, which takes pens too, the pen must still leave the cup upwards.
	var paper_spot := Vector3(-0.72, 0.73, -0.62)
	var spot := Vector3(-0.76, 0.73, -0.93)
	var top := pen.global_transform * pen._bounds().get_center()
	var far := pen.global_basis.x.normalized() * 0.065
	await click(top + (far if far.y > 0 else -far))
	var actor := player.interactor
	check(actor.active != null, "No pen was picked")
	var held := actor.target.get_parent() as LooseProp if actor.target else null
	check(held != null and held.draw_up, "Expected a pen, not %s" % actor.entity)
	if held:
		check(held.collision_layer == 2 and held.collision_mask == 3,
				"The held pen passes through loose props")
	var sheet := corner.get_node("../Clutter/Bill") as LooseProp
	check(sheet.get_collision_exceptions().is_empty(), "Paper ignores loose props")
	for id: String in ["Bill", "Printout", "Receipt", "OpenedPost"]:
		var paper := corner.get_node("../Clutter/" + id) as LooseProp
		check(paper.global_position.y >= 0.727, "%s slipped through the desk" % id)
	aim(paper_spot)
	var cup := corner.get_node("PenCup") as LooseProp
	var rim := cup.global_position.y + cup._bounds().end.y
	var cleared := false
	for i in 90:
		await physics_frame
		if held and not cleared:
			var bounds := held.global_transform * held._bounds()
			cleared = bounds.position.y > rim
	check(cleared, "The pen did not clear the rim")
	check(cup.global_basis.y.y > 0.99, "Taking a pen tipped the cup")
	check(actor.fit != null and actor.fit.label == "Write", "The notepad takes no pen")
	aim(spot)
	await ticks(60)
	await click(spot)
	await ticks(120)
	if held:
		var flat := Vector2(held.position.x - spot.x, held.position.z - spot.z).length()
		check(flat < 0.2 and held.position.y > 0.7, "The pen is at %s" % held.position)
		check(held.collision_layer == 2 and held.collision_mask == 3, "The pen stayed a ghost")


func check_lamp(lamp: DeskLamp) -> void:
	place(Vector3(-0.3, 0, -0.2), lamp.shade())
	await ticks(3)
	var light := lamp.lights[0]
	var gap := lamp.shade().distance_to(light.global_position)
	var began := lamp.shade()
	await picture("lamp_before")
	await click(began)
	check(player.interactor.target == lamp.item,
			"The lamp was not picked: %s" % player.interactor.describe())
	aim(began + Vector3(0.12, -0.15, 0.2))
	await ticks(90)
	await picture("lamp")
	var now := lamp.shade()
	check(now.distance_to(began) > 0.12, "The shade moved only %.2f m" % now.distance_to(began))
	check(absf(now.distance_to(light.global_position) - gap) < 0.001, "The light left the shade")
	# Pull it down into the desk. It must stop on top.
	aim(Vector3(now.x, 0.6, now.z))
	await ticks(120)
	check(lamp.shade().y > 0.73 + DeskLamp.SHADE_RADIUS - 0.01,
			"The shade went into the desk: %s" % lamp.shade())
	await click(Vector3(now.x, 0.6, now.z))
	check(player.interactor.active == null, "The lamp was not let go")
	var kept := lamp.pose
	var saved: Dictionary = JSON.parse_string(JSON.stringify(lamp.item.snapshot()))
	lamp.bend(Vector3.ZERO)
	check(lamp.shade().distance_to(began) < 0.001, "The lamp does not bend back")
	check(lamp.item.restore(saved) and lamp.pose.distance_to(kept) < 0.001,
			"The pose was not restored")


func place(at: Vector3, look: Vector3) -> void:
	player.global_position = at
	var way := look - (at + Vector3(0, 1.62, 0))
	player.rotation.y = atan2(-way.x, -way.z)
	player.eyes.rotation.x = atan2(way.y, Vector2(way.x, way.z).length())


func point() -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = KEY_ALT
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await ticks(2)


func aim(at: Vector3) -> void:
	var event := InputEventMouseMotion.new()
	event.position = player.eyes.unproject_position(at)
	root.push_input(event, true)


func button(at: Vector3, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = player.eyes.unproject_position(at)
	root.push_input(event, true)


func click(at: Vector3) -> void:
	aim(at)
	await ticks(3)
	button(at, true)
	button(at, false)
	await ticks(3)


## Wait until a carried item is over its place and has come to a stop. The checks that follow
## report one that never gets there.
func arrive(prop: LooseProp, goal: Vector3) -> void:
	for i in 300:
		await physics_frame
		var off := Vector2(prop.position.x - goal.x, prop.position.z - goal.z).length()
		if off < 0.05 and prop.linear_velocity.length() < 0.01:
			return


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func picture(title: String) -> void:
	if "--keep-pictures" in OS.get_cmdline_user_args():
		for i in 20:
			await process_frame
		root.get_texture().get_image().save_png("res://.local/handling_%s.png" % title)
