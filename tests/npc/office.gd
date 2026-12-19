extends Node3D

# Isolated demonstration office. All people and the company are generic test content.
const Demo = preload("demo.gd")
var demo: Demo
var stage: NpcStage
var generation := ""


func _ready() -> void:
	var registry := ContentRegistry.new()
	var errors := registry.discover("res://tests/content")
	if errors:
		push_error(str(errors))
		return
	var suite := Demo.build(registry)
	add_child(suite)
	demo = Demo.new(suite)
	if demo.errors:
		push_error(str(demo.errors))
		return
	demo.service.diagnostics = true
	demo.until("08:30")
	var focus := Node3D.new()
	focus.position = Vector3(-3, 0, 0)
	add_child(focus)
	# Created here because a scene that never enters the tree would leak it.
	stage = NpcStage.new()
	stage.focus = focus
	add_child(stage)
	var error := stage.setup(demo.service, demo.site, suite)
	if error:
		push_error(error)


func save() -> Dictionary:
	var result := demo.session.save("demo")
	if not result.has("error"):
		generation = result.generation
	return result


func load_latest() -> String:
	return demo.session.restore(generation) if generation else "Save first"


# Extra bodies for measurements. They share definitions but own no possessions or desks.
func crowd(count: int) -> int:
	var service := demo.service
	for i in count:
		var id := "extra_%d" % service.npcs.size()
		var source := demo.registry.get_definition(Demo.PEOPLE[i % 3]).duplicate() as NpcDefinition
		source.possessions = {}
		source.spots = []
		var key := StringName("extra_role_%d" % (i % 3))
		if not demo.registry.get_definition(key):
			source.id = key
			demo.registry._entries[key] = source
			service.world.definitions[String(key)] = 1
		@warning_ignore("integer_division") # Rows of nine.
		service.spawn(id, key, {"place": "office",
			"position": Vector3(-4 + (i % 9), 0, -0.6 + 0.6 * (i / 9 % 3))})
	return service.npcs.size()
