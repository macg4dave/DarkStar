class_name NpcMessages
extends RefCounted

# Deliveries in flight. A message is only an attempt until its recipient receives it.
const LIMIT := 64
var inbox := {}
var receipts := []
var serial := 0


func open(from: String, to: String, channel: String, entry: String, fact: Dictionary,
		now: int) -> Dictionary:
	serial += 1
	var row := {"id": serial, "from": from, "to": to, "channel": channel, "entry": entry,
		"v": fact.v, "at": fact.at, "c": fact.c, "sent": now, "status": "attempted", "received": 0}
	receipts.append(row)
	if receipts.size() > LIMIT:
		receipts.pop_front()
	return row


func queue(row: Dictionary) -> bool:
	if not inbox.has(row.to):
		inbox[row.to] = []
	if inbox[row.to].size() >= LIMIT:
		row.status = "failed"
		return false
	row.status = "queued"
	inbox[row.to].append(row)
	return true


func take(npc: String) -> Array:
	var rows: Array = inbox.get(npc, [])
	inbox.erase(npc)
	return rows


func snapshot() -> Dictionary:
	return {"serial": serial, "inbox": inbox.duplicate(true), "receipts": receipts.duplicate(true)}


func restore(data: Dictionary) -> void:
	var rows: Dictionary = NpcState.whole(data)
	serial = rows.serial
	inbox = rows.inbox
	receipts = rows.receipts


static func valid(data: Variant) -> bool:
	if (
			not data is Dictionary or not data.get("inbox") is Dictionary
			or not data.get("receipts") is Array or not data.has("serial")
	):
		return false
	var rows: Array = data.receipts.duplicate()
	for box: Variant in data.inbox.values():
		if not box is Array:
			return false
		rows.append_array(box)
	var fields := ["id", "from", "to", "channel", "entry", "v", "at", "c", "status"]
	return rows.all(
			func(row: Variant) -> bool: return row is Dictionary and row.has_all(fields))
