class_name DeskLamp
extends AnimatableBody3D
## Lets the arm of the Poly Haven desk lamp bend. The model is one mesh made of separate pieces, so
## it is taken apart when the room loads. Two pairs of parallel rods keep the shade level, like
## the real thing. The arm bends in the plane x = 0 of the model and the post turns.

signal clamp_moved

enum Part {
	CLAMP,
	POST,
	LOW_SPRING,
	LOW_ROD,
	LOW_STAY,
	ELBOW,
	TOP_SPRING,
	TOP_ROD,
	TOP_STAY,
	HEAD,
}

## Pins of the model in metres. A stay runs beside its rod.
const LOW_PIN := Vector3(0, 0.024, 0)
const LOW_STAY_PIN := Vector3(0, 0.040, 0.032)
const ELBOW_PIN := Vector3(0, 0.370, 0.275)
const TOP_STAY_PIN := Vector3(0, 0.406, 0.280)
const WRIST_PIN := Vector3(0, 0.677, -0.073)
const SHADE := Vector3(0, 0.694, -0.199)
const LOW_SPRING: Array[Vector3] = [Vector3(0, 0.090, 0.001), Vector3(0, 0.191, 0.134)]
const TOP_SPRING: Array[Vector3] = [Vector3(0, 0.406, 0.278), Vector3(0, 0.515, 0.113)]
const SHADE_RADIUS := 0.1
## The bulb must outshine the lit shade around it.
const BULB_GLOW := 12.0
## Range of the lower rods from upright, and of the bend at the elbow.
const LOW_RANGE := Vector2(-0.1, 1.35)
const BEND_RANGE := Vector2(0.35, 2.7)
## Nearest the shade comes to the post.
const NEAREST := 0.13

## The lamp model in the room.
@export var model: Node3D
## Lights that travel with the shade.
@export var lights: Array[Light3D]
## Turn of the post, then the change of angle of the lower and upper rods, in radians.
var pose := Vector3.ZERO
var clamp_switch: StaticBody3D
var bulb: BaseMaterial3D
var _parts: Array[MeshInstance3D] = []
var _rest: Array[Transform3D] = []
var _low_shape: CollisionShape3D
var _top_shape: CollisionShape3D
var _head_shape: CollisionShape3D
@onready var item: Interactable = $Interactable


func _ready() -> void:
	sync_to_physics = false
	collision_layer = PropHandle.LOOSE
	collision_mask = 0
	global_transform = model.global_transform
	_take_apart(model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D)
	for light in lights:
		_rest.append(global_transform.affine_inverse() * light.global_transform)
	lights[0].visibility_changed.connect(_light_bulb)
	_light_bulb()
	_add_shapes()
	var slide := InteractionAction.new()
	slide.id = &"slide_clamp"
	slide.category = &"interaction"
	slide.mode = InteractionAction.Mode.MOVE
	slide.label = "Slide clamp along desk"
	item.actions.append(slide)
	item.restored.connect(func() -> void:
		var saved: Variant = item.state.get("pose")
		if saved is Array and saved.size() == 3:
			bend(Vector3(saved[0], saved[1], saved[2]))
		else:
			bend(Vector3.ZERO)
		clamp_moved.emit())
	bend(pose)


## Middle of the shade in the world.
func shade(at := pose) -> Vector3:
	return global_transform * (_turn(at) * (SHADE + _wrist_shift(at)))


func elbow(at := pose) -> Vector3:
	return global_transform * (_turn(at) * (ELBOW_PIN + _elbow_shift(at)))


## The pose that brings the shade closest to a point in the world.
func solve(goal: Vector3) -> Vector3:
	var at := global_transform.affine_inverse() * goal
	var away := maxf(NEAREST, Vector2(at.x, at.z).length())
	var turn := pose.x
	if Vector2(at.x, at.z).length() > 0.02:
		turn = atan2(-at.x, -at.z)
	var hang := SHADE - WRIST_PIN
	# From here y is up and x is towards the back, so angles run from upright.
	var wrist := Vector2(-away - hang.z - LOW_PIN.z, at.y - hang.y - LOW_PIN.y)
	var low := _flat(ELBOW_PIN - LOW_PIN)
	var top := _flat(WRIST_PIN - ELBOW_PIN)
	var long := low.length()
	var short := top.length()
	var span := clampf(wrist.length(), 0.2, long + short - 0.005)
	var open := acos(clampf((long * long + span * span - short * short) / (2 * long * span), -1, 1))
	var low_angle := clampf(_lean(wrist) + open, LOW_RANGE.x, LOW_RANGE.y)
	var rest := wrist - Vector2(sin(low_angle), cos(low_angle)) * long
	var top_angle := low_angle - clampf(low_angle - _lean(rest), BEND_RANGE.x, BEND_RANGE.y)
	return Vector3(turn, low_angle - _lean(low), top_angle - _lean(top))


func bend(to: Vector3) -> void:
	pose = to
	var turn := Transform3D(_turn(to))
	var low := Basis(Vector3.RIGHT, to.y)
	var top := Basis(Vector3.RIGHT, to.z)
	var elbow_shift := _elbow_shift(to)
	var head := turn * Transform3D(Basis.IDENTITY, _wrist_shift(to))
	_parts[Part.POST].transform = turn
	_parts[Part.LOW_ROD].transform = turn * _about(LOW_PIN, low)
	_parts[Part.LOW_STAY].transform = turn * _about(LOW_STAY_PIN, low)
	_parts[Part.ELBOW].transform = turn.translated_local(elbow_shift)
	_parts[Part.TOP_ROD].transform = turn * _about(ELBOW_PIN, top, elbow_shift)
	_parts[Part.TOP_STAY].transform = turn * _about(TOP_STAY_PIN, top, elbow_shift)
	_parts[Part.HEAD].transform = head
	_parts[Part.LOW_SPRING].transform = turn * _stretch(
		LOW_SPRING, LOW_SPRING[0], _about(LOW_PIN, low) * LOW_SPRING[1])
	_parts[Part.TOP_SPRING].transform = turn * _stretch(
		TOP_SPRING, TOP_SPRING[0] + elbow_shift,
		_about(ELBOW_PIN, top, elbow_shift) * TOP_SPRING[1])
	_low_shape.transform = _lower(to)
	_top_shape.transform = _upper(to)
	_head_shape.transform = head.translated_local(SHADE)
	for i in lights.size():
		lights[i].global_transform = global_transform * head * _rest[i]


func _lower(at: Vector3) -> Transform3D:
	var turn := _turn(at)
	return _along(turn * LOW_PIN, turn * (ELBOW_PIN + _elbow_shift(at)))


func _upper(at: Vector3) -> Transform3D:
	var turn := _turn(at)
	return _along(turn * (ELBOW_PIN + _elbow_shift(at)), turn * (WRIST_PIN + _wrist_shift(at)))


func fits(at: Vector3, offset := Vector3.ZERO) -> bool:
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.exclude = [get_rid()]
	if clamp_switch and not offset.is_zero_approx():
		query.exclude = [get_rid(), clamp_switch.get_rid()]
	query.shape = _head_shape.shape
	query.transform.origin = shade(at) + offset
	if space.intersect_shape(query, 1):
		return false
	query.shape = _low_shape.shape
	query.transform = (global_transform * _lower(at)).translated(offset)
	if space.intersect_shape(query, 1):
		return false
	query.shape = _top_shape.shape
	query.transform = (global_transform * _upper(at)).translated(offset)
	return space.intersect_shape(query, 1).is_empty()


## Remember the pose for saving.
func keep() -> void:
	item.state.pose = [pose.x, pose.y, pose.z]


func _light_bulb() -> void:
	bulb.emission_enabled = lights[0].visible


func _add_shapes() -> void:
	_add_box(Vector3(0.03, 0.09, 0.05)).position = Vector3(0, 0.046, 0.018)
	_low_shape = _add_box(Vector3(0.045, 0.045, LOW_PIN.distance_to(ELBOW_PIN)))
	_top_shape = _add_box(Vector3(0.045, 0.045, ELBOW_PIN.distance_to(WRIST_PIN)))
	var ball := SphereShape3D.new()
	ball.radius = SHADE_RADIUS
	_head_shape = _add_shape(ball)


func _add_box(size: Vector3) -> CollisionShape3D:
	var box := BoxShape3D.new()
	box.size = size
	return _add_shape(box)


func _add_shape(form: Shape3D) -> CollisionShape3D:
	var node := CollisionShape3D.new()
	node.shape = form
	add_child(node)
	return node


static func _turn(at: Vector3) -> Basis:
	return Basis(Vector3.UP, at.x)


static func _elbow_shift(at: Vector3) -> Vector3:
	var rod := ELBOW_PIN - LOW_PIN
	return Basis(Vector3.RIGHT, at.y) * rod - rod


static func _wrist_shift(at: Vector3) -> Vector3:
	var rod := WRIST_PIN - ELBOW_PIN
	return _elbow_shift(at) + Basis(Vector3.RIGHT, at.z) * rod - rod


static func _flat(way: Vector3) -> Vector2:
	return Vector2(way.z, way.y)


static func _lean(way: Vector2) -> float:
	return atan2(way.x, way.y)


## A turn about a pin, then a move.
static func _about(pin: Vector3, turned: Basis, shift := Vector3.ZERO) -> Transform3D:
	return Transform3D(turned, pin - turned * pin + shift)


static func _along(from: Vector3, to: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(to - from, Vector3.UP), (from + to) / 2)


## Carry a spring from its own two ends to new ones.
static func _stretch(ends: Array[Vector3], from: Vector3, to: Vector3) -> Transform3D:
	var was := Basis.looking_at(ends[1] - ends[0], Vector3.RIGHT)
	var now := Basis.looking_at(to - from, Vector3.RIGHT)
	var longer := from.distance_to(to) / ends[0].distance_to(ends[1])
	var turned := now * Basis.from_scale(Vector3(1, 1, longer)) * was.inverse()
	return Transform3D(turned, from - turned * ends[0])


## Which part a piece belongs to, from the middle of its box.
static func _sort(middle: Vector3, size: Vector3) -> Part:
	if middle.y > 0.66:
		return Part.HEAD
	if size.y > 0.3:
		if middle.y < 0.3:
			return Part.LOW_ROD if middle.y < 0.206 else Part.LOW_STAY
		return Part.TOP_ROD if middle.y < 0.542 else Part.TOP_STAY
	if middle.y > 0.5:
		return Part.TOP_ROD
	if middle.y > 0.44:
		return Part.TOP_SPRING
	if middle.y > 0.3:
		return Part.ELBOW
	if middle.y > 0.17:
		return Part.LOW_ROD
	if middle.y > 0.1:
		return Part.LOW_SPRING
	return Part.POST if middle.y > 0.005 else Part.CLAMP


func _take_apart(whole: MeshInstance3D) -> void:
	var meshes: Array[ArrayMesh] = []
	for part in Part.size():
		meshes.append(ArrayMesh.new())
	for surface in whole.mesh.get_surface_count():
		var finish := whole.get_active_material(surface)
		if finish.resource_name.ends_with("_light"):
			bulb = finish.duplicate() as BaseMaterial3D
			bulb.emission = Color(1, 0.83, 0.62)
			# The downloaded glow picture is black over the bulb.
			bulb.emission_texture = null
			bulb.emission_energy_multiplier = BULB_GLOW
			finish = bulb
		var arrays := whole.mesh.surface_get_arrays(surface)
		var sorted := _sort_triangles(
			arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array,
			arrays[Mesh.ARRAY_INDEX] as PackedInt32Array)
		for part: int in sorted:
			var tool := SurfaceTool.new()
			var mesh := ArrayMesh.new()
			arrays[Mesh.ARRAY_INDEX] = sorted[part]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			# Leaves out the points that this part does not use.
			tool.create_from(mesh, 0)
			tool.deindex()
			tool.index()
			tool.commit(meshes[part])
			var last := meshes[part].get_surface_count() - 1
			meshes[part].surface_set_material(last, finish)
	for part in Part.size():
		var node := MeshInstance3D.new()
		node.name = (Part.keys()[part] as String).to_pascal_case()
		node.mesh = meshes[part]
		node.layers = whole.layers
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(node)
		_parts.append(node)
	whole.hide()


## Group triangles into connected pieces, then pieces into parts.
func _sort_triangles(points: PackedVector3Array, index: PackedInt32Array) -> Dictionary:
	var seen: Dictionary[Vector3i, int] = {}
	var joined := PackedInt32Array()
	joined.resize(points.size())
	# Points that share a place belong together, though seams store them twice.
	for i in points.size():
		var place := Vector3i((points[i] * 20000).round())
		joined[i] = seen.get_or_add(place, i)
	for t in range(0, index.size(), 3):
		var first := _root(joined, index[t])
		for side: int in [1, 2]:
			var other := _root(joined, index[t + side])
			joined[other] = first
	var boxes: Dictionary[int, AABB] = {}
	for i in points.size():
		var root := _root(joined, i)
		boxes[root] = (
				boxes[root].expand(points[i]) if boxes.has(root) else AABB(points[i], Vector3.ZERO)
		)
	var parts: Dictionary[int, Part] = {}
	for root in boxes:
		parts[root] = _sort(boxes[root].get_center(), boxes[root].size)
	var sorted := {}
	for t in range(0, index.size(), 3):
		var part := parts[_root(joined, index[t])]
		if not sorted.has(part):
			sorted[part] = []
		(sorted[part] as Array).append_array([index[t], index[t + 1], index[t + 2]])
	for part: int in sorted:
		sorted[part] = PackedInt32Array(sorted[part] as Array)
	return sorted


static func _root(joined: PackedInt32Array, i: int) -> int:
	while joined[i] != i:
		joined[i] = joined[joined[i]]
		i = joined[i]
	return i
