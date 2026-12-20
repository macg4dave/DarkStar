class_name OfficeCurtain
extends MeshInstance3D
## One heavy curtain, hung from rings on the rail. Every fold hangs on two strands with weight and
## stiffness. Strands keep apart, so folds never pass through each other, and things that brush
## past push them aside. curtain.gdshader folds the cloth between the strands. It hangs still and
## costs nothing until it is drawn or touched.

## Width and height of the cloth laid flat.
const CLOTH := 1.8
const DROP := 1.41
const PLEATS := 8
const STRANDS := PLEATS + 1
const ROWS := 12
const LINK := DROP / ROWS
## Detail of the visible cloth, for each fold and from top to bottom.
const FOLD_STEPS := 16
const DOWN_STEPS := 48
## Heights of the top edge and the rail, the depth of the rail in the room, and the fixed outer end.
const TOP := 2.143
const RAIL := 2.17
const DEPTH := -1.91
const END := 0.93
## Width covered when open and shut. Shut, the two meet in the middle.
const GATHERED := 0.38
const DRAWN := 0.928
## Widest a fold is pulled before it drags the next ring along, as a share of an even one.
const TAUT := 1.1
## How quickly the rings follow the hand, for each second, and the row that the hand holds.
const FOLLOW := 9.0
const HAND := 5
## Share of its speed that a strand takes from its neighbours, so that the cloth moves as a whole.
const DRAG := 0.4
## How far the visible cloth catches up in each tick.
const SMOOTH := 0.4
## Nearest that two strands come, and the depth of the cloth on each side of them.
const APART := 0.04
const THICK := 0.05
## The wall and the sill keep the strands in front of this.
const BACK := -1.922
## Speed kept from one tick to the next, and the pull of the folds towards an even hang and of the
## hand on the edge, for each metre.
const KEEP := 0.92
const EVEN := 200.0
const PULL := 300.0
## Moving less than this in a tick, for this many ticks, is at rest.
const STILL := 0.00003
const REST_TICKS := 20
## The same while settling unseen, and the most ticks that may take.
const CALM := 3
const SETTLE := 600
## Ways to fold in the table for the shader, from pressed together to flat.
const TABLE := 64

## Which end of the rail it hangs from: -1 left, 1 right.
var side := 1
## Where the rings are to go: 0 shut, 1 open.
var opening := 1.0:
	set(value):
		if value == opening:
			return
		opening = value
		_wake()
## How far along the rail each ring belongs and is, from the outer end.
var _places := PackedFloat32Array()
var _hung := PackedFloat32Array()
var _quiet := 0
## How much wider each fold hangs at the hem than at the rail.
var _spread := PackedFloat32Array()
var _at := PackedVector3Array()
var _was := PackedVector3Array()
var _seen := PackedVector3Array()
var _image := Image.create_empty(STRANDS, ROWS + 1, false, Image.FORMAT_RGBF)
var _strands := ImageTexture.create_from_image(_image)
var _rings := MultiMesh.new()
var _near := Area3D.new()
## The solid boxes of things that have touched it.
var _boxes: Dictionary[CollisionShape3D, AABB] = {}


## Call before adding it to the room.
func hang(end: int) -> void:
	side = end
	name = "LeftCloth" if side < 0 else "RightCloth"
	var random := RandomNumberGenerator.new()
	random.seed = 40 + side
	for i in PLEATS:
		_spread.append(random.randf_range(0.94, 1.2))
	_at.resize(STRANDS * (ROWS + 1))
	_places.resize(STRANDS)


func _ready() -> void:
	mesh = _sheet()
	custom_aabb = AABB(Vector3(-END - 0.2, TOP - DROP - 0.1, DEPTH - 0.2),
			Vector3(2 * END + 0.4, DROP + 0.2, 0.9))
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var cloth := Finish.hanging("curtain")
	cloth.set_shader_parameter("strands", _strands)
	cloth.set_shader_parameter("folds", folds())
	cloth.set_shader_parameter("pleat", CLOTH / PLEATS)
	cloth.set_shader_parameter("lean", 2.0 * side)
	cloth.set_shader_parameter("size", Vector2(CLOTH, DROP))
	material_override = cloth
	_make_rings()
	_near.collision_layer = 0
	_near.collision_mask = PropHandle.FIXED | PropHandle.LOOSE
	ItemShape.add_box(_near, Vector3(END, DROP, 2 * THICK + 0.04),
			Vector3(side * END / 2, TOP - DROP / 2, DEPTH))
	_near.body_entered.connect(_touched)
	add_child(_near)
	settle(opening)


## Where a strand is in the room, from the rail at row 0 to the hem. Strand 0 is the outer edge.
func strand(index: int, row: int) -> Vector3:
	return _seen[row * STRANDS + index]


## What moves near the cloth now.
func beside() -> Array[Node]:
	var found: Array[Node] = []
	for hit in _things():
		found.append(hit.get_parent())
	return found


func resting() -> bool:
	return not is_physics_processing()


static func width(open: float) -> float:
	return lerpf(DRAWN, GATHERED, open)


## Hang at rest at once, as if it had been there all day. Nobody sees it fall into place.
func settle(open: float) -> void:
	opening = open
	for i in STRANDS:
		_places[i] = GATHERED / PLEATS * i
	_slide()
	_hung = _places.duplicate()
	for i in _at.size():
		_at[i] = _hook(i % STRANDS) + Vector3.DOWN * LINK * (i / STRANDS)
	_was = _at.duplicate()
	for tick in SETTLE:
		_step(1.0 / Engine.physics_ticks_per_second, [])
		if _quiet > CALM:
			break
	_seen = _at.duplicate()
	_rest()
	_show()


func _rest() -> void:
	_was = _at.duplicate()
	set_physics_process(false)


func _wake() -> void:
	_quiet = 0
	set_physics_process(true)


func _touched(body: Node3D) -> void:
	if _moves(body):
		_wake()


func _moves(body: Node3D) -> bool:
	return not body is StaticBody3D or body is AnimatableBody3D


func _hook(index: int) -> Vector3:
	return Vector3(side * (END - _hung[index]), TOP, DEPTH)


## The hand draws the last ring. Pushed back, the folds bunch up from that end. Pulled out, each
## one opens before it drags the next along.
func _slide() -> void:
	var hand := width(opening)
	for i in STRANDS:
		var folds_left := PLEATS - i
		_places[i] = clampf(_places[i], hand - folds_left * DRAWN / PLEATS * TAUT,
				hand - folds_left * GATHERED / PLEATS)


func _physics_process(delta: float) -> void:
	_slide()
	for i in STRANDS:
		_hung[i] = lerpf(_hung[i], _places[i], 1.0 - exp(-FOLLOW * delta))
	var things := _things()
	_step(delta, things)
	for i in _at.size():
		_seen[i] = _seen[i].lerp(_at[i], SMOOTH)
	_show()
	if _quiet > REST_TICKS and things.is_empty():
		_rest()


## Each strand is a hanging chain, pulled straight by the weight of the cloth below. Its fastest
## swing is 4 * gravity * ROWS / LINK, squared, which one tick follows without growing.
func _step(delta: float, things: Array[CollisionShape3D]) -> void:
	var before := _at.duplicate()
	var pace := PackedVector3Array()
	for i in _at.size():
		pace.append(_at[i] - _was[i])
	_was = before
	var weight: float = ProjectSettings.get_setting("physics/3d/default_gravity") / LINK
	var hand := side * (END - width(opening))
	for i in STRANDS:
		_at[i] = _hook(i)
	for i in range(STRANDS, _at.size()):
		var row := i / STRANDS
		var column := i % STRANDS
		var place := before[i]
		var push := (before[i - STRANDS] - place) * (ROWS - row + 1) * weight
		var beside := pace[i - STRANDS]
		if row < ROWS:
			push += (before[i + STRANDS] - place) * (ROWS - row) * weight
			beside += pace[i + STRANDS]
		else:
			beside += pace[i]
		if column:
			push += (before[i - 1] - place - _gap(column, row)) * EVEN
		if column < PLEATS:
			push += (before[i + 1] - place + _gap(column + 1, row)) * EVEN
		elif row <= HAND:
			push.x += (hand - place.x) * PULL * row / HAND
		beside += pace[i - 1 if column else i] + pace[i + 1 if column < PLEATS else i]
		_at[i] = place + pace[i].lerp(beside / 4, DRAG) * KEEP + push * delta * delta
	for row in range(1, ROWS + 1):
		_hold(row, things)
	var moved := 0.0
	for i in _at.size():
		moved = maxf(moved, _at[i].distance_squared_to(before[i]))
	_quiet = _quiet + 1 if moved < STILL * STILL else 0


## The way back along the rail from a strand to the one before it, wider towards the hem.
func _gap(column: int, row: int) -> Vector3:
	var wide := _hung[column] - _hung[column - 1]
	wide *= lerpf(1.0, _spread[column - 1], float(row) / ROWS)
	return Vector3(side * wide, 0, 0)


## Keep a row clear of the wall, the other curtain and things, and as long as it is. Folds never
## close up or pass each other, and cloth does not stretch between them.
func _hold(row: int, things: Array[CollisionShape3D]) -> void:
	var first := row * STRANDS
	for i in range(first, first + STRANDS):
		var above := _at[i - STRANDS]
		var at := _at[i]
		for thing in things:
			at = _clear(at, thing)
		at.z = maxf(at.z, BACK)
		# The folds further in need room between this strand and the middle of the window.
		var least := 0.002 + APART * (first + PLEATS - i)
		var most := END + 0.1
		if i > first:
			var last := side * _at[i - 1].x
			least = maxf(least, last - CLOTH / PLEATS * 0.98)
			most = last - APART
		at.x = side * clampf(side * at.x, least, most)
		var reach := Vector2(at.x - above.x, at.z - above.z).limit_length(LINK * 0.9)
		_at[i] = above + Vector3(reach.x, -sqrt(LINK * LINK - reach.length_squared()), reach.y)


## The shapes of what moves near the cloth.
func _things() -> Array[CollisionShape3D]:
	var found: Array[CollisionShape3D] = []
	for body in _near.get_overlapping_bodies():
		if not _moves(body):
			continue
		if body is RigidBody3D and (body as RigidBody3D).sleeping:
			continue
		for hit: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
			if hit.disabled:
				continue
			if not _boxes.has(hit) or hit.shape is CapsuleShape3D:
				_boxes[hit] = hit.shape.get_debug_mesh().get_aabb()
			found.append(hit)
	return found


## The nearest place beside a thing, level with where the strand was.
func _clear(at: Vector3, thing: CollisionShape3D) -> Vector3:
	var local := thing.global_transform.affine_inverse() * at
	var box := _boxes[thing]
	if thing.shape is CapsuleShape3D:
		var round_reach := (thing.shape as CapsuleShape3D).radius + THICK
		var off := Vector2(local.x, local.z)
		if absf(local.y) > box.end.y or off.length() >= round_reach or off.is_zero_approx():
			return at
		off = off.normalized() * round_reach
		return thing.global_transform * Vector3(off.x, local.y, off.y)
	box = box.grow(THICK)
	if not box.has_point(local):
		return at
	var ways: Array[Vector3] = []
	for axis in 3:
		for end: float in [box.position[axis], box.end[axis]]:
			var out := local
			out[axis] = end
			ways.append(thing.global_transform * out)
	ways = ways.filter(func(way: Vector3) -> bool: return way.z > BACK)
	ways.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.distance_squared_to(at) < b.distance_squared_to(at))
	return ways[0] if ways else at


func _show() -> void:
	_image.set_data(STRANDS, ROWS + 1, false, Image.FORMAT_RGBF, _seen.to_byte_array())
	_strands.update(_image)
	# Rings stand across the rail, one at the start of each fold.
	var across := Basis(Vector3.BACK, PI / 2)
	for i in STRANDS:
		_rings.set_instance_transform(i,
				Transform3D(across, Vector3(_seen[i].x, RAIL - 0.0045, DEPTH)))


func _make_rings() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.0155
	ring.outer_radius = 0.0185
	ring.rings = 28
	ring.ring_segments = 10
	ring.material = Finish.named("metal")
	_rings.transform_format = MultiMesh.TRANSFORM_3D
	_rings.mesh = ring
	_rings.instance_count = STRANDS
	var shown := MultiMeshInstance3D.new()
	shown.multimesh = _rings
	shown.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(shown)


## How one fold lies for every width it can be given. Cloth turns from side to side in smooth loops
## and keeps its length. Across is the way along the fold, down is the width as a share of flat
## cloth. Red is how far it lies from an even step along, green how far in front, in folds.
static func folds() -> ImageTexture:
	var table := Image.create_empty(TABLE + 1, TABLE, false, Image.FORMAT_RGF)
	for row in TABLE:
		var share := (row + 0.5) / TABLE
		var low := 0.0
		var high := 2.35
		for step in 16:
			var bend := (low + high) / 2
			var run := 0.0
			for i in TABLE:
				run += cos(bend * cos(TAU * (i + 0.5) / TABLE)) / TABLE
			if run > share:
				low = bend
			else:
				high = bend
		var at := Vector2.ZERO
		for i in TABLE + 1:
			table.set_pixel(i, row, Color(at.x - share * i / TABLE, at.y, 0))
			at += Vector2.from_angle(low * cos(TAU * (i + 0.5) / TABLE)) / TABLE
	return ImageTexture.create_from_image(table)


## A flat sheet. The shader needs only the places on the cloth, from 0 to 1 each way.
static func _sheet() -> ArrayMesh:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	plane.subdivide_width = PLEATS * FOLD_STEPS - 1
	plane.subdivide_depth = DOWN_STEPS - 1
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, plane.get_mesh_arrays())
	return made
