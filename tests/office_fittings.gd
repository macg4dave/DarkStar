extends "ui/office_check.gd"
## Run with godot --headless --path . --script tests/office_fittings.gd
## Add -- --only=window,cloth to run some stages alone while working on them.

## A conversation for the telephone, which does not ring by itself yet.
const CALL := preload("res://resources/definitions/office_phone_call.tres")


func _use(path: String) -> void:
	var item := room.get_node(path + "/Interactable") as Interactable
	var actions := item.available(&"")
	var loose: bool = item.get_parent() is OfficePlug and not item.state.on
	var holds := actions.any(func(action: InteractionAction) -> bool: return action.id == &"put_away")
	check(actions.size() == (2 if loose or holds else 1), "Unexpected actions for " + path)
	if loose and actions.size() == 2:
		check(item.drag_action == actions[1] and actions[1].mode == InteractionAction.Mode.MOVE,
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
	check(hit == target, "%s at %s blocked by %s at %s" % [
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
	check(phone.first_call == null, "The phone rings by itself before it has conversations")
	var dialogue := CALL
	check(phone.ring(dialogue) and phone.calling == dialogue and not audio.playing,
			"An unplugged phone rang")
	_use("Telephone/PhonePlug")
	check(audio.playing and hook.available(&"")[0].label == "Answer", "The phone does not ring")
	check(not phone.ring(dialogue), "Two calls at once")
	_use("Telephone/Receiver")
	check(popup.visible and paused and hook.state.on, "Answering opened no conversation")
	check(not audio.playing, "Ringing or dial tone during a call")
	for i in 10:
		if popup.visible:
			popup.buttons[0].pressed.emit()
			await process_frame
	check(not popup.visible and not paused, "The conversation does not end")
	check(not hook.state.on and not audio.playing, "The receiver was not put back")
	check(timer.is_stopped(), "An answered caller rings again")
	print("STAGE missed call")
	check(phone.ring(dialogue) and audio.playing, "No second call")
	timer.timeout.emit()
	check(not audio.playing and not phone.calling and timer.time_left > 0, "It rings for ever")
	timer.timeout.emit()
	check(audio.playing, "A missed call is not tried again")
	_use("Telephone/Receiver")
	var escape := InputEventAction.new()
	escape.action = &"menu"
	escape.pressed = true
	root.push_input(escape)
	check(not popup.visible and not paused and not hook.state.on, "Escape does not hang up")
	_use("Telephone/Receiver")
	check(audio.playing and hook.state.on, "No dial tone after a call")
	_use("Telephone/Receiver")
	_use("Telephone/PhonePlug")


## Bounced light ignores the render layers and the walls, so a street light in reach tints the room.
func _bounce() -> void:
	var bounce := room.get_node("Lighting/Bounce") as VoxelGI
	check(bounce.data.interior, "Sky light soaks through the walls")
	var street := room.get_node("Lighting/Street") as OmniLight3D
	var inside := AABB(bounce.global_position - bounce.size / 2, bounce.size)
	var nearest := street.global_position.clamp(inside.position, inside.end)
	check(street.global_position.distance_to(nearest) > street.omni_range,
			"The street light reaches into the room")
	for id: String in ["Dusk", "Ceiling", "Lamp", "Glow"]:
		check((room.get_node("Lighting/" + id) as Light3D).shadow_enabled, id + " casts no shadow")
	# Specks drawn as squares floated over the screen and pictures. The haze does this job.
	for kind: String in ["CPUParticles3D", "GPUParticles3D"]:
		check(room.find_children("*", kind, true, false).is_empty(), "Loose specks float in the room")
	check(room.get_node("Lighting/Air") is FogVolume, "The room has no haze")
	# A lamp has a size, so its highlight on smooth glass was a hard white disc over the street.
	for pane: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		for i in pane.get_surface_override_material_count():
			var glass := pane.get_surface_override_material(i) as ShaderMaterial
			if glass and glass.shader.resource_path.ends_with("rain.gdshader"):
				check("specular_disabled" in glass.shader.code, "Lamps show as orbs in the window")
	for board: LayoutBlock in room.get_node("Layout/Shelf").get_children():
		var longest := board.size.max_axis_index()
		var along: Vector3 = board.mesh.get_instance_shader_parameter("along")
		check(along.max_axis_index() == longest, "Grain runs across the shelf's " + board.name)
	for mesh: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		# Live bounce is redone every frame, even for what stands still.
		check(mesh.gi_mode != GeometryInstance3D.GI_MODE_DYNAMIC,
				"%s redoes the bounced light every frame" % mesh.name)
	for body: Node in room.find_children("*", "RigidBody3D", true, false):
		for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
			check(mesh.gi_mode != GeometryInstance3D.GI_MODE_STATIC,
					"%s leaves its baked light behind when moved" % body.name)


## The panes reflect the room from where the player stands, and cost nothing out of sight.
func _mirror() -> void:
	var mirror := room.get_node("Window/Mirror") as SubViewport
	var from := Vector3(0.4, 1.5, 0.2)
	look(from, Vector3(0, 1.4, -2))
	await frames(3)
	check(mirror.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "The glass reflects nothing")
	var eye := mirror.get_camera_3d().global_position
	# Walking sets the height of the eyes, so compare with where they are.
	from = player.eyes.global_position
	check(is_equal_approx(eye.x, from.x) and is_equal_approx(eye.y, from.y),
			"The reflection is seen from %s" % eye)
	# The panes stand in the depth of the wall, behind its face at -2.
	var glass := (eye.z + from.z) / 2
	check(glass < -2.0 and glass > -2.3, "The glass is taken to be at %s" % glass)
	look(from, Vector3(0, 1.4, 2))
	await frames(3)
	check(mirror.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"The reflection is drawn behind the player's back")


## Old plastic yellows at its own rate, and every moulded finish needs its two pictures.
func _plastics() -> void:
	for id: String in Finish.MOULDED:
		var finish := Finish.named(id) as ShaderMaterial
		for map: String in ["mould_map", "smudge_map"]:
			check(finish.get_shader_parameter(map) is Texture2D, "%s lacks its %s" % [id, map])
	var ages: Array[float] = []
	for path: String in ["Monitor", "Phone"]:
		var model := room.get_node("Corner/" + path)
		var mesh := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var age: Variant = mesh.get_instance_shader_parameter("age")
		check(age is float, path + " has no age")
		ages.append(age if age is float else 0.0)
	check(ages[0] > ages[1], "The monitor is no yellower than the phone")


## Plants across the street belong to the street's lights, not the room's.
func _garden() -> void:
	var plants := room.get_node("Corner/Garden").get_children()
	check(plants.size() == 17, "Expected 12 hedges and 5 trees")
	for plant: Node in plants:
		var meshes := plant.find_children("*", "MeshInstance3D", true, false)
		check(not meshes.is_empty(), "%s has no model" % plant.name)
		for mesh: MeshInstance3D in meshes:
			check(mesh.layers == 4, "The room lights %s" % plant.name)
			for i in mesh.mesh.get_surface_count():
				var finish := mesh.get_active_material(i) as ShaderMaterial
				check(finish != null and finish.get_shader_parameter("color_map") is Texture2D,
						"The breeze does not move %s" % plant.name)
	for id: String in Finish.GROUND:
		var ground := Finish.named(id) as ShaderMaterial
		for map: String in ["color_map", "normal_map", "rough_map"]:
			check(ground.get_shader_parameter(map) is Texture2D, "%s lacks its %s" % [id, map])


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
	check(inside_out == 0, "%d faces of a lead point inwards" % inside_out)
	for device: String in room.get_node("Electrics").leads:
		var lead: MeshInstance3D = room.get_node("Electrics").leads[device]
		for point: Vector3 in lead.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			if point.y < 0.09 and point.x < -1.485:
				check(false, "The %s lead runs inside the skirting at %s" % [device, point])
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
				check(false, "A lead hangs level in the air at %s" % middle)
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
		check(_reachable(item), "Nobody can reach drop %d at %s" % [i, plug.global_position])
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
		check(not seen.has(mesh), "%s repeats another book" % body.name)
		seen[mesh] = true
	check(labels.size() == 11, "Expected 11 different binder labels, found %d" % labels.size())
	check(seen.size() == 37, "Expected 37 different books, found %d" % seen.size())


## Neighbouring boxes and crumpled sheets must not be copies of one model.
func _storage() -> void:
	var boxes := {}
	for id: String in ["BoxLow", "BoxHigh", "Storage", "TopBox"]:
		var body := room.get_node("Furnishings/" + id)
		boxes[(body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh] = id
	check(boxes.size() == 4, "Expected 4 different boxes, found %d" % boxes.size())
	var balls := {}
	for body: Node in room.find_children("Scrap*", "LooseProp", true, false):
		balls[(body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh] = true
	check(balls.size() == 3, "Expected 3 shapes of crumpled paper, found %d" % balls.size())
	for id: String in ["Bill", "Printout", "Receipt", "OpenedPost"]:
		var height := (room.get_node("Clutter/" + id) as LooseProp).position.y
		check(absf(height - 0.73) < 0.0005, "%s has sunk or risen to %.4f" % [id, height])
	var dropped := room.get_node("Clutter/Receipt") as LooseProp
	check(dropped.has_node("PaperSheet"), "Paper lacks PaperSheet aerodynamics")
	dropped.position.y += 0.4
	dropped.sleeping = false
	for i in 18:
		await physics_frame
	# Free fall for 0.3s is 0.44m (already on desk); air drag keeps paper falling noticeably slower.
	check(dropped.position.y > 0.85, "Dropped paper fell like a brick to %.3f" % dropped.position.y)
	for i in 72:
		await physics_frame
	check(absf(dropped.position.y - 0.73) < 0.01, "Dropped paper ended at %s" % dropped.position)
	for i in 14:
		var case := room.get_node("Furnishings/Case%d" % i) as LooseProp
		check(case.basis.z.x < -0.9 or case.basis.z.x > 0.9 or case.basis.y.z > 0.9,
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
			check(travel > 0.2 and travel < 0.7,
					"%s edge %d blocked at %.3f of the sweep" % [id, side, travel])
	var mat := room.get_node("Corner/Mat") as Node3D
	var at := mat.to_global(Vector3(0.08, 0, 0))
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.02, at, PropHandle.FIXED)
	var hit := space.intersect_ray(ray)
	check(not hit.is_empty() and hit.position.y > at.y + 0.003, "Mouse mat has no surface")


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
	check(grip.height == 0, "Seat rose through an obstruction")
	if grip.height > 0:
		grip.item.commit(adjust, {})
	# Only the outer corner of the back sweeps this point, clear of both end poses.
	block.global_position = chair.to_global(Vector3(0.07, 0.9, -0.31))
	await physics_frame
	grip.turn(PI / 2)
	check(grip.swivel > 0 and grip.swivel < PI / 4, "Chair stopped at %f rad" % grip.swivel)
	grip.turn(-grip.swivel)
	var lamp := room.get_node("DeskLamp") as DeskLamp
	var handle := lamp.get_node("Handle") as LampHandle
	var next := lamp.pose + Vector3(0.45, 0, 0)
	block.global_position = lamp.shade(next)
	await physics_frame
	check(not handle._clear(next), "Shade ignored a loose object")
	block.global_position = lamp.elbow(next)
	await physics_frame
	check(not handle._clear(next), "Lamp arm ignored a loose object")
	block.queue_free()
	await physics_frame
	check(handle._clear(next), "Lamp stayed blocked after removal")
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
	check(lamp.global_position.x > start.x + 0.05,
			"Lamp clamp stuck at %s from %s" % [lamp.global_position, start])
	check(control.global_position.is_equal_approx(lamp.global_position + offset),
			"Switch left the lamp")
	check(lamp.item.restore(saved) and control.global_position.is_equal_approx(start + offset),
			"Clamp failed to restore")


## Let go of an unplugged plug at an outlet.
func _drag_to(device: String, outlet: String) -> OfficePlug:
	var power := room.get_node("Electrics") as OfficeElectrics
	var item := power.controls[device + "Plug"]
	var plug := item.get_parent() as OfficePlug
	if item.state.on:
		act(item)
	plug.global_position = power.sockets.frames[outlet].origin + Vector3(0, 0.01, 0.01)
	item.commit(item.drag_action, {})
	return plug


## Power follows the outlet a plug is in, not the one it came from.
func _sockets() -> void:
	var power := room.get_node("Electrics") as OfficeElectrics
	var things := room.get_node("Appliances") as OfficeAppliances
	var pc := room.get_node("Computer") as DeskComputer
	act(things.power)
	_use("Electrics/FloorLampSwitch")
	check(things.audio.playing and things.light.visible, "The radio or floor lamp has no power")
	var first := things.audio.stream
	things.tuning.commit(things.tuning.actions[0], {})
	check(things.audio.stream != first and things.audio.playing, "The radio did not change station")
	var radio := _drag_to("Radio", "SpareLeft")
	check(not radio.seated(), "Two plugs share an outlet")
	_use("Electrics/FloorLampPlug")
	check(not things.light.visible, "The unplugged floor lamp stayed lit")
	radio = _drag_to("Radio", "SpareLeft")
	check(radio.seated() and radio.outlet() == "SpareLeft", "The radio plug did not go in")
	var aim_right: HeldUse = null
	for use in radio.held_uses(power.controls["RadioPlug"]):
		if use.at.origin.is_equal_approx(power.sockets.frames["SpareRight"].origin):
			aim_right = use
			break
	check(aim_right != null, "Free adjacent outlet missing from held uses")
	if aim_right:
		aim_right.act.call()
	check(radio.seated() and radio.outlet() == "SpareRight",
			"Aimed outlet lost to adjacent snap")
	radio = _drag_to("Radio", "SpareLeft")
	check(radio.seated() and radio.outlet() == "SpareLeft", "The radio plug did not go in")
	check(radio.global_transform.is_equal_approx(power.sockets.frames["SpareLeft"]),
			"The radio plug is not in its outlet")
	_use("Electrics/SpareRightOutlet")
	check(things.audio.playing, "The old outlet still feeds the radio")
	_use("Electrics/SpareLeftOutlet")
	check(not things.audio.playing, "The new outlet does not feed the radio")
	_use("Electrics/SpareLeftOutlet")
	_use("Electrics/SpareRightOutlet")
	var kept := power.controls["RadioPlug"].snapshot()
	check(OfficeSave._valid_state(kept.state), "The outlet of a plug cannot be saved")
	_use("Electrics/FloorLampPlug")
	check(things.light.visible, "A taken outlet kept the floor lamp from the free one")
	_use("Electrics/RadioPlug")
	check(power.controls["RadioPlug"].restore(kept) and radio.seated()
			and radio.outlet() == "SpareLeft" and things.audio.playing, "The outlet was not restored")
	var tower := _drag_to("Tower", "OutletThree")
	check(tower.seated() and not pc.tower_supply, "A switched-off strip outlet fed the tower")
	_use("Electrics/Accessories/OutletThreeSwitch")
	check(pc.tower_supply, "The strip does not feed the tower")
	_use("Electrics/ExtensionOutlet")
	check(not pc.tower_supply, "The strip has power of its own")
	_use("Electrics/ExtensionOutlet")
	check(not _drag_to("Extension", "OutletFour").seated(), "The strip feeds itself")
	check(not pc.tower_supply, "The unplugged strip still feeds the tower")
	_use("Electrics/ExtensionPlug")
	check(not _drag_to("Tower", "SpareRight").seated(), "A lead reached across the room")
	_use("Electrics/TowerPlug")
	check(pc.tower_supply, "The tower lost its supply")
	_leads()


## Wall items hang again.
func _hooks() -> void:
	var body := room.get_node("Equipment/Picture") as RigidBody3D
	var item := body.get_node("Interactable") as Interactable
	var grip := body.get_node("Handle") as PropHandle
	var hook := body.transform
	check(item.available(&"").all(func(action: InteractionAction) -> bool:
		return action.id != &"hang_up"), "A hanging picture offers to be hung")
	grip.take(body.global_position)
	body.position += Vector3(0.1, 0.05, 0)
	grip.let_go()
	check(body.freeze and body.transform.is_equal_approx(hook), "The picture missed its hook")
	grip.take(body.global_position)
	body.position += Vector3(0.9, 0, 0)
	grip.let_go()
	check(not body.freeze, "The picture hangs in mid-air")
	for i in 5:
		await physics_frame
	item.commit(item.available(&"")[1], {})
	check(body.freeze and body.transform.is_equal_approx(hook), "Hang up did nothing")


## Big and useful things stay put, whatever pushes them. Small things on a hook can be taken.
func _equipment() -> void:
	var gear := room.get_node("Equipment")
	var still: Dictionary[RigidBody3D, Transform3D] = {}
	for id: String in ["Keyboard", "Mouse", "MouseMat", "SpeakerNear", "SpeakerFar", "Monitor",
			"Tower", "Printer", "Telephone", "Modem", "PowerStrip", "Noticeboard", "Radio",
			"FloorLamp", "Wipeboard"]:
		var body := gear.get_node(id) as RigidBody3D
		var item := body.get_node("Interactable") as Interactable
		still[body] = body.global_transform
		check(item.available(&"").is_empty(), id + " can be taken")
		check(not body.has_node("Handle"), id + " can be dragged")
		check(body.collision_layer != 0, id + " is not solid")
		body.apply_central_impulse(Vector3(1, 2, 1) * body.mass)
		# As saved when it could still be carried off.
		var old := item.snapshot()
		old.position = [0.3, 1.0, 0.3]
		old.state.merge({"released": true, "location": "inventory"}, true)
		check(item.restore(old) and body.visible and not item.state.has("location"),
				id + " stayed away after an older save")
	var offsets: Dictionary[Node3D, Transform3D] = {}
	var starts: Dictionary[RigidBody3D, Vector3] = {}
	for id: String in ["Picture", "Seascape", "Clock", "Calendar"]:
		var body := gear.get_node(id) as RigidBody3D
		var item := body.get_node("Interactable") as Interactable
		var handle := body.get_node("Handle") as PropHandle
		var action := item.available(&"")[0]
		check(action.mode == InteractionAction.Mode.MOVE, id + " has no move action")
		starts[body] = body.global_position
		for part: Node3D in body.parts:
			offsets[part] = body.global_transform.affine_inverse() * part.global_transform
		handle.take(item.global_position)
		check(not body.freeze and body.collision_layer != 0, id + " pickup is not solid")
		body.linear_velocity = Vector3.UP * 0.35
	for tick in 10:
		await physics_frame
	for body in still:
		check(body.global_transform.is_equal_approx(still[body]), "%s moved" % body.name)
	for body in starts:
		check(body.global_position.distance_to(starts[body]) > 0.01,
				"%s could not be lifted" % body.name)
		for part: Node3D in body.parts:
			var expected := body.global_transform * offsets[part]
			check(expected.origin.distance_to(part.global_position) < 0.01,
					"%s detached from %s" % [part.name, body.name])
		(body.get_node("Handle") as PropHandle).let_go()


func _initialize() -> void:
	print("STAGE load office")
	await open(true)
	var hung := _strands()
	await ticks(5)
	var stirred := 0.0
	for i in hung.size():
		stirred = maxf(stirred, hung[i].distance_to(_strands()[i]))
	check(stirred < 0.001, "The curtains flutter %s m as the room opens" % stirred)
	var only := ""
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--only="):
			only = option.trim_prefix("--only=")
	for stage: Callable in [_desktop_blockers, _clearance, _names, _sight, _bounce, _mirror, _plastics,
			_garden, _leads, _level_leads, _books, _storage, _drops, _pendant, _lamp, _computer,
			_telephone, _modem_lamps, _sitting, _drawers_and_curtains, _window, _cloth, _obstacle,
			_sockets, _hooks, _equipment]:
		var id := stage.get_method().trim_prefix("_")
		if only and id not in only.split(","):
			continue
		print("STAGE ", id)
		await stage.call()
	await close()


func _names() -> void:
	var joined := RegEx.create_from_string("[a-z][A-Z0-9]")
	for thing: Interactable in room.find_children("*", "Interactable", true, false):
		check(not joined.search(thing.title), "The player reads " + thing.title)
	for id: String in ["Battery0", "Scrap3"]:
		var title := item("Clutter/" + id).title
		check(title == id.left(-1), "The player reads " + title)


## What the player must be able to point at from where they stand or crouch.
func _sight() -> void:
	for device: String in ["Tower", "Monitor", "Lamp", "Printer"]:
		var low := device in ["Tower", "Monitor"]
		var at := Vector3(-0.62, 0.87, 0.46) if low else Vector3(-0.51, 1.62, -0.1)
		_aim("Electrics/" + device + "Outlet", at)
		_aim("Electrics/" + device + "Plug", at)
	_aim("Electrics/LampSwitch", Vector3(-0.57, 1.62, -0.27))
	_aim("Electrics/PrinterPower", Vector3(-0.54, 1.62, -0.12))
	_aim("Telephone/Receiver", Vector3(-0.49, 1.62, -0.45))
	_aim("Layout/Door/Handle", Vector3(0.85, 1.62, 1.6))


func _pendant() -> void:
	var light := room.get_node("Lighting/Ceiling") as Light3D
	check(not light.visible, "Ceiling starts off")
	var shade := room.get_node("Layout/Pendant/Shade")
	var fixture := shade.find_child("Hanging", true, false) as MeshInstance3D
	var glass := shade.find_child("Glass", true, false) as MeshInstance3D
	var bulb := glass.get_active_material(0) as ShaderMaterial
	var cloth: StandardMaterial3D
	for i in fixture.mesh.get_surface_count():
		if fixture.mesh.surface_get_material(i).resource_name == "curtain":
			cloth = fixture.get_active_material(i) as StandardMaterial3D
	check(bulb != null and cloth != null, "Missing bulb or fabric")
	if not (bulb and cloth):
		return
	check(cloth != Finish.named("curtain"), "Pendant changed the shared curtain")
	# The shade blocks the light around it, but the glass lets it out.
	check(light.shadow_caster_mask & fixture.layers and fixture.cast_shadow
			and glass.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"The lampshade does not block the light, or the bulb hides it")
	var lit := func() -> Array[bool]:
		return [bulb.get_shader_parameter("energy") > 0.0, cloth.emission_enabled]
	check(lit.call() == [false, false], "Unlit pendant emits light")
	_use("Electrics/CeilingSwitch")
	check(light.visible, "Wall rocker must light the ceiling")
	check(lit.call() == [true, true], "Pendant stayed dark: %s" % [lit.call()])
	_use("Electrics/CeilingSwitch")
	check(lit.call() == [false, false], "Pendant stayed lit: %s" % [lit.call()])
	await _swing(fixture, light)


## Dragging the lampshade leans it towards the hand, with the light. Let go, it swings and settles.
func _swing(fixture: MeshInstance3D, light: Light3D) -> void:
	var path := "Layout/Pendant/Shade/Swing/Lampshade"
	var handle := room.get_node(path + "/Handle") as OfficePendant
	var item := room.get_node(path + "/Interactable") as Interactable
	check(item.actions.size() == 1 and item.actions[0].mode == InteractionAction.Mode.MOVE,
			"The lampshade is not moved by dragging")
	var rest := [fixture.global_transform, light.global_position]
	var rose := (room.get_node("Layout/Pendant/Shade/Swing") as Node3D).global_position
	# Eyes below and to the side, grabbing the middle of the shade, then moving the hand along x.
	var eyes := rose + Vector3(0, -0.8, 0.7)
	var grabbed := (room.get_node(path) as Node3D).global_position
	var reach := eyes.distance_to(grabbed)
	handle.take(grabbed)
	for i in 30:
		var hand := grabbed + Vector3(0.006 * i, 0, 0)
		handle.follow(eyes, (hand - eyes).normalized(), reach, 1.0 / 60.0)
		await physics_frame
	var moved := light.global_position - (rest[1] as Vector3)
	check(moved.x > 0.02 and absf(moved.z) < moved.x, "The lampshade did not follow the hand: %s"
			% moved)
	check(not fixture.global_transform.is_equal_approx(rest[0]), "The shade stayed still")
	check(absf(light.global_position.distance_to(rose) - (rest[1] as Vector3).distance_to(rose))
			< 0.001, "The bulb left its cord")
	var held := handle.lean
	await ticks(10)
	check(handle.lean == held, "The lampshade swung while held")
	handle.let_go()
	var back := false
	var first := 0.0
	for i in 60:
		first = maxf(first, handle.lean.length())
		back = back or handle.lean.x < 0.0
		await physics_frame
	check(back, "The lampshade did not swing back when let go")
	await ticks(240)
	var later := 0.0
	for i in 60:
		later = maxf(later, handle.lean.length())
		await physics_frame
	check(later < first * 0.5, "The swing does not die down: %.3f then %.3f" % [first, later])
	check(first <= OfficePendant.WIDEST, "It swung too far")


func _lamp() -> void:
	var lamp := room.get_node("Lighting/Lamp") as Light3D
	var bulb := (room.get_node("DeskLamp") as DeskLamp).bulb
	check(bulb.emission_enabled, "The lit lamp has a dark bulb")
	var probe := room.get_node("Lighting/Reflections") as ReflectionProbe
	var taken := probe.position
	_use("Electrics/LampPlug")
	check(not lamp.visible, "Unplugged lamp stayed on")
	check(not bulb.emission_enabled, "The bulb glows without power")
	check(probe.position != taken, "Reflections still show the lit lamp")
	_use("Electrics/LampOutlet")
	_use("Electrics/LampPlug")
	check(not lamp.visible, "An open outlet powered a lamp")
	_use("Electrics/LampOutlet")
	check(lamp.visible, "Lamp failed to recover")


## Exercise the power transition with no QEMU process or writable guest disk.
func _computer() -> void:
	var pc := room.get_node("Computer") as DeskComputer
	_machine(pc, VirtualMachine.State.RUNNING)
	_use("Electrics/MonitorPlug")
	check(not pc.monitor_supply and pc.tower_supply, "Monitor affected tower supply")
	check(pc.machine.state == VirtualMachine.State.RUNNING, "Monitor stopped the guest")
	_use("Electrics/TowerOutlet")
	check(pc.machine.state == VirtualMachine.State.STOPPING, "Tower did not request hard off")
	_machine(pc, VirtualMachine.State.OFF)
	check(pc.tower_item.available(&"Button").is_empty(), "Disconnected tower can start")
	_use("Electrics/TowerOutlet")
	_machine(pc, VirtualMachine.State.FAILED)
	check(pc.tower_item.state.on, "A failed computer keeps its lights on")
	_use("Electrics/TowerOutlet")
	check(pc.machine.state == VirtualMachine.State.OFF, "A failure survived losing power")
	_use("Electrics/TowerOutlet")
	check(not pc.tower_item.state.on, "A failed computer came back on by itself")
	_use("Electrics/TowerOutlet")
	await _reconnect("Electrics/MonitorPlug")


func _machine(pc: DeskComputer, state: VirtualMachine.State) -> void:
	pc.machine.state = state
	pc.machine.changed.emit()


## The telephone and the modem share one line. Starts and ends with the receiver down.
func _shared_line() -> void:
	var modem := room.get_node("Computer/Modem") as Modem
	var dial := PackedStringArray(["modem", "dial"])
	modem.machine.reported.emit(dial)
	check(modem.playing, "The modem does not dial")
	_use("Telephone/Receiver")
	check(not modem.playing, "Lifting the receiver does not stop the dialling")
	modem.machine.reported.emit(dial)
	check(not modem.playing, "The modem dials on a line in use")
	_use("Telephone/Receiver")
	modem.machine.reported.emit(dial)
	modem.machine.reported.emit(PackedStringArray(["modem", "connected"]))
	check(modem.connected, "The modem does not connect")
	_use("Telephone/PhonePlug")
	check(not modem.connected, "Unplugging the phone line kept the Internet")
	modem.machine.reported.emit(dial)
	check(not modem.playing, "The modem dials without a phone line")
	_use("Telephone/PhonePlug")
	modem.machine.reported.emit(dial)
	modem.machine.reported.emit(PackedStringArray(["modem", "connected"]))
	check(modem.connected, "The modem cannot connect after the line is plugged in again")
	_use("Telephone/Receiver")
	check(not modem.connected, "Lifting the receiver does not cut off the Internet")
	_use("Telephone/Receiver")
	# The computer may have been about to say that it is online.
	modem.machine.reported.emit(PackedStringArray(["modem", "connected"]))
	modem.machine.reported.emit(PackedStringArray(["modem", "disconnected"]))
	modem.machine.reported.emit(dial)
	check(modem.playing, "The modem cannot dial again after the line was cut")
	var phone := room.get_node("Telephone")
	var waiting: DialogueScript = phone._next
	check(phone.ring(CALL) and phone.calling == null and not phone.audio.playing,
			"The telephone rings while the Internet has the line")
	modem.hang_up()
	phone.timer.timeout.emit()
	check(phone.ringing, "The caller did not try again once the line was free")
	modem.machine.reported.emit(dial)
	check(not phone.ringing and phone.timer.time_left > 0, "It rings on while the modem dials")
	phone._next = waiting
	phone.timer.start(phone.call_after)
	modem.hang_up()


func _telephone() -> void:
	_shared_line()
	var audio := room.get_node("Telephone").find_children(
			"*", "AudioStreamPlayer3D", false, false)[0] as AudioStreamPlayer3D
	_use("Telephone/Receiver")
	check(audio.playing, "No dial tone")
	await physics_frame
	for i in 12:
		_aim("Telephone/PhoneKey%d" % i, Vector3(-0.49, 1.62, -0.58))
	var tone := audio.stream
	_use("Telephone/PhoneKey0")
	check(audio.stream != tone, "Key did not replace the dial tone")
	_use("Telephone/PhonePlug")
	check(not audio.playing, "Phone still connected")
	_use("Telephone/Receiver")
	await _call(audio)
	await _reconnect("Telephone/PhonePlug")


## The lamps on the modem show its power, the call and the packets on the line, as Modem.LAMPS
## names them.
func _modem_lamps() -> void:
	var accessories := room.get_node("Electrics/Accessories") as OfficeAccessories
	var modem := accessories.modem
	var lit := func() -> Array[bool]:
		var on: Array[bool] = []
		for lamp in accessories.lamps:
			on.append(lamp.material_override == Finish.named("led_green"))
		return on
	check(accessories.lamps.size() == Modem.LAMPS.size(), "The modem has the wrong lamps")
	# Every lamp lights for a moment when the power comes on.
	await create_timer(0.8).timeout
	check(lit.call() == [true, false, false, false, false, false],
			"An idle modem lights more than PWR")
	modem.machine.reported.emit(PackedStringArray(["modem", "dial"]))
	modem.machine.reported.emit(PackedStringArray(["modem", "connected"]))
	modem.machine.received += 3
	await frames(2)
	check(lit.call() == [true, true, true, false, true, false],
			"A call that receives does not light CD, RX and OH: %s" % [lit.call()])
	modem.hang_up()
	await create_timer(0.2).timeout
	check(lit.call() == [true, false, false, false, false, false],
			"The lamps stayed lit after hanging up: %s" % [lit.call()])
	modem.machine.reported.emit(PackedStringArray(["modem", "dial"]))
	modem.machine.reported.emit(PackedStringArray(["modem", "connected"]))
	_use("Electrics/Accessories/ModemSwitch")
	check(not modem.connected, "Switching off the modem kept the Internet")
	modem.machine.reported.emit(PackedStringArray(["modem", "dial"]))
	check(not modem.playing, "The modem dials without power")
	modem.machine.sent += 3
	await frames(2)
	check(not lit.call().has(true), "A modem without power lights up")
	_use("Electrics/Accessories/ModemSwitch")
	await create_timer(0.8).timeout
	check(lit.call() == [true, false, false, false, false, false], "PWR did not return with power")


## Let an unplugged lead fall, then find it and plug it in again.
func _reconnect(path: String) -> void:
	var plug := room.get_node(path) as OfficePlug
	await ticks(125)
	check(plug.global_position.y < 0.09, "Plug did not drop " + path)
	check(plug.global_position.distance_to(plug.guide) < plug.length + 0.01, "Flex overstretched")
	_aim(path, Vector3(-0.65, 0.87, 0.58))
	_use(path)
	check(plug.global_transform.is_equal_approx(plug.socket), "Failed to reconnect " + path)


func _sitting() -> void:
	var standing := player.eyes.global_position
	act(item("Furnishings/RollingChair"))
	check(player.eyes.global_position.y < 1.2, "Failed to sit")
	player.stand()
	check(player.eyes.global_position.is_equal_approx(standing), "Failed to stand")


## The right half always stands ajar, opens wide, and stops at what stands on the sill outside.
func _window() -> void:
	var window := room.get_node("Window") as OfficeWindow
	var casement := window.casement
	check(window.find_children("*", "Interactable", true, false).size() == 1,
			"Only the casement may open")
	check(is_zero_approx(casement.fraction()) and casement.rotation_degrees.y < -5.0,
			"The window is not ajar")
	var rain := room.get_node("Sound/Rain") as AudioStreamPlayer3D
	var faint := rain.volume_db
	_aim("Window/Casement", Vector3(0.3, 1.62, -1.5))
	_use("Window/Casement")
	await ticks(100)
	check(is_equal_approx(casement.fraction(), 1.0), "The window opened to %s" % casement.fraction())
	check(rain.volume_db > faint, "The open window lets in no more rain")
	var thing := room.get_node("Corner/Mug") as LooseProp
	var home := thing.global_transform
	var top := OfficeWindow.LEDGE.end.y
	thing.global_position = Vector3(0.2, top + 0.02, -2.42)
	thing.linear_velocity = Vector3.ZERO
	await ticks(40)
	var put := thing.global_position
	check(absf(put.y - top) < 0.03, "Things do not stand on the sill outside but at %s" % put)
	look(Vector3(0.1, 1.62, -0.9), put + Vector3(0, 0.05, 0))
	var seen := actor.probe.scan(player.eyes, -player.eyes.global_basis.z, null, actor.distance,
			actor.mask)
	check(seen == thing.get_node("Interactable"), "The sill is out of reach: %s" % actor.probe.reason)
	for way: Vector3 in [Vector3.FORWARD, Vector3.LEFT, Vector3.RIGHT]:
		thing.linear_velocity = (way + Vector3.UP) * 2.0
		await ticks(60)
		check(thing.global_position.y > top - 0.05, "It fell into the street going " + str(way))
	thing.global_position = Vector3(0.3, top + 0.02, -2.4)
	thing.linear_velocity = Vector3.ZERO
	await ticks(20)
	_use("Window/Casement")
	await ticks(100)
	check(casement.fraction() > 0.1 and casement.item.state.on, "The window closed through a mug")
	thing.global_transform = home
	thing.linear_velocity = Vector3.ZERO
	await ticks(5)
	_use("Window/Casement")
	await ticks(100)
	check(is_zero_approx(casement.fraction()), "The window cannot be pulled to")


## The curtains are cloth: they hang still, keep their length and folds, cover the window, and give
## way to people.
func _cloth() -> void:
	var left := room.get_node("Curtains/LeftCloth") as OfficeCurtain
	var right := room.get_node("Curtains/RightCloth") as OfficeCurtain
	var hem := OfficeCurtain.ROWS
	var last := OfficeCurtain.PLEATS
	# An earlier stage may have just drawn them.
	await ticks(240)
	check(left.resting() and right.resting(), "The curtains stir, with %s beside them" % [
			left.beside() + right.beside()])
	# A loaded save finds them hanging, instead of drawing them while the player looks on.
	var pull := item("Curtains/RightCurtain")
	for open: bool in [false, true]:
		pull.state.on = open
		pull.restored.emit()
		var hung := _strands()
		await ticks(5)
		check(hung == _strands() and right.resting(), "The curtains flutter after loading a save")
	for way: String in ["shut", "open"]:
		var turns := await _turns_while_drawn()
		check(turns <= 2, "The folds flutter %d times while drawn %s" % [turns, way])
	_use("Curtains/RightCurtain")
	for i in 60:
		await ticks(5)
		_folds_apart(left)
		_folds_apart(right)
	await ticks(120)
	var still := _strands()
	await ticks(1)
	var creep := 0.0
	for i in still.size():
		creep = maxf(creep, still[i].distance_to(_strands()[i]))
	check(left.resting() and right.resting(), "The drawn curtains still move %s m a tick" % creep)
	for row in hem + 1:
		var gap := right.strand(last, row).x - left.strand(last, row).x
		check(gap < 0.05, "The curtains leave %s open" % gap)
	var bottom := OfficeCurtain.TOP - OfficeCurtain.DROP
	check(absf(right.strand(4, hem).y - bottom) < 0.01, "The hem is at %s" % right.strand(4, hem))
	_use("Curtains/RightCurtain")
	await ticks(300)
	check(right.strand(last, hem).x > 0.4, "The curtain stays shut")
	var before := right.strand(4, 6)
	var stood := player.global_position
	player.global_position = Vector3(before.x, 0, -1.78)
	await ticks(30)
	_folds_apart(right)
	var moved := before.distance_to(right.strand(4, 6))
	check(moved > 0.015, "The curtain does not give way: %s" % moved)
	player.global_position = stood
	await ticks(300)
	check(right.resting(), "The curtain keeps moving after a touch")
	check(before.distance_to(right.strand(4, 6)) < 0.02, "The curtain hangs askew after a touch")


## Heavy cloth swings as a whole. Single folds that go to and fro while it is drawn look like
## paper in the wind. Returns the most times that any strand turned back.
func _turns_while_drawn() -> int:
	var before := _strands()
	var ways := PackedFloat32Array()
	var turns := PackedInt32Array()
	ways.resize(before.size())
	turns.resize(before.size())
	_use("Curtains/RightCurtain")
	for tick in 300:
		await ticks(1)
		var now := _strands()
		for i in now.size():
			var way := now[i].x - before[i].x
			if absf(way) < 0.0003:
				continue
			if way * ways[i] < 0.0:
				turns[i] += 1
			ways[i] = way
		before = now
	var most := 0
	for count in turns:
		most = maxi(most, count)
	return most


func _strands() -> PackedVector3Array:
	var found := PackedVector3Array()
	for id: String in ["LeftCloth", "RightCloth"]:
		var cloth := room.get_node("Curtains/" + id) as OfficeCurtain
		for row in OfficeCurtain.ROWS + 1:
			for i in OfficeCurtain.STRANDS:
				found.append(cloth.strand(i, row))
	return found


func _folds_apart(cloth: OfficeCurtain) -> void:
	for row in OfficeCurtain.ROWS + 1:
		for i in OfficeCurtain.PLEATS:
			var gap := cloth.side * (cloth.strand(i, row).x - cloth.strand(i + 1, row).x)
			check(gap > OfficeCurtain.APART * 0.8 and gap < OfficeCurtain.CLOTH / OfficeCurtain.PLEATS,
					"Fold %d of %s is %s wide in row %d" % [i, cloth.name, gap, row])


func _drawers_and_curtains() -> void:
	var dusk := room.get_node("Lighting/Dusk") as Light3D
	var energy := dusk.light_energy
	var notes := room.get_node("Furnishings/DrawerNotes") as LooseProp
	var start := notes.position
	_use("Curtains/LeftCurtain")
	for id: String in ["PrinterPlug", "LampPlug"]:
		_use("Electrics/" + id)
	await _drawers(true)
	check(dusk.light_energy < energy * 0.25, "Closed curtains still admit full light")
	check(notes.position.x > start.x + 0.36, "Drawer left contents at %s" % notes.position)
	for id: String in ["PrinterPlug", "LampPlug"]:
		_aim("Electrics/" + id, Vector3(-0.52, 1.62, 0.41))
		_use("Electrics/" + id)
	_use("Curtains/RightCurtain")
	await _drawers(false)
	check(is_equal_approx(dusk.light_energy, energy), "Curtains failed to reopen")
	check(notes.position.distance_to(start) < 0.06, "Notes escaped at %s" % notes.position)


## Use every drawer of the desk and the cabinet, and check where they all stop.
func _drawers(out: bool) -> void:
	for prefix: String in ["DeskDrawer", "FileDrawer"]:
		for i in 3:
			_use("Furnishings/" + prefix + str(i))
	await ticks(125)
	for tray: OfficeDrawer in room.find_children("*", "OfficeDrawer", true, false):
		var named := String(tray.name).begins_with("DeskDrawer") or \
				String(tray.name).begins_with("FileDrawer")
		var reach := tray.extension if out and named else 0.0
		check(absf(tray.position.x - tray.closed.x - reach) < 0.0001,
				"%s stopped at %s" % [tray.name, tray.position])


func _obstacle() -> void:
	var obstacle := LayoutBlock.new()
	obstacle.position = Vector3(-0.55, 0.5, -0.58)
	obstacle.size = Vector3(0.1, 0.2, 0.1)
	room.add_child(obstacle)
	_use("Furnishings/DeskDrawer0")
	await ticks(60)
	var blocked := room.get_node("Furnishings/DeskDrawer0") as OfficeDrawer
	check(blocked.position.x > -0.7 and blocked.position.x < -0.6,
			"Obstruction failed at %s" % blocked.position)
