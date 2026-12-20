extends "res://tests/vm/home.gd"
## Goes online with the Internet icon's own command, times a page and hangs up again.
## Run by cargo dev vm.

const SITE := "http://www.example.com/"


func _initialize() -> void:
	machine = VirtualMachine.new()
	machine.reported.connect(func(words: PackedStringArray) -> void:
		heard[words[0]] = words[1] if words.size() > 1 else ""
		print("GUEST ", " ".join(words)))
	root.add_child(machine)
	var modem := Modem.new()
	modem.machine = machine
	root.add_child(modem)
	await process_frame
	machine.start()
	if not await reach(func() -> bool: return heard.has("desktop"), DESKTOP_TIME, "desktop"):
		return
	if not await settle():
		return
	await type_key(KEY_T, [KEY_CTRL, KEY_ALT])
	if not await settle():
		return
	# Nothing answers before the call.
	await type_text("wget -q -T 3 -O /dev/null %s || dial &" % SITE)
	if not await reach(func() -> bool: return heard.get("modem") == "dial", 20, "dialling"):
		return
	var dialled := Time.get_ticks_msec()
	if not await reach(func() -> bool: return heard.get("modem") == "connected", 60, "online"):
		return
	if Time.get_ticks_msec() - dialled < 10000:
		stop("the modem did not take its time")
		return
	if not modem.connected:
		stop("the modem did not connect")
		return
	if not await settle():
		return
	# Give the terminal the keyboard back from the browser.
	await type_key(KEY_F4, [KEY_ALT])
	await create_timer(1).timeout
	heard.erase("modem")
	# The search finds the page, and even online there is no way to a real network.
	await type_text("wget -q -O - 'http://search.local/cgi-bin/find?q=speed' | grep -q example "
			+ "&& ! ip route get 192.0.2.1 && echo dial > /run/power")
	if not await reach(func() -> bool: return heard.get("modem") == "dial", 30, "search"):
		return
	# 38 KB at 5 KB a second takes about 8 seconds. Much faster or slower is wrong.
	await type_text("a=$(date +%s); wget -q -O /tmp/page " + SITE + "long.html; "
			+ "b=$(($(date +%s) - a)); [ $b -ge 6 ] && [ $b -le 16 ] && echo hang_up > /run/power")
	if not await reach(func() -> bool: return heard.get("modem") == "hang_up", 40, "timed page"):
		return
	if not await reach(func() -> bool: return heard.get("modem") == "disconnected", 10, "offline"):
		return
	# A page not yet read is out of reach again.
	await type_text("wget -q -T 3 -O /dev/null %s || echo off > /run/power" % SITE)
	if not await reach(
			func() -> bool: return machine.state == VirtualMachine.State.OFF, 30, "shutdown"):
		return
	print("WEB_READY")
	quit()
