extends RefCounted


# A successful freeze fences both simulation and inbound events until finish.
func freeze() -> bool:
	return false


func seal() -> Dictionary:
	return {}


func verify(_references: Dictionary) -> bool:
	return false


# Switch all machines to private writable children or leave all unchanged.
func activate(_references: Dictionary) -> bool:
	return false


func finish(_committed: bool) -> void:
	pass
