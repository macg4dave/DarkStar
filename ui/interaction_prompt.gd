extends Control
## Quiet help for the targeted item, in the bottom right corner so that the view stays clear.

const MARGIN := Vector2(28, 24)
const LINE := 24.0
## Radius of the crosshair in pixels, and of its ring over something to read or operate.
const DOT := 2.0
const RING := 9.0
## Metres from the eyes within which places for the item in hand are named.
const FAR := 4.0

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
	var usable := player.pointer.on and (player.active or player.choices)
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
	elif not player.pointer.on:
		draw_circle(size / 2, DOT, Color.WHITE)
		if not player.active and player.key:
			var tint := InteractionHighlight.TINTS[InteractionHighlight.Style.AIMED]
			draw_arc(size / 2, RING, 0, TAU, 32, tint, 2, true)
	_name_places()
	_name_target(item)
	var lines: Array[String] = []
	if not (player.captured or player.active):
		var key := "Press %s to " % binding("interaction_pointer")
		if player.pointer.on:
			lines.append("Right-drag look   Wheel zoom   %slook around" % key)
		elif is_instance_valid(item) and player.movable:
			lines.append("%s   %s examine   %spick up" % [item.title, binding("examine"), key])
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


## What is aimed at and what happens to it, beside the crosshair, so that nobody has to guess.
func _name_target(item: Interactable) -> void:
	if player.captured or not is_instance_valid(item) or player.pointer.over_bar():
		return
	var orange := InteractionHighlight.TINTS[InteractionHighlight.Style.AIMED]
	var blue := InteractionHighlight.TINTS[InteractionHighlight.Style.TOUCH]
	var at := (player.pointer.at if player.pointer.on else size / 2) + Vector2(RING + 14, 6)
	if player.hand.fit:
		_plate(at, player.hand.fit.place, player.hand.fit.label, orange)
	elif not player.active and player.choices:
		var action := player.choices[player.selected]
		_plate(at, item.title, action.label, blue if player.plain(action) else orange)
	elif not player.active and player.movable:
		_plate(at, item.title, "", blue)


## A name, with what can be done below it.
func _plate(at: Vector2, title: String, deed: String, tint: Color) -> void:
	var font := ThemeDB.fallback_font
	var width := maxf(font.get_string_size(title).x, font.get_string_size(deed).x)
	var lines := 2 if deed else 1
	draw_rect(Rect2(at - Vector2(6, 17), Vector2(width + 12, 20 * lines + 4)),
			Color(0, 0, 0, 0.65))
	draw_string(font, at, title)
	if deed:
		draw_string(font, at + Vector2(0, 20), deed, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, tint)


## The places for the item in hand, each named once where it is nearest.
func _name_places() -> void:
	var nearest: Dictionary[String, HeldUse] = {}
	var eyes := player.camera.global_position
	for use in player.hand.fits:
		if not use.place or (player.hand.fit and use.place == player.hand.fit.place):
			continue
		var away := eyes.distance_to(use.middle())
		if away > FAR or player.camera.is_position_behind(use.middle()):
			continue
		if not nearest.has(use.place) or away < eyes.distance_to(nearest[use.place].middle()):
			nearest[use.place] = use
	var font := ThemeDB.fallback_font
	for place in nearest:
		var spot := player.camera.unproject_position(nearest[place].top())
		spot -= Vector2(font.get_string_size(place).x / 2, 14)
		_plate(spot, place, "", Color.WHITE)


func _describe_active(lines: Array[String]) -> void:
	var use := "Right-click" if player.pointer.on else binding("interact") + " or click"
	var leave := binding("interaction_cancel")
	var mode := player.active.mode
	lines.append("%s   %s cancel" % [player.active.label, leave])
	if mode == InteractionAction.Mode.MODAL:
		lines.append(use + " finish")
	if mode == InteractionAction.Mode.HOLD:
		lines.append("Release to finish")
	if player.duration > 0:
		lines.append("%d%%" % (100 * player.elapsed / player.duration))
	if mode == InteractionAction.Mode.MOVE:
		var turn := binding("interaction_rotate") + " rotate   " if player.hand.turns() else ""
		var place := "Left-click" if player.pointer.on else binding("interact") + " or click"
		var result := "place" if player.hand.turns() else "let go"
		var action_hint := "%s %s" % [place, result]
		if player.hand.dragging:
			if player.hand.fit and not player.hand.on_paper():
				var deed := player.hand.fit.label.left(1).to_lower() + player.hand.fit.label.substr(1)
				action_hint = "Release to " + deed
			else:
				action_hint = "Release to " + result
		elif player.hand.on_paper():
			var deed := player.hand.fit.label.left(1).to_lower() + player.hand.fit.label.substr(1)
			action_hint = "Hold %s to %s" % [place, deed]
		elif player.hand.fit:
			var deed := player.hand.fit.label.left(1).to_lower() + player.hand.fit.label.substr(1)
			action_hint = "%s %s   %s %s" % [use, deed, place, result]
		if player.hand.handle is PropHandle and not player.hand.on_paper():
			turn = "Shift lift   " + turn
		if player.can_store():
			turn += binding("interaction_next") + " add to inventory   "
		turn += binding("examine") + " examine   "
		lines.append(turn + action_hint)


func _describe_choice(lines: Array[String], item: Interactable) -> void:
	var action := player.choices[player.selected]
	if player.pointer.on:
		if player.left_operates(item):
			lines.append("%s   Click %s" % [item.title, action.label])
			var long := player.long_choice()
			if long and player.selected == 0:
				lines.append(long.label)
			if item.drag_action:
				lines.append("Drag to move")
		elif player.can_examine(item):
			lines.append("%s   Left-click examine   Drag to move" % item.title)
			if player.key:
				lines.append("Right-click %s" % action.label)
		else:
			lines.append("%s   Drag %s" % [item.title, action.label])
	else:
		var use := binding("interact") + " or click"
		var extra := "   %s examine" % binding("examine")
		lines.append("%s   %s %s%s" % [item.title, use, action.label, extra])
		var long := player.long_choice()
		if long and player.selected == 0:
			lines.append(long.label)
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
