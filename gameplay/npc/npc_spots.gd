class_name NpcSpots
extends RefCounted

# Activity locations, their capabilities and exclusive reservations. Holds no references to scenes.
var rows := {}
var _index := {}
var _devices := {}
var _holders := {}
var _held := {}


func add(id: String, row: Dictionary) -> bool:
	if rows.has(id) or not row.has_all(["place", "capabilities"]):
		return false
	var spot := {"place": "", "position": Vector3.ZERO, "pose": Vector3.ZERO, "facing": 0.0,
		"capabilities": [],
		"capacity": 1, "slots": [], "device": "", "needs": {}, "permission": ""}
	spot.merge(row, true)
	rows[id] = spot
	_holders[id] = {}
	if spot.device:
		_devices[spot.device] = id
	for key: Variant in spot.capabilities:
		if not _index.has(String(key)):
			_index[String(key)] = {}
		_index[String(key)][id] = true
	return true


func remove(id: String) -> void:
	if not rows.has(id):
		return
	for npc: String in _holders[id].keys():
		release(npc)
	for key: Variant in rows[id].capabilities:
		_index[String(key)].erase(id)
	_devices.erase(rows[id].device)
	_holders.erase(id)
	rows.erase(id)


func offering(capability: String) -> Array:
	return _index.get(capability, {}).keys()


func for_device(device: String) -> String:
	return _devices.get(device, "")


func offers(id: String, capability: String) -> bool:
	return _index.get(capability, {}).has(id)


func free_for(id: String, npc: String) -> bool:
	return rows.has(id) and (_holders[id].has(npc) or _holders[id].size() < rows[id].capacity)


# One reservation per NPC. Taking another releases the first.
func reserve(id: String, npc: String, preferred := 0) -> bool:
	if not free_for(id, npc):
		return false
	if _held.get(npc, "") == id:
		return true
	release(npc)
	var slot := preferred
	var taken: Array = _holders[id].values() if rows[id].slots else []
	if slot in taken:
		slot = 0
	while slot < rows[id].slots.size() and slot in taken:
		slot += 1
	_holders[id][npc] = slot
	_held[npc] = id
	return true


func release(npc: String) -> void:
	var id: String = _held.get(npc, "")
	if id:
		_holders[id].erase(npc)
		_held.erase(npc)


func held(npc: String) -> String:
	return _held.get(npc, "")


func holders(id: String) -> Array:
	return _holders.get(id, {}).keys()


func clear_holders() -> void:
	_held.clear()
	for id: String in _holders:
		_holders[id] = {}


func slot_of(id: String, npc: String) -> int:
	return _holders.get(id, {}).get(npc, 0)


func offset(id: String, npc: String) -> Vector3:
	var slot := slot_of(id, npc)
	return rows[id].slots[slot] if slot < rows[id].slots.size() else Vector3.ZERO
