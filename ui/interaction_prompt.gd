extends Control

var player: Interactor
var until := 0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	player.lifecycle.connect(func(_id: String, _action: StringName, _phase: String, _reason: String) -> void:
		until = Time.get_ticks_msec() + 1600
	)

func _process(_delta: float) -> void:
	queue_redraw()

func binding(key: String) -> String:
	var events := InputMap.action_get_events(key)
	return events[0].as_text().trim_suffix(" - Physical").trim_suffix(" (Physical)") if events else key

func _draw() -> void:
	var center := size / 2
	var lines := PackedStringArray()
	var item := player.target
	if player.captured and is_instance_valid(item) and item.in_place:
		if Time.get_ticks_msec() < until + 2000:
			var hint := binding("interaction_cancel") + " to leave"
			var place := Vector2(center.x - 100, size.y - 24)
			draw_rect(Rect2(place - Vector2(0, 20), Vector2(200, 28)), Color(0, 0, 0, 0.75))
			draw_string(ThemeDB.fallback_font, place, hint, HORIZONTAL_ALIGNMENT_CENTER, 200)
		return
	if player.captured and is_instance_valid(item):
		draw_rect(Rect2(Vector2.ZERO, size), Color("14212c"))
		lines.append(item.state.get("text", item.get_meta("preview", item.title)))
	else:
		draw_circle(center, 2, Color.WHITE)
	if player.debug_draw:
		draw_circle(center, size.y * 0.016, Color.YELLOW, false, 1)
		var hit := player.camera.unproject_position(player.probe.hit_position)
		draw_line(center, hit, Color.YELLOW, 2)
		if is_instance_valid(item):
			var origin := player.camera.unproject_position(item.global_position)
			draw_circle(origin, 8, Color.GREEN, false, 2)
		lines.append("%s  %.2f m / %.2f m  %d us" % [player.probe.reason, player.camera.global_position.distance_to(player.probe.hit_position), item.reach if is_instance_valid(item) else player.distance, player.cost_us])
	if player.active:
		lines.append("%s   %s cancel" % [player.active.label, binding("interaction_cancel")])
		if player.active.mode == InteractionAction.Mode.MODAL:
			lines.append(binding("interact") + " finish")
		if player.active.mode == InteractionAction.Mode.HOLD:
			lines.append("Release " + binding("interact") + " to finish")
		if player.duration > 0:
			lines.append("%d%%" % (100 * player.elapsed / player.duration))
		if player.active.mode == InteractionAction.Mode.MOVE:
			lines.append(binding("interaction_rotate") + " rotate   " + binding("interact") + " place")
	elif is_instance_valid(item) and player.choices:
		var action := player.choices[player.selected]
		lines.append("%s   %s %s" % [item.title, binding("interact"), action.label])
		if player.choices.size() > 1:
			lines.append(binding("interaction_next") + " next")
		var reason: String = player.evaluate(item, action).get("reason", "")
		if reason:
			lines.append(reason)
	if Time.get_ticks_msec() < until and player.message:
		lines.append(player.message)
	for i in lines.size():
		var pos := center + Vector2(-180, 36 + i * 24)
		draw_rect(Rect2(pos - Vector2(6, 18), Vector2(372, 24)), Color(0,0,0,0.75))
		draw_string(ThemeDB.fallback_font, pos, lines[i], HORIZONTAL_ALIGNMENT_CENTER, 360)
