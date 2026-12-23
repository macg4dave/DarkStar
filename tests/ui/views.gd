extends "res://tests/ui/office_check.gd"
## Takes a picture and the mean graphics time of each view of the office with the desk lamp alone,
## with the floor lamp too and with every light on. Compare two labels to judge a change of light,
## material or effect. Needs a window: godot_console --path . --windowed --resolution 1920x1080
## --script tests/ui/views.gd -- --small --label=before
## Pictures go to .local/views_LABEL_VIEW_LIGHTS.png. Options after the second --:
## --views=Desk,Middle and --lights=all pick what is measured.
## --lines=1440 draws the 3D view at that height, whatever the settings say.
## --without=Clutter/Street,Curtains hides parts of the room, to see what they cost.
## --set=Curtains/Panel:visible=false;Corner/Garden/**:cast_shadow=0 tries other values. ** means every
## shape below.
## --use=Window/Casement,Curtains/LeftCurtain operates things first, and waits for them to settle.
## --film operates them in view instead and saves twelve moments as one picture, to judge movement.
## --output=3840x2160 draws off screen at that size, which may be larger than the monitor.
## --print=.local/print_editor.png prints that picture first. Switch the printer on with --use.
## --inspect=Electrics/Inkjet/Sheet0 shows a thing close up, after taking a printed page from the
## tray.
## --stages adds the time of every rendering stage. Give Godot --gpu-profile as well.
## --weigh lists the heaviest parts of the room by triangles.

## The eyes of someone standing: place, then the point looked at. Middle is the slowest view known.
const STANDING: Dictionary[String, Array] = {
	"Middle": [Vector3(0.5, 1.6, 0.9), Vector3(-0.3, 1.1, -1.8)],
	"LampSide": [Vector3(-0.1, 1.35, 0.35), Vector3(-1.05, 1.1, -0.75)],
	"Close": [Vector3(-0.62, 1.12, -0.72), Vector3(-0.98, 0.76, -0.98)],
	"Pane": [Vector3(0.25, 1.62, -0.35), Vector3(0.05, 1.35, -2.2)],
	"Sill": [Vector3(0.15, 1.62, -1.45), Vector3(0.25, 1.0, -2.45)],
	"Printer": [Vector3(-0.5, 1.3, 0.2), Vector3(-1.05, 0.68, 0.05)],
}
## The lights on besides the desk lamp, which is always on.
const LIGHTS: Dictionary[String, Array] = {
	"lamp": [], "floor": ["Standing"], "all": ["Ceiling", "Standing"],
}
## Shaders, shadows and the haze, which blends over many frames, need time to settle.
const SETTLE := 90
const SAMPLES := 60
## Ticks for a thing that was operated to come to rest.
const MOVING := 240
## Moments in a film, across and down, and the ticks between them.
const FILM := Vector2i(4, 3)
const FILM_TICKS := 13
const LIMIT_SECONDS := 300.0
const HEAVIEST := 30
## Stages quicker than this are left out of the list.
const STAGE_MS := 0.05

## What is measured: the window, or a larger picture off screen.
var screen: Viewport
var eye: Camera3D


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The views need a window")
		print("VIEWS_FAILED")
		quit(1)
		return
	create_timer(LIMIT_SECONDS, true, false, true).timeout.connect(_give_up)
	_run()


func _run() -> void:
	await open()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_prepare_screen()
	var height := int(screen.get_visible_rect().size.y)
	for path in _option("without", "").split(",", false):
		check(room.has_node(path), "Nothing to hide at " + path)
		if room.has_node(path):
			(room.get_node(path) as Node3D).hide()
	_try_values()
	var filming := "--film" in OS.get_cmdline_user_args()
	for path in _option("use", "").split(",", false):
		if filming:
			break
		act(item(path))
		await ticks(MOVING)
	if _option("print", ""):
		await _print_page(_option("print", ""))
	if _option("inspect", ""):
		act(item(_option("inspect", "")), &"inspect")
	print("SIZE %d lines drawn at %.0f" % [height, height * screen.scaling_3d_scale])
	if "--weigh" in OS.get_cmdline_user_args():
		_weigh()
	var fixed := room.get_node("Views")
	for id in STANDING:
		var camera := Camera3D.new()
		camera.name = id
		fixed.add_child(camera)
		camera.look_at_from_position(STANDING[id][0] as Vector3, STANDING[id][1] as Vector3)
	var wanted := _option("views", "").split(",", false)
	for id in wanted:
		check(fixed.has_node(id), "No view named " + id)
	var lit := _option("lights", ",".join(LIGHTS.keys())).split(",", false)
	for lights in lit:
		check(LIGHTS.has(lights), "No lights named " + lights)
		for id: String in ["Ceiling", "Standing"]:
			(room.get_node("Lighting/" + id) as Light3D).visible = id in LIGHTS.get(lights, [])
		for camera: Camera3D in fixed.get_children():
			if wanted.is_empty() or String(camera.name) in wanted:
				if filming:
					await _film(camera, _option("label", "now"))
				else:
					await _view(camera, _option("label", "now"), lights)
	await close()


func _print_page(path: String) -> void:
	var picture := Image.load_from_file("res://" + path)
	check(picture != null, "No picture at " + path)
	if not picture:
		return
	picture.convert(Image.FORMAT_RGB8)
	var printer := room.get_node("Electrics/Inkjet") as OfficePrinter
	printer.feed.state.paper = max(1, printer.paper_count())
	printer.supply(printer.powered)
	printer.machine.printed.emit(PrintedPage.of(picture, ""))
	check(printer.page.visible, "The printer does not print. Is it switched on?")
	while printer.page.visible and printer.working():
		await ticks(1)


func _prepare_screen() -> void:
	screen = root
	var size := _option("output", "")
	if size:
		var larger := SubViewport.new()
		larger.size = Vector2i(size.get_slice("x", 0).to_int(), size.get_slice("x", 1).to_int())
		larger.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		larger.positional_shadow_atlas_size = root.positional_shadow_atlas_size
		larger.scaling_3d_mode = root.scaling_3d_mode
		larger.scaling_3d_scale = minf(1.0, float(SettingsMenu.LINES) / larger.size.y)
		root.add_child(larger)
		root.disable_3d = true
		eye = Camera3D.new()
		larger.add_child(eye)
		screen = larger
	var lines := _option("lines", "").to_int()
	if lines:
		var height := int(screen.get_visible_rect().size.y)
		screen.scaling_3d_scale = minf(1.0, float(lines) / height)
	RenderingServer.viewport_set_measure_render_time(screen.get_viewport_rid(), true)


## Change properties for this run only, to see what they do and cost.
func _try_values() -> void:
	for change in _option("set", "").split(";", false):
		var path := change.get_slice(":", 0)
		var property := change.get_slice(":", 1).get_slice("=", 0)
		var value: Variant = str_to_var(change.get_slice("=", 1))
		var parts: Array[Node] = [room.get_node_or_null(path.trim_suffix("/**"))]
		if path.ends_with("/**") and parts[0]:
			parts = parts[0].find_children("*", "GeometryInstance3D", true, false)
		for part in parts:
			check(part and property.get_slice(".", 0) in part, "Cannot set " + change)
			if part:
				part.set_indexed(property.replace(".", ":"), value)


func _view(camera: Camera3D, label: String, lights: String) -> void:
	camera.make_current()
	if eye:
		eye.global_transform = camera.global_transform
		eye.fov = camera.fov
	await frames(SETTLE)
	var total := 0.0
	var worst := 0.0
	var stages: Dictionary[String, float] = {}
	for i in SAMPLES:
		await process_frame
		var took := RenderingServer.viewport_get_measured_render_time_gpu(screen.get_viewport_rid())
		total += took
		worst = maxf(worst, took)
		if "--stages" in OS.get_cmdline_user_args():
			_add_stages(stages)
	print("VIEW %s %s %s %.2f ms, worst %.2f" % [label, camera.name, lights, total / SAMPLES, worst])
	if stages:
		# The time above covers one viewport. Reflections and bounced light are drawn outside it.
		print("  FRAME %5.2f ms in all viewports" % [stages.values().reduce(_sum, 0.0) / SAMPLES])
	for stage in stages:
		if stages[stage] / SAMPLES >= STAGE_MS:
			print("  STAGE %6.2f ms %s" % [stages[stage] / SAMPLES, stage])
	var path := "res://.local/views_%s_%s_%s.png" % [label, camera.name, lights]
	check(screen.get_texture().get_image().save_png(path) == OK, "Cannot save " + path)


func _film(camera: Camera3D, label: String) -> void:
	camera.make_current()
	await frames(SETTLE)
	var whole := Vector2i(screen.get_visible_rect().size)
	var cell := whole / 2
	var sheet := Image.create_empty(cell.x * FILM.x, cell.y * FILM.y, false, Image.FORMAT_RGB8)
	for path in _option("use", "").split(",", false):
		act(item(path))
	var slowest := 0.0
	for i in FILM.x * FILM.y:
		for tick in FILM_TICKS:
			await ticks(1)
			slowest = maxf(slowest, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
		await RenderingServer.frame_post_draw
		var moment := screen.get_texture().get_image()
		moment.convert(Image.FORMAT_RGB8)
		moment.resize(cell.x, cell.y, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(moment, Rect2i(Vector2i.ZERO, cell), Vector2i(i % FILM.x, i / FILM.x) * cell)
	print("FILM %s %s, physics at most %.2f ms a tick" % [label, camera.name, slowest * 1000.0])
	var path := "res://.local/views_%s_%s_film.png" % [label, camera.name]
	check(sheet.save_png(path) == OK, "Cannot save " + path)


## Each stage lasts until the next one is marked.
func _add_stages(stages: Dictionary[String, float]) -> void:
	var device := RenderingServer.get_rendering_device()
	for i in device.get_captured_timestamps_count() - 1:
		var stage := device.get_captured_timestamp_name(i)
		var took := (device.get_captured_timestamp_gpu_time(i + 1)
				- device.get_captured_timestamp_gpu_time(i)) / 1000000.0
		stages[stage] = stages.get(stage, 0.0) + took


func _sum(total: float, more: float) -> float:
	return total + more


func _weigh() -> void:
	var rows: Array[Array] = []
	var everything := 0
	for part: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh or not part.is_visible_in_tree():
			continue
		var triangles := 0
		for i in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(i)
			var indices: Variant = arrays[Mesh.ARRAY_INDEX]
			var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			triangles += (indices.size() if indices else corners.size()) / 3
		everything += triangles
		rows.append([triangles, room.get_path_to(part), part.cast_shadow])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	print("WEIGH %d triangles in %d meshes" % [everything, rows.size()])
	for row in rows.slice(0, HEAVIEST):
		print("  %8d %s shadow=%d" % row)


func _option(key: String, other: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--%s=" % key):
			return argument.trim_prefix("--%s=" % key)
	return other


func _give_up() -> void:
	print("VIEWS_FAILED timed out")
	quit(1)
