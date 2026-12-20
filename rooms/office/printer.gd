class_name OfficePrinter
extends Node3D
## The colour inkjet in the room. It takes pages from the computer one at a time, when it has power,
## a closed lid and an empty tray. Until then they wait in the computer. It prints slowly,
## strip by strip, so the page comes out a little at a time.

## Most sheets in the room, because each is saved. The printer itself never runs out of paper.
const MOST := 30
const SHEET := Vector3(0.297, 0.001, 0.21)
## Seconds for the head to print one strip, and for the rollers to pass a strip or a blank one.
const CROSS := 1.05
const ROLL := 0.12
## The middle of the sheet when its edge is at the mouth, and when it lies in the tray.
const INSIDE := -0.0185
const OUT := 0.235
const LEVEL := 0.084

var lid: MeshInstance3D
var cover: Interactable
var feed: Interactable
var page: MeshInstance3D
var carriage: Tween
var powered := false
var tray: StaticBody3D
var pages: Array[LooseProp] = []
var machine: VirtualMachine
var sound := InkjetSound.new()
## What lies in the tray or is being printed, and what came after the lid was opened.
var _shown: PrintedPage
var _next: PrintedPage
var _asked := false
## Where to look next for a sheet that makes way for a new one.
var _turn := 0


func setup(printer: LayoutBlock, computer: VirtualMachine) -> void:
	position = printer.position
	machine = computer
	machine.changed.connect(_connected)
	machine.restarted.connect(_connected)
	machine.printed.connect(_receive)
	lid = printer.find_child("Lid", true, false) as MeshInstance3D
	var cover_body := OfficeControl.target(self, "PrinterCover", Vector3(0.016, 0.2, 0),
			Vector3(0.22, 0.016, 0.31))
	cover = OfficeControl.make(cover_body, "Printer lid", "Open", "Close", false)
	cover.models = [lid]
	cover.changed.connect(_position_lid.unbind(2))
	cover.restored.connect(_position_lid)
	var control := OfficeControl.target(self, "PaperFeed", Vector3(0.033, 0.789 - position.y, -0.175),
			Vector3(0.054, 0.013, 0.023))
	feed = OfficeControl.press(control, "Printer", "Feed a sheet")
	feed.changed.connect(_feed)
	feed.state.output = false
	feed.state.count = 0
	feed.restored.connect(_restore)
	page = Finish.block(SHEET, "paper")
	page.visible = false
	add_child(page)
	tray = OfficeControl.target(self, "OutputSheet", Vector3(0.28, 0.087, 0),
			Vector3(0.2, 0.006, 0.21))
	tray.collision_layer = 0
	var remove := OfficeControl.press(tray, "Output tray", "Take sheet")
	remove.changed.connect(_remove)
	sound.position = Vector3(0, 0.12, 0)
	add_child(sound)
	_position_lid()


func supply(live: bool) -> void:
	powered = live
	_refresh()


## Whether a page is on its way through, which a save would lose.
func working() -> bool:
	return _next != null or (carriage != null and carriage.is_valid())


func _ready_to_print() -> bool:
	return powered and not cover.state.on and not page.visible


func _refresh() -> void:
	feed.state.disabled = not _ready_to_print()
	if carriage and carriage.is_valid():
		if powered and not cover.state.on:
			carriage.play()
		else:
			carriage.pause()
	if not _ready_to_print():
		return
	if _next:
		var waiting := _next
		_next = null
		_print(waiting)
	elif not _asked and machine.state == VirtualMachine.State.RUNNING:
		_asked = true
		machine.take_page()


func _connected() -> void:
	# The new start knows nothing of an earlier request.
	_asked = false
	_refresh()


func _receive(printed: PrintedPage) -> void:
	_asked = false
	_next = printed
	_refresh()


func _position_lid() -> void:
	var hinge := Vector3(0, 0.18, -0.094)
	var turn := Basis(Vector3.RIGHT, -1.14 if cover.state.on else 0.0)
	lid.transform = Transform3D(turn, hinge - turn * hinge)
	var body := cover.get_parent_node_3d()
	body.position = Vector3(-0.058, 0.29, 0) if cover.state.on else Vector3(0.016, 0.2, 0)
	body.rotation.z = 1.14 if cover.state.on else 0.0
	_refresh()


func _feed(_action: InteractionAction, _decision: Dictionary) -> void:
	if not feed.state.disabled:
		_print(null)


## Run one sheet through. The head crosses every strip with ink on it, and blank ones pass quickly.
func _print(printed: PrintedPage) -> void:
	_show(printed)
	page.position = Vector3(INSIDE, LEVEL, 0)
	feed.state.disabled = true
	carriage = create_tween()
	var strip := SHEET.x / PrintedPage.STRIPS
	for i in PrintedPage.STRIPS:
		if printed and printed.inked and printed.inked[i]:
			carriage.tween_callback(sound.cross)
			carriage.tween_interval(CROSS)
		carriage.tween_callback(sound.roll)
		var place := minf(INSIDE + strip * (i + 1), OUT)
		carriage.tween_property(page, "position:x", place, ROLL)
	carriage.tween_callback(_finish)


func _finish() -> void:
	tray.collision_layer = PropHandle.FIXED
	# A finished tween still counts as valid here, so forget it.
	carriage = null


func _show(printed: PrintedPage) -> void:
	_shown = printed
	feed.state.output = true
	for old in page.get_children():
		page.remove_child(old)
		old.queue_free()
	feed.state.erase("print")
	feed.state.erase("words")
	if printed:
		feed.state.print = printed.packed
		feed.state.words = printed.words
		page.add_child(printed.ink(SHEET.y / 2 + 0.0004))
	page.visible = true


func _remove(_action: InteractionAction, _decision: Dictionary) -> void:
	var sheet := _spawn()
	_dress(sheet, _shown)
	_shown = null
	feed.state.count = pages.size()
	feed.state.output = false
	feed.state.erase("print")
	feed.state.erase("words")
	page.visible = false
	tray.collision_layer = 0
	var inventory := _inventory()
	if inventory:
		inventory.give(sheet.get_node("Interactable") as Interactable)
	_refresh()


func _restore() -> void:
	if carriage:
		carriage.kill()
		carriage = null
	_next = null
	if feed.state.output:
		_show(_saved(feed.state))
	page.visible = feed.state.output
	page.position = Vector3(OUT, LEVEL, 0)
	tray.collision_layer = PropHandle.FIXED if page.visible else 0
	_refresh()


func _saved(state: Dictionary) -> PrintedPage:
	return PrintedPage.unpack(state.print, state.get("words", "")) if state.has("print") else null


func set_sheet_count(count: int) -> void:
	while pages.size() > count:
		var extra: LooseProp = pages.pop_back()
		remove_child(extra)
		extra.queue_free()
	while pages.size() < count:
		_spawn()


func _inventory() -> Inventory:
	return get_tree().get_first_node_in_group(Inventory.OWNER) as Inventory


## Take away the sheet that is missed least and return its number. Blank sheets lying about go
## first, then printed ones. What the player holds, carries or has put away goes last.
func _clear_one() -> int:
	var inventory := _inventory()
	var least := 4
	var found := 0
	for i in MOST:
		var number := (_turn + i) % MOST
		var item := pages[number].get_node("Interactable") as Interactable
		var kept: bool = item.state.get("location", "world") != "world" \
				or (inventory != null and inventory.player.interactor.in_hand() == item)
		var worth := int(item.state.has("print")) + 2 * int(kept)
		if worth < least:
			least = worth
			found = number
	_turn = (found + 1) % MOST
	var old := pages[found]
	remove_child(old)
	old.queue_free()
	return found


func _spawn() -> LooseProp:
	var loose := LooseProp.new()
	var number := pages.size()
	if number == MOST:
		number = _clear_one()
	loose.name = "Sheet%d" % number
	loose.title = "Printer paper"
	loose.mass = 0.01
	loose.position = Vector3(0.38, 0.105, 0)
	loose.transform = global_transform * loose.transform
	loose.top_level = true
	loose.add_child(Finish.block(SHEET, "paper"))
	add_child(loose)
	if number == pages.size():
		pages.append(loose)
	else:
		pages[number] = loose
	var item := loose.get_node("Interactable") as Interactable
	item.restored.connect(func() -> void: _dress(loose, _saved(item.state)))
	return loose


## Put a print on a loose sheet, or take it off.
func _dress(sheet: LooseProp, printed: PrintedPage) -> void:
	var item := sheet.get_node("Interactable") as Interactable
	var old := sheet.get_node_or_null("Ink")
	if old:
		sheet.remove_child(old)
		old.queue_free()
	item.title = "Printed page" if printed else "Printer paper"
	if printed:
		item.state.print = printed.packed
		item.state.words = printed.words
		sheet.add_child(printed.ink(SHEET.y / 2 + 0.0004))
