extends Logger

var mutex := Mutex.new()
var rows := []
var cursor := 0


func _log_message(message: String, error: bool) -> void:
	record("error" if error else "info", "engine", message)


func _log_error(function: String, file: String, line: int, code: String, rationale: String,
		_notify: bool, kind: int, traces: Array[ScriptBacktrace]) -> void:
	var detail := "%s:%d %s %s %s" % [file, line, function, code, rationale]
	if not traces.is_empty():
		detail += str(traces[0])
	record("warning" if kind == ERROR_TYPE_WARNING else "error", "engine", detail)


func record(level: String, system: String, message: String) -> void:
	message = message.left(768)
	mutex.lock()
	cursor += 1
	var count := 1
	if (
			rows and rows[-1].message == message and rows[-1].level == level
			and rows[-1].system == system
	):
		count += rows.pop_back().count
	rows.append({"seq": cursor, "ms": Time.get_ticks_msec(), "level": level, "system": system,
		"message": message, "count": count})
	if rows.size() > 256:
		rows.pop_front()
	mutex.unlock()


func read(after: int, level: String, system: String, limit: int) -> Dictionary:
	var matches := []
	mutex.lock()
	var next := cursor
	for row: Dictionary in rows:
		if row.seq > after and level in ["*", row.level] and system in ["*", row.system]:
			matches.append(row)
			if matches.size() >= clampi(limit, 1, 32):
				next = row.seq
				break
	var oldest: int = rows[0].seq if rows else 0
	mutex.unlock()
	return {"cursor": next, "oldest": oldest, "rows": matches}
