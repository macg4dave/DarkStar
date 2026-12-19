class_name NpcSession
extends RefCounted

# Composition root for one campaign: clock, records, saves and NPC service.
signal capturing(world: RefCounted)
signal restored(world: RefCounted)

const Scope = preload("res://core/sim_scope.gd")
const Store = preload("res://core/save_store.gd")
var scope := Scope.new()
var store: Store
var service: NpcService


func _init(registry: ContentRegistry, campaign: String, development := false,
		random_seed := 0) -> void:
	store = Store.new(campaign, development)
	store.world.register_content(registry, 1)
	store.world.component("pose", 1, Store.World.valid_pose)
	store.world.component("interaction", 1, func(data: Variant) -> bool: return data is Dictionary)
	scope.bind(store.world)
	service = NpcService.new(scope, registry, store.world, random_seed)
	store.capture = _capture


func _capture(world: Store.World) -> String:
	var error := scope.capture(world)
	if error == "":
		error = service.capture(world)
	if error == "":
		capturing.emit(world)
	return error


func save(slot: String) -> Dictionary:
	return store.save(slot)


# Everything is checked before the running campaign is touched.
func restore(generation: String) -> String:
	var staged := store.inspect(generation)
	if staged.has("error"):
		return staged.error
	var error: String = service.preflight(staged.state).get("error", "")
	if error:
		return error
	var result := store.restore(generation)
	if result.has("error"):
		return result.error
	if not scope.load_state(store.world):
		return "Clock state rejected"
	error = service.load_state(store.world)
	if error == "":
		restored.emit(store.world)
	return error
