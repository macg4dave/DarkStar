class_name PaperSheet
extends Node
## Shared paper physics and curved document mesh for every loose sheet in a room.
## Gives sheets face-normal air drag, gentle aerodynamic flutter and soft non-bouncing landings,
## and builds curved A4 meshes matching the desk documents so printed pages look identical to them.

const A4 := Vector2(0.297, 0.21)
const A4_AREA := 0.297 * 0.21
const THICKNESS := 0.00018
const COLS := 10
const ROWS := 24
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
const FALL_THRESHOLD := 0.12

static var _physics_mat: PhysicsMaterial

var _body: RigidBody3D
var _phase := 0.0
var _freq := FLUTTER_HZ
var _drag_scale := 1.0


static func attach(body: RigidBody3D, area := A4_AREA, seed := 0) -> PaperSheet:
	var sheet := PaperSheet.new()
	sheet.name = "PaperSheet"
	sheet._body = body
	sheet._drag_scale = clampf(area / A4_AREA, 0.45, 1.4)
	sheet._phase = fmod(absf(float(seed) * 1.73), TAU)
	sheet._freq = FLUTTER_HZ * (0.88 + 0.24 * fposmod(float(seed) * 0.618, 1.0))
	body.add_child(sheet)
	return sheet


static func physics_material() -> PhysicsMaterial:
	if not _physics_mat:
		_physics_mat = PhysicsMaterial.new()
		_physics_mat.bounce = 0.0
		_physics_mat.friction = 0.72
	return _physics_mat


func _ready() -> void:
	if not _body:
		_body = get_parent() as RigidBody3D
	if _body:
		_body.physics_material_override = physics_material()


func _physics_process(delta: float) -> void:
	if not _body or _body.sleeping or _body.gravity_scale <= 0.0:
		return
	var vel := _body.linear_velocity
	var speed_sq := vel.length_squared()
	if speed_sq < 0.0001:
		return
	var normal := _body.global_basis.y.normalized()
	var v_n := vel.dot(normal)
	var v_t := vel - normal * v_n
	# Strong drag across the flat face, light drag slicing edge-on.
	var max_decel := absf(v_n) / maxf(delta, 0.001)
	var drag_n_mag := minf(absf(v_n) * (NORMAL_LINEAR + NORMAL_QUAD * absf(v_n)) * _drag_scale,
			max_decel * 0.75)
	var drag_acc := -normal * (signf(v_n) * drag_n_mag) - v_t * minf(EDGE_DRAG, 0.5 / maxf(delta, 0.001))
	# Gentle sideways glide when tilted in flight.
	if absf(v_n) > FALL_THRESHOLD:
		var tilt := Vector3(normal.x, 0.0, normal.z)
		drag_acc += tilt * (-v_n * GLIDE)
		_phase = fmod(_phase + delta * _freq * TAU, TAU)
		# Tend to plane flat while fluttering gently side to side.
		var right := normal.cross(Vector3.UP)
		var flutter := _body.global_basis.x * (sin(_phase) * FLUTTER_TORQUE) \
				+ _body.global_basis.z * (cos(_phase * 0.73) * FLUTTER_TORQUE * 0.7)
		var torque := (right * RIGHTING + flutter) * _drag_scale * minf(absf(v_n), 1.5)
		_body.apply_torque(torque)
		_body.angular_velocity = _body.angular_velocity.move_toward(Vector3.ZERO, AIR_SPIN_DAMP * delta)
	_body.apply_central_force(drag_acc * _body.mass)


## Build a subdivided curved sheet matching the room's desk documents.
## Local +X points to the top of the page, +Z to the right, +Y up.
## Surface 0 is the top face (with full page UVs); surface 1 is the plain underside.
static func build_mesh(size := A4, curl := 0.011, wave := 0.0005, seed := 0,
		droop := 0.0) -> ArrayMesh:
	var length := size.x
	var width := size.y
	var grid: Array[Array] = []
	var normals: Array[Array] = []
	var phase_a := float(seed) * 1.37
	var phase_b := float(seed) * 2.91
	for r in ROWS + 1:
		var row_pts: Array[Vector3] = []
		var row_nrm: Array[Vector3] = []
		var v := float(r) / ROWS
		# Top of page (+X) at v = 0, bottom (-X) at v = 1.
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
				# Clockwise looking from +Y: p00 -> p01 -> p11, p00 -> p11 -> p10.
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
		seed := 0, droop := 0.0) -> MeshInstance3D:
	var shown := MeshInstance3D.new()
	shown.name = "SheetMesh"
	shown.mesh = build_mesh(A4, curl, 0.0005, seed, droop)
	shown.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	apply_surface(shown, paper_material, printed)
	return shown


## Apply printed ink (or blank paper) directly to the curved top face of a sheet mesh.
static func apply_surface(shown: MeshInstance3D, paper_material: Material,
		printed: PrintedPage) -> void:
	shown.set_surface_override_material(0, printed.material() if printed else paper_material)
	shown.set_surface_override_material(1, paper_material)
