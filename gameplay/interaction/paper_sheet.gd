class_name PaperSheet
extends Node
## Shared paper physics, Rust XPBD thin-shell deformation and curved document mesh for every loose
## sheet in a room. Gives sheets face-normal air drag, aerodynamic flutter, soft landings, and real
## thin-shell bending/draping over desk edges and while carried in hand.

const A4 := Vector2(0.297, 0.21)
const A4_AREA := 0.297 * 0.21
const THICKNESS := 0.00018
const COLS := 10
const ROWS := 24
const XPBD_COLS := 3
const XPBD_ROWS := 4
## Aerodynamic drag perpendicular to the flat face (linear + quadratic) and along the edge.
const NORMAL_LINEAR := 5.2
const NORMAL_QUAD := 9.5
const EDGE_DRAG := 1.4
## Gentle horizontal glide and oscillating rock while falling through air.
const GLIDE := 1.6
const RIGHTING := 0.00028
const FLUTTER_TORQUE := 0.00011
const FLUTTER_HZ := 2.7
const AIR_SPIN_DAMP := 4.5
const SUPPORT_REFRESH := 8
const MESH_REFRESH := 2
const MOVE_WAKE_SQ := 4.0e-6
const PIN_WEIGHT_MIN := 0.08

const FALL_THRESHOLD := 0.45

static var _physics_mat: PhysicsMaterial

var _body: RigidBody3D
var _phase := 0.0
var _freq := FLUTTER_HZ
var _drag_scale := 1.0
var _xpbd: XpbdSheet
var _mesh_node: MeshInstance3D
var _rest_surfaces: Array[Array] = []
var _surface_mats: Array[Material] = []
var _interp_cache: Array[Dictionary] = []
var _bounds := AABB()
var _size := AABB().size
var _held := false
var _xpbd_active := false
var _pinned_by_weight := false
var _pin_ids: Array[int] = []
var _last_xform := Transform3D.IDENTITY
var _support_y := PackedFloat32Array()
var _support_tick := 0
var _mesh_tick := 0


static func attach(body: RigidBody3D, area := A4_AREA, sheet_seed := 0) -> PaperSheet:
	var sheet := PaperSheet.new()
	sheet.name = "PaperSheet"
	sheet._body = body
	sheet._drag_scale = clampf(area / A4_AREA, 0.45, 1.4)
	sheet._phase = fmod(absf(float(sheet_seed) * 1.73), TAU)
	sheet._freq = FLUTTER_HZ * (0.88 + 0.24 * fposmod(float(sheet_seed) * 0.618, 1.0))
	body.add_child(sheet)
	return sheet


static func physics_material() -> PhysicsMaterial:
	if not _physics_mat:
		_physics_mat = PhysicsMaterial.new()
		_physics_mat.bounce = 0.0
		_physics_mat.friction = 0.30
	return _physics_mat


func _ready() -> void:
	if not _body:
		_body = get_parent() as RigidBody3D
	if not _body:
		return
	_body.physics_material_override = physics_material()
	call_deferred("_init_xpbd")


func _init_xpbd() -> void:
	if not is_instance_valid(_body) or not _body.is_inside_tree():
		return
	_mesh_node = _find_sheet_mesh()
	if not _mesh_node or not _mesh_node.mesh:
		return
	_bounds = _mesh_node.mesh.get_aabb()
	_size = _bounds.size.max(Vector3(0.04, 0.0005, 0.04))
	_cache_rest_mesh()
	_xpbd = XpbdSheet.new()
	_xpbd.setup(_size.x, _size.z, XPBD_COLS, XPBD_ROWS, maxf(0.002, _body.mass), _mesh_origin())
	_last_xform = _body.global_transform
	_xpbd_active = false
	var handle := _body.get_node_or_null("Handle") as PropHandle
	if handle:
		handle.taken.connect(_on_taken)
		handle.dropped.connect(_on_dropped)
	var writing := _body.get_node_or_null("Page") as WritingSurface
	if writing:
		writing.sync_sheet(_mesh_node)


func _mesh_origin() -> Transform3D:
	if not _mesh_node:
		return _body.global_transform
	var center := Vector3(_bounds.get_center().x, maxf(0.0, _bounds.position.y),
			_bounds.get_center().z)
	return _mesh_node.global_transform * Transform3D(Basis.IDENTITY, center)


func _find_sheet_mesh() -> MeshInstance3D:
	var direct := _body.get_node_or_null("SheetMesh") as MeshInstance3D
	if direct:
		return direct
	for child: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
		if child.mesh:
			return child
	return null


func _cache_rest_mesh() -> void:
	_rest_surfaces.clear()
	_surface_mats.clear()
	_interp_cache.clear()
	var src := _mesh_node.mesh
	var live := ArrayMesh.new()
	var min_x := _bounds.position.x
	var min_z := _bounds.position.z
	var inv_sx := 1.0 / maxf(0.001, _size.x)
	var inv_sz := 1.0 / maxf(0.001, _size.z)
	var stride := XPBD_COLS + 1
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		_rest_surfaces.append(arrays)
		var rest_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx0 := PackedInt32Array()
		var idx1 := PackedInt32Array()
		var idx2 := PackedInt32Array()
		var idx3 := PackedInt32Array()
		var w_u := PackedFloat32Array()
		var w_v := PackedFloat32Array()
		var d_y := PackedFloat32Array()
		var n := rest_verts.size()
		idx0.resize(n)
		idx1.resize(n)
		idx2.resize(n)
		idx3.resize(n)
		w_u.resize(n)
		w_v.resize(n)
		d_y.resize(n)
		for i: int in n:
			var rv := rest_verts[i]
			var v_frac := clampf(1.0 - (rv.x - min_x) * inv_sx, 0.0, 1.0) * float(XPBD_ROWS)
			var u_frac := clampf((rv.z - min_z) * inv_sz, 0.0, 1.0) * float(XPBD_COLS)
			var r0 := mini(int(v_frac), XPBD_ROWS - 1)
			var c0 := mini(int(u_frac), XPBD_COLS - 1)
			idx0[i] = r0 * stride + c0
			idx1[i] = r0 * stride + c0 + 1
			idx2[i] = (r0 + 1) * stride + c0
			idx3[i] = (r0 + 1) * stride + c0 + 1
			w_u[i] = u_frac - float(c0)
			w_v[i] = v_frac - float(r0)
			d_y[i] = rv.y - _bounds.position.y
		_interp_cache.append({
			"i0": idx0, "i1": idx1, "i2": idx2, "i3": idx3,
			"u": w_u, "v": w_v, "dy": d_y,
		})
		var mat := _mesh_node.get_surface_override_material(s)
		if not mat:
			mat = src.surface_get_material(s)
		_surface_mats.append(mat)
		live.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mat:
			live.surface_set_material(s, mat)
	_mesh_node.mesh = live
	for s in _surface_mats.size():
		if _surface_mats[s]:
			_mesh_node.set_surface_override_material(s, _surface_mats[s])


func _on_taken(at: Vector3) -> void:
	if not _xpbd:
		return
	_held = true
	_xpbd_active = true
	_pinned_by_weight = false
	_pin_ids.clear()
	_last_xform = _body.global_transform
	_xpbd.reset_pose(_mesh_origin())
	_xpbd.clear_pins()
	_xpbd.pin_near(at, 0.07)
	_refresh_support()


func _on_dropped() -> void:
	if not _xpbd:
		return
	_held = false
	_xpbd_active = true
	_xpbd.clear_pins()
	_xpbd.wake()
	_refresh_support()


## Re-sync the XPBD sheet to the RigidBody3D pose and wake deformation (e.g. after teleport/load).
func wake_sheet() -> void:
	if not _xpbd or not _body:
		return
	_xpbd_active = true
	_last_xform = _body.global_transform
	_xpbd.reset_pose(_mesh_origin())
	_refresh_support()
	_xpbd.wake()


## Current vertical span (droop/curl) of the simulated thin-shell sheet in metres.
func vertical_droop() -> float:
	return _xpbd.vertical_span() if _xpbd else 0.0


## Lowest world-space Y coordinate across all simulated sheet vertices (or body Y if inactive).
func lowest_world_y() -> float:
	if not _xpbd:
		return _body.global_position.y if _body else INF
	var lowest := INF
	for p: Vector3 in _xpbd.world_positions():
		lowest = minf(lowest, p.y)
	return lowest


## Whether a heavy loose object is currently resting on and pinning part of this sheet.
func is_pinned_by_weight() -> bool:
	return _pinned_by_weight


## Whether the XPBD thin-shell solver is asleep (zero per-frame CPU/GPU work).
func is_xpbd_sleeping() -> bool:
	return not _xpbd_active or not _xpbd or _xpbd.is_sleeping()


func _apply_weight_pins() -> void:
	if not _xpbd or not _body or not _body.is_inside_tree():
		return
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(_size.x * 0.95, 0.024, _size.z * 0.95)
	query.shape = box
	query.transform = _body.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.014, 0))
	query.collision_mask = PropHandle.LOOSE
	query.exclude = [_body.get_rid()]
	var hits := _body.get_world_3d().direct_space_state.intersect_shape(query, 8)
	var heavy: Array[RigidBody3D] = []
	var ids: Array[int] = []
	for hit in hits:
		var other := hit.get("collider") as RigidBody3D
		if other and other.mass >= PIN_WEIGHT_MIN:
			heavy.append(other)
			ids.append(other.get_instance_id())
	ids.sort()
	if ids == _pin_ids:
		return
	_pin_ids = ids
	_xpbd.clear_pins()
	_pinned_by_weight = false
	for other in heavy:
		var other_box := ItemShape.join(ItemShape.boxes(other))
		var rad := clampf(maxf(other_box.size.x, other_box.size.z) * 0.55, 0.03, 0.14)
		_xpbd.pin_near(other.global_position, rad)
		_pinned_by_weight = true


func _physics_process(delta: float) -> void:
	if not _body:
		return
	_step_aero(delta)
	_step_xpbd(delta)


func _step_aero(delta: float) -> void:
	if _body.sleeping or _body.gravity_scale <= 0.0:
		return
	var vel := _body.linear_velocity
	if vel.length_squared() < 0.0001:
		return
	var normal := _body.global_basis.y.normalized()
	var v_n := vel.dot(normal)
	var v_t := vel - normal * v_n
	var max_decel := absf(v_n) / maxf(delta, 0.001)
	var drag_n_mag := minf(absf(v_n) * (NORMAL_LINEAR + NORMAL_QUAD * absf(v_n)) * _drag_scale,
			max_decel * 0.75)
	var drag_acc := -normal * (signf(v_n) * drag_n_mag) \
			- v_t * minf(EDGE_DRAG, 0.5 / maxf(delta, 0.001))
	if absf(v_n) > FALL_THRESHOLD:
		var tilt := Vector3(normal.x, 0.0, normal.z)
		drag_acc += tilt * (-v_n * GLIDE)
		_phase = fmod(_phase + delta * _freq * TAU, TAU)
		var right := normal.cross(Vector3.UP)
		var flutter := _body.global_basis.x * (sin(_phase) * FLUTTER_TORQUE) \
				+ _body.global_basis.z * (cos(_phase * 0.73) * FLUTTER_TORQUE * 0.7)
		var torque := (right * RIGHTING + flutter) * _drag_scale * minf(absf(v_n), 1.5)
		_body.apply_torque(torque)
		_body.angular_velocity = _body.angular_velocity.move_toward(Vector3.ZERO,
				AIR_SPIN_DAMP * delta)
	_body.apply_central_force(drag_acc * _body.mass)


func _step_xpbd(delta: float) -> void:
	if not _xpbd or not _mesh_node or _rest_surfaces.is_empty():
		return
	var grav := Vector3.DOWN * float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	if _held:
		var delta_xform := _body.global_transform * _last_xform.affine_inverse()
		var move_speed := delta_xform.origin.length() / maxf(delta, 0.001)
		if move_speed > 0.45:
			ContactAudio.rustle_on(_body, clampf((move_speed - 0.45) / 1.4, 0.2, 0.9))
		_xpbd.move_pins(delta_xform)
		_last_xform = _body.global_transform
		_refresh_support()
		_xpbd.step(delta, grav, _support_y)
		_mesh_tick += 1
		if _mesh_tick >= MESH_REFRESH:
			_mesh_tick = 0
			_apply_xpbd_to_mesh()
		return
	var moved := _body.global_position.distance_squared_to(_last_xform.origin) > MOVE_WAKE_SQ
	if moved:
		_xpbd_active = true
		_last_xform = _body.global_transform
		_xpbd.reset_pose(_mesh_origin())
		_refresh_support()
		_xpbd.wake()
	if not _xpbd_active or _xpbd.is_sleeping():
		return
	_support_tick += 1
	if _support_tick >= SUPPORT_REFRESH or _support_y.is_empty():
		_support_tick = 0
		_refresh_support()
		_apply_weight_pins()
	_xpbd.step(delta, grav, _support_y)
	_mesh_tick += 1
	if _mesh_tick >= MESH_REFRESH or _xpbd.is_sleeping():
		_mesh_tick = 0
		_apply_xpbd_to_mesh()


func _refresh_support() -> void:
	if not _xpbd or not _body or not _body.is_inside_tree():
		return
	var world_pts := _xpbd.world_positions()
	var count := world_pts.size()
	if _support_y.size() != count:
		_support_y.resize(count)
	var space := _body.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = PropHandle.FIXED | PropHandle.LOOSE
	ray.exclude = [_body.get_rid()]
	for i: int in count:
		var p := world_pts[i]
		var top := maxf(p.y, _body.global_position.y) + 0.006
		ray.from = Vector3(p.x, top, p.z)
		ray.to = Vector3(p.x, p.y - 0.18, p.z)
		var hit := space.intersect_ray(ray)
		_support_y[i] = (hit.position as Vector3).y if hit else -1000.0


func _apply_xpbd_to_mesh() -> void:
	var inv := _mesh_node.global_transform.affine_inverse()
	var grid := _xpbd.local_positions(inv)
	var live := _mesh_node.mesh as ArrayMesh
	if not live:
		return
	live.clear_surfaces()
	for s in _rest_surfaces.size():
		var src_arr: Array = _rest_surfaces[s]
		var out_arr := src_arr.duplicate()
		var cache: Dictionary = _interp_cache[s]
		var idx0: PackedInt32Array = cache["i0"]
		var idx1: PackedInt32Array = cache["i1"]
		var idx2: PackedInt32Array = cache["i2"]
		var idx3: PackedInt32Array = cache["i3"]
		var w_u: PackedFloat32Array = cache["u"]
		var w_v: PackedFloat32Array = cache["v"]
		var d_y: PackedFloat32Array = cache["dy"]
		var n := idx0.size()
		var verts := PackedVector3Array()
		verts.resize(n)
		for i: int in n:
			var top_row := grid[idx0[i]].lerp(grid[idx1[i]], w_u[i])
			var bot_row := grid[idx2[i]].lerp(grid[idx3[i]], w_u[i])
			var sim_p := top_row.lerp(bot_row, w_v[i])
			verts[i] = Vector3(sim_p.x, sim_p.y + d_y[i], sim_p.z)
		out_arr[Mesh.ARRAY_VERTEX] = verts
		live.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arr)
		if s < _surface_mats.size() and _surface_mats[s]:
			live.surface_set_material(s, _surface_mats[s])
	var writing := _body.get_node_or_null("Page") as WritingSurface
	if writing:
		writing.sync_sheet(_mesh_node)


## Build a subdivided curved sheet matching the room's desk documents.
## Local +X points to the top of the page, +Z to the right, +Y up.
## Surface 0 is the top face (with full page UVs); surface 1 is the plain underside.
static func build_mesh(size := A4, curl := 0.011, wave := 0.0005, sheet_seed := 0,
		droop := 0.0) -> ArrayMesh:
	var length := size.x
	var width := size.y
	var grid: Array[Array] = []
	var normals: Array[Array] = []
	var phase_a := float(sheet_seed) * 1.37
	var phase_b := float(sheet_seed) * 2.91
	for r in ROWS + 1:
		var row_pts: Array[Vector3] = []
		var row_nrm: Array[Vector3] = []
		var v := float(r) / ROWS
		var x := (0.5 - v) * length
		for c in COLS + 1:
			var u := float(c) / COLS
			var z := (u - 0.5) * width
			var y := _height(x, z, length, width, curl, wave, phase_a, phase_b, droop)
			row_pts.append(Vector3(x, y, z))
			var eps := 0.004
			var hx := _height(x + eps, z, length, width, curl, wave, phase_a, phase_b, droop) \
					- _height(x - eps, z, length, width, curl, wave, phase_a, phase_b, droop)
			var hz := _height(x, z + eps, length, width, curl, wave, phase_a, phase_b, droop) \
					- _height(x, z - eps, length, width, curl, wave, phase_a, phase_b, droop)
			row_nrm.append(Vector3(-hx / (2.0 * eps), 1.0, -hz / (2.0 * eps)).normalized())
		grid.append(row_pts)
		normals.append(row_nrm)
	var mesh := ArrayMesh.new()
	_add_face(mesh, grid, normals, true)
	_add_face(mesh, grid, normals, false)
	return mesh


static func _height(x: float, z: float, length: float, width: float, curl: float, wave: float,
		phase_a: float, phase_b: float, droop: float) -> float:
	var ripple := wave * 0.5 * (1.0 + 0.6 * sin(x * 19.0 + phase_a) * cos(z * 23.0 + phase_b)
			+ 0.4 * sin((x + z) * 31.0 + phase_b))
	var end_factor := maxf(0.0, absf(x) / length * 2.0 - 0.55)
	var edge_curl := curl * end_factor * end_factor
	var corner_factor := maxf(0.0, absf(z) / width * 2.0 - 0.65)
	var corner_curl := curl * 0.18 * corner_factor * corner_factor
	var sag := 0.0
	if droop > 0.0:
		var t := clampf((x + length * 0.5) / length, 0.0, 1.0)
		sag = -droop * t * t
	return 0.0003 + ripple + edge_curl + corner_curl + sag


static func _add_face(mesh: ArrayMesh, grid: Array[Array], normals: Array[Array],
		top: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var offset := Vector3.ZERO if top else Vector3(0.0, -THICKNESS, 0.0)
	var sign_n := 1.0 if top else -1.0
	for r in ROWS:
		var v0 := float(r) / ROWS
		var v1 := float(r + 1) / ROWS
		for c in COLS:
			var u0 := float(c) / COLS
			var u1 := float(c + 1) / COLS
			var p00: Vector3 = grid[r][c] + offset
			var p01: Vector3 = grid[r][c + 1] + offset
			var p10: Vector3 = grid[r + 1][c] + offset
			var p11: Vector3 = grid[r + 1][c + 1] + offset
			var n00: Vector3 = normals[r][c] * sign_n
			var n01: Vector3 = normals[r][c + 1] * sign_n
			var n10: Vector3 = normals[r + 1][c] * sign_n
			var n11: Vector3 = normals[r + 1][c + 1] * sign_n
			if top:
				_emit(st, p00, n00, Vector2(u0, v0))
				_emit(st, p01, n01, Vector2(u1, v0))
				_emit(st, p11, n11, Vector2(u1, v1))
				_emit(st, p00, n00, Vector2(u0, v0))
				_emit(st, p11, n11, Vector2(u1, v1))
				_emit(st, p10, n10, Vector2(u0, v1))
			else:
				_emit(st, p00, n00, Vector2(u0, v0))
				_emit(st, p11, n11, Vector2(u1, v1))
				_emit(st, p01, n01, Vector2(u1, v0))
				_emit(st, p00, n00, Vector2(u0, v0))
				_emit(st, p10, n10, Vector2(u0, v1))
				_emit(st, p11, n11, Vector2(u1, v1))
	st.commit(mesh)


static func _emit(st: SurfaceTool, point: Vector3, normal: Vector3, uv: Vector2) -> void:
	st.set_normal(normal)
	st.set_uv(uv)
	st.add_vertex(point)


## Create a curved document visual that accepts a PrintedPage material on its top face.
static func make_visual(paper_material: Material, printed: PrintedPage = null, curl := 0.011,
		sheet_seed := 0, droop := 0.0) -> MeshInstance3D:
	var shown := MeshInstance3D.new()
	shown.name = "SheetMesh"
	shown.mesh = build_mesh(A4, curl, 0.0005, sheet_seed, droop)
	shown.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	apply_surface(shown, paper_material, printed)
	return shown


## Apply printed ink (or blank paper) directly to the curved top face of a sheet mesh.
static func apply_surface(shown: MeshInstance3D, paper_material: Material,
		printed: PrintedPage) -> void:
	shown.set_surface_override_material(0, printed.material() if printed else paper_material)
	shown.set_surface_override_material(1, paper_material)
