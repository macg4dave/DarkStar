extends RefCounted


func run(check: Callable) -> void:
	var action := preload("res://tests/content/open.tres") as InteractionAction
	var body := StaticBody3D.new()
	var item := Interactable.new()
	body.add_child(item)
	item.entity_id = "unique"
	item.definition_id = "cabinet"
	item.actions = [action]
	item.state = {"open": false, "locked": false}
	check.call(item.available(&"") == [action], "Open omitted")
	var actor := Interactor.new()
	actor.policy = func(_item: Interactable, _action: InteractionAction) -> Dictionary:
		return {"reason": "Denied", "seconds": 2.0, "suspicious": true}
	check.call(actor.evaluate(item, action).reason == "Denied", "Ignored policy")
	body.position = Vector3(1, 2, 3)
	var record: Dictionary = JSON.parse_string(JSON.stringify(item.snapshot()))
	body.position = Vector3.ZERO
	item.state.open = true
	check.call(item.available(&"").is_empty(), "Repeated open")
	check.call(item.restore(record) and not item.state.open and body.position == Vector3(1, 2, 3),
			"JSON restore")
	record.state.open = true
	check.call(not item.state.open, "Shared snapshot")
	record.version = 2
	check.call(not item.restore(record), "Unknown version")
	record.version = 1
	record.entity = "other"
	check.call(not item.restore(record), "Wrong entity")
	var invalid := InteractionAction.new()
	invalid.mode = InteractionAction.Mode.TIMED
	check.call(invalid.validate().has("Invalid duration"), "Zero duration")
	body.free()
	actor.free()
