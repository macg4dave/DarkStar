class_name OfficeCasement
extends AnimatableBody3D
## The half of the window that opens. It turns outwards on its right edge and never shuts: pulled
## to, it still stands ajar.

## How far it has swung, from 0 when ajar to 1 when wide open.
signal swung(fraction: float)

## Degrees from shut.
const AJAR := 9.0
const WIDE := 82.0
## Degrees in a second.
const PACE := 55.0
## Where the stay is fixed to the sash, and the pin on the frame that it slides over, in the room.
const FOOT := Vector3(0.383, 0, -2.2)
const PIN := Vector3(0.3, 0, -2.165)
## The glazed frame, measured from the hinge.
const SASH := AABB(Vector3(-0.531, 0.997, 0.0), Vector3(0.531, 1.006, 0.04))

var item: Interactable
var stay: MeshInstance3D
var _stay_home: Transform3D


## Both models are drawn where they stand in the room with the window shut.
func fit(hinge: Vector3, sash: MeshInstance3D, arm: MeshInstance3D) -> void:
	name = "Casement"
	position = hinge
	sync_to_physics = false
	stay = arm
	_stay_home = arm.global_transform
	ItemShape.add_box(self, SASH.size, SASH.get_center())
	item = OfficeControl.make(self, "Window", "Open wide", "Pull to", false)
	item.position = SASH.get_center()
	item.models = [sash]
	item.changed.connect(set_physics_process.bind(true).unbind(2))
	item.restored.connect(_restore.bind(hinge))
	set_physics_process(false)


func _ready() -> void:
	# It moves, so the light baked into the room must not keep it.
	item.models[0].gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	item.models[0].reparent(self)
	_turn(-AJAR)


func fraction() -> float:
	return inverse_lerp(AJAR, WIDE, -rotation_degrees.y)


func _restore(hinge: Vector3) -> void:
	set_physics_process(false)
	position = hinge
	_turn(clampf(rotation_degrees.y, -WIDE, -AJAR))


func _physics_process(delta: float) -> void:
	var target := -WIDE if item.state.on else -AJAR
	var next := move_toward(rotation_degrees.y, target, PACE * delta)
	var pose := Transform3D(Basis(Vector3.UP, deg_to_rad(next)), position)
	# Things on the sill outside stop it, and it stays where it met them.
	if not ItemShape.clear(self, pose, PropHandle.LOOSE):
		item.state.on = not item.state.on
		set_physics_process(false)
		return
	_turn(next)
	if next == target:
		set_physics_process(false)


func _turn(degrees: float) -> void:
	rotation_degrees = Vector3(0, degrees, 0)
	var foot := position + basis * (FOOT - position)
	var way := PIN - foot
	# The arm is drawn pointing left from its foot.
	var turned := Basis(Vector3.UP, atan2(way.z, -way.x))
	stay.global_transform = Transform3D(turned, foot - turned * FOOT) * _stay_home
	swung.emit(fraction())
