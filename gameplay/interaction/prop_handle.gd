class_name PropHandle
extends MoveHandle
## Carries a RigidBody3D by steering its velocity, so it still bumps into things. Over a level
## surface in reach the item hovers where it would stand. Elsewhere it hangs in the air.

## Physics layer of fixed things, which items are stood on.
const FIXED := 1
## Physics layer of loose things.
const LOOSE := 2
const ARM := 2.0
## Height an item is lifted to clear low things on the way, and how near its place it comes down.
const LIFT := 0.05
const REST := 0.003
const NEAR := 0.04
const PULL := 14.0
const MAX_SPEED := 1.5
## Gentle enough that things inside a cup stay there.
const MAX_PUSH := 12.0
const MAX_SPIN := 8.0
## Fastest an item leaves the hand.
const TOSS := 2.0
## Ticks to wait for a clear place before becoming solid anyway.
const PATIENCE := 30

## Stand the item up while it is held.
@export var upright := false
## Pass through other loose things while held, such as a pen drawn out of a cup.
@export var slips := false
var _box: AABB
var _wanted: Basis
var _waited := 0
@onready var body := get_parent() as RigidBody3D


func _ready() -> void:
	set_physics_process(false)
	for shape: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
		var part := shape.transform * shape.shape.get_debug_mesh().get_aabb()
		_box = _box.merge(part) if _box.has_volume() else part


func take(_at: Vector3) -> void:
	_wanted = body.global_basis.orthonormalized()
	if upright:
		_wanted = Basis(Vector3.UP, _wanted.get_euler().y)
	body.gravity_scale = 0
	body.can_sleep = false
	body.sleeping = false
	if slips:
		set_physics_process(false)
		body.collision_mask = FIXED
		body.collision_layer = 0


func follow(from: Vector3, ahead: Vector3, reach: float, delta: float) -> bool:
	var middle := body.global_transform * _box.get_center()
	if middle.distance_to(from) > ARM + 1.0:
		return false
	var ray := PhysicsRayQueryParameters3D.create(from, from + ahead * ARM,
			FIXED | LOOSE if slips else FIXED)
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
			var aside := Vector2(goal.x - middle.x, goal.z - middle.z).length()
			if aside > NEAR:
				goal.y += LIFT
				rising = middle.y < goal.y - 0.01
		else:
			goal = from + ahead * minf(reach, maxf(0.2, from.distance_to(spot) - gap))
	var way := goal - middle
	if rising:
		# Up first, or it catches on what stands beside it.
		way = Vector3(0, way.y, 0)
	# Never faster than it can stop from in the distance left.
	var pace := minf(minf(way.length() * PULL, sqrt(MAX_PUSH * way.length())), MAX_SPEED)
	body.linear_velocity = body.linear_velocity.move_toward(
		way.normalized() * pace, MAX_PUSH * delta)
	var turned := (
			_wanted * body.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	if turned.w < 0:
		turned = -turned
	var angle := turned.get_angle()
	body.angular_velocity = Vector3.ZERO
	if angle > 0.001:
		body.angular_velocity = turned.get_axis() * minf(angle * PULL,
				minf(MAX_SPIN, angle / delta))
	return true


func turn(angle: float) -> void:
	_wanted = Basis(Vector3.UP, angle) * _wanted


func let_go() -> void:
	body.gravity_scale = 1
	body.can_sleep = true
	body.linear_velocity = body.linear_velocity.limit_length(TOSS)
	if slips:
		_waited = 0
		set_physics_process(true)


## Become solid to loose things again once clear of them.
func _physics_process(_delta: float) -> void:
	_waited += 1
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = LOOSE
	query.exclude = [body.get_rid()]
	for shape: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
		query.shape = shape.shape
		query.transform = shape.global_transform
		var near := body.get_world_3d().direct_space_state.intersect_shape(query, 1)
		if near and _waited < PATIENCE:
			# Still reachable by hand, though others ignore it.
			body.collision_layer = LOOSE
			return
	body.collision_layer = LOOSE
	body.collision_mask = FIXED | LOOSE
	set_physics_process(false)


## Half the size of the item as it stands, measured along a direction.
func _extent(along: Vector3) -> float:
	var half := _box.size / 2
	var way := body.global_basis.orthonormalized().inverse() * along
	return absf(way.x) * half.x + absf(way.y) * half.y + absf(way.z) * half.z
