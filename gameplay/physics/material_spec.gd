class_name MaterialSpec
extends Resource
## Physical material profile for tabletop rigid bodies: density, surface friction, bounce,
## realistic low damping (so objects rock and tip naturally) and acoustic class.

@export var id: StringName = &"plastic"
## Kilograms per cubic metre.
@export var density := 1050.0
@export_range(0.0, 2.0) var friction := 0.55
@export_range(0.0, 1.0) var bounce := 0.04
@export var linear_damp := 0.05
@export var angular_damp := 0.15
## Sound group for contact-driven impact, handling and continuous friction audio.
@export var acoustic_class: StringName = &"plastic"
## How strongly this surface damps hard impacts from other objects (0 = rigid/ringing, 1 = soft).
@export_range(0.0, 1.0) var acoustic_damping := 0.2
## Baseline pitch multiplier for this material class.
@export_range(0.5, 1.8) var base_pitch := 1.0

static var _presets: Dictionary[StringName, MaterialSpec] = {}
static var _physics_mats: Dictionary[String, PhysicsMaterial] = {}


func physics_material() -> PhysicsMaterial:
	var key := "%s:%.3f:%.3f" % [String(id), friction, bounce]
	if not _physics_mats.has(key):
		var mat := PhysicsMaterial.new()
		mat.friction = friction
		mat.bounce = bounce
		_physics_mats[key] = mat
	return _physics_mats[key]


## Resolve the MaterialSpec attached to a body or its owning ancestor, falling back to wood/plastic.
static func of(node: Node, fallback: StringName = &"wood") -> MaterialSpec:
	var cur := node
	for _i in 3:
		if not cur:
			break
		if cur.has_meta(&"material_spec"):
			var found := cur.get_meta(&"material_spec") as MaterialSpec
			if found:
				return found
		cur = cur.get_parent()
	return preset(fallback)


static func preset(kind: StringName) -> MaterialSpec:
	if _presets.is_empty():
		_presets[&"paper"] = _make(&"paper", 800.0, 0.30, 0.0, 0.08, 0.25, &"paper", 0.55, 1.05)
		_presets[&"cardboard"] = _make(&"cardboard", 520.0, 0.68, 0.02, 0.06, 0.18,
				&"cardboard", 0.48, 0.94)
		_presets[&"wood"] = _make(&"wood", 700.0, 0.58, 0.06, 0.04, 0.12, &"wood", 0.25, 1.0)
		_presets[&"plastic"] = _make(&"plastic", 1050.0, 0.52, 0.04, 0.08, 0.22,
				&"plastic", 0.22, 1.06)
		_presets[&"ceramic"] = _make(&"ceramic", 2400.0, 0.62, 0.04, 0.04, 0.10,
				&"ceramic", 0.08, 1.0)
		_presets[&"glass"] = _make(&"glass", 2500.0, 0.48, 0.06, 0.03, 0.10, &"glass", 0.06, 1.02)
		_presets[&"metal"] = _make(&"metal", 7850.0, 0.42, 0.10, 0.03, 0.10, &"metal", 0.05, 1.0)
		_presets[&"rubber"] = _make(&"rubber", 1150.0, 0.95, 0.18, 0.06, 0.20,
				&"rubber", 0.68, 0.92)
		_presets[&"fabric"] = _make(&"fabric", 350.0, 0.85, 0.0, 0.10, 0.25, &"fabric", 0.80, 0.98)
		_presets[&"carpet"] = _make(&"carpet", 400.0, 0.90, 0.0, 0.10, 0.25, &"carpet", 0.86, 0.90)
	return _presets.get(kind, _presets[&"plastic"])


static func _make(spec_id: StringName, rho: float, mu: float, e: float, lin: float, ang: float,
		sound: StringName, damping: float, pitch: float) -> MaterialSpec:
	var spec := MaterialSpec.new()
	spec.id = spec_id
	spec.density = rho
	spec.friction = mu
	spec.bounce = e
	spec.linear_damp = lin
	spec.angular_damp = ang
	spec.acoustic_class = sound
	spec.acoustic_damping = damping
	spec.base_pitch = pitch
	return spec
