class_name StateMotion
extends Node

@export var field := "open"
@export var travel := Vector3.ZERO
@export var turn := Vector3.ZERO
@export var pivot := Vector3.ZERO
@onready var body := get_parent() as Node3D
var rest: Transform3D


func _ready() -> void:
	var item := body.get_node("Interactable") as Interactable
	var offset := Transform3D(Basis.IDENTITY, pivot)
	var motion := offset * Transform3D(Basis.from_euler(turn), travel) * offset.inverse()
	rest = body.transform * motion.inverse() if item.state.get(field, false) else body.transform
	item.changed.connect(func(_action: InteractionAction, _decision: Dictionary) -> void:
		body.transform = rest * motion if item.state.get(field, false) else rest
	)
