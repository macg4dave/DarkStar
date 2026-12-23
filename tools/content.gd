extends SceneTree


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var demo := args.has("--demo")
	args.erase("--demo")
	var registry := ContentRegistry.new()
	var errors := registry.discover("res://tests/content") if demo else registry.discover()
	if not errors.is_empty():
		for error in errors:
			push_error(error)
		quit(1)
		return
	var action := args[0] if args.size() else "find"
	var term := args[1] if args.size() > 1 else ""
	if args.size() > 2 or action not in ["find", "show", "check", "probe"]:
		push_error("Expected find [term], show ID, check [ID] or --demo probe ID")
		quit(1)
		return
	if action == "find":
		for id in registry.ids():
			var item := registry.get_definition(id)
			var row := {"id": id, "category": item.category, "tags": item.tags,
				"path": item.resource_path}
			if term.is_empty() or JSON.stringify(row.values()).containsn(term):
				print(JSON.stringify(row))
	elif action != "check" or not term.is_empty():
		var item := registry.get_definition(term)
		if not item or (action == "probe" and not demo):
			push_error("Unknown ID or unavailable probe: " + term)
			quit(1)
			return
		if action == "probe":
			var sample := item as SampleDefinition
			if not sample or not sample.scene:
				push_error("Definition is not a valid SampleDefinition: " + term)
				quit(1)
				return
			var root_node := sample.scene.instantiate()
			var state := root_node.get_node_or_null("State") as SampleState
			if not state:
				root_node.free()
				push_error("Sample scene has no SampleState node: " + term)
				quit(1)
				return
			state.configure(sample, "probe_1")
			print(JSON.stringify(state.snapshot()))
			root_node.free()
		else:
			var data := {"path": item.resource_path, "script": item.get_script().resource_path}
			for field in item.get_property_list():
				if (
						field.usage & PROPERTY_USAGE_SCRIPT_VARIABLE
						and field.usage & PROPERTY_USAGE_STORAGE
				):
					var value: Variant = item.get(field.name)
					data[field.name] = value.resource_path if value is Resource else value
			print(JSON.stringify(data))
	print("CONTENT_OK ", registry.ids().size())
	quit()
