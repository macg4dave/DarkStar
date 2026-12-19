extends RefCounted

const World = preload("world_state.gd")
const Provider = preload("checkpoint_provider.gd")
const LIMIT := 16777216
const FORMAT := 2
var world := World.new()
var provider: Provider
var capture := Callable()
var migrate_content := Callable()
var root: String
var campaign: String
var worker: Thread
var started: int
var metrics := {}


func _init(id: String, development := false) -> void:
	if World.valid(id):
		campaign = id
		root = ("user://dev_saves/" if development else "user://saves/") + id + "/"


func _notification(what: int) -> void:
	# A Thread must be joined before it goes. No method of this object can be called any more.
	if what == NOTIFICATION_PREDELETE and worker:
		var result: Dictionary = worker.wait_to_finish()
		if provider:
			provider.finish(not result.has("error"))


static func _plain(value: Variant, depth := 0) -> bool:
	if depth > 24:
		return false
	match typeof(value):
		TYPE_DICTIONARY:
			for key: Variant in value:
				if not (key is String or key is StringName) or not _plain(value[key], depth + 1):
					return false
		TYPE_ARRAY:
			for child: Variant in value:
				if not _plain(child, depth + 1):
					return false
		TYPE_FLOAT, TYPE_INT:
			return is_finite(value) and abs(value) <= 9_007_199_254_740_991
		TYPE_STRING, TYPE_BOOL, TYPE_NIL:
			return true
		_:
			return false
	return true


static func _hash(value: Variant) -> bool:
	return (
			value is String and value.length() == 64 and value.is_valid_hex_number(false)
			and not value.begins_with("-") and not value.begins_with("+")
	)


static func _read(folder: String, name: String, digest: String) -> String:
	var dir := DirAccess.open(folder)
	if not dir or dir.is_link(name):
		return ""
	var file := FileAccess.open(folder + name, FileAccess.READ)
	if not file or file.get_length() > LIMIT:
		return ""
	var data := file.get_as_text()
	return data if data.sha256_text() == digest else ""


static func _publish(folder: String, data: String, name: String, digest: String) -> bool:
	if data.to_utf8_buffer().size() > LIMIT:
		return false
	if FileAccess.file_exists(folder + name):
		return _read(folder, name, digest) == data
	var temp := "pending_" + Crypto.new().generate_random_bytes(16).hex_encode()
	var file := FileAccess.open(folder + temp, FileAccess.WRITE)
	if not file or not file.store_string(data):
		return false
	file.flush()
	file.close()
	return (
			_read(folder, temp, digest) == data
			and DirAccess.rename_absolute(folder + temp, folder + name) == OK
	)


func begin(slot: String, kind := "manual") -> String:
	if worker or not root or not World.valid(slot) or kind not in ["manual", "quick", "auto"]:
		return "Invalid save request or busy"
	started = Time.get_ticks_usec()
	var refs := {}
	var before := Time.get_ticks_usec()
	if provider and not provider.freeze():
		return "Checkpoint busy"
	var captured := Time.get_ticks_usec()
	var error: String = capture.call(world) if capture.is_valid() else ""
	if not error:
		error = world.validate()
	if error:
		if provider:
			provider.finish(false)
		return error
	var snapshot := world.records.duplicate(true)
	var globals := world.globals.duplicate(true)
	var sealed := Time.get_ticks_usec()
	if provider:
		refs = provider.seal().duplicate(true)
		if not refs or not provider.verify(refs):
			provider.finish(false)
			return "Checkpoint rejected"
	var now := Time.get_ticks_usec()
	var manifest := {"format": FORMAT, "slot": slot, "kind": kind, "campaign": campaign,
		"created": Time.get_unix_time_from_system(),
		"id": "s" + Crypto.new().generate_random_bytes(16).hex_encode(),
		"game": ProjectSettings.get_setting("application/config/version", "development"),
		"build": ProjectSettings.get_setting("application/config/build", "local"),
		"external": refs, "regions": {}, "globals": globals}
	if not _plain(manifest):
		if provider:
			provider.finish(false)
		return "Expected bounded JSON values"
	metrics = {"checkpoint_us": captured - before + now - sealed, "capture_us": sealed - captured}
	worker = Thread.new()
	if worker.start(_write.bind(root, snapshot, manifest)) != OK:
		worker = null
		if provider:
			provider.finish(false)
		return "Cannot start writer"
	metrics.main_us = Time.get_ticks_usec() - started
	return ""


# Runs on its own thread and may outlast the store, so it uses nothing of it.
static func _write(folder: String, snapshot: Dictionary, manifest: Dictionary) -> Dictionary:
	# Only inspect Variant tags and detached containers before encoding.
	if not _plain(snapshot):
		return {"error": "Expected bounded JSON values"}
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return {"error": "Storage unavailable"}
	var groups := {}
	for id: String in snapshot:
		var region: String = snapshot[id].region
		if not groups.has(region):
			groups[region] = {}
		groups[region][id] = snapshot[id]
	var bytes := 0
	var growth := 0
	if groups.size() > 4096:
		return {"error": "Too many regions"}
	var encode := 0
	var write := 0
	for region: String in groups:
		var start := Time.get_ticks_usec()
		var data := JSON.stringify(groups[region], "", true, true)
		var digest := data.sha256_text()
		encode += Time.get_ticks_usec() - start
		start = Time.get_ticks_usec()
		var size := data.to_utf8_buffer().size()
		bytes += size
		if not FileAccess.file_exists(folder + digest):
			growth += size
		if bytes > LIMIT * 4 or not _publish(folder, data, digest, digest):
			return {"error": "Region write or integrity failure " + region}
		write += Time.get_ticks_usec() - start
		manifest.regions[region] = digest
	var body := JSON.stringify(manifest, "", true, true)
	var seal := body.sha256_text()
	var name: String = manifest.id + "_" + seal
	if not _publish(folder, body, name, seal):
		return {"error": "Manifest commit failed"}
	var overhead := body.to_utf8_buffer().size()
	return {"generation": name, "bytes": bytes + overhead, "growth": growth + overhead,
		"encode_us": encode, "write_us": write}


func finish() -> Dictionary:
	if not worker:
		return {"error": "No save pending"}
	var result: Dictionary = worker.wait_to_finish()
	worker = null
	if provider:
		provider.finish(not result.has("error"))
	metrics.total_us = Time.get_ticks_usec() - started
	metrics.peak_bytes = Performance.get_monitor(Performance.MEMORY_STATIC_MAX)
	result.merge(metrics)
	return result


func save(slot: String, kind := "manual") -> Dictionary:
	var error := begin(slot, kind)
	return {"error": error} if error else finish()


func metadata(name: String) -> Dictionary:
	if (
			not root or name.length() != 98 or not World.valid(name.left(33)) or name[33] != "_"
			or not _hash(name.right(64))
	):
		return {}
	var data := _read(root, name, name.right(64))
	if not data:
		return {}
	var m: Variant = JSON.parse_string(data)
	if (
			not m is Dictionary or not _plain(m)
			or not m.has_all(["format", "slot", "created", "regions", "external", "id", "campaign"])
	):
		return {}
	if (
			m.id != name.left(33) or m.campaign != campaign or not World.valid(m.slot)
			or not m.created is float or not m.regions is Dictionary or not m.external is Dictionary
	):
		return {}
	if (
			m.get("kind") not in ["manual", "quick", "auto"] or not m.get("game") is String
			or not m.get("build") is String or m.regions.size() > 4096
	):
		return {}
	for key: Variant in m.regions:
		if not World.valid(key) or not _hash(m.regions[key]):
			return {}
	return m


func list_saves(slot := "") -> Array:
	var result := []
	if root and DirAccess.dir_exists_absolute(root):
		for name in DirAccess.get_files_at(root):
			if name.length() != 98:
				continue
			var m := metadata(name)
			if m and (slot == "" or slot == m.slot):
				result.append({"generation": name, "slot": m.slot, "created": m.created,
					"format": m.format})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.created > b.created)
	return result


func inspect(name: String) -> Dictionary:
	var m := metadata(name)
	if not m:
		return {"error": "Invalid manifest"}
	if m.format == 1 and not m.has("globals"):
		m.globals = {}
	elif m.format != FORMAT:
		return {"error": "Unsupported format " + str(m.format)}
	if not m.get("globals") is Dictionary:
		return {"error": "Invalid globals"}
	if provider:
		if not provider.verify(m.external):
			return {"error": "Unavailable checkpoint"}
	elif m.external:
		return {"error": "Checkpoint provider required"}
	var staged := World.new()
	staged.schemas = world.schemas
	staged.definitions = world.definitions
	staged.globals = m.globals
	var bytes := 0
	for region: String in m.regions:
		var digest: String = m.regions[region]
		var data := _read(root, digest, digest)
		bytes += data.to_utf8_buffer().size()
		if not data or bytes > LIMIT * 4:
			return {"error": "Missing, oversized or corrupt region " + region}
		var rows: Variant = JSON.parse_string(data)
		if not rows is Dictionary or not _plain(rows):
			return {"error": "Malformed region " + region}
		for id: String in rows:
			if (
					staged.records.has(id) or not rows[id] is Dictionary
					or rows[id].get("region") != region
			):
				return {"error": "Duplicate or misplaced entity " + id}
			staged.records[id] = rows[id]
	if migrate_content.is_valid():
		var reason: String = migrate_content.call(staged)
		if reason:
			return {"error": reason}
	var error := staged.validate()
	return {"error": error} if error else {"state": staged, "manifest": m}


func restore(name: String) -> Dictionary:
	if worker:
		return {"error": "Busy"}
	var start := Time.get_ticks_usec()
	var result := inspect(name)
	if result.has("error"):
		return result
	if provider:
		if not provider.freeze():
			return {"error": "Busy"}
		if not provider.activate(result.manifest.external):
			provider.finish(false)
			return {"error": "Checkpoint activation failed"}
	world = result.state
	if provider:
		provider.finish(true)
	return {"generation": name, "load_us": Time.get_ticks_usec() - start}


func retire(name: String) -> bool:
	return (
			not worker and not metadata(name).is_empty()
			and DirAccess.rename_absolute(root + name, root + "retired_" + name) == OK
	)


func storage() -> Dictionary:
	var used := {}
	var bytes := 0
	var pending := 0
	var invalid := 0
	var blobs := []
	if root and DirAccess.dir_exists_absolute(root):
		for name in DirAccess.get_files_at(root):
			if DirAccess.open(root).is_link(name):
				continue
			var file := FileAccess.open(root + name, FileAccess.READ)
			if file:
				bytes += file.get_length()
			if name.begins_with("pending_"):
				pending += 1
			elif _hash(name):
				blobs.append(name)
			else:
				var m := metadata(name.trim_prefix("retired_"))
				if not m:
					invalid += 1
				else:
					for digest: String in m.regions.values():
						used[digest] = true
	return {"bytes": bytes, "pending": pending, "invalid": invalid,
		"unclaimed": blobs.filter(func(key: String) -> bool: return not used.has(key)).size()}
