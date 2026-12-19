extends "res://tests/interaction/room.gd"

const Station := preload("station.gd")
var stations := {}
var archive: Interactable
signal authorized(entity: String, cause: int)
var scope := preload("res://core/sim_scope.gd").new()
var saves := preload("res://core/save_store.gd").new("atrium_test"
		if "--vm-test" in OS.get_cmdline_user_args() else "atrium", true)
var worker := Thread.new()
var saving := false
var outcome := {}


func furnish() -> void:
	archive = $Door/Interactable
	saves.provider = preload("checkpoint.gd").new()
	saves.world.component("archive", 1,
			func(value: Variant) -> bool:
				return (
						value is Dictionary and value.get("open") is bool
						and value.get("locked") is bool
				))
	scope.register("atrium", archive.snapshot, ["open_archive"], [authorized])
	authorized.connect(apply_request)
	for id: String in ["east", "west"]:
		var x := 1.55 if id == "east" else -1.55
		var desk := preload(
				"res://prefabs/demo/assemblies/workstation.tscn").instantiate() as Node3D
		desk.position = Vector3(x, 0, -1.7)
		desk.get_node("Screen").hide()
		add_child(desk)
		var screen := make(id, desk.position + Vector3(-0.09, 0.974, -0.19),
				Vector3(0.59, 0.44, 0.16), ["operate", "off", "power"], {"on": true}, "monitor")
		screen.get_parent_node_3d().rotation = Vector3.ZERO
		var station := Station.new()
		add_child(station)
		station.setup(id, screen)
		station.requested.connect(open_archive.bind(id))
		stations[id] = station
	if "--vm-test" in OS.get_cmdline_user_args():
		smoke()


func open_archive(id: String) -> void:
	if saving or not stations.has(id) or archive.busy or not scope.enter("atrium"):
		return
	var cause := scope.record("atrium", "open_archive", id)
	scope.dispatch("atrium", authorized, id, cause)
	scope.leave("atrium")


func apply_request(id: String, cause: int) -> void:
	if archive.busy:
		return
	for action in archive.available(&"Handle"):
		if action.id == &"open":
			var decision := player.evaluate(archive, action)
			if decision.reason == "":
				archive.commit(action, decision)
				scope.record("atrium", "opened", id, cause)
				return
	scope.record("atrium", "denied", id, cause, ERR_UNAUTHORIZED)


func manage(id: String, op: String) -> Dictionary:
	var station: Station = stations[id]
	if op in ["save", "load"]:
		checkpoint(op)
	if saving:
		return {"saving": true}
	match op:
		"start":
			station.start()
		"off":
			station.stop()
		"status", "pause", "resume", "restart", "shutdown", "release":
			station.send({"op": op})
	return {"machine": station.details.duplicate(true), "checkpoint": outcome,
		"captured": station.panel.visible, "simulation": scope.metrics()}


func checkpoint(op: String, generation := "") -> void:
	if saving or not scope.idle():
		return
	saving = true
	player.cancel("Checkpoint")
	player.suspended = true
	for station: Station in stations.values():
		station.stop()
	for i in 100:
		if not stations.east.pid and not stations.west.pid:
			break
		await get_tree().create_timer(0.1).timeout
	if stations.east.pid or stations.west.pid:
		outcome = {"error": "Shutdown timeout"}
	else:
		saves.world.globals.archive = {"v": 1, "data": archive.state.duplicate(true)}
		worker.start(write_checkpoint.bind(op, generation))
		while worker.is_alive():
			await get_tree().process_frame
		outcome = worker.wait_to_finish()
		if op == "load" and not outcome.has("error"):
			archive.state = saves.world.globals.archive.data.duplicate(true)
			archive.restored.emit()
	saving = false
	player.suspended = false
	print("ATRIUM ", outcome)


func write_checkpoint(op: String, generation: String) -> Dictionary:
	if op == "save":
		return saves.save("office")
	if generation.is_empty():
		var rows := saves.list_saves("office")
		if rows.is_empty():
			return {"error": "No office saves"}
		generation = rows.front().generation
	return saves.restore(generation)


func _exit_tree() -> void:
	if worker.is_started():
		worker.wait_to_finish()


func _unhandled_input(event: InputEvent) -> void:
	super(event)
	if event is InputEventKey and event.pressed and not event.echo and not player.captured:
		if event.keycode == KEY_F5:
			checkpoint("save")
		elif event.keycode == KEY_F9:
			checkpoint("load")


func smoke() -> void:
	var station: Station = stations.east
	camera.look_at(station.screen.global_position)
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_press("interact")
	await get_tree().physics_frame
	Input.action_release("interact")
	for i in 30:
		await get_tree().create_timer(1).timeout
		manage("east", "status")
		print("VM ", station.details.get("state"), " ", station.details.get("frames"), " ",
				station.details.get("guest"), " ", station.details.get("error"))
		if station.details.has("ATRIUM_TEST desktop") and station.texture:
			for mask: int in [0, 1, 0]:
				var click := InputEventMouseButton.new()
				click.position = station.panel.size / 2 + Vector2(-410,
						-167) * minf(station.panel.size.x / 1024, station.panel.size.y / 768)
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = mask == 1
				get_viewport().push_input(click, true)
				await get_tree().create_timer(0.2).timeout
			await get_tree().create_timer(2).timeout
			print("DOOR ", archive.state)
			if (
					not archive.state.open or not station.details.has("ATRIUM_TEST isolated")
					or not player.captured
			):
				break
			await checkpoint("save")
			if outcome.has("error"):
				break
			archive.state.open = false
			await checkpoint("load")
			if outcome.has("error") or not archive.state.open or player.captured:
				break
			print("VM_READY")
			get_tree().quit()
			return
		if not station.pid:
			break
	get_tree().quit(1)
