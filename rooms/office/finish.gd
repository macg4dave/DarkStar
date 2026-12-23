@tool
class_name Finish
extends RefCounted
## Every material in the office, by name. Models carry only the names.

const ART := "res://assets/office/%s_%s.jpg"
## Glow of the ceiling bulb's middle while it is on. Its rim glows about a quarter of this.
const BULB_GLOW := 9.0
## Plain surfaces: tint, roughness, metal, grime, dust, and optionally bump and grain.
const PLAIN := {
	"ochre": [Color("d09b31"), 0.72, 0.0, 0.4, 0.15],
	"ink_red": [Color("97372b"), 0.52, 0.0, 0.25, 0.2],
	"lcd": [Color("9ca588"), 0.26, 0.0, 0.3, 0.15],
	"beige": [Color("cdc4a6"), 0.46, 0.0, 0.35, 0.35, 0.0, 130.0],
	"beige_dark": [Color("aea38a"), 0.5, 0.0, 0.4, 0.2, 0.0, 130.0],
	"steel_beige": [Color("c2ad7c"), 0.42, 0.0, 0.3, 0.4, 0.25, 70.0],
	"key": [Color("d9d0b8"), 0.42, 0.0, 0.45, 0.1, 0.0, 80.0],
	"worn_key": [Color("cfc5ab"), 0.27, 0.0, 0.55, 0.05, 0.0, 80.0],
	"key_dark": [Color("aba08a"), 0.45, 0.0, 0.45, 0.1, 0.0, 80.0],
	"phone": [Color("3d4044"), 0.42, 0.0, 0.3, 0.25, 0.0, 60.0],
	"phone_dark": [Color("2b2d30"), 0.5, 0.0, 0.3, 0.1, 0.0],
	"casing": [Color("cfcdc4"), 0.42, 0.0, 0.2, 0.2, 0.0, 130.0],
	"casing_dark": [Color("5c5f63"), 0.5, 0.0, 0.2, 0.25, 0.0, 130.0],
	"bin_plastic": [Color("3a3d42"), 0.46, 0.0, 0.35, 0.35, 0.0, 130.0],
	"board_white": [Color("d9d4c6"), 0.82, 0.0, 0.35, 0.3, 0.3, 60.0],
	"cardboard_print": [Color("c9a878"), 0.85, 0.0, 0.2, 0.0, 0.0],
	"tape": [Color("9a7040"), 0.2, 0.0, 0.2, 0.25, 0.1, 40.0],
	"smoke": [Color("17191c"), 0.1, 0.0, 0.15, 0.1, 0.0],
	"cover_red": [Color("7e332c"), 0.42, 0.0, 0.3, 0.2, 0.05],
	"cover_navy": [Color("2a3752"), 0.4, 0.0, 0.3, 0.2, 0.05],
	"cover_green": [Color("3c5443"), 0.45, 0.0, 0.3, 0.2, 0.05],
	"cover_teal": [Color("3b6064"), 0.4, 0.0, 0.3, 0.2, 0.05],
	"cover_black": [Color("1d1d20"), 0.38, 0.0, 0.25, 0.25, 0.05],
	"cover_white": [Color("ddd8cb"), 0.4, 0.0, 0.4, 0.2, 0.05],
	"cover_cream": [Color("cbb98f"), 0.5, 0.0, 0.4, 0.2, 0.05],
	"cover_yellow": [Color("c2a048"), 0.42, 0.0, 0.35, 0.2, 0.05],
	"cover_sand": [Color("ac9c80"), 0.6, 0.0, 0.5, 0.25, 0.05],
	"cover_slate": [Color("66727c"), 0.45, 0.0, 0.4, 0.2, 0.05],
	"cover_maroon": [Color("4b2426"), 0.6, 0.0, 0.4, 0.25, 0.2],
	"cover_olive": [Color("66654a"), 0.5, 0.0, 0.4, 0.2, 0.05],
	"cover_brown": [Color("59432f"), 0.6, 0.0, 0.4, 0.25, 0.2],
	"sticky": [Color("d9c765"), 0.85, 0.0, 0.1, 0.0],
	"manila": [Color("b8935f"), 0.8, 0.0, 0.25, 0.05],
	"cover_orange": [Color("a8623f"), 0.42, 0.0, 0.35, 0.2, 0.05],
	"pages": [Color("cdbf9d"), 0.9, 0.0, 0.3, 0.3, 0.4, 70.0],
	"print_white": [Color("e8e4d8"), 0.45, 0.0, 0.1, 0.0, 0.0],
	"print_gold": [Color("cfa95a"), 0.38, 0.75, 0.1, 0.0, 0.0],
	"void": [Color("0b0a09"), 0.9, 0.0, 0.0, 0.0],
	"rubber": [Color("1b1a19"), 0.8, 0.0, 0.2, 0.3],
	"cable": [Color("1d1c1b"), 0.6, 0.0, 0.1, 0.4],
	"cable_beige": [Color("b5aa90"), 0.5, 0.0, 0.3, 0.4],
	"metal": [Color("c4c1ba"), 0.26, 1.0, 0.2, 0.05, 0.0, 90.0],
	"lamp_metal": [Color("2f2a24"), 0.34, 0.6, 0.2, 0.3, 0.05],
	"wipe_white": [Color("d6d8d5"), 0.2, 0.0, 0.08, 0.04, 0.0],
	"ink": [Color("1c1b1a"), 0.6, 0.0, 0.0, 0.0],
	"ink_grey": [Color("56524a"), 0.6, 0.0, 0.0, 0.0],
	"sticker": [Color("1d3f78"), 0.3, 0.0, 0.2, 0.0],
	"paper": [Color("dcd8cb"), 0.85, 0.0, 0.1, 0.0],
	"mat_cloth": [Color("25324f"), 0.92, 0.0, 0.35, 0.25, 0.8, 90.0],
	"ironing_cloth": [Color("a9b4b8"), 0.92, 0.0, 0.4, 0.25, 0.6, 90.0],
	"ironing_stripe": [Color("5f7d92"), 0.92, 0.0, 0.4, 0.2, 0.6, 90.0],
	"grille": [Color("23211f"), 0.9, 0.0, 0.1, 0.1, 1.0, 120.0],
	"glaze": [Color("e6dfcf"), 0.12, 0.0, 0.1, 0.0, 0.05],
	"glaze_band": [Color("2f4a6b"), 0.14, 0.0, 0.1, 0.0, 0.05],
	"tea": [Color("5a3216"), 0.06, 0.0, 0.0, 0.0, 0.0],
	"gloss": [Color("e2ded3"), 0.24, 0.0, 0.1, 0.15, 0.05, 26.0],
	"gloss_dark": [Color("9c978c"), 0.6, 0.0, 0.2, 0.0],
	"concrete": [Color("7a776f"), 0.9, 0.0, 0.4, 0.0],
	"bark": [Color("40362c"), 0.95, 0.0, 0.5, 0.0],
	"hedge": [Color("1c2a16"), 0.95, 0.0, 0.5, 0.0],
	"door_paint": [Color("27403a"), 0.4, 0.0, 0.2, 0.0],
	"window_dark": [Color("0b0f16"), 0.08, 0.0, 0.0, 0.0],
}
## Moulded plastics and the depth of their pebbled finish. Worn keys are nearly smooth.
const MOULDED := {
	"beige": 1.3, "beige_dark": 1.2, "key": 0.8, "worn_key": 0.15, "key_dark": 0.8, "phone": 0.8,
	"phone_dark": 0.8, "casing": 0.9, "casing_dark": 1.0, "bin_plastic": 1.0,
}
## Printed pictures.
const PRINTS := {
	"print_landscape": "res://assets/office/print_landscape.jpg",
	"print_flowers": "res://assets/office/print_flowers.jpg",
	"print_seascape": "res://assets/office/print_seascape.jpg",
	# Our own desk, on the covers of the magazine and the guide.
	"print_computer": "res://rooms/office/print_computer.jpg",
}
## Surfaces that give off light: colour and strength.
const GLOWING := {
	"led_green": [Color("5dff6a"), 2.5],
	"led_amber": [Color("ffae2b"), 2.0],
	"led_off": [Color("33120c"), 0.0],
	"window_lit": [Color("ffb765"), 1.0],
	"window_dim": [Color("b8713c"), 0.4],
	"sodium": [Color("ff9a3a"), 9.0],
}
## Photographed surfaces: texture set, tint, texture repeats per metre, normal strength, and whether
## to map from world space.
const PHOTO := {
	"wallpaper": ["wallpaper", Color("dfd8c4"), 1.1, 0.9, true],
	"ceiling": ["ceiling", Color(1.0, 1.0, 0.97), 0.7, 0.32, true],
	"carpet": ["carpet", Color(1.75, 1.6, 1.5), 1.6, 0.8, true],
	# The picture covers 1.83 m, with the grain upright.
	"desk_wood": ["oak_veneer", Color(0.88, 0.87, 0.74), 1.0 / 1.83, 0.7, false],
	# The bookshelf was bought separately: paler and yellower than the desk.
	"veneer": ["oak_veneer", Color(1.14, 1.12, 0.98), 1.0 / 1.83, 0.7, false],
	"brick": ["house_brick", Color(0.8, 0.66, 0.6), 0.55, 1.0, true],
	"roof": ["roof_tile", Color(0.75, 0.62, 0.56), 0.5, 1.0, true],
	"chair_cloth": ["chair_weave", Color(0.5, 0.62, 0.95), 4.0, 1.0, false],
	"cardboard": ["cardboard", Color(0.85, 0.9, 1.12), 3.5, 0.7, false],
	"cork": ["cork", Color(0.84, 0.87, 0.86), 2.4, 1.0, true],
	"curtain": ["curtain_cloth", Color(1.9, 1.65, 1.3), 3.0, 0.4, false],
}
## Ground outside, drawn by ground.gdshader: texture set, tint, repeats per metre, normal strength,
## unevenness, dampness, shine, and whether the picture runs along the street.
const GROUND := {
	"asphalt": ["road", Color(1.0, 1.0, 1.0), 1.0 / 7.0, 1.0, 0.35, 0.6, 0.5, true],
	"paving": ["paving", Color(0.85, 0.85, 0.85), 1.0 / 2.7, 1.0, 0.3, 0.3, 0.4, false],
	"lawn": ["lawn", Color(0.62, 0.66, 0.55), 1.0 / 1.4, 1.2, 0.55, 0.0, 0.04, false],
}
## Surfaces drawn by wear.gdshader. The order gives surface_kind. Veneer is wood for plain
## boxes, which have no useful UVs.
const WORN := ["desktop", "carpet", "wallpaper", "desk_wood", "veneer", "ceiling"]
static var made: Dictionary = {}


static func named(id: String) -> Material:
	if not made.has(id):
		made[id] = build(id)
	return made[id]


static func build(id: String) -> Material:
	if id in WORN:
		return worn(id)
	if PHOTO.has(id):
		return photo(id)
	if PRINTS.has(id):
		var art := StandardMaterial3D.new()
		art.albedo_texture = load(PRINTS[id] as String)
		art.roughness = 0.6
		art.cull_mode = BaseMaterial3D.CULL_DISABLED
		art.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		return art
	if GROUND.has(id):
		return ground(id)
	if GLOWING.has(id):
		var lamp := StandardMaterial3D.new()
		lamp.albedo_color = GLOWING[id][0]
		lamp.roughness = 0.3
		lamp.emission_enabled = GLOWING[id][1] > 0
		lamp.emission = GLOWING[id][0]
		lamp.emission_energy_multiplier = GLOWING[id][1]
		return lamp
	if id == "glass":
		var pane := StandardMaterial3D.new()
		pane.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pane.albedo_color = Color(0.75, 0.82, 0.85, 0.05)
		pane.roughness = 0.04
		pane.metallic_specular = 0.6
		return pane
	if id == "screen":
		var tube := ShaderMaterial.new()
		tube.shader = preload("res://rooms/office/crt.gdshader")
		tube.set_shader_parameter("noise", grain())
		return tube
	if not PLAIN.has(id):
		push_error("No finish named " + id)
		return null
	var row: Array = PLAIN[id]
	var plain := ShaderMaterial.new()
	plain.shader = preload("res://rooms/office/surface.gdshader")
	plain.set_shader_parameter("noise", grain())
	var fields := ["tint", "rough", "metal", "grime", "dust", "bump", "grain"]
	for i in row.size():
		plain.set_shader_parameter(fields[i], row[i])
	if MOULDED.has(id):
		plain.set_shader_parameter("mould", MOULDED[id])
		plain.set_shader_parameter("mould_map", load(ART % ["plastic_mould", "normal"]))
		plain.set_shader_parameter("smudge_map", load(ART % ["plastic_smudge", "rough"]))
	return plain


static func worn(id: String) -> ShaderMaterial:
	var kind := WORN.find(id)
	var row: Array = PHOTO[id if PHOTO.has(id) else "desk_wood"]
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://rooms/office/wear.gdshader")
	for map: String in ["color", "normal", "rough"]:
		surface.set_shader_parameter(map + "_map", load(ART % [row[0], map]))
	surface.set_shader_parameter("grain_map", grain())
	surface.set_shader_parameter("surface_kind", kind)
	surface.set_shader_parameter("tint", row[1])
	surface.set_shader_parameter("repeats", row[2])
	surface.set_shader_parameter("strength", row[3])
	return surface


static func ground(id: String) -> ShaderMaterial:
	var row: Array = GROUND[id]
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://rooms/office/ground.gdshader")
	for map: String in ["color", "normal", "rough"]:
		surface.set_shader_parameter(map + "_map", load(ART % [row[0], map]))
	surface.set_shader_parameter("noise", grain())
	var fields := ["tint", "repeats", "strength", "uneven", "damp", "shine", "along_street"]
	for i in fields.size():
		surface.set_shader_parameter(fields[i], row[i + 1])
	return surface


## Let the breeze move a downloaded plant. Its own pictures stay, and only leaves tremble.
static func sway(root: Node) -> void:
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(index) as BaseMaterial3D
			if not source:
				continue
			if not made.has(source):
				made[source] = living(source)
			part.set_surface_override_material(index, made[source])


static func living(source: BaseMaterial3D) -> ShaderMaterial:
	var plant := ShaderMaterial.new()
	plant.shader = preload("res://rooms/office/foliage.gdshader")
	plant.set_shader_parameter("color_map", source.albedo_texture)
	plant.set_shader_parameter("normal_map", source.normal_texture)
	plant.set_shader_parameter("rough_map", source.roughness_texture)
	plant.set_shader_parameter("uv_scale", source.uv1_scale)
	plant.set_shader_parameter("uv_offset", source.uv1_offset)
	if not (source.resource_name.ends_with("trunk") or source.resource_name.ends_with("branches")):
		plant.set_shader_parameter("flutter", 0.018)
		plant.set_shader_parameter("glow_through", Color(0.16, 0.2, 0.08))
	return plant


static func photo(id: String) -> Material:
	var row: Array = PHOTO[id]
	var surface := StandardMaterial3D.new()
	surface.albedo_texture = load(ART % [row[0], "color"])
	surface.albedo_color = row[1]
	surface.normal_enabled = true
	surface.normal_texture = load(ART % [row[0], "normal"])
	surface.normal_scale = row[3]
	surface.roughness_texture = load(ART % [row[0], "rough"])
	surface.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	surface.uv1_scale = Vector3.ONE * row[2]
	surface.uv1_triplanar = row[4]
	surface.uv1_world_triplanar = row[4]
	surface.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if id in ["chair_cloth", "cardboard"]:
		# These move, so they are mapped from the model instead of the room.
		surface.uv1_triplanar = true
	if id == "chair_cloth":
		surface.rim_enabled = true
		surface.rim = 0.25
		surface.rim_tint = 0.8
	if id == "curtain":
		surface.cull_mode = BaseMaterial3D.CULL_DISABLED
		surface.backlight_enabled = true
		surface.backlight = Color(0.12, 0.13, 0.12)
	return surface


## A photographed cloth for curtain.gd, whose shader folds it.
static func hanging(id: String) -> ShaderMaterial:
	var row: Array = PHOTO[id]
	var cloth := ShaderMaterial.new()
	cloth.shader = preload("res://rooms/office/curtain.gdshader")
	cloth.set_shader_parameter("picture", load(ART % [row[0], "color"]))
	cloth.set_shader_parameter("bumps", load(ART % [row[0], "normal"]))
	cloth.set_shader_parameter("roughness", load(ART % [row[0], "rough"]))
	cloth.set_shader_parameter("tint", row[1])
	cloth.set_shader_parameter("repeats", row[2])
	cloth.set_shader_parameter("bumpiness", row[3])
	cloth.set_shader_parameter("glow_through", Color(0.12, 0.13, 0.12))
	return cloth


## One soft tiling noise shared by every plain surface.
static func grain() -> Texture2D:
	if not made.has("noise"):
		var source := FastNoiseLite.new()
		source.seed = 2002
		source.frequency = 0.02
		source.fractal_octaves = 5
		var texture := ImageTexture.create_from_image(mipped(source.get_seamless_image(512, 512)))
		made["noise"] = texture
	return made["noise"]


static func mipped(image: Image) -> Image:
	image.generate_mipmaps()
	return image


## Give every surface under a model the material its name asks for.
static func dress(root: Node) -> void:
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(index)
			if source and source.resource_name:
				part.set_surface_override_material(index, named(source.resource_name))


## A plain block of one material, such as a sticker or a sheet of paper.
static func block(size: Vector3, id: String) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var made_block := MeshInstance3D.new()
	made_block.mesh = box
	made_block.material_override = named(id)
	return made_block


## Baked bounce would stay behind when a thing is moved. It still receives bounced light.
static func unbaked(root: Node) -> void:
	for part: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		part.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


## Let the bulb and the fabric shade of a lamp glow while its light is on.
static func lit_by(mesh: MeshInstance3D, light: Light3D) -> void:
	for i in mesh.mesh.get_surface_count():
		var finish := mesh.mesh.surface_get_material(i).resource_name
		if finish == "glaze":
			var glass := ShaderMaterial.new()
			glass.shader = preload("res://rooms/office/bulb.gdshader")
			var shine := func() -> void:
				glass.set_shader_parameter("energy", BULB_GLOW if light.visible else 0.0)
			shine.call()
			light.visibility_changed.connect(shine)
			mesh.set_surface_override_material(i, glass)
			continue
		if finish != "curtain":
			continue
		var local := mesh.get_active_material(i).duplicate() as StandardMaterial3D
		local.emission_texture = local.albedo_texture
		# The turned shade has no UVs.
		local.uv1_triplanar = true
		local.uv1_scale = Vector3.ONE * 5.0
		local.emission = Color(1, 0.8, 0.55)
		local.emission_energy_multiplier = 0.5
		local.emission_enabled = light.visible
		mesh.set_surface_override_material(i, local)
		light.visibility_changed.connect(func() -> void:
			local.emission_enabled = light.visible)


## Flat words in one of the fonts in assets/office. height is that of the letters in metres. Words
## wider than widest are set smaller.
static func lettering(words: String, font: String, height: float, ink: String,
		widest: float) -> MeshInstance3D:
	var mesh := TextMesh.new()
	mesh.text = words
	for kind: String in ["otf", "ttf"]:
		var path := "res://assets/office/font_%s.%s" % [font, kind]
		if ResourceLoader.exists(path):
			mesh.font = load(path)
	mesh.font_size = 64
	mesh.pixel_size = height / 64
	mesh.depth = 0.0
	var label := MeshInstance3D.new()
	label.mesh = mesh
	label.material_override = named(ink)
	label.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	label.scale = Vector3.ONE * minf(1.0, widest / mesh.get_aabb().size.x)
	return label
