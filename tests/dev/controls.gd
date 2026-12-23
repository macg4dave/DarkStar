extends RefCounted

const Targets = preload("res://tests/interaction/targets.gd")
const Office = preload("res://tests/vm/office.gd")
const SCENES := {"home": "res://rooms/office/office.tscn",
	"vm": "res://tests/vm/office.tscn", "office": "res://rooms/office/office.tscn",
	"lab": "res://tests/dev/lab.tscn", "main": "res://core/main.tscn",
	"suite": "res://prefabs/demo/environments/suite.tscn"}
## Real seconds for sounds to be let go.
const AUDIO_RELEASE := 0.3
var simulation := preload("simulation.gd").new()
var saves: RefCounted
var world: DevWorld
var tree: SceneTree
var held := {}
var scene := ""
var steps := 0
var frame_ms := 0.0
var rng := RandomNumberGenerator.new()


func _init(bus: DevCommands, source: DevWorld) -> void:
	world = source
	simulation.register(bus)
	saves = preload("save_commands.gd").new(bus, source.tree)
	bus.register("vm", "Office desktop and paired checkpoints",
			[["station", "east|west"], ["operation",
				"status|start|pause|resume|restart|release|shutdown|off|save|load"]], "snapshot",
			"vm", true, vm)
	bus.register("fixture", "Office interaction checks",
			[["case", "setup|block|clear|screen|unplug|remove|small|far|hundred|thousand"]],
			"ready", "interaction",
			true, fixture)
	bus.register("interaction", "Target, actions and ownership", [], "snapshot", "interaction",
			false, interaction)
	bus.register("aim", "Face entity in room", [["entity", "text"]], "entity", "interaction", true,
			aim)
	bus.register("pointer", "Use the free pointer on an entity. Press interaction_pointer first",
			[["entity", "text"], ["mode", "move|press|release|use|use_release|zoom_in|zoom_out"]], "position",
			"interaction", true, pointer)
	bus.register("item", "Inspect interaction entity", [["entity", "text"]], "state", "interaction",
			false, item)
	bus.register("rays", "Toggle interaction diagnostics", [["visible", "bool"]], "visible",
			"interaction", true, rays)
	tree = world.tree
	bus.register("scene", "Load registered scene",
			[["name", "main|suite|lab|vm|office|home|reload"]], "requested", "runtime", true,
			change)
	bus.register("status", "Active scene and simulation", [], "state", "runtime", false, status)
	bus.register("pause", "Set pause state", [["paused", "bool", "true"]], "paused", "runtime",
			true, pause)
	bus.register("step", "Advance one physics tick", [], "requested", "runtime", true, step,
			"paused only")
	bus.register("speed", "Simulation percent 1..400", [["percent", "int"]], "scale", "runtime",
			true, speed)
	bus.register("seed", "Seed scenario RNG", [["seed", "int"]], "seed", "runtime", true, set_seed)
	bus.register("input", "Simulate mapped action",
			[["action", "text"], ["mode", "press|release|read"]], "pressed", "input", true, action)
	bus.register("metrics", "Engine monitors", [], "measurements", "runtime", false, metrics)
	bus.register("reset", "Clear temporary state and resume", [], "state", "runtime", true, reset)
	bus.register("capture", "Save .local/debug.png", [], "path", "runtime", true, capture,
			"graphical only")
	bus.register("stop", "Quit debug session", [], "stopping", "runtime", true, stop)
	bus.register("view", "Use a fixed review camera, or Eyes for the player", [["camera", "text"]],
			"camera", "runtime", true, view)


func vm(id: String, operation: String) -> Variant:
	var office := tree.current_scene.get_node_or_null("Stations") as Office
	if scene != "vm" or not office:
		return DevCommands.fail("Load vm first")
	return office.manage(id, operation)


func status() -> Dictionary:
	return {"engine": Engine.get_version_info().string, "display": DisplayServer.get_name(),
		"scene": tree.current_scene.scene_file_path if tree.current_scene else "",
		"paused": tree.paused,
		"speed": Engine.time_scale, "seed": rng.seed, "held": held.keys(),
		"temporary": world.temporary.keys(), "ticks": Engine.get_physics_frames()}


func change(key: String) -> Variant:
	if key == "reload":
		key = scene
	if not SCENES.has(key):
		return DevCommands.fail("No scene")
	reset()
	if tree.change_scene_to_file(SCENES[key]) != OK:
		return DevCommands.fail("Cannot load " + key)
	scene = key
	return key


func pause(on: bool) -> bool:
	tree.paused = on
	steps = 0
	return on


func step() -> Variant:
	if not tree.paused:
		return DevCommands.fail("Pause first")
	steps = 1
	tree.paused = false
	return "requested"


func speed(percent: int) -> Variant:
	if percent < 1 or percent > 400:
		return DevCommands.fail("Expected 1..400")
	Engine.time_scale = percent / 100.0
	return Engine.time_scale


func set_seed(value: int) -> int:
	rng.seed = value
	return value


func action(key: String, mode: String) -> Variant:
	if not InputMap.has_action(key):
		return DevCommands.fail("Unknown InputMap action")
	if mode == "press":
		Input.action_press(key)
		held[key] = true
	elif mode == "release" and held.erase(key):
		Input.action_release(key)
	return Input.is_action_pressed(key)


func reset() -> Dictionary:
	for key: String in held.keys():
		action(key, "release")
	world.clear()
	pause(false)
	speed(100)
	return status()


func metrics() -> Dictionary:
	var data := {"fps": Performance.get_monitor(Performance.TIME_FPS),
		"process_s": Performance.get_monitor(Performance.TIME_PROCESS),
		"physics_s": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS),
		"bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)}
	data.merge(simulation.scope.metrics())

	if frame_ms > 0:
		data.frame_interval_ms = frame_ms
	if DisplayServer.get_name() != "headless":
		data.draw_calls = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		data.primitives = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	for key: StringName in Performance.get_custom_monitor_names().slice(0, 16):
		data[key] = Performance.get_custom_monitor(key)
	return data


func capture() -> Variant:
	if DisplayServer.get_name() == "headless":
		return DevCommands.fail("Graphical session required")
	var image := tree.root.get_texture().get_image()
	if image and image.save_png("res://.local/debug.png") == OK:
		return ".local/debug.png"
	return DevCommands.fail("Capture failed")


## Quitting while the audio server still holds a sound reports it as a leak.
func stop() -> String:
	tree.unload_current_scene()
	tree.create_timer(AUDIO_RELEASE, true, false, true).timeout.connect(tree.quit)
	return "stopping"


func interaction() -> Dictionary:
	var actor := tree.get_first_node_in_group("interactor") as Interactor
	return actor.describe() if actor else DevCommands.fail("No interactor")


func rays(enabled: bool) -> Variant:
	var actor := tree.get_first_node_in_group("interactor") as Interactor
	if not actor:
		return DevCommands.fail("No interactor")
	actor.debug_draw = enabled
	return enabled


func lookup(id: String) -> Interactable:
	for component: Interactable in tree.get_nodes_in_group("interactable"):
		if component.entity_id == id:
			return component
	return null


func item(id: String) -> Dictionary:
	var component := lookup(id)
	if not component:
		return DevCommands.fail("Unknown entity")
	var data := component.snapshot()
	data.points = {}
	for marker in component.points:
		data.points[marker.name] = marker.global_position
	data.reach = component.reach
	return data


func aim(id: String) -> Variant:
	var component := lookup(id)
	if scene not in ["vm", "office", "home"] or not component:
		return DevCommands.fail("Expected room entity")
	tree.root.get_camera_3d().look_at(component.global_position)
	return id


func pointer(id: String, mode: String) -> Variant:
	var actor := tree.get_first_node_in_group("interactor") as Interactor
	var component := lookup(id)
	if not actor or not actor.pointer.on or not component:
		return DevCommands.fail("Expected the free pointer and an entity")
	if actor.camera.is_position_behind(component.global_position):
		return DevCommands.fail("Entity is behind the view")
	var event: InputEventMouse = InputEventMouseMotion.new()
	if mode != "move":
		var button := InputEventMouseButton.new()
		button.pressed = mode not in ["release", "use_release"]
		button.button_index = MOUSE_BUTTON_LEFT
		if mode in ["use", "use_release"]:
			button.button_index = MOUSE_BUTTON_RIGHT
		elif mode == "zoom_in":
			button.button_index = MOUSE_BUTTON_WHEEL_UP
		elif mode == "zoom_out":
			button.button_index = MOUSE_BUTTON_WHEEL_DOWN
		event = button
	event.position = actor.camera.unproject_position(component.global_position)
	tree.root.push_input(event, true)
	return event.position


func fixture(key: String) -> Variant:
	if scene != "office" or not tree.current_scene:
		return DevCommands.fail("Load office first")
	var targets := tree.current_scene.get_node_or_null("Targets") as Targets
	if key == "setup" and not targets:
		var player := tree.current_scene.get_node_or_null("Player") as Player
		if player:
			player.set_fov(75.0)
		targets = Targets.new()
		targets.name = "Targets"
		tree.current_scene.add_child(targets)
		return true
	if not targets or key == "setup":
		return DevCommands.fail("Expected one fixture setup per scene")
	return targets.fixture(key)


func view(id: String) -> Variant:
	var found := tree.current_scene.find_children(id, "Camera3D")
	if found.is_empty():
		return DevCommands.fail("Unknown camera")
	(found[0] as Camera3D).make_current()
	return id
