extends RefCounted


func run(check: Callable) -> void:
	var registry := ContentRegistry.new()
	check.call(registry.discover().is_empty(), "Production definitions")
	var errors := registry.discover("res://tests/content")
	check.call(errors.is_empty(), str(errors))
	var a := registry.get_definition(&"alpha") as SampleDefinition
	var b := registry.get_definition(&"beta") as SampleDefinition
	check.call(a != null and b != null and not registry.get_definition(&"absent"), "Lookup")
	if not a or not b:
		return
	check.call(a.initial == 5 and b.initial == 20 and a.scene == b.scene, "Variant data")
	check.call(str(registry.build([a, a])).contains("Duplicate alpha"), "Duplicate accepted")
	check.call(str(registry.build([b])).contains("missing alpha"), "Broken reference accepted")
	var invalid := a.duplicate() as SampleDefinition
	invalid.dependencies = ["beta"]
	check.call(str(registry.build([invalid, b])).contains("cycle"), "Cycle accepted")
	invalid.dependencies = []
	invalid.initial = 101
	check.call(str(registry.build([invalid])).contains("outside"), "Range accepted")
	check.call(SampleDefinition.new().validate().size() == 3, "Required fields")
	check.call(registry.get_definition(&"alpha") == a, "Failed rebuild changed registry")

	var states: Array[SampleState] = []
	for source: SampleDefinition in [a, a, b]:
		var entity := source.scene.instantiate()
		var state := entity.get_node("State") as SampleState
		check.call(not state.configure(source, ""), "Blank identity")
		check.call(state.configure(source, "entity_%d" % states.size()), "Composition")
		states.append(state)
	var events: Array = []
	states[0].changed.connect(func(id: String, value: int) -> void: events.append([id, value]))
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	states[0].advance(rng)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(states[0].snapshot()))
	check.call(events == [["entity_0", states[0].value]] and states[0].value > 5, "Signal")
	check.call(states[1].definition == states[0].definition and a.initial == 5
		and states[1].value == 5 and states[2].value == 20, "Shared state leaked")
	rng.seed = 42
	states[1].advance(rng)
	check.call(states[1].value == saved.value, "Seeded replay")
	states[0].get_parent().free()
	var restored := SampleState.new()
	check.call(restored.configure(registry.get_definition(saved.definition), saved.entity),
			"Rebind")
	restored.value = int(saved.value)
	check.call(restored.entity_id == "entity_0" and restored.value == states[1].value
		and saved.version == 1, "Persistent identity and state")
	restored.free()
	states[1].get_parent().free()
	states[2].get_parent().free()
