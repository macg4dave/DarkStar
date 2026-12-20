extends "res://tests/vm/home.gd"
## Prints from the terminal, the text editor and the web browser as the player does, and reads what
## arrives. Saves each page as .local/print_NAME.png. Run by cargo dev vm.

const MEMO := "/home/operator/Documents/Memos/Memo 121 - Wording.txt"
var pages: Array[PrintedPage] = []


func _initialize() -> void:
	machine = VirtualMachine.new()
	machine.reported.connect(func(words: PackedStringArray) -> void:
		heard[words[0]] = words[1] if words.size() > 1 else ""
		print("GUEST ", " ".join(words)))
	machine.printed.connect(func(page: PrintedPage) -> void: pages.append(page))
	root.add_child(machine)
	await process_frame
	machine.start()
	if not await reach(func() -> bool: return heard.has("desktop"), DESKTOP_TIME, "desktop"):
		return
	if not await settle():
		return
	await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
	if not await settle():
		return
	await type_text("lpr '%s'" % MEMO)
	await create_timer(8).timeout
	if pages:
		stop("a page came before the printer asked for one")
		return
	if not await _arrives("terminal", "wording"):
		return
	await type_text("mousepad '%s' &" % MEMO)
	if not await settle():
		return
	await type_key(KEY_P, [KEY_CTRL])
	await _choose("editor")
	if not await _arrives("editor", "wording"):
		return
	await type_key(KEY_F4, [KEY_ALT])
	await create_timer(1).timeout
	await type_text("netsurf http://start.local/ &")
	if not await settle():
		return
	# The browser asks for the paper first.
	await type_key(KEY_P, [KEY_CTRL])
	if not await settle():
		return
	await type_key(KEY_A, [KEY_ALT])
	await _choose("browser")
	if not await _arrives("browser", "Records audit on Friday"):
		return
	machine.shut_down()
	if not await reach(
			func() -> bool: return machine.state == VirtualMachine.State.OFF, 30, "shutdown"):
		return
	print("PRINT_READY")
	quit()


## Print on the only printer, with the keyboard alone, once the print window is open.
func _choose(id: String) -> void:
	await settle()
	await _picture("window_" + id)
	await type_key(KEY_ENTER)
	await settle()
	await _picture("sent_" + id)


func _picture(id: String) -> void:
	await keep_picture()
	DirAccess.rename_absolute("res://.local/desktop.png", "res://.local/print_%s.png" % id)


func _arrives(id: String, passage: String) -> bool:
	pages.clear()
	machine.take_page()
	if not await reach(func() -> bool: return not pages.is_empty(), 60, "page from the " + id):
		return false
	var page := pages[0]
	page.image.save_png("res://.local/print_%s.png" % id)
	print("PAGE %s: %d of %d strips, %d KB saved, %d characters" % [id, page.inked.count(1),
			page.inked.size(), page.packed.length() / 1024, page.words.length()])
	if not page.inked.count(1) or (passage and not page.says(passage)):
		stop("the page from the %s says %s" % [id, page.words.left(300)])
		return false
	return true
