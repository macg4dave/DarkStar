class_name OfficePendant
extends MoveHandle
## The ceiling light hangs on its cord from the rose. Hold the lampshade and drag it to lean it on
## its cord. Let go and it swings from there, at the speed it was moving, then settles. The light
## moves with the bulb, so shadows sway with it. A swing is not saved.

## Metres from the top of the cord to the weight of the shade, which sets how fast it swings.
const LENGTH := 0.3
const GRAVITY := 9.8
## How quickly a swing dies down, per second.
const DAMPING := 0.35
## The furthest it may lean, in radians, before the shade would touch the ceiling.
const WIDEST := 0.5
## How quickly the shade catches up with the hand, per second.
const GRIP := 12.0

var item: Interactable
## Lean of the cord away from straight down, towards +x and +z, and how fast it changes.
var lean := Vector2.ZERO
var speed := Vector2.ZERO
## Whether a hand holds it.
var held := false
var _swing := Node3D.new()
var _meshes: Array[MeshInstance3D] = []
var _light: Light3D
## Where the meshes and the light are, seen from the swing while it hangs still.
var _rests: Array[Transform3D] = []
var _light_rest: Vector3
## The grabbed point, seen from the swing.
var _grab: Vector3


## Block holds the model. Top is the top of the cord in it, where the shade hangs from. Meshes are
## the parts below the rose.
func setup(block: Node3D, top: Vector3, meshes: Array[MeshInstance3D], light: Light3D,
		shade_centre: Vector3, shade_size: Vector3) -> void:
	turns = false
	_swing.name = "Swing"
	_swing.position = top
	block.add_child(_swing)
	_meshes = meshes
	for mesh in meshes:
		_rests.append(_swing.global_transform.affine_inverse() * mesh.global_transform)
	_light = light
	_light_rest = _swing.to_local(light.global_position)
	var body := OfficeControl.target(_swing, "Lampshade", _swing.to_local(shade_centre),
			shade_size)
	item = Interactable.make("office_lampshade", "office_lampshade", "Lampshade")
	var swing := InteractionAction.make(&"swing", "Swing")
	swing.mode = InteractionAction.Mode.MOVE
	item.actions.append(swing)
	body.add_child(item)
	name = "Handle"
	body.add_child(self)


func take(at: Vector3) -> void:
	held = true
	# The swing turns with the shade, so this is where the point is while it hangs still.
	_grab = _swing.to_local(at)


func follow(from: Vector3, ahead: Vector3, reach: float, delta: float) -> bool:
	var hand := from + ahead * reach - _swing.global_position
	var rest := _grab.normalized()
	var wanted := hand.normalized()
	# The turn that takes the grabbed point towards the hand, without twisting the cord.
	var axis := rest.cross(wanted)
	var angle := rest.angle_to(wanted)
	var flat := Vector2(axis.z, -axis.x)
	var goal := (flat.normalized() * angle if flat.length() > 0.0001 else Vector2.ZERO)
	var next := lean.lerp(goal.limit_length(WIDEST), 1.0 - exp(-GRIP * delta))
	speed = (next - lean) / maxf(delta, 0.001)
	lean = next
	_place()
	return true


func let_go() -> void:
	held = false


func _physics_process(delta: float) -> void:
	if held or (lean == Vector2.ZERO and speed == Vector2.ZERO):
		return
	var angle := lean.length()
	var pull := lean / angle * sin(angle) if angle > 0.0 else Vector2.ZERO
	speed += (-GRAVITY / LENGTH * pull - DAMPING * speed) * delta
	lean = (lean + speed * delta).limit_length(WIDEST)
	if lean.length() < 0.0005 and speed.length() < 0.002:
		lean = Vector2.ZERO
		speed = Vector2.ZERO
	_place()


## Turning about this axis moves the bottom of the cord towards the lean.
func _axis() -> Vector3:
	var angle := lean.length()
	return Vector3(-lean.y, 0, lean.x) / angle if angle > 0.0 else Vector3.UP


func _place() -> void:
	_swing.global_basis = Basis(_axis(), lean.length())
	for i in _meshes.size():
		_meshes[i].global_transform = _swing.global_transform * _rests[i]
	_light.global_position = _swing.to_global(_light_rest)
