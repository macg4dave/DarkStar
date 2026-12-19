extends RefCounted

const Store = preload("res://core/save_store.gd")
var store := Store.new("interaction", true)
var tree: SceneTree


func _init(bus: DevCommands, runtime: SceneTree) -> void:
	tree = runtime
	store.world.component("pose", 1, Store.World.valid_pose)
	store.world.component("interaction", 1, func(data: Variant) -> bool:
		if not data is Dictionary:
			return false
		for key: Variant in data:
			if not data[key] is bool and not (key == "text" and data[key] is String):
				return false
		return true)
	for definition: String in ["door", "drawer", "switch", "parcel", "document", "monitor",
		"token"]:
		store.world.definitions[definition] = 1
	bus.register("saves", "Disposable interaction room saves", [
		["operation", "create|load|migrate|retire"],
		["slot", "text", "demo"], ["entity", "text", "door"], ["other", "text", "copy"]],
		"result", "persistence", true, command)

	bus.register("saved", "Disposable interaction room saved", [
		["operation", "list|info|validate|entity|diff|storage"],
		["slot", "text", "demo"], ["entity", "text", "door"], ["other", "text", "copy"]],
		"result", "persistence", false, command)


func generation(slot: String) -> String:
	if slot.length() == 98:
		return slot
	var entries := store.list_saves(slot)
	return entries[0].generation if entries else ""


func command(op: String, slot: String, id: String, other: String) -> Dictionary:
	var result := execute(op, slot, id, other)
	return DevCommands.fail(result.error) if result.has("error") else result


func execute(op: String, slot: String, id: String, other: String) -> Dictionary:
	if op == "list":
		return {"entries": store.list_saves().slice(0, 20)}
	if op == "storage":
		return store.storage()
	if op == "create":
		if tree.current_scene.scene_file_path != "res://tests/interaction/room.tscn":
			return DevCommands.fail("Requires interaction room")
		var previous := store.world.records
		store.world.records = {}
		for item: Interactable in tree.get_nodes_in_group("interactable"):
			if store.world.records.has(item.entity_id) or not store.world.capture(item, "room"):
				store.world.records = previous
				return DevCommands.fail("Duplicate, busy or unknown " + item.entity_id)
		return store.save(slot)
	var name := generation(slot)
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
			var next := store.inspect(generation(other))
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
		"load":
			var items := tree.get_nodes_in_group("interactable")
			if (
					tree.current_scene.scene_file_path != "res://tests/interaction/room.tscn"
					or items.size() != state.roots("room").size()
			):
				return DevCommands.fail("Room composition mismatch")
			var seen := {}
			for item: Interactable in items:
				var row: Dictionary = state.records.get(item.entity_id, {})
				if (
						item.busy or seen.has(item.entity_id)
						or row.get("definition") != item.definition_id or row.removed or row.owner
						or row.region != "room" or not row.parts.has_all(["interaction", "pose"])
				):
					return DevCommands.fail("Cannot restore " + item.entity_id)
				seen[item.entity_id] = true
			store.world = state
			for item: Interactable in items:
				if not state.restore(item):
					return DevCommands.fail("Restore failed")
			return {"restored": items.size(), "generation": name}
	return DevCommands.fail("Unknown operation")
