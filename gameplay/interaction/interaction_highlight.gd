class_name InteractionHighlight
extends Node3D
## Shows what can be touched. With the free pointer up everything usable in reach is outlined in
## blue, stronger under the pointer. There a thing that can be read or operated turns orange, and
## one that is only moved stays blue. With an item in hand only the places it can be used are
## framed, and the prompt names them. While looking around with empty hands nothing is marked. The
## ring of the crosshair is enough.

## Seconds between looks at what is in reach.
const PERIOD := 0.1
## A frame stands this far off its surface, in metres.
const GAP := 0.002

enum Style { TOUCH, POINTED, AIMED, FITS, FIT }

const TINTS: Dictionary[Style, Color] = {
	Style.TOUCH: Color(0.2, 0.75, 1.0, 0.85),
	Style.POINTED: Color(0.2, 0.75, 1.0, 1.0),
	Style.AIMED: Color(1.0, 0.45, 0.0, 1.0),
	Style.FITS: Color(1.0, 0.45, 0.0, 0.8),
	Style.FIT: Color(1.0, 0.45, 0.0, 1.0),
}


## How solid a frame is. Places for the item in hand must be plain to see from across the desk.
const FILLS: Dictionary[Style, float] = {
	Style.TOUCH: 0.06,
	Style.POINTED: 0.2,
	Style.AIMED: 0.2,
	Style.FITS: 0.15,
	Style.FIT: 0.3,
}


## How one item is drawn: by its own meshes, or by frames around its collision boxes.
class Look:
	var body: CollisionObject3D
	var meshes: Array[MeshInstance3D] = []
	var boxes: Array[AABB] = []
	## Around all of it, measured from the body.
	var bounds := AABB()

	func cover(box: AABB) -> void:
		bounds = bounds.merge(box) if bounds.has_surface() else box


var actor: Interactor
## What is marked now.
var shown: Dictionary[Interactable, Style] = {}
var _looks: Dictionary[Interactable, Look] = {}
var _lit: Dictionary[MeshInstance3D, Style] = {}
var _frames: Array[MeshInstance3D] = []
var _overlays: Dictionary[Style, ShaderMaterial] = {}
var _edges: Dictionary[Style, ShaderMaterial] = {}
var _drop_ring: MeshInstance3D
var _drop_line: MeshInstance3D
var _drop_mat: StandardMaterial3D
var _line_mat: StandardMaterial3D
var _wait := 0.0
var _seen := []


func _ready() -> void:
	top_level = true
	for style: Style in TINTS:
		var strong := style in [Style.POINTED, Style.AIMED, Style.FIT]
		var glow := _material(preload("glow.gdshader"), style)
		glow.set_shader_parameter("fill", 0.2 if strong else 0.05)
		glow.next_pass = _material(preload("outline.gdshader"), style)
		glow.next_pass.set_shader_parameter("pixels", 4.0 if strong else 2.0)
		_overlays[style] = glow
		_edges[style] = _material(preload("frame.gdshader"), style)
		_edges[style].set_shader_parameter("fill", FILLS[style])
		_edges[style].set_shader_parameter("pixels", 3.0 if strong else 1.5)
	_make_drop_guide()


func _exit_tree() -> void:
	clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		clear()


func clear() -> void:
	for mesh: MeshInstance3D in _lit:
		if is_instance_valid(mesh):
			mesh.material_overlay = null
	_lit.clear()
	shown.clear()
	for frame in _frames:
		frame.hide()
	if _drop_ring:
		_drop_ring.hide()
	if _drop_line:
		_drop_line.hide()
	_seen = []


func _process(delta: float) -> void:
	if actor.captured or actor.suspended or not actor.camera.current:
		if _seen:
			clear()
		return
	var now := [actor.pointer.on, actor.target, actor.active, actor.hand.fit, actor.point]
	_wait -= delta
	if now != _seen or _wait <= 0:
		if actor.pointer.on and not (_seen and _seen[0]):
			# Things may have gained or lost parts since the last time.
			_looks.clear()
		_seen = now
		_wait = PERIOD
		_choose()
		_light()
	_place_frames()
	_place_drop_guide()


## Subtle landing ring and vertical plumb line beneath a held PropHandle for 3D depth clarity.
func _make_drop_guide() -> void:
	_drop_mat = StandardMaterial3D.new()
	_drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_drop_mat.no_depth_test = false
	_drop_mat.albedo_color = Color(0.75, 0.9, 1.0, 0.55)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.86
	ring.outer_radius = 1.0
	ring.rings = 24
	ring.ring_segments = 8
	_drop_ring = MeshInstance3D.new()
	_drop_ring.mesh = ring
	_drop_ring.material_override = _drop_mat
	_drop_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drop_ring.visible = false
	add_child(_drop_ring)
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_mat.albedo_color = Color(0.75, 0.9, 1.0, 0.32)
	var line := CylinderMesh.new()
	line.top_radius = 0.0015
	line.bottom_radius = 0.0015
	line.height = 1.0
	line.radial_segments = 6
	_drop_line = MeshInstance3D.new()
	_drop_line.mesh = line
	_drop_line.material_override = _line_mat
	_drop_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drop_line.visible = false
	add_child(_drop_line)


func _place_drop_guide() -> void:
	var prop := actor.hand.handle as PropHandle
	if not prop or not actor.active or actor.hand.fit != null or actor.hand.on_paper():
		_drop_ring.hide()
		_drop_line.hide()
		return
	var spot := prop.drop_spot()
	if spot.is_empty():
		_drop_ring.hide()
		_drop_line.hide()
		return
	var tint := Color(1.0, 0.65, 0.2, 0.65) if prop.lifting else Color(0.75, 0.9, 1.0, 0.55)
	_drop_mat.albedo_color = tint
	_line_mat.albedo_color = Color(tint.r, tint.g, tint.b, 0.35)
	var normal: Vector3 = (spot.normal as Vector3).normalized()
	var to: Vector3 = spot.to
	var radius: float = spot.radius
	var up := Vector3.FORWARD if absf(normal.y) > 0.98 else Vector3.UP
	var x := up.cross(normal).normalized()
	var z := normal.cross(x).normalized()
	_drop_ring.global_transform = Transform3D(
			Basis(x * radius, normal * 0.002, z * radius), to + normal * GAP)
	_drop_ring.show()
	var from: Vector3 = spot.from
	var drop_h := from.y - to.y
	if drop_h > 0.015:
		_drop_line.global_transform = Transform3D(
				Basis.from_scale(Vector3(1.0, drop_h, 1.0)),
				Vector3(to.x, (from.y + to.y) * 0.5, to.z))
		_drop_line.show()
	else:
		_drop_line.hide()


func _choose() -> void:
	shown.clear()
	if actor.active:
		# The item in hand stays as it is, so that it can be told from where it goes.
		return
	if not actor.pointer.on:
		return
	for item: Interactable in get_tree().get_nodes_in_group("interactable"):
		if _touchable(item):
			shown[item] = Style.TOUCH
	if is_instance_valid(actor.target) and (actor.choices or actor.movable):
		# Of a thing with parts only the part is orange.
		shown[actor.target] = Style.AIMED if actor.key and not _part() else Style.POINTED


func _part() -> TouchPart:
	for marker in actor.target.points:
		if marker is TouchPart and marker.name == actor.point:
			return marker
	return null


func _touchable(item: Interactable) -> bool:
	var body := item.get_parent() as CollisionObject3D
	if not body or not body.collision_layer & actor.mask or not body.is_visible_in_tree():
		return false
	var eyes := actor.camera.global_position
	var bounds := look(item).bounds
	var near := (body.global_transform.affine_inverse() * eyes).clamp(bounds.position, bounds.end)
	if eyes.distance_to(body.global_transform * near) > minf(item.reach, actor.distance):
		return false
	if item.points.is_empty():
		return not item.available(&"").is_empty()
	return item.points.any(func(marker: Marker3D) -> bool:
		return not item.available(marker.name).is_empty())


func look(item: Interactable) -> Look:
	if _looks.has(item):
		return _looks[item]
	var made := Look.new()
	made.body = item.get_parent() as CollisionObject3D
	_looks[item] = made
	var models: Array[Node3D] = item.models
	if models.is_empty():
		models = [made.body]
	for model in models:
		_meshes(model, made)
	var boxes := ItemShape.boxes(made.body)
	for box in boxes:
		made.cover(box)
	if made.meshes.is_empty():
		made.boxes = boxes
	return made


## Parts that are touched separately keep their own mark.
func _meshes(node: Node, into: Look) -> void:
	if node is WritingSurface:
		return
	var mesh := node as MeshInstance3D
	if mesh and mesh.mesh and mesh.is_visible_in_tree():
		into.meshes.append(mesh)
	for child in node.get_children():
		if not child.has_node("Interactable"):
			_meshes(child, into)


func _light() -> void:
	var wanted: Dictionary[MeshInstance3D, Style] = {}
	for item: Interactable in shown:
		for mesh: MeshInstance3D in look(item).meshes:
			# A lid belongs to its machine too, so the stronger mark stays.
			if is_instance_valid(mesh) and shown[item] >= wanted.get(mesh, Style.TOUCH):
				wanted[mesh] = shown[item]
	for mesh: MeshInstance3D in _lit:
		if is_instance_valid(mesh) and not wanted.has(mesh):
			mesh.material_overlay = null
	for mesh in wanted:
		if _lit.get(mesh, -1) != wanted[mesh]:
			mesh.material_overlay = _overlays[wanted[mesh]]
	_lit = wanted


func _place_frames() -> void:
	var used := 0
	var part: TouchPart
	if not actor.active and actor.pointer.on and actor.key and is_instance_valid(actor.target):
		part = _part()
	for item: Interactable in shown:
		if is_instance_valid(item):
			var found := look(item)
			for box in found.boxes:
				if part and item == actor.target and _covers(part, found.body, box):
					continue
				_frame(used, found.body.global_transform, box, shown[item])
				used += 1
	if actor.active:
		for use in actor.hand.fits:
			if use == actor.hand.fit and actor.hand.on_paper():
				continue
			for box in use.boxes:
				_frame(used, use.at, box, Style.FIT if use == actor.hand.fit else Style.FITS)
				used += 1
	elif part:
		_frame(used, part.global_transform, part.box(), Style.AIMED)
		used += 1
	for i in range(used, _frames.size()):
		_frames[i].hide()


## Whether a part is the whole of a collision box, so that two frames would hide each other.
func _covers(part: TouchPart, body: Node3D, box: AABB) -> bool:
	return (part.size.is_equal_approx(box.size)
			and (body.global_transform * box.get_center()).distance_to(part.global_position) < 0.001)


func _frame(index: int, at: Transform3D, box: AABB, style: Style) -> void:
	if index == _frames.size():
		var made := MeshInstance3D.new()
		made.mesh = BoxMesh.new()
		made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		made.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(made)
		_frames.append(made)
	var frame := _frames[index]
	var grown := box.grow(GAP)
	frame.global_transform = at * Transform3D(Basis.from_scale(grown.size), grown.get_center())
	frame.material_override = _edges[style]
	frame.show()


func _material(shader: Shader, style: Style) -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = shader
	made.set_shader_parameter("tint", TINTS[style])
	return made
