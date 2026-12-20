class_name PrintedPage
extends RefCounted
## One printed A4 page: its picture, and the words on it, by which the game can tell what was
## printed. The words come from the guest, so only ever compare them.

## Most characters of a saved picture and of its words.
const LIMIT := 500000
const WORDS := 16000
## Photographs are kept less sharp, so that a room full of them still fits in a save.
const QUALITIES: Array[float] = [0.85, 0.6, 0.35, 0.15]
## The print head covers this many strips from the top of the page to the bottom.
const STRIPS := 35
const WHITE := 250
## Size of the paper, with the top of the page along X.
const PAPER := Vector2(0.297, 0.21)

var image: Image
var words: String
## The picture as text, for a save.
var packed: String
## The strips with something on them, from the top.
var inked := PackedByteArray()


## Slow, so call it away from the main thread.
static func of(picture: Image, text: String) -> PrintedPage:
	var page := PrintedPage.new()
	page.words = text.left(WORDS)
	var small := picture.duplicate() as Image
	small.convert(Image.FORMAT_L8)
	for strip in STRIPS:
		var top := strip * small.get_height() / STRIPS * small.get_width()
		var end := (strip + 1) * small.get_height() / STRIPS * small.get_width()
		page.inked.append(int(_lowest(small.get_data().slice(top, end)) < WHITE))
	page.packed = _pack(picture)
	page.image = picture
	page.image.generate_mipmaps()
	return page


## The picture as text, small enough for a save. A page full of fine detail loses some of it.
static func _pack(picture: Image) -> String:
	var small := picture.duplicate() as Image
	while true:
		for quality in QUALITIES:
			var saved := Marshalls.raw_to_base64(small.save_jpg_to_buffer(quality))
			if saved.length() <= LIMIT:
				return saved
		small.resize(small.get_width() / 2, small.get_height() / 2, Image.INTERPOLATE_BILINEAR)
	return ""


static func _lowest(dots: PackedByteArray) -> int:
	dots.sort()
	return dots[0] if dots else 255


## Whether a save may hold this as a page.
static func valid(saved: Variant) -> bool:
	return saved is String and saved.length() <= LIMIT


static func unpack(saved: String, text: String) -> PrintedPage:
	var picture := Image.new()
	if picture.load_jpg_from_buffer(Marshalls.base64_to_raw(saved)) != OK:
		return null
	var page := PrintedPage.new()
	page.image = picture
	page.image.generate_mipmaps()
	page.words = text
	page.packed = saved
	return page


## Whether this passage is on the page, whatever the spacing, capitals and line ends.
func says(passage: String) -> bool:
	var wanted := _plain(passage)
	return not wanted.is_empty() and _plain(words).contains(wanted)


static func _plain(text: String) -> String:
	return "".join(text.to_lower().split(" ", false)).replace("\n", "").replace("\t", "")


## The ink, lying just above a sheet whose top points along X.
func ink(above: float) -> MeshInstance3D:
	var face := QuadMesh.new()
	face.size = Vector2(PAPER.y, PAPER.x)
	var surface := StandardMaterial3D.new()
	surface.albedo_texture = ImageTexture.create_from_image(image)
	surface.albedo_color = Color("efece2")
	surface.roughness = 0.85
	surface.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	face.material = surface
	var shown := MeshInstance3D.new()
	shown.name = "Ink"
	shown.mesh = face
	shown.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shown.transform = Transform3D(Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP),
			Vector3.UP * above)
	return shown
