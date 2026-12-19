class_name NpcState
extends RefCounted

# Mutable state for one individual. Only fields in snapshot() persist.
enum Detail {
	FULL,
	REDUCED,
	ABSTRACT,
}
const VERSION := 1
const FACTS := 48
const SHAPE := {"appearance": TYPE_STRING, "place": TYPE_STRING, "position": TYPE_ARRAY,
	"plan": TYPE_DICTIONARY,
	"suspended": TYPE_DICTIONARY, "step_at": TYPE_INT, "think_at": TYPE_INT, "sense_at": TYPE_INT,
	"job": TYPE_INT,
	"serial": TYPE_INT, "cooldowns": TYPE_DICTIONARY, "facts": TYPE_DICTIONARY,
	"relations": TYPE_DICTIONARY,
	"changes": TYPE_ARRAY, "cancelled": TYPE_DICTIONARY, "duties": TYPE_ARRAY,
	"account": TYPE_DICTIONARY,
	"counts": TYPE_DICTIONARY}

var id: String
var definition: NpcDefinition
var archetype: NpcArchetype
var traits := {}
var permissions := {}
var responsibilities := {}
var appearance: String
var place: String
var position := Vector3.ZERO
var plan := {}
var suspended := {}
var step_at := 0
var think_at := 0
var sense_at := 0
var job := 0
var serial := 0
var cooldowns := {}
var facts := {}
var relations := {}
var changes := []
var cancelled := {}
var duties := []
var account := {}
var counts := {}
# Derived or transient.
var detail := Detail.ABSTRACT
var blocks: Array[Dictionary] = []
var booked := 0


func configure(entity: String, source: NpcDefinition, template: NpcArchetype,
		employer: NpcOrganisation) -> void:
	id = entity
	definition = source
	archetype = template
	traits = template.traits.merged(source.traits, true)
	for group: Array in [template.permissions, source.permissions,
		employer.grants(source.role, "permissions") if employer else []]:
		for key: Variant in group:
			permissions[String(key)] = true
	for group: Array in [template.responsibilities, source.responsibilities,
		employer.grants(source.role, "responsibilities") if employer else []]:
		for key: Variant in group:
			responsibilities[String(key)] = true
	compile()


func compile() -> void:
	blocks = NpcSchedule.compile(archetype.schedule + definition.schedule + changes)


func responsible(key: String) -> bool:
	return responsibilities.has(key) or key in duties


func seed_defaults() -> void:
	appearance = String(definition.appearance)
	place = String(definition.home)
	relations = definition.relationships.duplicate(true)
	account = definition.account.duplicate(true)
	for row in definition.knowledge:
		facts["%s:%s" % [row.subject, row.property]] = {"v": row.value, "at": 0, "from": "authored",
			"c": 1.0, "told": []}


func snapshot() -> Dictionary:
	var data := {}
	for key: String in SHAPE:
		data[key] = get(key)
	data.position = [position.x, position.y, position.z]
	return data.duplicate(true)


func restore(data: Dictionary) -> void:
	var rows: Dictionary = whole(data)
	for key: String in SHAPE:
		if key != "position":
			set(key, rows[key])
	position = Vector3(data.position[0], data.position[1], data.position[2])
	compile()


static func valid_relation(row: Variant) -> bool:
	if not row is Dictionary or not row.get("kinds") is Array:
		return false
	for key: String in ["familiarity", "trust"]:
		if not (row.get(key) is float or row.get(key) is int) or row[key] < 0 or row[key] > 1:
			return false
	return true


static func valid(data: Variant) -> bool:
	if not data is Dictionary or data.size() != SHAPE.size():
		return false
	for key: String in SHAPE:
		var value: Variant = data.get(key)
		if SHAPE[key] == TYPE_INT:
			if not (value is int or value is float) or value < 0 or value != floorf(value):
				return false
		elif typeof(value) != SHAPE[key]:
			return false
	if data.position.size() != 3 or not data.position.all(
			func(v: Variant) -> bool: return (v is float or v is int) and is_finite(v)):
		return false
	if data.facts.size() > FACTS:
		return false
	for fact: Variant in data.facts.values():
		if (
				not fact is Dictionary or not fact.has_all(["v", "at", "from", "c", "told"])
				or not fact.told is Array
		):
			return false
	if (
			not data.relations.values().all(valid_relation)
			or not NpcSchedule.problems(data.changes).is_empty()
	):
		return false
	return (
			data.plan.is_empty() or data.plan.has_all(
					["activity", "step", "serial", "since", "place", "position", "spot", "slot",
						"subject"])
	)


# JSON turns integers into floats. Restore whole numbers before use as ticks and indices.
static func whole(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			return int(value) if value == floorf(value) and absf(value) < 9e15 else value
		TYPE_ARRAY:
			return value.map(whole)
		TYPE_DICTIONARY:
			var copy := {}
			for key: Variant in value:
				copy[key] = whole(value[key])
			return copy
	return value
