class_name WritingSurface
extends Node3D
## A flat area that the right held tools write on or wipe, such as a marker on a wipe board.
## X runs right, Y up and Z out of the surface, with the origin in the middle. The marks are kept
## in the interaction state of the thing they are on when the room is saved.

const GROUP := &"writing_surface"
## Most characters of a saved picture. Full scribbles stay well below it.
const LIMIT := 4000000
## Marks lie this far off the surface, in metres.
const LIFT := 0.0005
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
## Optional curved/deforming sheet mesh whose top face this ink layer conforms to.
var conforms_to: MeshInstance3D
var _texture: ImageTexture
var _face: MeshInstance3D
var _ink_mat: StandardMaterial3D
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
	add_to_group(ItemPair.GROUP)
	add_to_group(GROUP)
	set_physics_process(false)


## Attach a pen-writable surface onto the top face of a flat paper prop or curved sheet.
static func attach_paper(body: Node3D, bounds: AABB, is_sheet := false) -> WritingSurface:
	if bounds.size.x < 0.04 or bounds.size.z < 0.04:
		return null
	if bounds.size.y >= minf(bounds.size.x, bounds.size.z) * 0.6:
		return null
	var page := WritingSurface.new()
	page.name = "Page"
	page.size = Vector2(bounds.size.x, bounds.size.z)
	page.tools = [&"pen"]
	page.rotation_degrees = Vector3(-90, 0, 0)
	var center := bounds.get_center()
	if is_sheet:
		page.position = Vector3(center.x, bounds.position.y + 0.0005, center.z)
		page.depth = maxf(0.008, bounds.size.y + 0.004)
	else:
		page.position = Vector3(center.x, bounds.end.y, center.z)
		page.depth = 0.006
	body.add_child(page)
	return page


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
	if global_basis.y.normalized().y < 0.99 or not ItemShape.clear(
			body, pose, PropHandle.LOOSE):
		return
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.global_transform = pose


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


## Carried-to-carried writing pairs for realistic drag-and-drop onto the real 3D item.
func item_pairs(item: Interactable) -> Array[ItemPair]:
	var found: Array[ItemPair] = []
	if not is_instance_valid(keeper) or keeper.state.get("location", "world") != "inventory":
		return found
	var inv := get_tree().get_first_node_in_group(Inventory.OWNER) as Inventory
	if not inv or item == keeper or not item.has_meta(&"tool"):
		return found
	var tool := item.get_meta(&"tool") as WritingTool
	if tool.kind in tools:
		var verb := "Wipe " if tool.wipes else "Write on "
		found.append(ItemPair.make(verb + keeper.title, keeper,
				inv.open_writing.bind(self, item), false))
	return found


## Raycast onto this writing surface at `at` and return normalised UV (0..1, top-left origin),
## or Vector2.INF on miss.
func hit_uv(from: Vector3, ahead: Vector3, at := global_transform) -> Vector2:
	var back := at.affine_inverse()
	var hit: Variant = Plane(Vector3.BACK).intersects_ray(back * from, back.basis * ahead)
	if hit == null or absf(hit.x) > size.x / 2 or absf(hit.y) > size.y / 2:
		return Vector2.INF
	return Vector2(hit.x / size.x + 0.5, 0.5 - hit.y / size.y)


## Prepare the ink texture before 2D or 3D drawing.
func prepare() -> void:
	_prepare()


## Draw or wipe a stroke in normalised UV coordinates (0..1, top-left origin).
func stroke_uv(from_uv: Vector2, to_uv: Vector2, tool: WritingTool) -> void:
	_prepare()
	var dims := Vector2(image.get_size())
	_stroke(from_uv * dims, to_uv * dims, tool, true)


## Finalise mipmaps after a 2D stroke session ends.
func finish_stroke() -> void:
	if _changed:
		_changed = false
		_soften()


## Hold the tool where the player points and mark the surface while it is pressed down.
func _draw(from: Vector3, ahead: Vector3, down: bool, item: Interactable,
		tool: WritingTool) -> void:
	_used_at = Engine.get_physics_frames()
	set_physics_process(true)
	var uv := hit_uv(from, ahead)
	if uv == Vector2.INF:
		_last = Vector2.INF
		return
	var local_hit := Vector3((uv.x - 0.5) * size.x, (0.5 - uv.y) * size.y, 0.0)
	if not _pose(item, tool, local_hit) or not down:
		_last = Vector2.INF
		return
	_prepare()
	var spot := uv * Vector2(image.get_size())
	_stroke(spot if _last == Vector2.INF else _last, spot, tool, false)
	_last = spot


func _stroke(start: Vector2, spot: Vector2, tool: WritingTool, include_start: bool) -> void:
	var gap := (minf(tool.wipes.x, tool.wipes.y) if tool.wipes else tool.width) * sharpness * STEP
	var steps := maxi(1, ceili(start.distance_to(spot) / maxf(1.0, gap)))
	for i in range(0 if include_start else 1, steps + 1):
		_dab(start.lerp(spot, float(i) / steps), tool)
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
	_ink_mat = StandardMaterial3D.new()
	_ink_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ink_mat.albedo_texture = _texture
	_ink_mat.roughness = 0.45
	_ink_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_face = MeshInstance3D.new()
	_face.material_override = _ink_mat
	_face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_face.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_face)
	if is_instance_valid(conforms_to) and conforms_to.mesh:
		sync_sheet(conforms_to)
	else:
		_use_quad()


func _use_quad() -> void:
	var sheet := QuadMesh.new()
	sheet.size = size
	_face.mesh = sheet
	_face.position = Vector3(0, 0, LIFT)


## Conform the ink overlay mesh to the top face of a curved or XPBD-deforming sheet mesh.
func sync_sheet(sheet_mesh: MeshInstance3D) -> void:
	conforms_to = sheet_mesh
	if not _face or not is_instance_valid(sheet_mesh) or not sheet_mesh.mesh:
		return
	var src := sheet_mesh.mesh
	if src.get_surface_count() == 0:
		_use_quad()
		return
	var arrays := src.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		_use_quad()
		return
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var to_local_xform := transform.affine_inverse() * _relative_to_parent(sheet_mesh)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri_count := (indices.size() if not indices.is_empty() else verts.size()) / 3
	var emitted := 0
	var inv_sx := 1.0 / maxf(0.001, size.x)
	var inv_sy := 1.0 / maxf(0.001, size.y)
	for t: int in tri_count:
		var i0 := indices[t * 3] if not indices.is_empty() else t * 3
		var i1 := indices[t * 3 + 1] if not indices.is_empty() else t * 3 + 1
		var i2 := indices[t * 3 + 2] if not indices.is_empty() else t * 3 + 2
		var p0 := to_local_xform * verts[i0]
		var p1 := to_local_xform * verts[i1]
		var p2 := to_local_xform * verts[i2]
		var n := (p2 - p0).cross(p1 - p0)
		var n_len := n.length()
		if n_len < 1.0e-9:
			continue
		n /= n_len
		if n.z < 0.25:
			continue
		var lift := n * (LIFT * 1.4)
		for p: Vector3 in [p0, p1, p2]:
			st.set_normal(n)
			st.set_uv(Vector2(p.x * inv_sx + 0.5, 0.5 - p.y * inv_sy))
			st.add_vertex(p + lift)
		emitted += 1
	if emitted == 0:
		_use_quad()
		return
	_face.mesh = st.commit()
	_face.position = Vector3.ZERO


func _relative_to_parent(node: Node3D) -> Transform3D:
	var root := get_parent()
	var pose := Transform3D.IDENTITY
	var cur: Node = node
	while cur and cur != root:
		if cur is Node3D:
			pose = (cur as Node3D).transform * pose
		cur = cur.get_parent()
	return pose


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
