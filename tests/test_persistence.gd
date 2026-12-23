extends RefCounted

const Store = preload("res://core/save_store.gd")


class Fake:
	extends "res://core/checkpoint_provider.gd"
	var disk := "early"
	var frozen := false
	var pins := {}
	var fail := false

	func freeze() -> bool:
		frozen = true
		return true

	func seal() -> Dictionary:
		if fail or not frozen:
			return {}
		pins[disk] = true
		return {"screen": {"base": "demo", "checkpoint": disk, "policy": "off"}}

	func verify(refs: Dictionary) -> bool:
		return (
				refs.get("screen") is Dictionary and pins.has(refs.screen.get("checkpoint"))
				and refs.screen.get("policy") == "off"
		)

	func activate(refs: Dictionary) -> bool:
		if not frozen or fail:
			return false
		disk = refs.screen.checkpoint
		return true

	func finish(_ok: bool) -> void:
		frozen = false


func box(id: String, definition: String) -> Node3D:
	var body := preload("res://tests/dev/box.tscn").instantiate() as Node3D
	body.add_child(Interactable.make(id, definition, id))
	return body


func region_cycle(check: Callable, store: Store) -> void:
	var state := store.world
	state.component("pose", 1, Store.World.valid_pose)
	state.component("interaction", 1, func(value: Variant) -> bool: return value is Dictionary)
	var body := box("crate", "box")
	body.position = Vector3(3, 5, 7)
	var item := body.get_node("Interactable") as Interactable
	item.state.open = true
	check.call(state.capture(item, "warehouse"), "Capture moved prefab")
	body.free()
	var scene := state.rebuild("warehouse", box)
	check.call(scene != null and scene.get_child_count() == 1, "Rebuild region")
	if scene:
		var restored := scene.get_child(0) as Node3D
		check.call(restored.position == Vector3(3, 5, 7)
				and restored.get_node("Interactable").state.open, "Rebuild pose and interaction")
		scene.free()
	state.records.crate.parts.pose.data = []
	check.call(store.save("invalid").has("error"), "Invalid pose")
	state.remove("crate")
	scene = state.rebuild("warehouse", box)
	check.call(scene.get_child_count() == 0, "Removed prefab stayed absent")
	scene.free()


func run(check: Callable) -> void:
	var store := Store.new("test_" + Crypto.new().generate_random_bytes(8).hex_encode(), true)
	var fake := Fake.new()
	store.provider = fake
	store.world.definitions = {"box": 1}
	region_cycle(check, store)
	records(check, store.world)
	var first := saving(check, store, fake)
	if not first:
		return
	var second := branching(check, store, fake, first)
	if not second:
		return
	content(check, store, first)
	check.call(not store.restore(second).has("error") and fake.disk == "late"
			and store.world.records.item.owner == "b", "Branch")
	legacy_format(check, store, first)
	damage(check, store, first, second)
	scale(check, store, first)
	for entry in DirAccess.get_files_at(store.root):
		DirAccess.remove_absolute(store.root + entry)
	DirAccess.remove_absolute(store.root)


## Things move between places and owners, and never lose each other.
func records(check: Callable, w: Store.World) -> void:
	w.component("count", 2, func(n: Variant) -> bool: return n is float or n is int,
		func(p: Dictionary) -> Dictionary: return {"v": 2, "data": p.data} if p.v == 1 else p)
	w.globals.count = {"v": 1, "data": 4}
	for id: String in ["a", "b", "item", "gone", "screen"]:
		check.call(w.add(id, "box", "room", {}), "Spawn " + id)
	check.call(not w.add("a", "box", "room", {}) and not w.add("", "box", "room", {}),
			"Invalid IDs")
	check.call(w.remove("gone") and not w.add("gone", "box", "room", {}), "Tombstone")
	check.call(w.transfer("item", "room", "a") and not w.transfer("a", "room", "item"), "Cycle")
	check.call(w.transfer("a", "away") and w.records.item.region == "away", "Nested transfer")
	w.records.b.refs = ["item"]
	check.call(not w.remove("item"), "Dangling reference")


## Returns the generation of a save made in two steps, or nothing.
func saving(check: Callable, store: Store, fake: Fake) -> String:
	var w := store.world
	store.capture = func(_state: Store.World) -> String: return "" if fake.frozen else "Not fenced"
	var problem := store.begin("one")
	check.call(problem == "" and fake.frozen, "Freeze " + problem)
	w.transfer("item", "room", "b")
	w.globals.count.data = 8
	var first := store.finish()
	check.call(first.has("generation") and not fake.frozen, str(first))
	if not first.has("generation"):
		return ""
	return first.generation


## A second save, and going back to the first. Returns the generation of the second, or nothing.
func branching(check: Callable, store: Store, fake: Fake, first: String) -> String:
	var w := store.world
	fake.disk = "late"
	# A store that is dropped while saving must finish the file and release its provider.
	var dropped := Store.new(store.campaign, true)
	dropped.provider = fake
	check.call(dropped.begin("dropped") == "" and fake.frozen, "Begin before dropping")
	dropped = null
	check.call(store.list_saves("dropped").size() == 1 and not fake.frozen,
			"Dropped store lost its save")
	var second := store.save("two")
	check.call(second.has("generation"), str(second))
	if not second.has("generation"):
		return ""
	var copy := store.save("auto", "auto")
	check.call(copy.growth < copy.bytes, "Reuse unchanged regions")
	fake.fail = true
	check.call(store.save("one").has("error") and not fake.frozen, "Abort seal")
	check.call(store.restore(first).has("error") and store.world == w,
			"Abort activation")
	fake.fail = false
	check.call(not store.restore(first).has("error") and fake.disk == "early",
			"Restore external")
	check.call(store.world.records.item.owner == "a" and store.world.globals.count.data == 4
			and store.world.globals.count.v == 2, "Detached capture")
	check.call(store.world.roots("away") == ["a"] and store.world.records.gone.removed,
			"Reload filtered region")
	return second.generation


## Saves whose definitions were removed or renamed.
func content(check: Callable, store: Store, first: String) -> void:
	store.world.definitions.erase("box")
	check.call(store.inspect(first).has("error"), "Missing content")
	store.world.definitions.replacement = 1
	store.migrate_content = func(staged: Store.World) -> String:
		for row: Variant in staged.records.values():
			if row is Dictionary and row.get("definition") == "box":
				row.definition = "replacement"
		return ""
	var migrated := store.inspect(first)
	check.call(migrated.has("state") and migrated.state.records.a.definition == "replacement",
			"Content remap")
	store.migrate_content = Callable()
	store.world.definitions.box = 1
	store.world.records.b.refs = ["absent"]
	check.call(store.save("invalid").has("error"), "Missing reference")


func legacy_format(check: Callable, store: Store, first: String) -> void:
	var legacy := store.metadata(first)
	legacy.erase("globals")
	legacy.format = 1
	var body := JSON.stringify(legacy)
	var name: String = legacy.id + "_" + body.sha256_text()
	check.call(Store._publish(store.root, body, name, body.sha256_text())
			and not store.restore(name).has("error") and not store.world.globals, "Legacy defaults")
	check.call(store.save("converted").has("generation") and store.metadata(name).format == 1,
			"Preserve original")


func spoil(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func damage(check: Callable, store: Store, first: String, second: String) -> void:
	var copy: String = store.list_saves("auto")[0].generation
	spoil(store.root + "pending_test", "{")
	spoil(store.root + copy, "{}")
	check.call(store.storage().pending == 1 and store.storage().invalid == 1
			and store.inspect(copy).has("error"), "Interrupted and corrupt")
	check.call(store.retire(second) and not store.list_saves("two")
			and not store.restore(first).has("error"), "Retain backup")
	check.call(store.metadata("../escape").is_empty() and store.save("../escape").has("error"),
			"Path rejected")


func scale(check: Callable, store: Store, first: String) -> void:
	for size: int in [100, 1000, 10000]:
		while store.world.records.size() < size:
			store.world.add("e" + str(store.world.records.size()), "box",
					"bench" + str(store.world.records.size() % 10), {})
		var sample := store.save("bench")
		check.call(sample.has("generation"), str(sample))
		if sample.has("generation"):
			var loaded := store.restore(sample.generation)
			check.call(loaded.has("load_us") and store.world.records.size() == size,
					"Scale round trip")
			print("SAVE_PROFILE ", size, " ", sample, " ", loaded)
	var bench: String = store.list_saves("bench")[0].generation
	var digest: String = store.metadata(bench).regions.bench0
	spoil(store.root + digest, "{}")
	check.call(store.restore(bench).has("error")
			and not store.restore(first).has("error"), "Corrupt region recovery")
