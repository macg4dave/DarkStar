extends "res://core/checkpoint_provider.gd"

var executable := ProjectSettings.globalize_path("res://tools/vm/target/release/darkvm.exe")
var home := (
		OS.get_environment("DARKVM_HOME") if OS.has_environment("DARKVM_HOME")
		else ProjectSettings.globalize_path("res://.local/vm")
)
var frozen := false
var last := {}


func freeze() -> bool:
	if frozen:
		return false
	frozen = true
	return true


func invoke(args: PackedStringArray) -> Dictionary:
	var output := []
	var status := OS.execute(executable, args, output)
	var result: Variant = JSON.parse_string("".join(output))
	if not result is Dictionary:
		return {}
	last = result
	return result if status == 0 else {}


func seal() -> Dictionary:
	return invoke(["seal"]) if frozen else {}


func verify(refs: Dictionary) -> bool:
	var key: Variant = refs.get("checkpoint")
	return (
			key is String and key.length() == 32 and key.is_valid_hex_number()
			and refs.get("dependency") == FileAccess.get_sha256(home.path_join("images.sha256"))
			and FileAccess.file_exists(home.path_join("%s.sealed" % key))
	)


func activate(refs: Dictionary) -> bool:
	return frozen and verify(refs) and not invoke(["restore", refs.checkpoint]).is_empty()


func finish(_committed: bool) -> void:
	frozen = false
