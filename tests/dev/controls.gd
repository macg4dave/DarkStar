extends RefCounted

const SCENES := {"lab":"res://tests/dev/lab.tscn","main":"res://core/main.tscn","suite":"res://prefabs/demo/environments/suite.tscn"}
var world: DevWorld
var tree: SceneTree
var held := {}
var scene := ""
var steps := 0
var frame_ms := 0.0
var rng := RandomNumberGenerator.new()

func _init(bus: DevCommands,source: DevWorld) -> void:
	world = source
	tree = world.tree
	bus.register("scene","Load registered scene",[["name","main|suite|lab|reload"]],"requested","runtime",true,change)
	bus.register("status","Active scene and simulation",[],"state","runtime",false,status)
	bus.register("pause","Set pause state",[["paused","bool","true"]],"paused","runtime",true,pause)
	bus.register("step","Advance one physics tick",[],"requested","runtime",true,step,"paused only")
	bus.register("speed","Simulation percent 1..400",[["percent","int"]],"scale","runtime",true,speed)
	bus.register("seed","Seed scenario RNG",[["seed","int"]],"seed","runtime",true,set_seed)
	bus.register("input","Simulate mapped action",[["action","text"],["mode","press|release|read"]],"pressed","input",true,action)
	bus.register("metrics","Engine monitors",[],"measurements","runtime",false,metrics)
	bus.register("reset","Clear temporary state and resume",[],"state","runtime",true,reset)
	bus.register("capture","Save .local/debug.png",[],"path","runtime",true,capture,"graphical only")
	bus.register("stop","Quit debug session",[],"stopping","runtime",true,stop)

func status() -> Dictionary:
	return {"engine":Engine.get_version_info().string,"display":DisplayServer.get_name(),"scene":tree.current_scene.scene_file_path if tree.current_scene else "", "paused":tree.paused,
		"speed":Engine.time_scale,"seed":rng.seed,"held":held.keys(),"temporary":world.temporary.keys(),"ticks":Engine.get_physics_frames()}

func change(key: String) -> Variant:
	if key=="reload":
		key = scene
	if not SCENES.has(key):
		return DevCommands.fail("No scene")
	reset()
	if tree.change_scene_to_file(SCENES[key])!=OK:
		return DevCommands.fail("Cannot load "+key)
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
	if percent<1 or percent>400:
		return DevCommands.fail("Expected 1..400")
	Engine.time_scale = percent/100.0
	return Engine.time_scale

func set_seed(value: int) -> int:
	rng.seed = value
	return value

func action(key: String,mode: String) -> Variant:
	if not InputMap.has_action(key):
		return DevCommands.fail("Unknown InputMap action")
	if mode=="press":
		Input.action_press(key)
		held[key] = true
	elif mode=="release" and held.erase(key):
		Input.action_release(key)
	return Input.is_action_pressed(key)

func reset() -> Dictionary:
	for key: String in held.keys():
		action(key,"release")
	world.clear()
	pause(false)
	speed(100)
	return status()

func metrics() -> Dictionary:
	var data := {"fps":Performance.get_monitor(Performance.TIME_FPS),
		"process_s":Performance.get_monitor(Performance.TIME_PROCESS),
		"physics_s":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS),
		"bytes":Performance.get_monitor(Performance.MEMORY_STATIC),
		"objects":Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)}
	if frame_ms>0:
		data.frame_interval_ms = frame_ms
	if DisplayServer.get_name()!="headless":
		data.draw_calls = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		data.primitives = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	for key in Performance.get_custom_monitor_names().slice(0,16):
		data[key] = Performance.get_custom_monitor(key)
	return data

func capture() -> Variant:
	if DisplayServer.get_name()=="headless":
		return DevCommands.fail("Graphical session required")
	var image := tree.root.get_texture().get_image()
	if image and image.save_png("res://.local/debug.png")==OK:
		return ".local/debug.png"
	return DevCommands.fail("Capture failed")

func stop() -> String:
	tree.quit()
	return "stopping"
