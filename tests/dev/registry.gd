class_name DevCommands
extends RefCounted

signal executed(words: Array, result: Dictionary)

var specs := {}
var handlers := {}
var aliases := {"?": "help", "ls": "find"}


func register(command: String, description: String, args: Array, result: String,
		system: String, writes: bool, handler: Callable, restriction := "debug") -> bool:
	if specs.has(command) or aliases.has(command) or not handler.is_valid():
		return false
	specs[command] = {"command": command, "description": description, "args": args,
		"returns": result, "system": system, "writes": writes, "restriction": restriction}
	handlers[command] = handler
	return true


func search(term: String, offset := 0) -> Array:
	var rows := []
	var keys := specs.keys()
	keys.sort()
	for key: String in keys:
		var spec: Dictionary = specs[key]
		if (key + " " + spec.description + " " + spec.system).containsn(term):
			rows.append(key + " " + spec.description)
	return rows.slice(mini(offset, rows.size()), offset + 24)


func execute(words: Array) -> Dictionary:
	var result := _execute(words)
	if words and words[0] is String and words[0] != "logs" and words.all(
			func(v: Variant) -> bool: return v is String):
		executed.emit(words, result)
	return result


func _execute(words: Array) -> Dictionary:
	if words.is_empty() or words.size() > 12:
		return fail("Expected command and up to 11 arguments")
	for word: Variant in words:
		if not word is String or word.length() > 256:
			return fail("Expected short string arguments")
	var key: String = aliases.get(words[0], words[0])
	if not specs.has(key):
		return fail("Unknown command. Try help")
	var fields: Array = specs[key].args
	if words.size() > fields.size() + 1:
		return fail("Extra arguments for " + key)
	var args := []
	for i in fields.size():
		var field: Array = fields[i]
		var raw: String = (
				words[i + 1] if i + 1 < words.size() else field[2] if field.size() > 2 else ""
		)
		var value: Variant = parse_arg(raw, field[1])
		if value == null:
			return fail("Expected %s (%s)" % [field[0], field[1]])
		args.append(value)
	var handler: Callable = handlers[key]
	if not handler.is_valid():
		return fail("Subsystem unavailable")
	var result: Variant = handler.callv(args)
	if result == null:
		return fail("No result")
	return result if result is Dictionary and result.has("ok") else {"ok": true, "data": result}


func parse_arg(raw: String, kind: String) -> Variant:
	match kind:
		"text":
			if raw != "":
				return raw
			return null
		"bool":
			if raw in ["true", "false"]:
				return raw == "true"
			return null
		"int":
			if raw.is_valid_int() and raw.length() < 10 and raw.to_int() >= 0:
				return raw.to_int()
			return null
		"vec3":
			var parts := raw.split(",")
			if parts.size() == 3:
				for part in parts:
					if (
							not part.is_valid_float() or absf(part.to_float()) > 100000
							or not is_finite(part.to_float())
					):
						return null
				return Vector3(parts[0].to_float(), parts[1].to_float(), parts[2].to_float())
	if raw in kind.split("|"):
		return raw
	return null


static func fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}
