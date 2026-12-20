class_name DeskCalculator
extends RefCounted
## Keys occupy the top face of the handheld model. Q still selects Pick up.

const KEYS := "789/456*123-0C=+"
var screen := Label3D.new()
var item: Interactable


func fit(body: LooseProp) -> void:
	item = body.get_node("Interactable") as Interactable
	screen.position = Vector3(0, 0.0172, -0.051)
	screen.rotation.x = -PI / 2
	screen.font_size = 42
	screen.pixel_size = 0.00026
	screen.modulate = Color("1b211c")
	body.add_child(screen)
	for i in KEYS.length():
		var point := Marker3D.new()
		point.name = "Button%d" % i
		point.position = Vector3(-0.03 + (i % 4) * 0.02, 0.018, -0.016 + floorf(i / 4.0) * 0.022)
		item.add_child(point)
		item.points.append(point)
		var key := InteractionAction.new()
		key.id = StringName("calc_%d" % i)
		key.category = &"interaction"
		key.label = "Press " + KEYS[i]
		key.point = point.name
		item.actions.push_front(key)
	item.state = {"display": "0", "lhs": 0.0, "op": "", "fresh": true}
	item.changed.connect(_press)
	item.restored.connect(_show)
	_show()


func _show() -> void:
	screen.text = item.state.display


func _press(action: InteractionAction, _decision: Dictionary) -> void:
	if not action.point:
		return
	var key := action.label.right(1)
	var state := item.state
	if key == "C" or state.display == "Error":
		state.merge({"display": "0", "lhs": 0.0, "op": "", "fresh": true}, true)
	elif key.is_valid_int():
		if state.fresh or state.display == "0":
			state.display = ""
		if state.display.length() < 9:
			state.display += key
		state.fresh = false
	else:
		var value := float(state.display)
		if not state.fresh:
			match state.op:
				"+":
					value = state.lhs + value
				"-":
					value = state.lhs - value
				"*":
					value = state.lhs * value
				"/":
					value = state.lhs / value if value != 0.0 else INF
		state.lhs = value if is_finite(value) else 0.0
		state.display = String.num(value, 6).left(10) if absf(value) < 1e9 else "Error"
		state.op = "" if key == "=" else key
		state.fresh = true
	_show()
