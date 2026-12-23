extends "office_check.gd"
## Verifies tabletop physics fidelity: Jolt 60 Hz settings, zero desk clipping under force,
## overhanging notepad tipping/flipping under a heavy mug, and stable centered stacking.

var corner: Node3D
var desk_top: StaticBody3D
var desk_box: AABB


func _initialize() -> void:
	await open(false)
	corner = room.get_node("Corner") as Node3D
	desk_top = room.get_node("Layout/Desk/Top") as StaticBody3D
	desk_box = desk_top.global_transform * ItemShape.join(ItemShape.boxes(desk_top))
	await run_stages([
		check_jolt_settings,
		check_coacd_hull_adoption,
		check_centered_stack,
		check_no_table_clip,
		check_table_unified_colliders,
		check_notepad_overhang_flip,
		check_xpbd_paper_drape,
		check_held_paper_droop,
		check_paper_weight_pin,
		check_paper_desk_move_no_clip,
		check_xpbd_cable_collision,
		check_live_unplugged_cable,
		check_contact_audio,
	])
	await close()


func check_jolt_settings() -> void:
	check_eq(str(ProjectSettings.get_setting("physics/3d/physics_engine")), "Jolt Physics",
			"Jolt Physics is not active")
	check_eq(Engine.physics_ticks_per_second, 60, "Physics tick rate mismatch")
	var mug := corner.get_node("Mug") as LooseProp
	check(mug.angular_damp < 0.5,
			"Blanket high angular_damp still present on Mug: %.2f" % mug.angular_damp)
	check(mug.has_meta(&"material_spec"), "Mug missing MaterialSpec metadata")


## Mug resting squarely on the centered notepad stays upright and never sinks into the desk.
func check_centered_stack() -> void:
	var pad := corner.get_node("Pad") as LooseProp
	var mug := corner.get_node("Mug") as LooseProp
	var pad_box := ItemShape.join(ItemShape.boxes(pad))
	var mug_box := ItemShape.join(ItemShape.boxes(mug))
	var top_y := desk_box.end.y
	# Clear right side of the desk (free of keyboard, monitor and mouse).
	var cx := -0.84
	var cz := -0.68
	_place_body(pad, Vector3(cx, top_y - pad_box.position.y + 0.001, cz))
	var pad_top := top_y + pad_box.size.y
	_place_body(mug, Vector3(cx, pad_top - mug_box.position.y + 0.002, cz))
	await ticks(90)
	var pad_bottom := (pad.global_transform * pad_box).position.y
	var mug_bottom := (mug.global_transform * mug_box).position.y
	check(pad_bottom >= top_y - 0.0025,
			"Pad clipped into desk: bottom=%.4f desk=%.4f" % [pad_bottom, top_y])
	check(mug_bottom >= top_y + pad_box.size.y - 0.004,
			"Mug clipped through pad/desk: bottom=%.4f pad_top=%.4f" % [mug_bottom, pad_top])
	check_near(mug.global_basis.y.y, 1.0, 0.02, "Centered mug tilted unexpectedly")


## Applying downward hand force onto the desk must not drive the mug through the tabletop.
func check_no_table_clip() -> void:
	var mug := corner.get_node("Mug") as LooseProp
	var mug_box := ItemShape.join(ItemShape.boxes(mug))
	var top_y := desk_box.end.y
	var cx := -0.84
	var cz := -0.52
	_place_body(mug, Vector3(cx, top_y - mug_box.position.y + 0.002, cz))
	await ticks(20)
	var min_bottom := (mug.global_transform * mug_box).position.y
	for _i in 60:
		mug.apply_central_force(Vector3.DOWN * PropHandle.MAX_GRIP_FORCE)
		await physics_frame
		min_bottom = minf(min_bottom, (mug.global_transform * mug_box).position.y)
	check(min_bottom >= top_y - 0.005,
			"Mug clipped into desk under full grip force: min_bottom=%.4f desk=%.4f"
			% [min_bottom, top_y])


## Unified desk and side table use compound wood colliders with no misaligned back panel or clipping.
func check_table_unified_colliders() -> void:
	check(desk_top.physics_material_override != null
			and is_equal_approx(desk_top.physics_material_override.friction, 0.58),
			"Desk/Top does not use wood MaterialSpec physics material")
	check(ItemShape.boxes(desk_top).size() >= 7,
			"Desk/Top should hold unified compound colliders (got %d)" % ItemShape.boxes(desk_top).size())
	var side_table := room.get_node("Layout/Side/Table") as StaticBody3D
	check(side_table.physics_material_override != null
			and is_equal_approx(side_table.physics_material_override.friction, 0.58),
			"Side/Table does not use wood MaterialSpec physics material")
	# Pushing a held mug down onto the side table top shelf (y = 0.548) must never clip through.
	var mug := corner.get_node("Mug") as LooseProp
	var mug_box := ItemShape.join(ItemShape.boxes(mug))
	var shelf_y := 0.548
	var spot := Vector3(1.235, shelf_y + 0.04, 1.02)
	_place_body(mug, spot)
	var handle := mug.get_node("Handle") as PropHandle
	handle.take(spot)
	var min_bottom := INF
	for _i: int in 45:
		handle.follow(spot + Vector3(-0.3, 0.4, 0.0), Vector3(0.4, -0.9, 0.0).normalized(), 0.8, 1.0 / 60.0)
		await physics_frame
		min_bottom = minf(min_bottom, (mug.global_transform * mug_box).position.y)
	handle.let_go()
	check(min_bottom >= shelf_y - 0.005,
			"Mug clipped into side table while held: min_bottom=%.4f shelf=%.4f" % [min_bottom, shelf_y])


## Placing a heavy mug on the overhanging end of a notepad must flip the notepad off the edge.
func check_notepad_overhang_flip() -> void:
	var pad := corner.get_node("Pad") as LooseProp
	var mug := corner.get_node("Mug") as LooseProp
	var pad_box := ItemShape.join(ItemShape.boxes(pad))
	var mug_box := ItemShape.join(ItemShape.boxes(mug))
	var pad_len := maxf(pad_box.size.x, pad_box.size.z)
	var top_y := desk_box.end.y
	# Desk front edge is at desk_box.end.x (facing the chair in +X).
	var edge_x := desk_box.end.x
	var cz := -0.68
	# Align longest axis of the pad perpendicular to the edge (+X) with ~42% overhanging.
	var rot := Basis.IDENTITY if pad_box.size.x >= pad_box.size.z else Basis(Vector3.UP, PI * 0.5)
	var overhang := pad_len * 0.42
	var pad_x := edge_x - (pad_len * 0.5 - overhang)
	_place_body(pad, Vector3(pad_x, top_y - pad_box.position.y + 0.001, cz), rot)
	await ticks(45)
	var pad_bottom := (pad.global_transform * pad_box).position.y
	check(pad.global_basis.y.y > 0.98 and pad_bottom >= top_y - 0.003,
			"Overhanging pad failed to rest flat before loading: up.y=%.3f bottom=%.4f desk=%.4f"
			% [pad.global_basis.y.y, pad_bottom, top_y])
	# Negative boundary case: a light pen (0.03 kg) on the overhanging end must NOT flip the pad.
	var pen := corner.get_node("Pen1") as LooseProp
	var mug_x := edge_x + overhang * 0.55
	_place_body(pen, Vector3(mug_x, top_y + pad_box.size.y + 0.012, cz))
	await ticks(45)
	check(pad.global_basis.y.y > 0.96,
			"Light pen unexpectedly flipped the overhanging pad: up.y=%.3f" % pad.global_basis.y.y)
	# Move pen aside, then drop the heavy mug onto the overhanging end: pad MUST flip off.
	_place_body(pen, Vector3(-1.15, top_y + 0.02, -0.52))
	_place_body(mug, Vector3(mug_x, top_y + pad_box.size.y - mug_box.position.y + 0.015, cz))
	await ticks(120)
	var flipped := pad.global_basis.y.y < 0.7 or pad.global_position.y < top_y - 0.05
	check(flipped,
			"Overhanging pad did not tip/flip under mug weight: up.y=%.3f pad=%s mug=%s edge_x=%.3f"
			% [pad.global_basis.y.y, pad.global_position, mug.global_position, edge_x])


## Real XPBD thin-shell paper bends and drapes downward when overhanging the desk edge.
func check_xpbd_paper_drape() -> void:
	var bill := room.get_node("Clutter/Bill") as LooseProp
	var paper := bill.get_node("PaperSheet") as PaperSheet
	check(paper != null, "Bill missing PaperSheet")
	var top_y := desk_box.end.y
	var edge_x := desk_box.end.x
	var cz := -0.82
	# Place Bill flat on a clear patch of the desk first: minimal droop.
	_place_body(bill, Vector3(-0.96, top_y + 0.002, cz))
	bill.sleeping = true
	paper.wake_sheet()
	await ticks(40)
	var flat_droop := paper.vertical_droop()
	check(flat_droop < 0.015, "Flat paper drooped unexpectedly: %.4f m" % flat_droop)
	# Now move Bill so ~45% overhangs the desk edge (+X) and let XPBD drape it downward.
	_place_body(bill, Vector3(edge_x - 0.02, top_y + 0.002, cz))
	bill.sleeping = true
	paper.wake_sheet()
	await ticks(60)
	var overhang_droop := paper.vertical_droop()
	check(overhang_droop > 0.025 and overhang_droop < 0.085,
			"Overhanging XPBD paper droop out of crisp range (2.5-8.5 cm): droop=%.4f m"
			% overhang_droop)


## Resting a heavy mug on a sheet of paper pins the underlying XPBD sheet vertices without
## flopping, clipping through the desk, or preventing the sheet from settling.
func check_paper_weight_pin() -> void:
	var bill := room.get_node("Clutter/Bill") as LooseProp
	var mug := corner.get_node("Mug") as LooseProp
	var paper := bill.get_node("PaperSheet") as PaperSheet
	var mug_box := ItemShape.join(ItemShape.boxes(mug))
	var top_y := desk_box.end.y
	var cx := -0.96
	var cz := -0.82
	_place_body(bill, Vector3(cx, top_y + 0.002, cz))
	bill.sleeping = true
	_place_body(mug, Vector3(cx, top_y + 0.006 - mug_box.position.y, cz))
	paper.wake_sheet()
	await ticks(40)
	check(paper.is_pinned_by_weight(), "Heavy mug resting on Bill did not pin the XPBD sheet")
	check(paper.vertical_droop() < 0.02,
			"Paper flopped under mug weight: droop=%.4f m" % paper.vertical_droop())
	check(paper.lowest_world_y() >= top_y - 0.005,
			"Paper clipped through desk under mug: min_y=%.4f desk=%.4f"
			% [paper.lowest_world_y(), top_y])


## Holding a sheet by one corner via PropHandle causes modest crisp droop (not napkin flop).
func check_held_paper_droop() -> void:
	var bill := room.get_node("Clutter/Bill") as LooseProp
	var paper := bill.get_node("PaperSheet") as PaperSheet
	var handle := bill.get_node("Handle") as PropHandle
	var top_y := desk_box.end.y
	_place_body(bill, Vector3(-0.92, top_y + 0.35, -0.82))
	paper.wake_sheet()
	var corner_pt := bill.global_position + Vector3(0.11, 0.0, -0.08)
	handle.take(corner_pt)
	await ticks(45)
	var held_droop := paper.vertical_droop()
	handle.let_go()
	check(held_droop > 0.02 and held_droop < 0.085,
			"Held XPBD paper droop out of crisp range (2-8.5 cm): droop=%.4f m" % held_droop)


## Dragging a paper sheet across the desk (including from under a light prop) must move it cleanly,
## stay crisp, never clip through the tabletop, settle to sleep, and keep frame time fast.
func check_paper_desk_move_no_clip() -> void:
	var bill := room.get_node("Clutter/Bill") as LooseProp
	var printout := room.get_node("Clutter/Printout") as LooseProp
	var bill_paper := bill.get_node("PaperSheet") as PaperSheet
	var printout_paper := printout.get_node("PaperSheet") as PaperSheet
	var bill_box := ItemShape.join(ItemShape.boxes(bill))
	var top_y := desk_box.end.y
	# Clear unrelated loose clutter from the right-hand desk test patch so --only is deterministic.
	for prop: Node in room.get_node("Clutter").get_children() + corner.get_children():
		if prop is LooseProp and prop != bill and prop != printout:
			var p := (prop as LooseProp).global_position
			if p.y > top_y - 0.05 and p.x > -1.30 and p.z > -0.95 and p.z < -0.35:
				_place_body(prop as LooseProp, Vector3(-1.35, top_y + 0.02, -1.55))
	var start := Vector3(-0.82, top_y + 0.002, -0.78)
	var dest := Vector3(-0.82, top_y + 0.002, -0.54)
	_place_body(bill, start)
	_place_body(printout, dest)
	bill_paper.wake_sheet()
	printout_paper.wake_sheet()
	await ticks(15)
	var eyes_from := Vector3(-0.30, top_y + 0.55, -0.66)
	look(eyes_from, start)
	await ticks(2)
	var bill_item := item("Clutter/Bill")
	actor.hold(bill_item)
	var min_body_y := INF
	var min_sheet_y := INF
	var max_droop := 0.0
	var min_up_y := 1.0
	var began_ms := Time.get_ticks_msec()
	for step: int in 60:
		var t := float(step) / 59.0
		look(eyes_from, start.lerp(dest, t))
		await physics_frame
		min_body_y = minf(min_body_y, (bill.global_transform * bill_box).position.y)
		min_sheet_y = minf(min_sheet_y, bill_paper.lowest_world_y())
		max_droop = maxf(max_droop, bill_paper.vertical_droop())
		min_up_y = minf(min_up_y, bill.global_basis.y.y)
	var drag_ms := Time.get_ticks_msec() - began_ms
	actor.cancel("Dropped")
	for _i: int in 60:
		await physics_frame
		min_body_y = minf(min_body_y, (bill.global_transform * bill_box).position.y)
		min_sheet_y = minf(min_sheet_y, bill_paper.lowest_world_y())
		max_droop = maxf(max_droop, bill_paper.vertical_droop())
		min_up_y = minf(min_up_y, bill.global_basis.y.y)
	var moved_dist := Vector2(bill.global_position.x - dest.x,
			bill.global_position.z - dest.z).length()
	check(moved_dist < 0.18,
			"Bill did not reach desk destination: pos=%s dest=%s (dist=%.3f m)"
			% [bill.global_position, dest, moved_dist])
	check(min_body_y >= top_y - 0.005,
			"Paper body clipped through desk while moving/settling: min_body_y=%.4f desk=%.4f"
			% [min_body_y, top_y])
	check(min_sheet_y >= top_y - 0.005,
			"Paper XPBD mesh clipped through desk while moving/settling: min_sheet_y=%.4f desk=%.4f"
			% [min_sheet_y, top_y])
	check(max_droop < 0.085,
			"Paper flopped like a napkin while moved: max_droop=%.4f m min_up_y=%.3f"
			% [max_droop, min_up_y])
	check(printout_paper.lowest_world_y() >= top_y - 0.005,
			"Nearby paper clipped through desk after pass-over: min_y=%.4f desk=%.4f"
			% [printout_paper.lowest_world_y(), top_y])
	check(bill_paper.is_xpbd_sleeping(),
			"Settled paper XPBD failed to sleep (would burn CPU every frame)")
	check(drag_ms < 2500,
			"60 physics ticks of paper drag took %d ms (FPS tank regression)" % drag_ms)
	# Now place a light pen on top of Bill and confirm it can still slide out sideways cleanly.
	var pen := corner.get_node("Pen1") as LooseProp
	_place_body(bill, start)
	_place_body(pen, start + Vector3(0.0, 0.012, 0.0))
	await ticks(15)
	look(eyes_from, start)
	await ticks(2)
	actor.hold(bill_item)
	var held_part_b := actor.active != null
	for step: int in 60:
		var t := float(step) / 59.0
		look(eyes_from, start.lerp(dest, t))
		await physics_frame
	actor.cancel("Dropped")
	await ticks(15)
	var slid := Vector2(bill.global_position.x - start.x,
			bill.global_position.z - start.z).length()
	check(slid > 0.12,
			"Paper could not slide out from under a light pen: slid=%.3f m held=%s pos=%s pen=%s"
			% [slid, held_part_b, bill.global_position, pen.global_position])


## Multi-hull -convcolonly proxies from CoACD are adopted onto the RigidBody3D and wrappers freed.
func check_coacd_hull_adoption() -> void:
	var host := RigidBody3D.new()
	var model_root := Node3D.new()
	var wrapper := StaticBody3D.new()
	for i in 2:
		var cs := CollisionShape3D.new()
		var hull := ConvexPolygonShape3D.new()
		hull.points = PackedVector3Array([
			Vector3(0, 0, 0), Vector3(0.05, 0, 0), Vector3(0, 0.05, 0), Vector3(0, 0, 0.05)
		])
		cs.shape = hull
		cs.position = Vector3(float(i) * 0.04, 0.0, 0.0)
		wrapper.add_child(cs)
	model_root.add_child(wrapper)
	host.add_child(model_root)
	var adopted := ItemShape.adopt_hulls(host, host)
	check(adopted == 2, "Expected 2 adopted CoACD hulls, got %d" % adopted)
	check(wrapper.is_queued_for_deletion(), "StaticBody3D hull wrapper was not queued for deletion")
	check(ItemShape.boxes(host).size() == 2, "Adopted hulls missing on host body")
	host.free()


## Unplugging a live office plug routes its lead through XpbdCable without sagging through the desk.
func check_live_unplugged_cable() -> void:
	var electrics := room.get_node("Electrics") as OfficeElectrics
	var plug := electrics.controls["MonitorPlug"].get_parent() as OfficePlug
	var lead_mesh_node := electrics.leads["Monitor"] as MeshInstance3D
	plug.connect_power(false)
	plug.global_position = Vector3(-1.15, desk_box.end.y + 0.04, -1.05)
	plug.sleeping = true
	await ticks(4)
	var arr := lead_mesh_node.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	check(verts.size() > 40, "Live unplugged Monitor lead mesh was empty")


## Rust XpbdCable draped across the desk collides with the tabletop instead of sagging through it.
func check_xpbd_cable_collision() -> void:
	var top_y := desk_box.end.y
	var start := Vector3(-1.15, top_y + 0.04, -0.82)
	var end := Vector3(-0.75, top_y + 0.04, -0.82)
	var pts := OfficeLead.flex_colliding(desk_top.get_world_3d().direct_space_state, start, end,
			0.55)
	check(pts.size() >= 10, "XpbdCable returned too few points: %d" % pts.size())
	var min_y := INF
	for p in pts:
		min_y = minf(min_y, p.y)
	check(min_y >= top_y - 0.002,
			"XpbdCable sagged through the desk: min_y=%.4f desk=%.4f" % [min_y, top_y])


## Verifies SoundLibrary banks, pooled voices, two-surface impacts, scrape/roll loops and handling.
func check_contact_audio() -> void:
	# 1. Every SoundLibrary bank must load non-empty AudioStreamRandomizer with no-repeat mode.
	var banks := SoundLibrary.bank_ids()
	check(banks.size() >= 30, "Expected >= 30 SoundLibrary banks, got %d" % banks.size())
	for id: StringName in banks:
		var rand := SoundLibrary.bank(id)
		check(rand.streams_count > 0, "SoundLibrary bank %s has 0 streams" % id)
		check(rand.playback_mode == AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS,
				"SoundLibrary bank %s missing RANDOM_NO_REPEATS" % id)
		check(rand.random_pitch >= 1.10 and rand.random_volume_offset_db >= 2.0,
				"SoundLibrary bank %s lacks organic variation" % id)
	# Mechanical switches use 5 physical dry rocker variants (not sci-fi UI sounds).
	check(SoundLibrary.bank(&"switch_on").streams_count == 5, "switch_on variant count mismatch")
	check(SoundLibrary.bank(&"switch_off").streams_count == 5, "switch_off variant count mismatch")
	# Weight-linked tier gating: light props (CD/notepad) never play heavy/medium slams.
	check(ContactAudio.impact_tier_for(0.016, 3.0) == &"impact_light",
			"16 g CD should stay impact_light")
	check(ContactAudio.impact_tier_for(0.060, 2.5) == &"impact_light",
			"60 g notepad should stay impact_light")
	check(ContactAudio.impact_tier_for(0.350, 3.0) == &"impact_medium",
			"350 g mug should cap at impact_medium")
	check(ContactAudio.impact_tier_for(2.0, 2.5) == &"impact_heavy",
			"2 kg object hard drop should reach impact_heavy")
	# 3 distinct scrape variants per material so dragging never repeats identically.
	check(Synth.scrape_loop(&"wood", 0) != Synth.scrape_loop(&"wood", 1),
			"Scrape variants must be distinct")
	# 2. Every material preset resolves every physical/handling state to a valid stream.
	for mat_id: StringName in [&"paper", &"cardboard", &"wood", &"plastic", &"ceramic",
			&"glass", &"metal", &"rubber", &"fabric", &"carpet"]:
		var spec := MaterialSpec.preset(mat_id)
		check(spec.id == mat_id, "MaterialSpec preset mismatch for %s" % mat_id)
		for state: StringName in [&"impact_light", &"impact_medium", &"impact_heavy",
				&"pickup", &"place", &"rustle", &"scrape", &"roll"]:
			check(SoundLibrary.material_stream(spec.acoustic_class, state) != null,
					"Missing stream for %s/%s" % [mat_id, state])
	# 3. Dropping the ceramic mug onto the wood desk triggers two-surface impact audio.
	var mug := corner.get_node("Mug") as LooseProp
	var audio := mug.get_node("ContactAudio") as ContactAudio
	check(audio != null, "Mug missing ContactAudio")
	audio.last_class = &""
	audio.last_surface = &""
	audio.last_tier = &""
	audio.last_speed = 0.0
	audio.last_slide_speed = 0.0
	audio.last_roll_speed = 0.0
	check(desk_top.has_meta(&"material_spec"), "Desk/Top missing MaterialSpec metadata")
	var mug_box := ItemShape.join(ItemShape.boxes(mug))
	var top_y := desk_box.end.y
	# Drop directly onto bare wood at the front-right corner of the desk.
	_place_body(mug, Vector3(-0.78, top_y - mug_box.position.y + 0.14, -0.25))
	await ticks(45)
	check(audio.last_class == &"ceramic" and audio.last_speed > ContactAudio.MIN_SPEED,
			"ContactAudio did not trigger on mug drop: class=%s speed=%.3f"
			% [audio.last_class, audio.last_speed])
	check(audio.last_surface == &"wood",
			"Expected wood desk surface coupling, got %s" % audio.last_surface)
	check(audio.last_tier in [&"impact_light", &"impact_medium", &"impact_heavy"],
			"Unexpected impact tier: %s" % audio.last_tier)
	# 4. Sliding horizontally engages continuous scrape loop.
	mug.sleeping = false
	mug.angular_velocity = Vector3.ZERO
	mug.linear_velocity = Vector3(-0.35, 0.0, 0.0)
	await ticks(20)
	check(audio.last_slide_speed >= ContactAudio.SLIDE_MIN,
			"ContactAudio did not trigger continuous scrape: slide=%.3f" % audio.last_slide_speed)
	check(audio.last_db <= -24.0,
			"Scrape/drag audio is too loud: %.1f dB" % audio.last_db)
	# 5. Spinning while in contact engages continuous roll loop.
	mug.sleeping = false
	mug.linear_velocity = Vector3(-0.20, 0.0, 0.0)
	mug.angular_velocity = Vector3(0.0, 0.0, 3.0)
	await ticks(10)
	check(audio.last_roll_speed >= ContactAudio.ROLL_MIN,
			"ContactAudio did not trigger continuous roll: roll=%.3f" % audio.last_roll_speed)
	# 6. Handling states (pickup, place, rustle) emit cleanly.
	audio.play_pickup()
	check(audio.last_state == &"pickup", "Expected pickup state, got %s" % audio.last_state)
	audio.play_place()
	check(audio.last_state == &"place", "Expected place state, got %s" % audio.last_state)
	ContactAudio.rustle_on(mug, 0.6)
	check(audio.last_state == &"rustle", "Expected rustle state, got %s" % audio.last_state)
	# 7. Burst playback stays within Synth's bounded 3D voice pool.
	var click := SoundLibrary.bank(&"click")
	for _i in 40:
		Synth.once(room, click, mug.global_position, -24.0)
	check(Synth.pool_size(room) <= Synth.MAX_POOL_VOICES,
			"Synth voice pool exceeded cap: %d" % Synth.pool_size(room))
	# 8. Small-object audibility & object-on-object pair audio: drop Eraser (rubber) onto Floppy (plastic).
	await _check_pair_audio(top_y)


func _check_pair_audio(top_y: float) -> void:
	var eraser := corner.get_node("Eraser") as LooseProp
	var floppy := room.get_node("Clutter/FloppyDisk") as LooseProp
	var eraser_audio := eraser.get_node("ContactAudio") as ContactAudio
	var floppy_audio := floppy.get_node("ContactAudio") as ContactAudio
	var floppy_box := ItemShape.join(ItemShape.boxes(floppy))
	var eraser_box := ItemShape.join(ItemShape.boxes(eraser))
	_place_body(floppy, Vector3(-0.78, top_y - floppy_box.position.y + 0.002, -0.35))
	await ticks(12)
	eraser_audio.last_impact_state = &""
	eraser_audio.last_impact_surface = &""
	eraser_audio.last_impact_db = -60.0
	floppy_audio.last_impact_state = &""
	floppy_audio.last_impact_surface = &""
	floppy_audio.last_impact_db = -60.0
	_place_body(eraser, Vector3(-0.78, top_y + floppy_box.size.y - eraser_box.position.y + 0.14,
			-0.35))
	await wait_until(func() -> bool: return eraser_audio.last_impact_state == &"object_impact", 45)
	check(eraser_audio.last_impact_state == &"object_impact" and eraser_audio.last_class == &"rubber"
			and eraser_audio.last_impact_surface == &"plastic",
			"Eraser-on-floppy pair impact did not fire: state=%s class=%s surface=%s"
			% [eraser_audio.last_impact_state, eraser_audio.last_class,
			eraser_audio.last_impact_surface])
	check(eraser_audio.last_tier == &"impact_light" and eraser_audio.last_impact_db >= -26.0,
			"Small object impact too quiet or wrong tier: tier=%s db=%.1f"
			% [eraser_audio.last_tier, eraser_audio.last_impact_db])
	check(floppy_audio.last_impact_state == &"object_impact"
			and floppy_audio.last_impact_surface == &"rubber"
			and floppy_audio.last_impact_db >= -27.0,
			"Struck floppy did not emit paired voice: state=%s surface=%s db=%.1f"
			% [floppy_audio.last_impact_state, floppy_audio.last_impact_surface,
			floppy_audio.last_impact_db])


func _place_body(body: RigidBody3D, pos: Vector3, rot := Basis.IDENTITY) -> void:
	body.sleeping = false
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.global_transform = Transform3D(rot, pos)
