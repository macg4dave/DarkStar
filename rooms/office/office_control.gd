class_name OfficeControl
extends RefCounted


## Node names tell similar things apart. The player reads plain words without the number.
static func words(id: String) -> String:
	var text := id.rstrip("0123456789").capitalize()
	return text.left(1) + text.substr(1).to_lower()


static func press(body: PhysicsBody3D, title: String, label: String) -> Interactable:
	var item := make(body, title, label, label, false)
	item.actions.resize(1)
	item.actions[0].changes = {}
	item.actions[0].when = {}
	item.actions[0].id = StringName(item.entity_id)
	return item


static func make(body: PhysicsBody3D, title: String, enable: String, disable: String,
		initial: bool) -> Interactable:
	var item := Interactable.new()
	item.name = "Interactable"
	item.entity_id = "office_" + String(body.name).to_snake_case()
	item.definition_id = item.entity_id
	item.title = title
	item.state = {"on": initial}
	for on: bool in [true, false]:
		var action := InteractionAction.new()
		action.label = enable if on else disable
		action.id = StringName(action.label.to_snake_case().replace(" ", "_"))
		action.category = &"interaction"
		action.when = {"on": not on}
		action.changes = {"on": on}
		item.actions.append(action)
	body.add_child(item)
	return item
