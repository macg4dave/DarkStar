class_name NpcSite
extends ContentDefinition

# Logical map shared by every simulation level.
@export var region: String
# Place ID to optional min and max corners, and tags. Places without bounds are never loaded.
@export var places: Dictionary = {}
# Rows with id, a, b, metres, and optional at_a, at_b, door and permission.
@export var links: Array[Dictionary] = []
# Spot ID to row, for places without scenes. See NpcSpots.add.
@export var spots: Dictionary = {}
# Device definition to the state anyone would consider normal. Other values get noticed.
@export var observable: Dictionary = {}
@export var profiles: Array[NpcSpotProfile] = []


func validate() -> PackedStringArray:
	var errors := super.validate()
	if region.is_empty() or places.is_empty():
		errors.append("Missing region or places")
	var seen := {}
	for link in links:
		if not link.has_all(["id", "a", "b", "metres"]) or seen.has(link.get("id")):
			errors.append("Incomplete or duplicate link %s" % link.get("id", ""))
			continue
		seen[link.id] = true
		if not places.has(link.a) or not places.has(link.b) or link.a == link.b or link.metres < 0:
			errors.append("Link %s joins invalid places" % link.id)
	for spot: Variant in spots:
		if not places.has(spots[spot].get("place", "")):
			errors.append("Spot %s is nowhere" % spot)
	for profile in profiles:
		if not profile:
			errors.append("Null profile")
		else:
			errors.append_array(profile.problems())
	return errors
