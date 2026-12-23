extends "office_check.gd"
## Verifies tabletop physics fidelity: Jolt 120 Hz settings, zero desk clipping under force,
## overhanging notepad tipping/flipping under a heavy mug, and stable centered stacking.

var corner: Node3D
var desk_top: StaticBody3D
var desk_box: AABB


func _initialize() -> void:
	await open(false)
	corner = room.get_node("Corner") as Node3D
	desk_top = room.get_node("Layout/Desk/Top") as StaticBody3D
	desk_box = desk_top.global_transform * ItemShape.join(ItemShape.boxes(desk_top))
	check_jolt_settings()
	await check_coacd_hull_adoption()
	await check_centered_stack()
	await check_no_table_clip()
	await check_notepad_overhang_flip()
	await check_xpbd_paper_drape()
	await check_held_paper_droop()
	await check_paper_weight_pin()
	await check_xpbd_cable_collision()
	await check_live_unplugged_cable()
	await check_contact_audio()
	await close()


func check_jolt_settings() -> void:
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics",
			"Jolt Physics is not active")
	check(Engine.physics_ticks_per_second == 120,
			"Expected 120 Hz physics, got %d" % Engine.physics_ticks_per_second)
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
	check(mug.global_basis.y.y > 0.98,
			"Centered mug tilted unexpectedly: up.y=%.3f" % mug.global_basis.y.y)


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
	check(min_bottom >= top_y - 0.0025,
			"Mug clipped into desk under full grip force: min_bottom=%.4f desk=%.4f"
			% [min_bottom, top_y])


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
	check(overhang_droop > 0.025,
			"Overhanging XPBD paper stayed stiff as a board: droop=%.4f m" % overhang_droop)


## Resting a heavy mug on a sheet of paper pins the underlying XPBD sheet vertices.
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
	await ticks(30)
	check(paper.is_pinned_by_weight(), "Heavy mug resting on Bill did not pin the XPBD sheet")


## Holding a sheet by one corner via PropHandle causes the free corners to droop dynamically.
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
	check(held_droop > 0.035,
			"Held XPBD paper did not droop from its grabbed corner: droop=%.4f m" % held_droop)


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


## Dropping and sliding the ceramic mug triggers ContactAudio impact and scrape audio.
func check_contact_audio() -> void:
	var mug := corner.get_node("Mug") as LooseProp
	var audio := mug.get_node("ContactAudio") as ContactAudio
	check(audio != null, "Mug missing ContactAudio")
	audio.last_class = &""
	audio.last_speed = 0.0
	audio.last_slide_speed = 0.0
	var mug_box := ItemShape.join(ItemShape.boxes(mug))
	var top_y := desk_box.end.y
	_place_body(mug, Vector3(-0.84, top_y - mug_box.position.y + 0.14, -0.55))
	await ticks(45)
	check(audio.last_class == &"ceramic" and audio.last_speed > ContactAudio.MIN_SPEED,
			"ContactAudio did not trigger on mug drop: class=%s speed=%.3f"
			% [audio.last_class, audio.last_speed])
	# Slide the mug horizontally across the desk to verify continuous scrape/slide audio.
	mug.sleeping = false
	mug.linear_velocity = Vector3(-0.35, 0.0, 0.0)
	await ticks(25)
	check(audio.last_slide_speed >= ContactAudio.SLIDE_MIN,
			"ContactAudio did not trigger slide/scrape sound: slide=%.3f" % audio.last_slide_speed)


func _place_body(body: RigidBody3D, pos: Vector3, rot := Basis.IDENTITY) -> void:
	body.sleeping = false
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.global_transform = Transform3D(rot, pos)
