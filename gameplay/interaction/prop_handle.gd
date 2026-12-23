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
## Physics layer of boxes that only the pointer meets, such as the place of a curtain.
const AIM := 4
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
const MAX_FREE_SPEED := 2.2
const PULL_FREE := 18.0
const MAX_SPIN := 8.0
## Force-limited PD servo constants so contacts push back instead of clipping into tables.
const SERVO_TAU := 0.025
const MAX_GRIP_FORCE := 38.0
const MAX_ANG_ACCEL := 110.0
const MAX_GRIP_TORQUE := 6.0
## Vertical lift clamp offsets (metres) when holding Shift while dragging.
const LIFT_MIN_Y := 0.05
const LIFT_MAX_ABOVE_EYES := 0.75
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
## Current horizontal drag plane height so crossing a table edge does not lurch in depth.
var _plane_y := 0.0
## Set once the player adjusts height with Shift so the object stays at that height while dragging.
var _height_locked := false
## Local offset from bounding-box center to where the object was grabbed.
var _grab_offset := Vector3.ZERO
## Whether Shift vertical-lift mode is currently active.
var lifting := false
## Where the item is wanted on this tick, when something shows it in use.
var _shown: Transform3D
var _showing := false
## This body and what it holds.
var _own: Array[RID] = []
@onready var body := get_parent() as RigidBody3D


func _ready() -> void:
	_box = ItemShape.join(ItemShape.boxes(body))


func take(at: Vector3) -> void:
	taken.emit(at)
	_wanted = body.global_basis.orthonormalized()
	var is_sheet := body is LooseProp and (body as LooseProp).sheet
	if upright or is_sheet:
		_wanted = Basis(Vector3.UP, _wanted.get_euler().y)
	if is_sheet:
		body.axis_lock_angular_x = true
		body.axis_lock_angular_z = true
		# Collide with desk/walls while held, but slide cleanly out from under resting props.
		body.collision_layer = 0
		body.collision_mask = FIXED
	body.gravity_scale = 0.0
	body.can_sleep = false
	body.sleeping = false
	_own = _contents()
	var middle := body.global_transform * _box.get_center()
	_rest_height = middle.y
	_plane_y = middle.y
	_height_locked = false
	lifting = false
	magnet = Vector3.INF
	var local := body.global_basis.orthonormalized().inverse() * (at - middle)
	var half := _box.size * 0.5
	_grab_offset = local.clamp(-half, half)
	_clear_height = -INF
	if draw_up and absf(_wanted.x.y) > 0.5:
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
		lifting = false
		_follow_shown(delta)
		return true
	var middle := body.global_transform * _box.get_center()
	if middle.distance_to(from) > ARM + 1.0:
		return false
	var world_offset := body.global_basis.orthonormalized() * _grab_offset
	var ray := PhysicsRayQueryParameters3D.create(from, from + ahead * ARM,
			FIXED | LOOSE if draw_up else FIXED)
	ray.exclude = [body.get_rid()]
	var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
	var goal := from + ahead * reach
	var rising := false
	lifting = Input.is_key_pressed(KEY_SHIFT)
	if magnet.is_finite() and not lifting:
		goal = magnet
		_plane_y = goal.y
		_rest_height = INF
	elif lifting:
		goal = _vertical_goal(from, ahead, middle, world_offset)
		_plane_y = goal.y
		_height_locked = true
		_rest_height = INF
	elif _height_locked:
		goal = _plane_goal(from, ahead, reach, hit, world_offset, _plane_y)
		if hit and (hit.normal as Vector3).y > 0.7:
			var floor_y := (hit.position as Vector3).y + _extent(hit.normal as Vector3) + REST
			if floor_y > goal.y:
				goal.y = floor_y
		_grab_offset = _grab_offset.move_toward(Vector3.ZERO, delta * 0.18)
	elif hit and (hit.normal as Vector3).y > 0.7:
		var normal: Vector3 = hit.normal
		var spot: Vector3 = hit.position
		var gap := _extent(normal)
		var surface_y := spot.y + gap + REST
		goal = Vector3(spot.x - world_offset.x, surface_y, spot.z - world_offset.z)
		if not draw_up:
			goal.y += _step(goal)
		_plane_y = lerpf(_plane_y, goal.y, minf(1.0, delta * 14.0))
		var aside_dist := Vector2(goal.x - middle.x, goal.z - middle.z).length()
		if middle.y > _rest_height + LIFT * 0.6:
			_rest_height = INF
		if aside_dist > (NEAR if _rest_height == INF else SLIDE):
			goal.y += LIFT
			rising = middle.y < goal.y - 0.01
		_grab_offset = _grab_offset.move_toward(Vector3.ZERO, delta * 0.18)
	else:
		goal = _plane_goal(from, ahead, reach, hit, world_offset, _plane_y + LIFT)
		_grab_offset = _grab_offset.move_toward(Vector3.ZERO, delta * 0.18)
	if middle.y < _clear_height - REST:
		goal = Vector3(middle.x, _clear_height, middle.z)
	else:
		_clear_height = -INF
	if aside and _box.get_longest_axis_size() < SMALL:
		goal = _beside(from, ahead, minf(reach, from.distance_to(hit.position) if hit else reach))
		rising = false
	if not magnet.is_finite():
		var floor_y := _support_floor(goal, middle)
		if floor_y > goal.y:
			goal.y = floor_y
	var is_sheet := body is LooseProp and (body as LooseProp).sheet
	var way := goal - middle
	if rising and not is_sheet:
		# Up first, or it catches on what stands beside it; sheets slide horizontally out from under props.
		way = Vector3(0, way.y, 0)
	var max_accel := MAX_PUSH / maxf(1.0, sqrt(body.mass / 0.35))
	if is_sheet:
		max_accel = 25.0
	if upright:
		# Keep the contents seated during descent and braking.
		max_accel = minf(max_accel, 7.0)
	var dist := way.length()
	var pull := PULL if upright else PULL_FREE
	var top_speed := MAX_SPEED if upright else MAX_FREE_SPEED
	var pace := minf(minf(dist * pull, sqrt(max_accel * dist)), top_speed)
	var desired := way.normalized() * pace if dist > 0.0001 else Vector3.ZERO
	var tau := maxf(SERVO_TAU, delta)
	var accel := ((desired - body.linear_velocity) / tau).limit_length(max_accel)
	if is_sheet:
		# A 5g sheet has too little mass for F=ma to beat static friction without overshooting;
		# steering velocity smoothly keeps Jolt contacts intact with zero fling.
		body.linear_velocity = body.linear_velocity.move_toward(
				desired.limit_length(1.2), 24.0 * delta)
	else:
		var grip_force := (accel * body.mass).limit_length(MAX_GRIP_FORCE)
		body.apply_central_force(grip_force)
	_turn_to(_wanted, PULL, MAX_SPIN, delta)
	return true


## Project the pointer ray onto a vertical plane facing the camera for Shift vertical lifting.
func _vertical_goal(from: Vector3, ahead: Vector3, middle: Vector3,
		world_offset: Vector3) -> Vector3:
	var face := Vector3(from.x - middle.x, 0.0, from.z - middle.z)
	if face.length_squared() < 0.0001:
		face = Vector3(-ahead.x, 0.0, -ahead.z)
	if face.length_squared() < 0.0001:
		face = Vector3.FORWARD
	var plane := Plane(face.normalized(), middle)
	var hit_pt: Variant = plane.intersects_ray(from, ahead)
	if hit_pt == null:
		return middle
	var target_y := clampf((hit_pt as Vector3).y - world_offset.y, LIFT_MIN_Y,
			from.y + LIFT_MAX_ABOVE_EYES)
	return Vector3(middle.x, target_y, middle.z)


## Prevent dragging or lowering a held object into a fixed horizontal tabletop directly below it.
func _support_floor(goal: Vector3, middle: Vector3) -> float:
	var gap := _extent(Vector3.UP)
	var ray := PhysicsRayQueryParameters3D.create(
			Vector3(goal.x, maxf(middle.y, goal.y) + 0.08, goal.z),
			Vector3(goal.x, goal.y - gap - 0.06, goal.z), FIXED)
	ray.exclude = [body.get_rid()]
	var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit and (hit.normal as Vector3).y > 0.7:
		return (hit.position as Vector3).y + gap + REST
	return -INF


## Glide on a horizontal plane at `plane_y` so height stays locked or crossing gaps never lurches.
func _plane_goal(from: Vector3, ahead: Vector3, reach: float, hit: Dictionary,
		world_offset: Vector3, plane_y: float) -> Vector3:
	var plane := Plane(Vector3.UP, plane_y)
	var hit_pt: Variant = plane.intersects_ray(from, ahead)
	var max_dist := ARM
	if hit:
		var gap := _extent(hit.normal as Vector3)
		max_dist = minf(max_dist, maxf(0.2, from.distance_to(hit.position as Vector3) - gap))
	if hit_pt != null:
		var pt: Vector3 = hit_pt
		var dist := from.distance_to(pt)
		if dist <= max_dist and ahead.dot(pt - from) > 0.0:
			return Vector3(pt.x - world_offset.x, pt.y, pt.z - world_offset.z)
	return from + ahead * minf(reach, max_dist)


## Surface landing point directly beneath the held item for the 3D drop indicator.
func drop_spot() -> Dictionary:
	var middle := body.global_transform * _box.get_center()
	var bottom := middle.y - _extent(Vector3.UP)
	var ray := PhysicsRayQueryParameters3D.create(
			middle, middle + Vector3.DOWN * 3.0, FIXED | LOOSE)
	ray.exclude = _own
	var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit:
		return {}
	return {
		"from": Vector3(middle.x, bottom, middle.z),
		"to": hit.position as Vector3,
		"normal": hit.normal as Vector3,
		"radius": clampf(maxf(_box.size.x, _box.size.z) * 0.5, 0.025, 0.25),
	}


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
	var desired := Vector3.ZERO
	if angle > 0.001:
		desired = turned.get_axis() * minf(angle * pull, minf(most, angle / delta))
	if body is LooseProp and (body as LooseProp).sheet:
		body.angular_velocity = body.angular_velocity.move_toward(desired, MAX_ANG_ACCEL * delta)
		return
	var tau := maxf(SERVO_TAU, delta * 2.0)
	var ang_accel := ((desired - body.angular_velocity) / tau).limit_length(MAX_ANG_ACCEL)
	var basis := body.global_basis.orthonormalized()
	var local_accel := basis.inverse() * ang_accel
	var s := _box.size.max(Vector3.ONE * 0.006)
	var inv12 := body.mass / 12.0
	var local_torque := Vector3(
			local_accel.x * inv12 * (s.y * s.y + s.z * s.z),
			local_accel.y * inv12 * (s.x * s.x + s.z * s.z),
			local_accel.z * inv12 * (s.x * s.x + s.y * s.y))
	body.apply_torque((basis * local_torque).limit_length(MAX_GRIP_TORQUE))


func turn(angle: float) -> void:
	_wanted = Basis(Vector3.UP, angle) * _wanted


func let_go() -> void:
	lifting = false
	_height_locked = false
	magnet = Vector3.INF
	body.axis_lock_angular_x = false
	body.axis_lock_angular_z = false
	if body is LooseProp and (body as LooseProp).sheet:
		body.collision_layer = LOOSE
		body.collision_mask = FIXED | LOOSE
	body.gravity_scale = 1
	body.can_sleep = true
	body.linear_velocity = body.linear_velocity.limit_length(TOSS)
	body.angular_velocity = body.angular_velocity.limit_length(3.0)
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
