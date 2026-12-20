class_name PropHandle
extends MoveHandle
## Carries a RigidBody3D by steering its velocity, so it still bumps into things. Over a level
## surface in reach the item hovers where it would stand. Elsewhere it hangs in the air.

signal taken(at: Vector3)
signal dropped

## Physics layer of fixed things, which items are stood on.
const FIXED := 1
## Physics layer of loose things.
const LOOSE := 2
const ARM := 2.0
## Height an item is lifted to clear low things on the way, and how near its place it comes down.
const LIFT := 0.05
const REST := 0.003
const NEAR := 0.04
## An item just picked up may shift this much before it is lifted, or it would plough into what
## lies beside it.
const SLIDE := 0.005
## Things lower than this lie under an item. Higher up they are inside it, like pens in a cup.
const UNDER := 0.01
const PULL := 14.0
const MAX_SPEED := 1.5
## Gentle enough that things inside a cup stay there.
const MAX_PUSH := 12.0
const MAX_SPIN := 8.0
## Pull and top speed of an item shown in use, which has to keep up with the pointer.
const QUICK := 40.0
const MAX_SHOW := 4.0
const BESIDE := 0.15
## Only things smaller than this step aside. Nothing is held nearer to the eyes than ARM_LEAST.
const SMALL := 0.3
const ARM_LEAST := 0.3
## Fastest an item leaves the hand.
const TOSS := 2.0

## Stand the item up while it is held.
@export var upright := false
## Lift steeply tilted writing tools clear of their holder before moving sideways.
@export var draw_up := false
var _box: AABB
var _wanted: Basis
var _clear_height := -INF
## Height of the middle when picked up, until it has been lifted once.
var _rest_height := INF
## Where the item is wanted on this tick, when something shows it in use.
var _shown: Transform3D
var _showing := false
## This body and what it holds.
var _own: Array[RID] = []
@onready var body := get_parent() as RigidBody3D


func _ready() -> void:
	for shape: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
		var part := shape.transform * shape.shape.get_debug_mesh().get_aabb()
		_box = _box.merge(part) if _box.has_volume() else part


func take(at: Vector3) -> void:
	taken.emit(at)
	_wanted = body.global_basis.orthonormalized()
	if upright:
		_wanted = Basis(Vector3.UP, _wanted.get_euler().y)
	body.gravity_scale = 0
	body.can_sleep = false
	body.sleeping = false
	_own = _contents()
	_rest_height = (body.global_transform * _box.get_center()).y
	_clear_height = -INF
	if draw_up and absf(_wanted.x.y) > 0.5:
		var middle := body.global_transform * _box.get_center()
		_clear_height = middle.y + _box.get_longest_axis_size()


## Hold the item in one exact place for the next tick, such as a pen against a board. Returns
## false while a pen still has to be drawn out of its cup.
func present(pose: Transform3D) -> bool:
	_shown = pose
	_showing = (body.global_transform * _box.get_center()).y >= _clear_height - REST
	return _showing


func _follow_shown(delta: float) -> void:
	_showing = false
	var way := _shown.origin - body.global_position
	# Only fast when it is almost there, so that it does not sweep the desk on its way.
	var most := MAX_SHOW if way.length() < BESIDE else MAX_SPEED
	body.linear_velocity = (way * minf(QUICK, 0.8 / delta)).limit_length(most)
	_clear_height = -INF
	_turn_to(_shown.basis, QUICK, MAX_SPIN * 2, delta)


func follow(from: Vector3, ahead: Vector3, reach: float, delta: float) -> bool:
	if _showing:
		_follow_shown(delta)
		return true
	var middle := body.global_transform * _box.get_center()
	if middle.distance_to(from) > ARM + 1.0:
		return false
	var ray := PhysicsRayQueryParameters3D.create(from, from + ahead * ARM,
			FIXED | LOOSE if draw_up else FIXED)
	ray.exclude = [body.get_rid()]
	var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
	var goal := from + ahead * reach
	var rising := false
	if hit:
		var normal: Vector3 = hit.normal
		var spot: Vector3 = hit.position
		var gap := _extent(normal)
		if normal.y > 0.7:
			goal = spot + normal * (gap + REST)
			if not draw_up:
				goal.y += _step(goal)
			var aside := Vector2(goal.x - middle.x, goal.z - middle.z).length()
			if middle.y > _rest_height + LIFT * 0.6:
				_rest_height = INF
			if aside > (NEAR if _rest_height == INF else SLIDE):
				goal.y += LIFT
				rising = middle.y < goal.y - 0.01
		else:
			goal = from + ahead * minf(reach, maxf(0.2, from.distance_to(spot) - gap))
	if middle.y < _clear_height - REST:
		goal = Vector3(middle.x, _clear_height, middle.z)
	else:
		_clear_height = -INF
	if aside and _box.get_longest_axis_size() < SMALL:
		goal = _beside(from, ahead, minf(reach, from.distance_to(hit.position) if hit else reach))
		rising = false
	var way := goal - middle
	if rising:
		# Up first, or it catches on what stands beside it.
		way = Vector3(0, way.y, 0)
	# Never faster than it can stop from in the distance left.
	# Limit hand force on heavier objects without making small stationery twitchy.
	var acceleration := MAX_PUSH / maxf(1.0, sqrt(body.mass / 0.35))
	if upright:
		# Keep the contents seated during descent and braking.
		acceleration = minf(acceleration, 7.0)
	var pace := minf(minf(way.length() * PULL, sqrt(acceleration * way.length())), MAX_SPEED)
	body.linear_velocity = body.linear_velocity.move_toward(
		way.normalized() * pace, acceleration * delta)
	_turn_to(_wanted, PULL, MAX_SPIN, delta)
	return true


## Low and to the right of the line of sight, in front of what is aimed at.
func _beside(from: Vector3, ahead: Vector3, reach: float) -> Vector3:
	var right := ahead.cross(Vector3.UP).normalized()
	var low := ahead.cross(right).normalized()
	var clear := _box.get_longest_axis_size() * 0.6 + 0.03
	return from + ahead * maxf(ARM_LEAST, reach - clear) + right * clear + low * clear * 0.6


func _turn_to(wanted: Basis, pull: float, most: float, delta: float) -> void:
	var turned := (
			wanted * body.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	if turned.w < 0:
		turned = -turned
	var angle := turned.get_angle()
	body.angular_velocity = Vector3.ZERO
	if angle > 0.001:
		body.angular_velocity = turned.get_axis() * minf(angle * pull,
				minf(most, angle / delta))


func turn(angle: float) -> void:
	_wanted = Basis(Vector3.UP, angle) * _wanted


func let_go() -> void:
	body.gravity_scale = 1
	body.can_sleep = true
	body.linear_velocity = body.linear_velocity.limit_length(TOSS)
	dropped.emit()


func _contents() -> Array[RID]:
	var found: Array[RID] = [body.get_rid()]
	var query := _footprint(body.global_transform * _box.get_center() + Vector3.UP * UNDER)
	for touch in body.get_world_3d().direct_space_state.intersect_shape(query):
		found.append(touch.rid)
	return found


## How much higher the item must stand because of low things in its place, such as a disk or
## paper. Pressing on down to the surface would force thin things through its walls.
func _step(goal: Vector3) -> float:
	var query := _footprint(goal + Vector3.UP * LIFT)
	query.motion = Vector3.DOWN * LIFT
	query.exclude = _own
	var free := body.get_world_3d().direct_space_state.cast_motion(query)
	# Something taller already stands there, so the item bumps into it as before.
	if free.is_empty() or free[0] <= 0.0:
		return 0.0
	return LIFT * (1.0 - free[0])


func _footprint(middle: Vector3) -> PhysicsShapeQueryParameters3D:
	var form := BoxShape3D.new()
	form.size = _box.size
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = form
	query.transform = Transform3D(body.global_basis.orthonormalized(), middle)
	query.collision_mask = LOOSE
	query.exclude = [body.get_rid()]
	return query


## Half the size of the item as it stands, measured along a direction.
func _extent(along: Vector3) -> float:
	var half := _box.size / 2
	var way := body.global_basis.orthonormalized().inverse() * along
	return absf(way.x) * half.x + absf(way.y) * half.y + absf(way.z) * half.z
