extends RefCounted


func run(check: Callable) -> void:
	var bus := DevCommands.new()
	var handler := func(flag: bool) -> bool: return flag
	var fields := [["flag", "bool", "false"]]
	check.call(bus.register("flag", "Example", fields, "bool", "demo", false, handler),
			"Registration")
	check.call(not bus.register("flag", "Duplicate", fields, "bool", "demo", true, handler),
			"Duplicate accepted")
	check.call(bus.execute(["flag"]) == {"ok": true, "data": false}, "Default argument")
	check.call(bus.execute(["flag", "true"]).data == true, "Typed conversion")
	for words: Array in [[], ["missing"], ["flag", true], ["flag", "yes"],
		["flag", "true", "more"]]:
		check.call(not bus.execute(words).ok, "Malformed request accepted " + str(words))
	var logbook := preload("dev/journal.gd").new()
	logbook.record("error", "test", "failure")
	logbook.record("error", "test", "failure")
	var page := logbook.read(0, "error", "test", 2)
	check.call(page.rows.size() == 1 and page.rows[0].count == 2, "Duplicate diagnostics")
	check.call(logbook.read(page.cursor, "error", "test", 2).rows.is_empty(), "Repeated log page")
	check.call(not ProjectSettings.has_setting("autoload/DevLaunch"), "Debug launcher autoloaded")
	var console := preload("dev/console.gd").new()
	console.setup(bus)
	console.handle_key(KEY_F10)
	check.call(console.visible, "Console shortcut")
	console.entry.text = "fl"
	console.handle_key(KEY_TAB)
	check.call(console.entry.text == "flag ", "Completion")
	console.submit("flag true")
	console.tick()
	check.call(console.output.text.contains('"data": true'), "Console dispatch")
	console.handle_key(KEY_UP)
	check.call(console.entry.text == "flag true", "History")
	console.free()
