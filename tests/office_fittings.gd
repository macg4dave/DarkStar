extends SceneTree
## Run with godot --headless --path . --script tests/office_fittings.gd

var room: Node
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _use(path: String) -> void:
	var item := room.get_node(path + "/Interactable") as Interactable
	var actions := item.available(&"")
	var loose: bool = item.get_parent() is OfficePlug and not item.state.on
	var holds := actions.any(func(action: InteractionAction) -> bool: return action.id == &"put_away")
	_check(actions.size() == (2 if loose or holds else 1), "Unexpected actions for " + path)
	if loose and actions.size() == 2:
		_check(item.drag_action == actions[1] and actions[1].mode == InteractionAction.Mode.MOVE,
				"Disconnected plug cannot be dragged")
	if actions:
		item.commit(actions[0], {})


func _aim(path: String, at: Vector3) -> void:
	var player := room.get_node("Player") as Player
	var actor := player.interactor
	var eyes := player.eyes
	var rest := eyes.transform
	var target := room.get_node(path + "/Interactable") as Interactable
	eyes.global_position = at
	eyes.look_at(target.global_position)
	var hit := actor.probe.scan(eyes, -eyes.global_basis.z, null, actor.distance, actor.mask)
	_check(hit == target, "%s at %s blocked by %s at %s" % [
			path, target.global_position, hit.entity_id if hit else "geometry",
			actor.probe.hit_position])
	eyes.transform = rest


## Starts and ends with the line unplugged and the receiver down.
func _call(audio: AudioStreamPlayer3D) -> void:
	print("STAGE telephone call")
	var phone := room.get_node("Telephone")
	var popup := room.get_node("Dialogue") as DialoguePopup
	var hook: Interactable = phone.hook
	var timer: Timer = phone.timer
	_check(timer.time_left > 0 and phone.first_call != null, "No call is on its way")
	timer.timeout.emit()
	_check(phone.calling == phone.first_call and not audio.playing, "An unplugged phone rang")
	_use("Telephone/PhonePlug")
	_check(audio.playing and hook.available(&"")[0].label == "Answer", "The phone does not ring")
	_check(not phone.ring(phone.first_call), "Two calls at once")
	_use("Telephone/Receiver")
	_check(popup.visible and paused and hook.state.on, "Answering opened no conversation")
	_check(not audio.playing, "Ringing or dial tone during a call")
	for i in 10:
		if popup.visible:
			popup.buttons[0].pressed.emit()
			await process_frame
	_check(not popup.visible and not paused, "The conversation does not end")
	_check(not hook.state.on and not audio.playing, "The receiver was not put back")
	_check(timer.is_stopped(), "An answered caller rings again")
	print("STAGE missed call")
	_check(phone.ring(phone.first_call) and audio.playing, "No second call")
	timer.timeout.emit()
	_check(not audio.playing and not phone.calling and timer.time_left > 0, "It rings for ever")
	timer.timeout.emit()
	_check(audio.playing, "A missed call is not tried again")
	_use("Telephone/Receiver")
	var escape := InputEventAction.new()
	escape.action = &"menu"
	escape.pressed = true
	root.push_input(escape)
	_check(not popup.visible and not paused and not hook.state.on, "Escape does not hang up")
	_use("Telephone/Receiver")
	_check(audio.playing and hook.state.on, "No dial tone after a call")
	_use("Telephone/Receiver")
	_use("Telephone/PhonePlug")


## Bounced light ignores the render layers and the walls, so a street light in reach tints the room.
func _bounce() -> void:
	var bounce := room.get_node("Lighting/Bounce") as VoxelGI
	_check(bounce.data.interior, "Sky light soaks through the walls")
	var street := room.get_node("Lighting/Street") as OmniLight3D
	var inside := AABB(bounce.global_position - bounce.size / 2, bounce.size)
	var nearest := street.global_position.clamp(inside.position, inside.end)
	_check(street.global_position.distance_to(nearest) > street.omni_range,
			"The street light reaches into the room")
	for id: String in ["Dusk", "Ceiling", "Lamp", "Glow"]:
		_check((room.get_node("Lighting/" + id) as Light3D).shadow_enabled, id + " casts no shadow")
	for board: LayoutBlock in room.get_node("Layout/Shelf").get_children():
		var longest := board.size.max_axis_index()
		var along: Vector3 = board.mesh.get_instance_shader_parameter("along")
		_check(along.max_axis_index() == longest, "Grain runs across the shelf's " + board.name)
	for body: Node in room.find_children("*", "RigidBody3D", true, false):
		for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
			_check(mesh.gi_mode != GeometryInstance3D.GI_MODE_STATIC,
					"%s leaves its baked light behind when moved" % body.name)


## Old plastic yellows at its own rate, and every moulded finish needs its two pictures.
func _plastics() -> void:
	for id: String in Finish.MOULDED:
		var finish := Finish.named(id) as ShaderMaterial
		for map: String in ["mould_map", "smudge_map"]:
			_check(finish.get_shader_parameter(map) is Texture2D, "%s lacks its %s" % [id, map])
	var ages: Array[float] = []
	for path: String in ["Monitor", "Phone"]:
		var model := room.get_node("Corner/" + path)
		var mesh := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var age: Variant = mesh.get_instance_shader_parameter("age")
		_check(age is float, path + " has no age")
		ages.append(age if age is float else 0.0)
	_check(ages[0] > ages[1], "The monitor is no yellower than the phone")


## Plants across the street belong to the street's lights, not the room's.
func _garden() -> void:
	var plants := room.get_node("Corner/Garden").get_children()
	_check(plants.size() == 17, "Expected 12 hedges and 5 trees")
	for plant: Node in plants:
		var meshes := plant.find_children("*", "MeshInstance3D", true, false)
		_check(not meshes.is_empty(), "%s has no model" % plant.name)
		for mesh: MeshInstance3D in meshes:
			_check(mesh.layers == 4, "The room lights %s" % plant.name)
			for i in mesh.mesh.get_surface_count():
				var finish := mesh.get_active_material(i) as ShaderMaterial
				_check(finish != null and finish.get_shader_parameter("color_map") is Texture2D,
						"The breeze does not move %s" % plant.name)
	for id: String in Finish.GROUND:
		var ground := Finish.named(id) as ShaderMaterial
		for map: String in ["color_map", "normal_map", "rough_map"]:
			_check(ground.get_shader_parameter(map) is Texture2D, "%s lacks its %s" % [id, map])


## Flex must show its outside, stay in one piece round a corner and clear the skirting.
func _leads() -> void:
	var bend := PackedVector3Array([Vector3.ZERO, Vector3(0, 0, 0.2), Vector3(0.2, 0, 0.2)])
	var arrays := OfficeLead.tube(bend).surface_get_arrays(0)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var inside_out := 0
	for i in range(0, order.size(), 3):
		var face := Plane(at[order[i]], at[order[i + 1]], at[order[i + 2]]).normal
		inside_out += int(face.dot(arrays[Mesh.ARRAY_NORMAL][order[i]]) <= 0.0)
	_check(inside_out == 0, "%d faces of a lead point inwards" % inside_out)
	for device: String in room.get_node("Electrics").leads:
		var lead: MeshInstance3D = room.get_node("Electrics").leads[device]
		for point: Vector3 in lead.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			if point.y < 0.09 and point.x < -1.485:
				_check(false, "The %s lead runs inside the skirting at %s" % [device, point])
				break


## Flex must rest on something or sag. A level stretch in mid-air looks like a rod.
func _level_leads() -> void:
	var electrics := room.get_node("Electrics")
	var drawn: Array[MeshInstance3D] = []
	drawn.assign(electrics.leads.values())
	drawn.append_array(electrics.accessories.wires)
	for lead in drawn:
		var skin: PackedVector3Array = lead.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var from := Vector3.INF
		for ring in range(0, skin.size(), OfficeLead.SIDES):
			var middle := Vector3.ZERO
			for side in OfficeLead.SIDES:
				middle += skin[ring + side] / OfficeLead.SIDES
			var tops := [OfficeLead.FLOOR]
			if middle.z < -0.34:
				tops.append(OfficeLead.DESK)
			elif middle.z > -0.23:
				tops.append(OfficeLead.CABINET)
			var resting := tops.any(
					func(top: float) -> bool: return absf(middle.y - top) < 0.012)
			if resting or from == Vector3.INF or absf(middle.y - from.y) > 0.004:
				from = middle
			elif middle.distance_to(from) > 0.1:
				_check(false, "A lead hangs level in the air at %s" % middle)
				break


## Whether a player can aim at it from anywhere near, standing or crouching.
func _reachable(item: Interactable) -> bool:
	var actor := (room.get_node("Player") as Player).interactor
	var eyes := (room.get_node("Player") as Player).eyes
	var rest := eyes.transform
	var found := false
	for height: float in [1.62, 1.1]:
		for x in 7:
			for z in 8:
				eyes.global_position = Vector3(-0.9 + x * 0.2, height, -0.6 + z * 0.25)
				eyes.look_at(item.global_position)
				found = found or actor.probe.scan(eyes, -eyes.global_basis.z, null,
						actor.distance, actor.mask) == item
	eyes.transform = rest
	return found


## A pulled plug must never fall into the gap behind the printer, where nobody can reach it.
func _drops() -> void:
	var plug := room.get_node("Electrics/PrinterPlug") as OfficePlug
	var item := plug.get_node("Interactable") as Interactable
	for i in 8:
		item.state.on = false
		plug.connect_power(false)
		plug.angular_velocity *= 0.9 + i * 0.03
		for tick in 60:
			await physics_frame
		_check(_reachable(item), "Nobody can reach drop %d at %s" % [i, plug.global_position])
		item.state.on = true
		plug.connect_power(true)
		await physics_frame


## Every book on the shelf is its own, and every binder says what it holds.
func _books() -> void:
	var seen := {}
	var labels := {}
	for body: LooseProp in room.find_children("Book*", "LooseProp", true, false):
		var mesh := (body.get_child(0) as MeshInstance3D).mesh
		if body.title.begins_with("Ring binder"):
			labels[((body.get_node("Label") as MeshInstance3D).mesh as TextMesh).text] = true
			continue
		_check(not seen.has(mesh), "%s repeats another book" % body.name)
		seen[mesh] = true
	_check(labels.size() == 11, "Expected 11 different binder labels, found %d" % labels.size())
	_check(seen.size() == 37, "Expected 37 different books, found %d" % seen.size())


## Neighbouring boxes and crumpled sheets must not be copies of one model.
func _storage() -> void:
	var boxes := {}
	for id: String in ["BoxLow", "BoxHigh", "Storage", "TopBox"]:
		var body := room.get_node("Furnishings/" + id)
		boxes[(body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh] = id
	_check(boxes.size() == 4, "Expected 4 different boxes, found %d" % boxes.size())
	var balls := {}
	for body: Node in room.find_children("Scrap*", "LooseProp", true, false):
		balls[(body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh] = true
	_check(balls.size() == 3, "Expected 3 shapes of crumpled paper, found %d" % balls.size())
	for id: String in ["Bill", "Printout", "Receipt", "OpenedPost"]:
		var height := (room.get_node("Clutter/" + id) as LooseProp).position.y
		_check(absf(height - 0.73) < 0.0005, "%s has sunk or risen to %.4f" % [id, height])
	var dropped := room.get_node("Clutter/Receipt") as LooseProp
	dropped.position.y += 0.4
	dropped.sleeping = false
	for i in 90:
		await physics_frame
	_check(absf(dropped.position.y - 0.73) < 0.01, "Dropped paper ended at %s" % dropped.position)
	for i in 14:
		var case := room.get_node("Furnishings/Case%d" % i) as LooseProp
		_check(case.basis.z.x < -0.9 or case.basis.z.x > 0.9 or case.basis.y.z > 0.9,
				"Case%d does not stand on edge" % i)


func _desktop_blockers() -> void:
	var space := (room as Node3D).get_world_3d().direct_space_state
	var tip := SphereShape3D.new()
	tip.radius = 0.003
	var sweep := PhysicsShapeQueryParameters3D.new()
	sweep.shape = tip
	sweep.collision_mask = PropHandle.FIXED
	for id: String in ["SpeakerNear", "SpeakerFar"]:
		var speaker := room.get_node("Corner/" + id) as Node3D
		var shell := speaker.find_child("Body", true, false) as MeshInstance3D
		var box := shell.get_aabb()
		# Sweep a pen-sized shape across both edges of the actual grille.
		for side: int in [-1, 1]:
			var start := box.get_center()
			start.x += side * (box.size.x * 0.5 - 0.006)
			start.z = box.end.z + 0.04
			sweep.transform.origin = shell.to_global(start)
			sweep.motion = -shell.global_basis.z * 0.08
			var travel := space.cast_motion(sweep)[0]
			_check(travel > 0.2 and travel < 0.7,
					"%s edge %d blocked at %.3f of the sweep" % [id, side, travel])
	var mat := room.get_node("Corner/Mat") as Node3D
	var at := mat.to_global(Vector3(0.08, 0, 0))
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.02, at, PropHandle.FIXED)
	var hit := space.intersect_ray(ray)
	_check(not hit.is_empty() and hit.position.y > at.y + 0.003, "Mouse mat has no surface")


func _clearance() -> void:
	var chair := room.get_node("Furnishings/RollingChair") as RigidBody3D
	var grip := chair.get_node("Handle") as ChairHandle
	var block := LayoutBlock.new()
	block.size = Vector3(0.035, 0.02, 0.035)
	block.position = chair.to_global(Vector3(0, 0.54, 0))
	block.collision_layer = PropHandle.LOOSE
	room.add_child(block)
	await physics_frame
	var adjust := grip.item.actions[2]
	grip.item.commit(adjust, {})
	_check(grip.height == 0, "Seat rose through an obstruction")
	if grip.height > 0:
		grip.item.commit(adjust, {})
	# Only the outer corner of the back sweeps this point, clear of both end poses.
	block.global_position = chair.to_global(Vector3(0.07, 0.9, -0.31))
	await physics_frame
	grip.turn(PI / 2)
	_check(grip.swivel > 0 and grip.swivel < PI / 4, "Chair stopped at %f rad" % grip.swivel)
	grip.turn(-grip.swivel)
	var lamp := room.get_node("DeskLamp") as DeskLamp
	var handle := lamp.get_node("Handle") as LampHandle
	var next := lamp.pose + Vector3(0.45, 0, 0)
	block.global_position = lamp.shade(next)
	await physics_frame
	_check(not handle._clear(next), "Shade ignored a loose object")
	block.global_position = lamp.elbow(next)
	await physics_frame
	_check(not handle._clear(next), "Lamp arm ignored a loose object")
	block.queue_free()
	await physics_frame
	_check(handle._clear(next), "Lamp stayed blocked after removal")
	var saved := lamp.item.snapshot()
	var start := lamp.global_position
	var control := room.get_node("Electrics/LampSwitch") as Node3D
	var offset := control.global_position - start
	var slide := lamp.item.actions[1]
	handle.take(lamp.shade())
	lamp.item.begin(slide)
	for i in 8:
		handle.follow(lamp.shade(), Vector3.RIGHT, 0.1, 1.0 / 60)
	handle.let_go()
	lamp.item.end(slide, true, {}, 0.14)
	_check(lamp.global_position.x > start.x + 0.05,
			"Lamp clamp stuck at %s from %s" % [lamp.global_position, start])
	_check(control.global_position.is_equal_approx(lamp.global_position + offset),
			"Switch left the lamp")
	_check(lamp.item.restore(saved) and control.global_position.is_equal_approx(start + offset),
			"Clamp failed to restore")


## Let go of an unplugged plug at an outlet.
func _drag_to(device: String, outlet: String) -> OfficePlug:
	var power := room.get_node("Electrics") as OfficeElectrics
	var item := power.controls[device + "Plug"]
	var plug := item.get_parent() as OfficePlug
	if item.state.on:
		item.commit(item.available(&"")[0], {})
	plug.global_position = power.sockets.frames[outlet].origin + Vector3(0, 0.01, 0.01)
	item.commit(item.drag_action, {})
	return plug


## Power follows the outlet a plug is in, not the one it came from.
func _sockets() -> void:
	var power := room.get_node("Electrics") as OfficeElectrics
	var things := room.get_node("Appliances") as OfficeAppliances
	var pc := room.get_node("Computer") as DeskComputer
	things.power.commit(things.power.available(&"")[0], {})
	_use("Electrics/FloorLampSwitch")
	_check(things.audio.playing and things.light.visible, "The radio or floor lamp has no power")
	var first := things.audio.stream
	things.tuning.commit(things.tuning.actions[0], {})
	_check(things.audio.stream != first and things.audio.playing, "The radio did not change station")
	var radio := _drag_to("Radio", "SpareLeft")
	_check(not radio.seated(), "Two plugs share an outlet")
	_use("Electrics/FloorLampPlug")
	_check(not things.light.visible, "The unplugged floor lamp stayed lit")
	radio = _drag_to("Radio", "SpareLeft")
	_check(radio.seated() and radio.outlet() == "SpareLeft", "The radio plug did not go in")
	_check(radio.global_transform.is_equal_approx(power.sockets.frames["SpareLeft"]),
			"The radio plug is not in its outlet")
	_use("Electrics/SpareRightOutlet")
	_check(things.audio.playing, "The old outlet still feeds the radio")
	_use("Electrics/SpareLeftOutlet")
	_check(not things.audio.playing, "The new outlet does not feed the radio")
	_use("Electrics/SpareLeftOutlet")
	_use("Electrics/SpareRightOutlet")
	var kept := power.controls["RadioPlug"].snapshot()
	_check(OfficeSave._valid_state(kept.state), "The outlet of a plug cannot be saved")
	_use("Electrics/FloorLampPlug")
	_check(things.light.visible, "A taken outlet kept the floor lamp from the free one")
	_use("Electrics/RadioPlug")
	_check(power.controls["RadioPlug"].restore(kept) and radio.seated()
			and radio.outlet() == "SpareLeft" and things.audio.playing, "The outlet was not restored")
	var tower := _drag_to("Tower", "OutletThree")
	_check(tower.seated() and not pc.tower_supply, "A switched-off strip outlet fed the tower")
	_use("Electrics/Accessories/OutletThreeSwitch")
	_check(pc.tower_supply, "The strip does not feed the tower")
	_use("Electrics/ExtensionOutlet")
	_check(not pc.tower_supply, "The strip has power of its own")
	_use("Electrics/ExtensionOutlet")
	_check(not _drag_to("Extension", "OutletFour").seated(), "The strip feeds itself")
	_check(not pc.tower_supply, "The unplugged strip still feeds the tower")
	_use("Electrics/ExtensionPlug")
	_check(not _drag_to("Tower", "SpareRight").seated(), "A lead reached across the room")
	_use("Electrics/TowerPlug")
	_check(pc.tower_supply, "The tower lost its supply")
	_leads()


## Wall items hang again, and leads hold equipment back.
func _hooks() -> void:
	var body := room.get_node("Equipment/Picture") as RigidBody3D
	var item := body.get_node("Interactable") as Interactable
	var grip := body.get_node("Handle") as PropHandle
	var hook := body.transform
	_check(item.available(&"").all(func(action: InteractionAction) -> bool:
		return action.id != &"hang_up"), "A hanging picture offers to be hung")
	grip.take(body.global_position)
	body.position += Vector3(0.1, 0.05, 0)
	grip.let_go()
	_check(body.freeze and body.transform.is_equal_approx(hook), "The picture missed its hook")
	grip.take(body.global_position)
	body.position += Vector3(0.9, 0, 0)
	grip.let_go()
	_check(not body.freeze, "The picture hangs in mid-air")
	for i in 5:
		await physics_frame
	item.commit(item.available(&"")[1], {})
	_check(body.freeze and body.transform.is_equal_approx(hook), "Hang up did nothing")
	var radio := room.get_node("Equipment/Radio") as RigidBody3D
	grip = radio.get_node("Handle") as PropHandle
	var start := radio.global_position
	grip.take(start)
	for i in 90:
		radio.linear_velocity = Vector3(-1, 0.6, 0)
		await physics_frame
	var gone := radio.global_position.distance_to(start)
	_check(gone > 0.2 and gone < 0.65, "The radio was carried %.2f m on its lead" % gone)
	grip.let_go()


func _equipment() -> void:
	var offsets: Dictionary[Node3D, Transform3D] = {}
	var starts: Dictionary[RigidBody3D, Vector3] = {}
	var gear := room.get_node("Equipment")
	for id: String in ["Keyboard", "Mouse", "MouseMat", "SpeakerNear", "SpeakerFar", "Monitor",
			"Tower", "Printer", "Telephone", "Modem", "PowerStrip", "Picture", "Seascape",
			"Clock", "Noticeboard", "Calendar", "Radio", "FloorLamp", "Wipeboard"]:
		var body := gear.get_node(id) as RigidBody3D
		var item := body.get_node("Interactable") as Interactable
		var handle := body.get_node("Handle") as PropHandle
		var action := item.available(&"")[0]
		_check(action.mode == InteractionAction.Mode.MOVE, id + " has no move action")
		starts[body] = body.global_position
		for part: Node3D in body.parts:
			offsets[part] = body.global_transform.affine_inverse() * part.global_transform
		handle.take(item.global_position)
		_check(not body.freeze and body.collision_layer != 0, id + " pickup is not solid")
		body.linear_velocity = Vector3.UP * 0.35
	for tick in 10:
		await physics_frame
	for body in starts:
		_check(body.global_position.distance_to(starts[body]) > 0.01,
				"%s could not be lifted" % body.name)
		for part: Node3D in body.parts:
			var expected := body.global_transform * offsets[part]
			_check(expected.origin.distance_to(part.global_position) < 0.01,
					"%s detached from %s" % [part.name, body.name])
		(body.get_node("Handle") as PropHandle).let_go()


func _run() -> void:
	print("STAGE load office")
	room = preload("res://rooms/office/office.tscn").instantiate()
	root.add_child(room)
	for i in 5:
		await physics_frame
	print("STAGE names")
	_desktop_blockers()
	await _clearance()
	var joined := RegEx.create_from_string("[a-z][A-Z0-9]")
	for item: Interactable in room.find_children("*", "Interactable", true, false):
		_check(not joined.search(item.title), "The player reads " + item.title)
	for id: String in ["Battery0", "Scrap3"]:
		var title := (room.get_node("Clutter/%s/Interactable" % id) as Interactable).title
		_check(title == id.left(-1), "The player reads " + title)
	print("STAGE circuits")
	for device: String in ["Tower", "Monitor", "Lamp", "Printer"]:
		var low := device in ["Tower", "Monitor"]
		var at := Vector3(-0.62, 0.87, 0.46) if low else Vector3(-0.51, 1.62, -0.1)
		_aim("Electrics/" + device + "Outlet", at)
		_aim("Electrics/" + device + "Plug", at)
	_aim("Electrics/LampSwitch", Vector3(-0.57, 1.62, -0.27))
	_aim("Electrics/PrinterPower", Vector3(-0.54, 1.62, -0.12))
	_aim("Telephone/Receiver", Vector3(-0.49, 1.62, -0.45))
	_aim("Layout/Door/Handle", Vector3(0.85, 1.62, 1.6))
	_bounce()
	_plastics()
	_garden()
	_leads()
	_level_leads()
	_books()
	await _storage()
	await _drops()
	var light := room.get_node("Lighting/Ceiling") as Light3D
	_check(not light.visible, "Ceiling starts off")
	var shade := room.get_node("Layout/Pendant/Shade")
	var fixture := shade.find_child("Body", true, false) as MeshInstance3D
	var glow: Array[StandardMaterial3D] = []
	for i in fixture.mesh.get_surface_count():
		var finish := fixture.mesh.surface_get_material(i).resource_name
		if finish in ["glaze", "curtain"]:
			var local := fixture.get_active_material(i) as StandardMaterial3D
			_check(local != Finish.named(finish), "Pendant changed the shared " + finish)
			_check(not local.emission_enabled, "Unlit pendant emits light")
			glow.append(local)
	_check(glow.size() == 2, "Missing bulb or fabric")
	var dusk := room.get_node("Lighting/Dusk") as Light3D
	var energy := dusk.light_energy
	_use("Curtains/LeftCurtain")
	_use("Electrics/CeilingSwitch")
	_check(light.visible, "Wall rocker must light the ceiling")
	for surface in glow:
		_check(surface.emission_enabled, "Pendant stayed dark")
	_use("Electrics/CeilingSwitch")
	for surface in glow:
		_check(not surface.emission_enabled, "Pendant stayed lit")
	var lamp := room.get_node("Lighting/Lamp") as Light3D
	var bulb := (room.get_node("DeskLamp") as DeskLamp).bulb
	_check(bulb.emission_enabled, "The lit lamp has a dark bulb")
	var probe := room.get_node("Lighting/Reflections") as ReflectionProbe
	var taken := probe.position
	_use("Electrics/LampPlug")
	_check(not lamp.visible, "Unplugged lamp stayed on")
	_check(not bulb.emission_enabled, "The bulb glows without power")
	_check(probe.position != taken, "Reflections still show the lit lamp")
	_use("Electrics/LampOutlet")
	_use("Electrics/LampPlug")
	_check(not lamp.visible, "An open outlet powered a lamp")
	_use("Electrics/LampOutlet")
	_check(lamp.visible, "Lamp failed to recover")
	_use("Electrics/PrinterPlug")
	_use("Electrics/LampPlug")
	var pc := room.get_node("Computer") as DeskComputer
	# Exercise the power transition with no QEMU process or writable guest disk.
	pc.machine.state = VirtualMachine.State.RUNNING
	pc.machine.changed.emit()
	_use("Electrics/MonitorPlug")
	_check(not pc.monitor_supply and pc.tower_supply, "Monitor affected tower supply")
	_check(pc.machine.state == VirtualMachine.State.RUNNING, "Monitor stopped the guest")
	_use("Electrics/TowerOutlet")
	_check(pc.machine.state == VirtualMachine.State.STOPPING, "Tower did not request hard off")
	pc.machine.state = VirtualMachine.State.OFF
	pc.machine.changed.emit()
	_check(pc.tower_item.available(&"Button").is_empty(), "Disconnected tower can start")
	_use("Electrics/TowerOutlet")
	pc.machine.state = VirtualMachine.State.FAILED
	pc.machine.changed.emit()
	_check(pc.tower_item.state.on, "A failed computer keeps its lights on")
	_use("Electrics/TowerOutlet")
	_check(pc.machine.state == VirtualMachine.State.OFF, "A failure survived losing power")
	_use("Electrics/TowerOutlet")
	_check(not pc.tower_item.state.on, "A failed computer came back on by itself")
	_use("Electrics/TowerOutlet")
	print("STAGE telephone and chair")
	var audio := room.get_node("Telephone").find_children(
			"*", "AudioStreamPlayer3D", false, false)[0] as AudioStreamPlayer3D
	_use("Telephone/Receiver")
	_check(audio.playing, "No dial tone")
	await physics_frame
	for i in 12:
		_aim("Telephone/PhoneKey%d" % i, Vector3(-0.49, 1.62, -0.58))
	var tone := audio.stream
	_use("Telephone/PhoneKey0")
	_check(audio.stream != tone, "Key did not replace the dial tone")
	_use("Telephone/PhonePlug")
	_check(not audio.playing, "Phone still connected")
	_use("Telephone/Receiver")
	await _call(audio)
	var player := room.get_node("Player") as Player
	var standing := player.eyes.global_position
	var chair := room.get_node("Furnishings/RollingChair/Interactable") as Interactable
	chair.commit(chair.actions[0], {})
	_check(player.eyes.global_position.y < 1.2, "Failed to sit")
	player.stand()
	_check(player.eyes.global_position.is_equal_approx(standing), "Failed to stand")
	print("STAGE drawers")
	var notes := room.get_node("Furnishings/DrawerNotes") as LooseProp
	var start := notes.position
	for prefix: String in ["DeskDrawer", "FileDrawer"]:
		for i in 3:
			_use("Furnishings/" + prefix + str(i))
	for i in 85:
		await physics_frame
	_check(dusk.light_energy < energy * 0.25, "Closed curtains still admit full light")
	for id: String in ["PrinterPlug", "LampPlug"]:
		_aim("Electrics/" + id, Vector3(-0.52, 1.62, 0.41))
		_use("Electrics/" + id)
	for path: String in ["Electrics/MonitorPlug", "Telephone/PhonePlug"]:
		var plug := room.get_node(path) as OfficePlug
		_check(plug.global_position.y < 0.09, "Plug did not drop " + path)
		_check(plug.global_position.distance_to(plug.guide) < plug.length + 0.01,
				"Flex overstretched")
		_aim(path, Vector3(-0.65, 0.87, 0.58))
		_use(path)
		_check(plug.global_transform.is_equal_approx(plug.socket), "Failed to reconnect " + path)
	_use("Curtains/RightCurtain")
	_check(notes.position.x > start.x + 0.36, "Drawer left contents at %s" % notes.position)
	for prefix: String in ["DeskDrawer", "FileDrawer"]:
		for i in 3:
			var path := "Furnishings/" + prefix + str(i)
			var tray := room.get_node(path) as OfficeDrawer
			_check(is_equal_approx(tray.position.x, tray.closed.x + tray.extension),
					"%s stopped at %s" % [path, tray.position])
			_use(path)
	for i in 85:
		await physics_frame
	for tray: OfficeDrawer in room.find_children("*", "OfficeDrawer", true, false):
		_check(tray.position.is_equal_approx(tray.closed), "Failed to close " + str(tray.name))
	_check(is_equal_approx(dusk.light_energy, energy), "Curtains failed to reopen")
	_check(notes.position.distance_to(start) < 0.06, "Notes escaped at %s" % notes.position)
	var obstacle := LayoutBlock.new()
	obstacle.position = Vector3(-0.55, 0.5, -0.58)
	obstacle.size = Vector3(0.1, 0.2, 0.1)
	room.add_child(obstacle)
	_use("Furnishings/DeskDrawer0")
	for i in 60:
		await physics_frame
	var blocked := room.get_node("Furnishings/DeskDrawer0") as OfficeDrawer
	_check(blocked.position.x > -0.7 and blocked.position.x < -0.6,
			"Obstruction failed at %s" % blocked.position)
	print("STAGE sockets")
	_sockets()
	print("STAGE hooks and tethers")
	await _hooks()
	await _equipment()
	room.queue_free()
	# Allow the audio server to release the room's active sources.
	var freed := Time.get_ticks_msec()
	while Time.get_ticks_msec() - freed < 300:
		await process_frame
	print("FAILED" if failed else "OFFICE FITTINGS OK")
	quit(int(failed))
