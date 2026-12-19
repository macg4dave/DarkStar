extends NpcDigital

# TEST ADAPTER. Stands in for a guest mail and document service that does not exist yet.
# Keeps fictional records in memory and in the demo save. It never touches files, guests or
# networks.
const LIMIT := 256
var records := []
var offline := false
var accounts := {}


func available(account: String, _station: String) -> bool:
	return not offline and accounts.has(account)


func perform(request: Dictionary) -> String:
	if not available(request.account, request.station):
		return "Digital service unavailable"
	for row: Dictionary in records:
		if row.key == request.key:
			return ""
	if records.size() >= LIMIT:
		records.pop_front()
	records.append(request.duplicate())
	return ""


func capture(world: RefCounted) -> void:
	world.globals.demo_digital = {"v": 1, "data": records.duplicate(true)}


func restore(world: RefCounted) -> void:
	records = NpcState.whole(world.globals.get("demo_digital", {"data": []}).data)
