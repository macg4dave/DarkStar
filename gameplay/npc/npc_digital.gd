class_name NpcDigital
extends RefCounted

# Contract for game-owned digital services. This base refuses everything.
# Requests contain only IDs, an operation below and a stable key, so a retry must not create a
# second record. Implementations must never reach host files, real accounts or external networks.
const OPERATIONS: Array[String] = ["read_messages", "send_message", "update_document", "log_access"]


func available(_account: String, _station: String) -> bool:
	return false


# Returns an error text or an empty string. Request keys: op, account, station, npc, activity,
# subject, at, key.
func perform(_request: Dictionary) -> String:
	return "Digital service unavailable"
