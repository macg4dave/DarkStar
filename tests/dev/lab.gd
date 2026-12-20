extends Node3D

var presses := 0
var accepting := false
var simulation_ticks := 0


func _physics_process(_delta: float) -> void:
	simulation_ticks += 1
	var down := Input.is_action_pressed("ui_accept")
	if down and not accepting:
		presses += 1
	accepting = down
