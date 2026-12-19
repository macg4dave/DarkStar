extends ReflectionProbe
## Retake the room's reflections when its lighting changes. A probe is otherwise taken once, and
## shiny things keep showing a lamp that has been switched off.

## Smallest move that makes the engine take the probe again.
const NUDGE := 0.001

@export var lamps: Array[Light3D]
@export var curtains: Node
@onready var _home := position
var _aside := false
var _opening := -1.0


func _ready() -> void:
	for lamp in lamps:
		lamp.visibility_changed.connect(retake)


func _process(_delta: float) -> void:
	# Wait for the curtains to come to rest, since a retake draws the room six times.
	var opening: float = curtains.opening
	if opening != _opening and not (curtains.motion and curtains.motion.is_running()):
		_opening = opening
		retake()


func retake() -> void:
	_aside = not _aside
	position = _home + Vector3(0, NUDGE if _aside else 0.0, 0)
