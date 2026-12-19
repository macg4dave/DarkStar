class_name NpcMemory
extends RefCounted

# What one NPC believes. Facts are keyed subject:property and may be wrong or out of date.
const FRESH := 12 * 60 * 60000


static func key(who: String, what: String) -> String:
	return who + ":" + what


static func subject(entry: String) -> String:
	return entry.get_slice(":", 0)


static func property(entry: String) -> String:
	return entry.get_slice(":", 1)


# Beliefs mix types, and comparing a string with a boolean is an error in GDScript.
static func same(a: Variant, b: Variant) -> bool:
	var numeric := (a is int or a is float) and (b is int or b is float)
	return (numeric or typeof(a) == typeof(b)) and a == b


# Returns true when the believed value changed. Older evidence never replaces newer evidence.
static func learn(npc: NpcState, entry: String, value: Variant, at: int, source: String,
		confidence := 1.0) -> bool:
	var old: Dictionary = npc.facts.get(entry, {})
	if not old.is_empty() and at < old.at:
		return false
	var repeated: bool = not old.is_empty() and same(old.v, value)
	if repeated and at - old.at < NpcSchedule.MINUTE and old.c >= confidence:
		return false
	if old.is_empty() and npc.facts.size() >= NpcState.FACTS and not _forget(npc):
		return false
	npc.facts[entry] = {"v": value, "at": at, "from": source, "c": clampf(confidence, 0, 1),
		"told": old.told if repeated else []}
	return not repeated


static func _forget(npc: NpcState) -> bool:
	var oldest := ""
	for entry: String in npc.facts:
		if (
				npc.facts[entry].from != "authored"
				and (oldest == "" or npc.facts[entry].at < npc.facts[oldest].at)
		):
			oldest = entry
	return oldest != "" and npc.facts.erase(oldest)


static func recall(npc: NpcState, entry: String, now: int, age := FRESH) -> Variant:
	var fact: Dictionary = npc.facts.get(entry, {})
	if fact.is_empty() or (fact.from != "authored" and now - fact.at > age):
		return null
	return fact.v


# Most recent fact matching an activity trigger, or an empty string.
static func find(npc: NpcState, trigger: Dictionary, now: int) -> String:
	var best := ""
	for entry: String in npc.facts:
		var fact: Dictionary = npc.facts[entry]
		if (
				property(entry) == trigger.property and same(fact.v, trigger.value)
				and fact.c >= 0.3 and (fact.from == "authored" or now - fact.at <= FRESH)
		):
			if best == "" or fact.at > npc.facts[best].at:
				best = entry
	return best


# Newest fact worth telling someone who has not heard it from, or supplied it to, this NPC.
static func news(npc: NpcState, listener: String, now: int) -> String:
	var best := ""
	for entry: String in npc.facts:
		var fact: Dictionary = npc.facts[entry]
		if fact.from == "authored" or listener in fact.told or fact.from.ends_with(":"
				+ listener) or fact.c < 0.3 \
				or property(entry) == "place" or subject(
						entry) == listener or now - fact.at > FRESH:
			continue
		if best == "" or fact.at > npc.facts[best].at:
			best = entry
	return best
