extends SceneTree
## Writes the licence texts of the engine and its libraries to the file named after --.
## Run by cargo dev package.


func _initialize() -> void:
	var lines := PackedStringArray(["GODOT ENGINE", "", Engine.get_license_text()])
	for component in Engine.get_copyright_info():
		lines.append("\n" + str(component.name))
		for part: Dictionary in component.parts:
			for owner: String in part.copyright:
				lines.append("  Copyright " + owner)
			lines.append("  Licence: " + str(part.license))
	var licences := Engine.get_license_info()
	for licence: String in licences:
		lines.append("\n\n%s\n\n%s" % [licence, licences[licence]])
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Expected output file path after --")
		quit(1)
		return
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	if not file or not file.store_string("\n".join(lines)):
		push_error("Cannot write the engine notices")
		quit(1)
		return
	print("NOTICES_READY")
	quit()
