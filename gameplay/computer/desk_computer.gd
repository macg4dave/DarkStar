class_name DeskComputer
extends Node3D
## Joins a virtual machine to a monitor and a tower standing in a room: power buttons, lights,
## the live picture on the glass, the light it casts, and leaning in to use it.
##
## The models must name their surfaces screen, led_green and led_amber. The screen material needs
## the shader parameters picture, lines, span and power. Bodies under Monitor and Tower follow the
## models.

## Part of the glass that the picture covers. The rest is the dark edge of the tube.
const SPAN := Vector2(0.955, 0.95)
const LIGHT_GREEN := Color("5dff6a")
const LIGHT_AMBER := Color("ffae2b")
## Seconds for the tube to warm up and for its light to fade.
const WARM := 1.6
const COOL := 0.25

@export var monitor: Node3D
@export var tower: Node3D
## Light that the screen casts into the room.
@export var glow: Light3D
## Energy of that light when the whole screen is white.
@export var glow_energy := 1.6
var monitor_on := true
var monitor_supply := true
var tower_supply := true
var _warmth := 0.0
var _light := Color.BLACK
var _disk := 0
var _disk_until := 0
var _glass: TriangleMesh
var _faces: PackedVector3Array
var _places: PackedVector2Array
var _bounds: AABB
var _glass_node: MeshInstance3D
var _screen: ShaderMaterial
var _power_light: StandardMaterial3D
var _disk_light: StandardMaterial3D
var _monitor_light: StandardMaterial3D
@onready var machine: VirtualMachine = $Machine
@onready var screen_item: Interactable = $Monitor/Screen/Interactable
@onready var monitor_item: Interactable = $Monitor/Power/Interactable
@onready var tower_item: Interactable = $Tower/Power/Interactable
@onready var seat: Camera3D = $Monitor/Seat
@onready var notice: SubViewport = $Notice
@onready var notice_text: Label = $Notice/Text


func _ready() -> void:
	($Monitor as Node3D).global_transform = monitor.global_transform
	($Tower as Node3D).global_transform = tower.global_transform
	($Modem as Node3D).global_position = tower.global_position
	_screen = _own(monitor, "screen") as ShaderMaterial
	_monitor_light = _own(monitor, "led_green") as StandardMaterial3D
	_power_light = _own(tower, "led_green") as StandardMaterial3D
	_disk_light = _own(tower, "led_amber") as StandardMaterial3D
	_screen.set_shader_parameter("span", SPAN)
	_read_glass()
	machine.changed.connect(_refresh)
	machine.drawn.connect(_show)
	# The two buttons of the tower stand side by side. Each has its own collision box.
	_add_button(tower_item, "Button", $Tower/Power/ButtonShape)
	_add_button(tower_item, "Reset", $Tower/Power/ResetShape)
	_add_button(monitor_item, "Button", $Monitor/Power/Shape)
	tower_item.changed.connect(_press_tower)
	monitor_item.changed.connect(_press_monitor)
	monitor_item.restored.connect(_restore_monitor)
	screen_item.activity.connect(_use)
	screen_item.routed.connect(_route)
	_refresh()


func _process(delta: float) -> void:
	var lit := _has_picture()
	_warmth = move_toward(_warmth, float(lit), delta / (WARM if lit else COOL))
	_screen.set_shader_parameter("power", _warmth * _warmth)
	if glow:
		var strength := _light.get_luminance()
		glow.visible = _warmth > 0 and strength > 0.002
		glow.light_color = _light / maxf(maxf(_light.r, _light.g), maxf(_light.b, 0.001))
		glow.light_energy = glow_energy * strength * _warmth
	if machine.disk != _disk:
		_disk = machine.disk
		_disk_until = Time.get_ticks_msec() + 120
	var reading := tower_supply and machine.is_on() and Time.get_ticks_msec() < _disk_until
	_shine(_disk_light, LIGHT_AMBER, reading)


func _add_button(item: Interactable, id: StringName, shape: CollisionShape3D) -> void:
	var extent := (shape.shape as BoxShape3D).size
	TouchPart.add(item, id, AABB(shape.position - extent / 2, extent))


func describe() -> Dictionary:
	var data := machine.describe()
	data.merge({"monitor": monitor_on and monitor_supply, "used": screen_item.busy,
		"tower_supply": tower_supply, "monitor_supply": monitor_supply,
		"warmth": snappedf(_warmth, 0.01),
		"light": _light.to_html(false)})
	return data


## Switched on as far as the player can tell. A machine that failed keeps its lights on.
func _running() -> bool:
	return machine.state != VirtualMachine.State.OFF


func _has_picture() -> bool:
	return monitor_on and monitor_supply and tower_supply and (
			machine.state == VirtualMachine.State.FAILED or machine.texture != null)


func supply(tower_live: bool, monitor_live: bool) -> void:
	if tower_supply and not tower_live:
		machine.cut_power()
		# Without power a broken computer is simply off.
		machine.clear()
	tower_supply = tower_live
	monitor_supply = monitor_live
	_refresh()


func _refresh() -> void:
	var running := tower_supply and _running()
	tower_item.state.disabled = not tower_supply
	tower_item.state.on = running
	screen_item.state.lit = monitor_on and monitor_supply and running
	monitor_item.state.on = monitor_on
	_shine(_power_light, LIGHT_GREEN, running)
	_shine(_monitor_light, LIGHT_GREEN if running else LIGHT_AMBER, monitor_on and monitor_supply)
	if machine.state == VirtualMachine.State.FAILED:
		# The reason is in the log. The room only shows what a broken computer would.
		_show_notice("DISK BOOT FAILURE\n\nCheck the drive and switch off and on again _")
	elif not running:
		_light = Color.BLACK


func _show(light: Color) -> void:
	_light = light.srgb_to_linear()
	_screen.set_shader_parameter("picture", machine.texture)
	_screen.set_shader_parameter("lines", machine.texture.get_size())
	screen_item.surface_size = machine.texture.get_size()


func _show_notice(words: String) -> void:
	notice_text.text = words
	notice.render_target_update_mode = SubViewport.UPDATE_ONCE
	_screen.set_shader_parameter("picture", notice.get_texture())
	_screen.set_shader_parameter("lines", Vector2(notice.size))
	_light = Color(0.01, 0.01, 0.01)


func _press_tower(action: InteractionAction, _decision: Dictionary) -> void:
	if not tower_supply:
		return
	match action.id:
		&"computer_start":
			machine.start()
		&"computer_shut_down":
			if machine.state == VirtualMachine.State.FAILED:
				machine.clear()
			else:
				machine.shut_down()
		&"computer_cut_power":
			machine.cut_power()
		&"computer_reset":
			if machine.state == VirtualMachine.State.FAILED:
				# A broken computer looks for its disk again.
				machine.start()
			else:
				machine.reset()


func _press_monitor(_action: InteractionAction, _decision: Dictionary) -> void:
	monitor_on = not monitor_on
	_refresh()


func _restore_monitor() -> void:
	monitor_on = monitor_item.state.on
	_refresh()


func _use(_action: InteractionAction, phase: String, _elapsed: float) -> void:
	if phase == "started":
		var player := get_viewport().get_camera_3d().get_parent() as Player
		if player:
			player.lean(seat)
	elif phase in ["completed", "cancelled"]:
		machine.release()


func _route(event: InputEvent) -> void:
	if event is InputEventKey:
		machine.press_key(event)
	elif event is InputEventMouse:
		var window := get_viewport().get_visible_rect().size
		var place := _touch(event.position * window / screen_item.surface_size)
		machine.point(place, event as InputEventMouseButton)


## The guest pixel under a place in the window, following the curve of the glass.
func _touch(at: Vector2) -> Vector2i:
	var camera := get_viewport().get_camera_3d()
	var into := _glass_node.global_transform.affine_inverse()
	var from := into * camera.global_position
	var ray := into.basis * camera.project_ray_normal(at)
	# Keep the pointer on the glass when the mouse leaves it.
	var flat := from + ray * ((_bounds.get_center().z - from.z) / minf(ray.z, -0.001))
	var low := _bounds.position + _bounds.size * 0.002
	var high := _bounds.end - _bounds.size * 0.002
	flat = flat.clamp(Vector3(low.x, low.y, flat.z), Vector3(high.x, high.y, flat.z))
	var hit := _glass.intersect_ray(from, (flat - from).normalized())
	if hit.is_empty():
		return Vector2i(screen_item.surface_size / 2)
	var first: int = hit.face_index * 3
	var part := Geometry3D.get_triangle_barycentric_coords(hit.position, _faces[first],
			_faces[first + 1], _faces[first + 2])
	var place := _places[first] * part.x + _places[first + 1] * part.y + _places[first + 2] * part.z
	place = ((place - Vector2(0.5, 0.5)) / SPAN + Vector2(0.5, 0.5)).clamp(Vector2.ZERO,
			Vector2.ONE)
	return Vector2i((place * screen_item.surface_size).min(screen_item.surface_size - Vector2.ONE))


func _read_glass() -> void:
	var found := _surface(monitor, "screen")
	if found.is_empty():
		return
	_glass_node = found[0]
	var arrays := _glass_node.mesh.surface_get_arrays(found[1])
	var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var spots: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		_faces.append(corners[index])
		_places.append(spots[index])
	_bounds = AABB(corners[0], Vector3.ZERO)
	for corner in corners:
		_bounds = _bounds.expand(corner)
	_glass = TriangleMesh.new()
	_glass.create_from_faces(_faces)


## Find a named surface. Returns its mesh instance and index.
static func _surface(model: Node3D, title: String) -> Array:
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(index)
			if source and source.resource_name == title:
				return [part, index]
	push_error("%s has no surface named %s" % [model.name, title])
	return []


## Give a named surface its own copy of its material, so changing it affects nothing else.
static func _own(model: Node3D, title: String) -> Material:
	var found := _surface(model, title)
	if found.is_empty():
		return null
	var part: MeshInstance3D = found[0]
	var copy := part.get_active_material(found[1]).duplicate() as Material
	part.set_surface_override_material(found[1], copy)
	return copy


static func _shine(light: StandardMaterial3D, color: Color, on: bool) -> void:
	light.albedo_color = color if on else color.darkened(0.8)
	light.emission = color
	light.emission_energy_multiplier = 1.2 if on else 0.0
