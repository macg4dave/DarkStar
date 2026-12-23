extends Node3D
## Draws both curtains along the rail together, and passes on how much light and noise they let by.

signal opening_changed(fraction: float)

## Seconds to draw them from end to end.
const DRAW := 1.9

@export var dusk: Light3D
var panels: Array[OfficeCurtain] = []
var targets: Array[StaticBody3D] = []
var opening := 1.0
var daylight: float
var motion: Tween


func _ready() -> void:
	daylight = dusk.light_energy
	for side: int in [-1, 1]:
		var cloth := OfficeCurtain.new()
		cloth.hang(side)
		add_child(cloth)
		panels.append(cloth)
		var body := StaticBody3D.new()
		# Only the pointer meets this box. The cloth itself gives way to things.
		body.collision_layer = PropHandle.AIM
		body.collision_mask = 0
		body.name = "LeftCurtain" if side < 0 else "RightCurtain"
		ItemShape.add_box(body, Vector3.ONE)
		add_child(body)
		targets.append(body)
		var item := OfficeControl.make(body, "Curtains", "Open", "Close", true)
		item.changed.connect(_move.bind(item))
		item.restored.connect(_restore.bind(item))
	_set_opening(1.0)


func _restore(item: Interactable) -> void:
	if motion:
		motion.kill()
	_set_opening(float(item.state.on))
	for cloth in panels:
		cloth.settle(opening)


func _move(_action: InteractionAction, _decision: Dictionary, item: Interactable) -> void:
	for target in targets:
		(target.get_node("Interactable") as Interactable).state.on = item.state.on
	if motion:
		motion.kill()
	motion = create_tween().set_trans(Tween.TRANS_SINE)
	motion.tween_method(_set_opening, opening, float(item.state.on), DRAW)


func _set_opening(value: float) -> void:
	opening = value
	opening_changed.emit(value)
	dusk.light_energy = daylight * lerpf(0.16, 1.0, value)
	var width := OfficeCurtain.width(value)
	for i in 2:
		var side := 2 * i - 1
		panels[i].opening = value
		targets[i].position = Vector3(side * (OfficeCurtain.END - width * 0.5),
				OfficeCurtain.TOP - OfficeCurtain.DROP / 2, OfficeCurtain.DEPTH)
		var hit := targets[i].get_child(0) as CollisionShape3D
		(hit.shape as BoxShape3D).size = Vector3(width, OfficeCurtain.DROP, 0.08)
