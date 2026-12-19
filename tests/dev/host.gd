extends CanvasLayer

var bus := DevCommands.new()
var server := TCPServer.new()
var peer: StreamPeerTCP
var buffer := PackedByteArray()
var deadline := 0
var previous_frame := 0
var token := ""
var journal := preload("journal.gd").new()
var console := preload("console.gd").new()
var controls: RefCounted
var world: DevWorld


func _ready() -> void:
	if not OS.is_debug_build() or OS.has_feature("release"):
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	token = OS.get_environment("DARKSTAR_SESSION")
	OS.unset_environment("DARKSTAR_SESSION")
	if token.length() != 64 or server.listen(0, "127.0.0.1") != OK:
		get_tree().quit(1)
		return
	OS.add_logger(journal)
	bus.executed.connect(record_command)
	world = DevWorld.new(bus, get_tree())
	controls = preload("controls.gd").new(bus, world)
	var spatial := preload("spatial.gd").new()
	add_child(spatial)
	spatial.setup(bus, world)
	bus.register("help", "Describe command or search",
			[["term", "text", "*"], ["offset", "int", "0"]], "schema or list", "console", false,
			help)
	bus.register("logs", "Read incremental diagnostics",
			[["after", "int", "0"], ["level", "*|info|warning|error", "*"], ["system", "text", "*"],
				["limit", "int", "10"]], "rows and cursor", "console", false, journal.read)
	add_child(console)
	console.setup(bus)
	controls.change("main")
	print("DEBUG_PORT ", server.get_local_port())


func help(term: String, first: int) -> Variant:
	if bus.specs.has(term):
		return bus.specs[term]
	return bus.search("" if term == "*" else term, first)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if previous_frame and controls:
		controls.frame_ms = (now - previous_frame) / 1000.0
	previous_frame = now


func _physics_process(_delta: float) -> void:
	if controls.steps:
		controls.pause(true)
	console.tick()
	if not peer and server.is_connection_available():
		peer = server.take_connection()
		deadline = Time.get_ticks_msec() + 1500
		buffer.clear()
	if not peer:
		return
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() > deadline:
		peer = null
		return
	var size := peer.get_available_bytes()
	if size == 0:
		return
	if size + buffer.size() > 4096:
		reply(DevCommands.fail("Request too large"))
		return
	var chunk := peer.get_data(size)
	if chunk[0] != OK:
		peer = null
		return
	buffer.append_array(chunk[1])
	if not buffer.has(10):
		return
	var line := buffer.get_string_from_utf8()
	if not line.begins_with(token + " "):
		reply(DevCommands.fail("Unauthorized"))
		return
	var words: Variant = JSON.parse_string(line.substr(65))
	if not words is Array:
		reply(DevCommands.fail("Expected argument array"))
		return
	reply(bus.execute(words))


func record_command(words: Array, result: Dictionary) -> void:
	journal.record("info" if result.ok else "error", "commands",
			str(words).left(320) + " " + str(result.get("error", "")))


func reply(result: Dictionary) -> void:
	var data := JSON.stringify(result).to_utf8_buffer()
	if data.size() > 49152:
		data = JSON.stringify(DevCommands.fail(
				"Result too large, narrow selection")).to_utf8_buffer()
	peer.put_data(data)
	peer.disconnect_from_host()
	peer = null


func _exit_tree() -> void:
	if server.is_listening():
		server.stop()
		OS.remove_logger(journal)
