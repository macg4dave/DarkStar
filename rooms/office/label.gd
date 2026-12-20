@tool
class_name OfficeLabel
extends Node3D
## Flat words on a prop, facing +Z. Uses the fonts and inks of finish.gd.

@export var words := "":
	set(value):
		words = value
		_write()
@export var font := "hand":
	set(value):
		font = value
		_write()
var _text: MeshInstance3D


func _write() -> void:
	if _text:
		remove_child(_text)
		_text.queue_free()
		_text = null
	if words:
		_text = Finish.lettering(words, font, 0.0125, "sticker", 0.058)
		add_child(_text)
