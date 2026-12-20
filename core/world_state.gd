extends RefCounted

# Trusted configuration belongs to the caller. Records never supply a scene path.
var definitions := {}
var schemas := {}
var records := {}
var globals := {}


static func valid(value: Variant) -> bool:
	return value is String and value.length() <= 64 and value.is_valid_ascii_identifier()


func register_content(registry: ContentRegistry, revision: int) -> void:
	for id in registry.ids():
		definitions[String(id)] = revision


func component(key: String, version: int, accepts: Callable, migrate := Callable()) -> void:
	schemas[key] = {"version": version, "check": accepts, "upgrade": migrate}


func add(id: String, definition: String, region: String, parts: Dictionary) -> bool:
	if not valid(id) or records.has(id) or not definitions.has(definition) or not valid(region):
		return false
	records[id] = {"definition": definition, "revision": definitions[definition], "region": region,
		"owner": "", "removed": false, "parts": parts.duplicate(true), "refs": []}
	return true


func transfer(id: String, region: String, owner := "") -> bool:
	if not records.has(id) or records[id].removed or not valid(region):
		return false
	var cursor := owner
	var seen := {id: true}
	while cursor != "":
		if (
				seen.has(cursor) or not records.has(cursor) or records[cursor].removed
				or records[cursor].region != region
		):
			return false
		seen[cursor] = true
		cursor = records[cursor].owner
	var children := {}
	for key: String in records:
		var parent: String = records[key].owner
		if parent != "":
			if not children.has(parent):
				children[parent] = []
			children[parent].append(key)
	records[id].owner = owner
	var pending := [id]
	while not pending.is_empty():
		var key: String = pending.pop_back()
		records[key].region = region
		pending.append_array(children.get(key, []))
	return true


func remove(id: String) -> bool:
	if not records.has(id) or records[id].removed:
		return false
	for row: Dictionary in records.values():
		if row.owner == id or id in row.refs:
			return false
	records[id].merge({"removed": true, "owner": "", "parts": {}, "refs": []}, true)
	return true


func roots(region: String) -> Array:
	return records.keys().filter(func(id: String) -> bool:
		var row: Dictionary = records[id]
		return row.region == region and not row.removed and row.owner == "")


# Factory returns an off-tree body with a configured Interactable child.
# Attach the completed region only after all children have restored successfully.
func rebuild(region: String, factory: Callable) -> Node3D:
	var group := Node3D.new()
	for id: String in roots(region):
		var body: Node3D = factory.call(id, records[id].definition)
		if not body:
			group.free()
			return null
		group.add_child(body)
		var item := body.get_node_or_null("Interactable") as Interactable
		if not item or item.entity_id != id or not restore(item):
			group.free()
			return null
	return group


func capture(item: Interactable, region: String) -> bool:
	if item.busy:
		return false
	var data := item.snapshot()
	var parts := {"interaction": {"v": 1, "data": data.state},
		"pose": {"v": 1, "data": [data.position, data.rotation]}}
	if not records.has(data.entity):
		return add(data.entity, data.definition, region, parts)
	var row: Dictionary = records[data.entity]
	if row.removed or row.definition != data.definition or row.region != region or row.owner != "":
		return false
	row.parts.merge(parts, true)
	return true


func restore(item: Interactable) -> bool:
	var row: Dictionary = records.get(item.entity_id, {})
	if row.is_empty() or row.removed or not row.parts.has_all(["interaction", "pose"]):
		return false
	var pose: Array = row.parts.pose.data
	return item.restore({"entity": item.entity_id, "definition": row.definition, "version": 1,
		"state": row.parts.interaction.data, "position": pose[0], "rotation": pose[1]})


static func valid_pose(data: Variant) -> bool:
	if not data is Array or data.size() != 2:
		return false
	for triple: Variant in data:
		if not triple is Array or triple.size() != 3:
			return false
		for number: Variant in triple:
			if not (number is float or number is int) or not is_finite(number) or abs(number) > 1e7:
				return false
	return true


func _parts(parts: Dictionary) -> String:
	for key: Variant in parts:
		var part: Variant = parts[key]
		if not schemas.has(key) or not part is Dictionary or not part.has_all(["v", "data"]):
			return "Unknown or malformed component %s" % key
		var schema: Dictionary = schemas[key]
		if part.v != schema.version and schema.upgrade.is_valid():
			part = schema.upgrade.call(part)
			parts[key] = part
		if (
				not part is Dictionary or part.get("v") != schema.version or not part.has("data")
				or not schema.check.call(part.data)
		):
			return "Incompatible component %s" % key
	return ""


func validate() -> String:
	var error := _parts(globals)
	if error:
		return error
	for id: Variant in records:
		var row: Variant = records[id]
		if (
				not valid(id) or not row is Dictionary
				or not row.has_all(["region", "owner", "definition", "revision", "removed", "parts",
					"refs"])
		):
			return "Invalid record " + str(id)
		if (
				not valid(row.region) or not valid(row.definition)
				or not definitions.has(row.definition)
				or definitions[row.definition] != row.revision
		):
			return "Missing or incompatible content for " + id
		if (
				not row.owner is String or not row.removed is bool or not row.parts is Dictionary
				or not row.refs is Array
		):
			return "Malformed state " + id
		if row.removed and (row.owner != "" or row.parts or row.refs):
			return "Invalid tombstone " + id
		error = _parts(row.parts)
		if error:
			return id + " " + error
	for id: String in records:
		var row: Dictionary = records[id]
		for target: Variant in row.refs:
			if not valid(target) or not records.has(target) or records[target].removed:
				return "Missing reference from " + id
		var cursor: String = row.owner
		var depth := 0
		while cursor != "":
			depth += 1
			if (
					depth > 64 or not records.has(cursor) or records[cursor].removed
					or records[cursor].region != row.region
			):
				return "Invalid ownership " + id
			cursor = records[cursor].owner
	return ""
