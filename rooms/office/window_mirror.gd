extends SubViewport
## What the window panes reflect. A camera stands where the glass would show the player's eyes, on
## the far side of it, and its view is cut to the panes, so every pixel drawn is one on the glass.
## Draws nothing while the window is out of sight.

## Height of the picture. The reflection is faint, so it needs less detail than the room.
const LINES := 480
## Just inside the glass, so that the panes and their raindrops are not in the picture.
const INSIDE := 0.006
const FAR := 7.0
## Eyes nearer to the glass than this see it edge on.
const NEAREST := 0.05

var eye := Camera3D.new()
## The panes as one upright rectangle in the world, at the room side of the glass.
var panes: AABB
var glass: ShaderMaterial


## Call before adding this to the room. The room's own environment lights the reflection.
func setup(bounds: AABB, material: ShaderMaterial) -> void:
	name = "Mirror"
	panes = bounds
	glass = material
	size = Vector2i(roundi(LINES * bounds.size.x / bounds.size.y), LINES)
	render_target_update_mode = UPDATE_DISABLED
	# Linear light, which the glass adds to the view before the picture is graded.
	use_hdr_2d = true
	positional_shadow_atlas_size = 1024
	mesh_lod_threshold = 4.0
	msaa_3d = Viewport.MSAA_2X
	eye.rotation.y = PI
	eye.projection = Camera3D.PROJECTION_FRUSTUM
	add_child(eye)


func _ready() -> void:
	var environment := get_parent().get_viewport().find_world_3d().environment
	if environment:
		eye.environment = _plain(environment)
	glass.set_shader_parameter("mirror", get_texture())
	glass.set_shader_parameter("mirror_corner", Vector2(panes.end.x, panes.end.y))
	glass.set_shader_parameter("mirror_size", Vector2(panes.size.x, panes.size.y))


func _process(_delta: float) -> void:
	var watcher := get_parent().get_viewport().get_camera_3d()
	var seen := watcher != null and _in_view(watcher)
	render_target_update_mode = UPDATE_ALWAYS if seen else UPDATE_DISABLED
	if seen:
		_follow(watcher.global_position)


func _follow(from: Vector3) -> void:
	var away := from.z - panes.end.z
	var middle := panes.get_center()
	eye.global_position = Vector3(from.x, from.y, panes.end.z - away)
	# Widen the cut with the distance from the glass to where the picture begins.
	var reach := (away + INSIDE) / away
	# The camera looks back into the room, so its right is the window's left.
	var aside := Vector2(from.x - middle.x, middle.y - from.y) * reach
	eye.set_frustum(panes.size.y * reach, aside, away + INSIDE, away + FAR)


func _in_view(watcher: Camera3D) -> bool:
	if watcher.global_position.z - panes.end.z < NEAREST:
		return false
	for side in watcher.get_frustum():
		# The planes face outwards. Beyond one of them means out of sight.
		if side.distance_to(panes.get_support(-side.normal)) > 0.0:
			return false
	return true


## The same light without the effects that are lost in a faint reflection or belong to the final view.
func _plain(environment: Environment) -> Environment:
	var plain := environment.duplicate() as Environment
	plain.ssao_enabled = false
	plain.ssil_enabled = false
	plain.glow_enabled = false
	plain.volumetric_fog_enabled = false
	plain.adjustment_enabled = false
	plain.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	plain.tonemap_exposure = 1.0
	return plain
