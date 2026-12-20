class_name WritingSurface
extends Node3D
## A flat area that the right held tools write on or wipe, such as a marker on a wipe board.
## X runs right, Y up and Z out of the surface, with the origin in the middle. The marks are kept
## in the interaction state of the thing they are on when the room is saved.

const GROUP := &"writing_surface"
## Most characters of a saved picture. Full scribbles stay well below it.
const LIMIT := 4000000
## Marks lie this far off the surface, in metres.
const LIFT := 0.0004
## A pen leans this way from its tip.
const LEAN := Vector3(0.45, -0.45, 0.77)
## Part of a line's width between two dots of it.
const STEP := 0.25

@export var size := Vector2(0.2, 0.28)
## Kinds of WritingTool that work here.
@export var tools: Array[StringName]
## Dots per metre. Fine pens need more than markers.
@export var sharpness := 3000.0
## How far in front of the surface the collider of its body stands, so that it can be aimed at.
@export var depth := 0.004
var keeper: Interactable
var image: Image
var _texture: ImageTexture
var _brushes: Dictionary[WritingTool, Image] = {}
## The last place touched in dots, or infinity when the tool is off the surface.
var _last := Vector2.INF
var _used_at := 0
var _changed := false
var _smooth := false
var _held: Node
## Where each tool lies when it is not in use, measured from this surface.
var _homes: Dictionary[Interactable, Transform3D] = {}


func _ready() -> void:
	add_to_group(HeldUse.GROUP)
	add_to_group(GROUP)
	set_physics_process(false)


## The thing that carries this surface and remembers the marks.
func belong(item: Interactable) -> void:
	keeper = item
	item.restored.connect(_recall)


## The place where a tool lies now is where it goes back to when it is let go at the surface.
func home(tool: Interactable) -> void:
	_homes[tool] = global_transform.affine_inverse() * tool.get_parent_node_3d().global_transform


## Put a tool that was let go here back in its place, or it would fall down behind the furniture.
func _return(body: RigidBody3D) -> void:
	var item := body.get_node("Interactable") as Interactable
	if not _homes.has(item) or item.busy or item.state.get("location", "world") != "world":
		return
	# Only while the surface hangs level, and nothing else lies there.
	var pose := global_transform * _homes[item]
	if global_basis.y.normalized().y < 0.99 or not _clear(body, pose):
		return
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.global_transform = pose


func _clear(body: RigidBody3D, pose: Transform3D) -> bool:
	for node: CollisionShape3D in body.find_children("*", "CollisionShape3D", false, false):
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = node.shape
		query.transform = pose * node.transform
		query.collision_mask = PropHandle.LOOSE
		query.exclude = [body.get_rid()]
		if not body.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return false
	return true


func held_uses(item: Interactable) -> Array[HeldUse]:
	var found: Array[HeldUse] = []
	if not item.has_meta(&"tool"):
		return found
	var tool := item.get_meta(&"tool") as WritingTool
	if tool.kind not in tools or not is_visible_in_tree():
		return found
	var boxes: Array[AABB] = [AABB(Vector3(-size.x / 2, -size.y / 2, 0),
			Vector3(size.x, size.y, depth))]
	var use := HeldUse.make("Wipe" if tool.wipes else "Write", global_transform, boxes, Callable())
	use.named(keeper.title if keeper else "Writing surface")
	use.keeps = true
	use.draw = _draw.bind(item, tool)
	found.append(use)
	return found


## Hold the tool where the player points and mark the surface while it is pressed down.
func _draw(from: Vector3, ahead: Vector3, down: bool, item: Interactable,
		tool: WritingTool) -> void:
	_used_at = Engine.get_physics_frames()
	set_physics_process(true)
	var back := global_transform.affine_inverse()
	var hit: Variant = Plane(Vector3.BACK).intersects_ray(back * from, back.basis * ahead)
	if hit == null or absf(hit.x) > size.x / 2 or absf(hit.y) > size.y / 2:
		_last = Vector2.INF
		return
	if not _pose(item, tool, hit) or not down:
		_last = Vector2.INF
		return
	_prepare()
	var spot := Vector2(hit.x + size.x / 2, size.y / 2 - hit.y) * sharpness
	var start := spot if _last == Vector2.INF else _last
	var gap := (minf(tool.wipes.x, tool.wipes.y) if tool.wipes else tool.width) * sharpness * STEP
	var steps := maxi(1, ceili(start.distance_to(spot) / maxf(1.0, gap)))
	for i in range(1, steps + 1):
		_dab(start.lerp(spot, float(i) / steps), tool)
	_last = spot
	_changed = true
	_texture.update(image)


func _dab(at: Vector2, tool: WritingTool) -> void:
	if tool.wipes:
		var area := tool.wipes * sharpness
		image.fill_rect(Rect2i(Rect2(at - area / 2, area)).intersection(
				Rect2i(Vector2i.ZERO, image.get_size())), Color.TRANSPARENT)
		return
	var brush := _brush(tool)
	image.blend_rect(brush, Rect2i(Vector2i.ZERO, brush.get_size()),
			Vector2i((at - Vector2(brush.get_size()) / 2).round()))


## A round dot with a soft edge.
func _brush(tool: WritingTool) -> Image:
	if _brushes.has(tool):
		return _brushes[tool]
	var radius := maxf(0.8, tool.width * sharpness / 2)
	var span := ceili(radius * 2) + 2
	var dot := Image.create_empty(span, span, false, Image.FORMAT_RGBA8)
	for x in span:
		for y in span:
			var away := (Vector2(x, y) + Vector2.ONE / 2 - Vector2.ONE * span / 2).length()
			var ink := tool.colour
			ink.a *= clampf(radius - away + 0.5, 0.0, 1.0)
			dot.set_pixel(x, y, ink)
	_brushes[tool] = dot
	return dot


## Returns false while the tool cannot come to the surface yet.
func _pose(item: Interactable, tool: WritingTool, at: Vector3) -> bool:
	var lie := Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN)
	if not tool.wipes:
		var along := -LEAN.normalized() * signf(tool.tip.x)
		var over := Vector3.BACK.slide(along).normalized()
		lie = Basis(along, over, along.cross(over))
	var pose := Transform3D(lie, at + Vector3.BACK * 0.001)
	pose.origin -= lie * tool.tip
	if not (item.get_node("../Handle") as PropHandle).present(global_transform * pose):
		return false
	_uncap(item.get_parent())
	return true


## A marker is drawn without its cap while it is at the surface. Its collider still has the cap
## and would hold the nib away, so the two bodies pass through each other meanwhile.
func _uncap(body: Node) -> void:
	if _held == body:
		return
	var base := keeper.get_parent() as PhysicsBody3D
	for other: Variant in [_held, body]:
		if not is_instance_valid(other):
			continue
		if other == body:
			base.add_collision_exception_with(other)
		else:
			base.remove_collision_exception_with(other)
		var bare := (other as Node).find_child("Open", true, false) as Node3D
		if bare:
			bare.visible = other == body
			(bare.get_node("../Model") as Node3D).visible = other != body
	_held = body


func _physics_process(_delta: float) -> void:
	if Engine.get_physics_frames() - _used_at < 3:
		return
	set_physics_process(false)
	_last = Vector2.INF
	var body := _held as RigidBody3D
	_uncap(null)
	if body:
		_return(body)
	if _changed:
		_changed = false
		_soften()


func _prepare() -> void:
	if not image:
		image = Image.create_empty(roundi(size.x * sharpness), roundi(size.y * sharpness), false,
				Image.FORMAT_RGBA8)
	if not _texture:
		_texture = ImageTexture.create_from_image(image)
		_show()
	elif _smooth:
		_texture.set_image(image)
	_smooth = false


## Thin lines break up in the distance without smaller copies, which are too slow to make while
## drawing.
func _soften() -> void:
	var copy := image.duplicate() as Image
	copy.generate_mipmaps()
	_texture.set_image(copy)
	_smooth = true


## Only made for the first mark, so a blank surface costs nothing.
func _show() -> void:
	var ink := StandardMaterial3D.new()
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.albedo_texture = _texture
	ink.roughness = 0.45
	ink.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var face := MeshInstance3D.new()
	var sheet := QuadMesh.new()
	sheet.size = size
	face.mesh = sheet
	face.material_override = ink
	face.position.z = LIFT
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	face.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(face)


## Put the marks in the state of their keeper, ready for a save.
func keep() -> void:
	if not image or image.is_invisible():
		keeper.state.erase("writing")
	else:
		keeper.state.writing = Marshalls.raw_to_base64(image.save_png_to_buffer())


func _recall() -> void:
	var saved: String = keeper.state.get("writing", "")
	if not saved and not image:
		return
	_prepare()
	image.fill(Color.TRANSPARENT)
	if saved:
		var read := Image.new()
		if (
				read.load_png_from_buffer(Marshalls.base64_to_raw(saved)) == OK
				and read.get_size() == image.get_size()
		):
			read.convert(Image.FORMAT_RGBA8)
			image.copy_from(read)
		else:
			push_error("Cannot read the writing on " + keeper.entity_id)
	_soften()
