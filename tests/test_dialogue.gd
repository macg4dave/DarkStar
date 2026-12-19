extends RefCounted


func run(check: Callable) -> void:
	var demo := load("res://tests/content/dialogue_demo.tres") as DialogueScript
	check.call(demo.validate().is_empty(), str(demo.validate()))
	check.call(demo.after(0) == 1 and demo.after(1, "second_answer") == 3, "Order and jumps")
	check.call(demo.after(1, "question") == 1, "A line may lead back")
	check.call(demo.after(2, DialogueScript.END) == -1 and demo.after(3) == -1, "Both endings")
	check.call(DialogueScript.new().validate().size() == 4, "Required fields")
	var broken := {
		"missing line": [{"text": "a", "next": "nowhere"}],
		"no text": [{"text": " "}],
		"repeated": [{"id": "a", "text": "a"}, {"id": "a", "text": "b"}],
		"repeated line name 'end'": [{"id": "end", "text": "a"}],
		"unknown field": [{"text": "a", "nxet": "end"}],
		"no usable replies": [{"text": "a", "replies": []}],
		"malformed reply": [{"text": "a", "replies": ["yes"]}],
		"reply leads to missing": [{"text": "a", "replies": [{"text": "b", "next": "c"}]}],
		"both next and replies": [{"text": "a", "next": "end", "replies": [{"text": "b"}]}],
	}
	for reason: String in broken:
		var dialogue := demo.duplicate() as DialogueScript
		# A duplicate shares its arrays, so give it a new one.
		var rows: Array[Dictionary] = []
		rows.assign(broken[reason])
		dialogue.lines = rows
		var errors := dialogue.validate()
		check.call(errors.size() == 1 and errors[0].contains(reason),
				"Expected '%s', got %s" % [reason, errors])
	check.call(demo.lines.size() == 4, "Shared dialogue changed")
