class_name DialogueScript
extends ContentDefinition
## A scripted conversation. Lines follow each other unless a line or reply names the next one.

## Name a line can jump to in order to finish.
const END := "end"
const LINE_KEYS: Array[String] = ["id", "speaker", "text", "next", "replies"]
const REPLY_KEYS: Array[String] = ["id", "text", "next"]

@export var speaker: String
## Each line has text, and may have id, speaker, next and replies. Each reply has text, and may
## have id and next.
@export var lines: Array[Dictionary]


func validate() -> PackedStringArray:
	var errors := super.validate()
	if speaker.strip_edges().is_empty():
		errors.append("Missing speaker")
	if lines.is_empty():
		errors.append("No lines")
	var names := {}
	for line in lines:
		if not line.has("id"):
			continue
		var title := str(line.id)
		if not title.is_valid_ascii_identifier() or title == END or names.has(title):
			errors.append("Bad or repeated line name '%s'" % title)
		names[title] = true
	for i in lines.size():
		_check_entry(lines[i], LINE_KEYS, "Line %d" % (i + 1), names, errors)
		_check_replies(lines[i], "Line %d" % (i + 1), names, errors)
	return errors


## Index of the line that follows, or -1 at the end. A blank name means the next one in order.
func after(index: int, title := "") -> int:
	if title == END:
		return -1
	if title:
		return lines.find_custom(
				func(line: Dictionary) -> bool: return str(line.get("id", "")) == title)
	return index + 1 if index + 1 < lines.size() else -1


func _check_replies(line: Dictionary, place: String, names: Dictionary,
		errors: PackedStringArray) -> void:
	if not line.has("replies"):
		return
	if not line.replies is Array or line.replies.is_empty():
		errors.append(place + " has no usable replies")
		return
	if line.has("next"):
		errors.append(place + " has both next and replies")
	for reply: Variant in line.replies:
		if reply is Dictionary:
			_check_entry(reply, REPLY_KEYS, place + " reply", names, errors)
		else:
			errors.append(place + " has a malformed reply")


func _check_entry(entry: Dictionary, keys: Array[String], place: String, names: Dictionary,
		errors: PackedStringArray) -> void:
	for key: Variant in entry:
		if str(key) not in keys:
			errors.append("%s has unknown field %s" % [place, key])
	if str(entry.get("text", "")).strip_edges().is_empty():
		errors.append(place + " has no text")
	var next := str(entry.get("next", ""))
	if next and next != END and not names.has(next):
		errors.append("%s leads to missing line %s" % [place, next])
