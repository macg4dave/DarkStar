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
	var id := "office_" + String(body.name).to_snake_case()
	var item := Interactable.make(id, id, title)
	item.state = {"on": initial}
	for on: bool in [true, false]:
		var label := enable if on else disable
		var action := InteractionAction.make(label.to_snake_case().replace(" ", "_"), label,
				{"on": not on})
		action.changes = {"on": on}
		item.actions.append(action)
	body.add_child(item)
	return item


## An unseen box to aim at, such as a key or a lid.
static func target(parent: Node3D, id: String, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = id
	body.position = at
	ItemShape.add_box(body, size)
	parent.add_child(body)
	return body
