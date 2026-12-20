extends RefCounted

const Store = preload("res://core/save_store.gd")
var tree: SceneTree


func _init(bus: DevCommands, runtime: SceneTree) -> void:
	tree = runtime
	bus.register("saves", "Disposable office saves", [
		["operation", "create|load|migrate|retire"],
		["slot", "text", "demo"], ["entity", "text", "office_ceiling_switch"],
		["other", "text", "copy"]],
		"result", "persistence", true, command)

	bus.register("saved", "Inspect disposable office saves", [
		["operation", "list|info|validate|entity|diff|storage"],
		["slot", "text", "demo"], ["entity", "text", "office_ceiling_switch"],
		["other", "text", "copy"]],
		"result", "persistence", false, command)


func generation(store: Store, slot: String) -> String:
	if slot.length() == 98:
		return slot
	var entries := store.list_saves(slot)
	return entries[0].generation if entries else ""


func command(op: String, slot: String, id: String, other: String) -> Dictionary:
	var result := execute(op, slot, id, other)
	return DevCommands.fail(result.error) if result.has("error") else result


func execute(op: String, slot: String, id: String, other: String) -> Dictionary:
	var scene := tree.current_scene
	if (
			not scene or scene.scene_file_path != "res://rooms/office/office.tscn"
			or scene.has_node("Targets")
	):
		return DevCommands.fail("Load a clean office first")
	var office := scene.get_node("RoomSave") as OfficeSave
	var store := office.create_store("office", true)
	if op == "list":
		return {"entries": store.list_saves().slice(0, 20)}
	if op == "storage":
		return store.storage()
	if op == "create":
		return office.save_room(store, slot)
	var name := generation(store, slot)
	if name.is_empty():
		return {"error": "Missing office save"}
	if op == "load":
		return office.load_room(store, name)
	if op == "retire":
		return {"retired": store.retire(name)}
	if op == "info":
		return store.metadata(name)
	var staged := store.inspect(name)
	if staged.has("error"):
		return staged
	var state: Store.World = staged.state
	match op:
		"validate":
			return {"valid": true, "format": staged.manifest.format, "target": Store.FORMAT,
				"count": state.records.size()}
		"entity":
			return state.records.get(id, {"error": "Missing entity"})
		"diff":
			var next := store.inspect(generation(store, other))
			if next.has("error"):
				return next
			var a: Dictionary = state.records.get(id, {})
			var b: Dictionary = next.state.records.get(id, {})
			var keys: Dictionary = a.get("parts", {}).duplicate()
			keys.merge(b.get("parts", {}))
			var changed := []
			for key: String in keys:
				if a.get("parts", {}).get(key) != b.get("parts", {}).get(key):
					changed.append(key)
			return {"changed": a != b, "components": changed}
		"migrate":
			var previous := store.world
			store.world = state
			var result := store.save(other)
			store.world = previous
			return result
	return DevCommands.fail("Unknown operation")
