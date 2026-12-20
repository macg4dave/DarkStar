class_name SampleState
extends Node

signal changed(entity_id: String, value: int)

var definition: SampleDefinition
var entity_id: String
var value: int


func configure(source: SampleDefinition, identity: String) -> bool:
	if definition or not source or identity.strip_edges().is_empty():
		return false
	definition = source
	entity_id = identity
	value = source.initial
	return true


func advance(rng: RandomNumberGenerator) -> void:
	value += rng.randi_range(1, 10)
	changed.emit(entity_id, value)


func snapshot() -> Dictionary:
	return {"version": 1, "entity": entity_id, "definition": String(definition.id), "value": value}
