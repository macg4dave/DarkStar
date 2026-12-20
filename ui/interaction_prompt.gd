extends Control
## Quiet help for the targeted item, in the bottom right corner so that the view stays clear.

const MARGIN := Vector2(28, 24)
const LINE := 24.0
## Radius of the crosshair in pixels, and of its ring over something to read or operate.
const DOT := 2.0
const RING := 9.0

var player: Interactor
var until := 0
var _shape := Input.CURSOR_ARROW


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	player.lifecycle.connect(
			func(_id: String, _action: StringName, _phase: String, _reason: String) -> void:
		until = Time.get_ticks_msec() + 1600
	)


func _exit_tree() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _process(_delta: float) -> void:
	var usable := player.pointing and (player.active or player.choices)
	var shape := Input.CURSOR_POINTING_HAND if usable else Input.CURSOR_ARROW
	if shape != _shape:
		_shape = shape
		Input.set_default_cursor_shape(shape)
	queue_redraw()


func binding(key: StringName) -> String:
	return GameSettings.label(key)


func _draw() -> void:
	var item := player.target
	if player.captured and is_instance_valid(item) and item.in_place:
		if Time.get_ticks_msec() < until + 2000:
			_write([binding("interaction_cancel") + " to leave"])
		return
	if player.captured and is_instance_valid(item):
		draw_rect(Rect2(Vector2.ZERO, size), Color("14212c"))
		var words: String = item.state.get("text", item.get_meta("preview", item.title))
		draw_string(ThemeDB.fallback_font, Vector2(0, size.y / 2), words,
				HORIZONTAL_ALIGNMENT_CENTER, size.x)
	elif not player.pointing:
		draw_circle(size / 2, DOT, Color.WHITE)
		if not player.active and player.key:
			var tint := InteractionHighlight.TINTS[InteractionHighlight.Style.AIMED]
			draw_arc(size / 2, RING, 0, TAU, 32, tint, 2, true)
	_name_part(item)
	var lines: Array[String] = []
	if not (player.captured or player.active):
		var key := "Press %s to " % binding("interaction_pointer")
		if player.pointing:
			lines.append(key + "look around")
		elif is_instance_valid(item) and player.movable:
			lines.append("%s   %spick up" % [item.title, key])
		elif not player.choices:
			lines.append(key + "see what you can touch")
	if player.debug_draw:
		_draw_debug(lines, item)
	if player.active:
		_describe_active(lines)
	elif is_instance_valid(item) and player.choices:
		_describe_choice(lines, item)
	if Time.get_ticks_msec() < until and player.message:
		lines.append(player.message)
	_write(lines)


## What the part aimed at does, beside the crosshair, because the parts of small things are close.
func _name_part(item: Interactable) -> void:
	if player.captured or player.active or not player.key or not is_instance_valid(item):
		return
	if not item.points.any(func(marker: Marker3D) -> bool:
		return marker is TouchPart and marker.name == player.point):
			return
	var at := player.pointer if player.pointing else size / 2
	var words := player.choices[player.selected].label
	var font := ThemeDB.fallback_font
	var start := at + Vector2(RING + 14, 6)
	draw_rect(Rect2(start - Vector2(6, 17), Vector2(font.get_string_size(words).x + 12, LINE)),
			Color(0, 0, 0, 0.6))
	draw_string(font, start, words)


func _describe_active(lines: Array[String]) -> void:
	var use := "Click" if player.pointing else binding("interact")
	var leave := "Right click" if player.pointing else binding("interaction_cancel")
	var mode := player.active.mode
	lines.append("%s   %s cancel" % [player.active.label, leave])
	if mode == InteractionAction.Mode.MODAL:
		lines.append(use + " finish")
	if mode == InteractionAction.Mode.HOLD:
		lines.append("Release%s to finish" % ("" if player.pointing else " " + use))
	if player.duration > 0:
		lines.append("%d%%" % (100 * player.elapsed / player.duration))
	if mode == InteractionAction.Mode.MOVE:
		var turn := binding("interaction_rotate") + " rotate   " if player.turns() else ""
		var result := "place" if player.turns() else "let go"
		if player.fit:
			result = player.fit.label.left(1).to_lower() + player.fit.label.substr(1)
		if player.dragging():
			use = "Release to"
		if player.fit and player.fit.draw.is_valid():
			use = "Hold %s to" % (binding("interact") + (" or click" if player.pointing else ""))
			if player.dragging():
				use = "Release, then " + use.to_lower()
		if player.can_store():
			turn += binding("interaction_next") + " add to inventory   "
		lines.append("%s%s %s" % [turn, use, result])


func _describe_choice(lines: Array[String], item: Interactable) -> void:
	var use := binding("interact")
	if player.pointing:
		use += " or click"
	var action := player.choices[player.selected]
	lines.append("%s   %s %s" % [item.title, use, action.label])
	var long := player.long_choice()
	if long and player.selected == 0:
		lines.append(long.label)
	if player.pointing and item.drag_action and player.selected == 0:
		lines.append("Drag to move   Wheel for more")
	elif player.pointing and player.choices.size() > 1:
		lines.append("Wheel for more")
	var reason: String = player.evaluate(item, action).get("reason", "")
	if reason:
		lines.append(reason)


func _draw_debug(lines: Array[String], item: Interactable) -> void:
	var center := size / 2
	draw_circle(center, size.y * 0.016, Color.YELLOW, false, 1)
	draw_line(center, player.camera.unproject_position(player.probe.hit_position), Color.YELLOW, 2)
	if is_instance_valid(item):
		var origin := player.camera.unproject_position(item.global_position)
		draw_circle(origin, 8, Color.GREEN, false, 2)
	var away := player.camera.global_position.distance_to(player.probe.hit_position)
	var reach := item.reach if is_instance_valid(item) else player.distance
	lines.append("%s  %.2f m / %.2f m  %d us" % [player.probe.reason, away, reach, player.cost_us])


## Lines end at the bottom right corner. Each is as wide as its words.
func _write(lines: Array[String]) -> void:
	var font := ThemeDB.fallback_font
	for i in lines.size():
		var width := font.get_string_size(lines[i]).x
		var at := size - MARGIN - Vector2(width, LINE * (lines.size() - 1 - i))
		draw_rect(Rect2(at - Vector2(8, 18), Vector2(width + 16, LINE)), Color(0, 0, 0, 0.6))
		draw_string(font, at, lines[i])
