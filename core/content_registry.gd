class_name ContentRegistry
extends RefCounted

var _entries: Dictionary[StringName, ContentDefinition] = {}


func get_definition(id: StringName) -> ContentDefinition:
	return _entries.get(id)


func ids() -> Array[StringName]:
	var keys := _entries.keys()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return keys


func discover(folder: String = "res://resources/definitions") -> PackedStringArray:
	var definitions: Array[ContentDefinition] = []
	var errors := PackedStringArray()
	_collect(folder, definitions, errors)
	if not errors.is_empty():
		return errors
	return build(definitions)


func _collect(folder: String, definitions: Array[ContentDefinition],
		errors: PackedStringArray) -> void:
	for entry in ResourceLoader.list_directory(folder):
		var path := folder.path_join(entry)
		if entry.ends_with("/"):
			_collect(path.trim_suffix("/"), definitions, errors)
		elif entry.get_extension() in ["tres", "res"]:
			var definition := load(path) as ContentDefinition
			if definition:
				definitions.append(definition)
			else:
				errors.append(path + ": expected ContentDefinition")


func build(definitions: Array[ContentDefinition]) -> PackedStringArray:
	var pending: Dictionary[StringName, ContentDefinition] = {}
	var errors := PackedStringArray()
	for definition in definitions:
		if not definition:
			errors.append("Null definition")
			continue
		for error in definition.validate():
			errors.append("%s (%s): %s" % [definition.resource_path, definition.id, error])
		if pending.has(definition.id):
			errors.append("Duplicate %s in %s and %s" % [definition.id,
				pending[definition.id].resource_path, definition.resource_path])
		pending[definition.id] = definition
	var visited := {}
	for id in pending:
		_visit(id, pending, visited, errors)
	if errors.is_empty():
		_entries = pending
	return errors


func _visit(id: StringName, entries: Dictionary[StringName, ContentDefinition],
		visited: Dictionary, errors: PackedStringArray) -> void:
	if visited.has(id):
		if not visited[id]:
			errors.append("Dependency cycle at " + String(id))
		return
	visited[id] = false
	for dependency in entries[id].dependencies:
		if entries.has(dependency):
			_visit(dependency, entries, visited, errors)
		else:
			errors.append("%s requires missing %s" % [id, dependency])
	visited[id] = true
