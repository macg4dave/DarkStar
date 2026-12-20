class_name BookText
extends ContentDefinition
## What a book, letter or manual says. The reader divides it into pages.

@export var title: String
@export var subtitle: String
## Each has a title and a text. A blank line parts two paragraphs.
@export var sections: Array[Dictionary]


func validate() -> PackedStringArray:
	var errors := super.validate()
	if title.strip_edges().is_empty():
		errors.append("Missing title")
	if sections.is_empty():
		errors.append("Missing sections")
	for i in sections.size():
		for field: String in ["title", "text"]:
			var words: Variant = sections[i].get(field)
			if not words is String or words.strip_edges().is_empty():
				errors.append("Section %d has no %s" % [i + 1, field])
		for field: String in sections[i]:
			if field not in ["title", "text"]:
				errors.append("Section %d has an unknown field %s" % [i + 1, field])
	return errors
