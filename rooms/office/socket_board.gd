class_name OfficeSockets
extends RefCounted
## Every outlet in the room and the plugs that can use it. A plug remembers its outlet in its own
## interaction state, so occupancy is always derived and saves need nothing more.

## A plug was pulled out because its outlet moved beyond its lead.
signal pulled

var frames: Dictionary[String, Transform3D] = {}
## Says whether an outlet is switched on and fed.
var feeds: Dictionary[String, Callable] = {}
var plugs: Array[OfficePlug] = []


func add(id: String, frame: Transform3D, feed: Callable) -> void:
	frames[id] = frame
	feeds[id] = feed


## Whether the outlet that holds this plug supplies power.
func is_live(plug: OfficePlug) -> bool:
	return plug.seated() and feeds.has(plug.outlet()) and feeds[plug.outlet()].call()


func can_take(id: String, plug: OfficePlug) -> bool:
	if not frames.has(id) or id in plug.refused or not plug.reaches(frames[id].origin):
		return false
	for other in plugs:
		if other != plug and other.seated() and other.outlet() == id:
			return false
	return true


## The closest free outlet within a distance that the lead allows, or an empty name.
func nearest(plug: OfficePlug, at: Vector3, within := INF) -> String:
	var found := ""
	for id in frames:
		var gap := frames[id].origin.distance_to(at)
		if gap < within and can_take(id, plug):
			within = gap
			found = id
	return found


## Carry the plug along with an outlet that moves, such as one in the extension lead.
func shift(id: String, frame: Transform3D) -> void:
	frames[id] = frame
	for plug in plugs:
		if not plug.seated() or plug.outlet() != id:
			continue
		if plug.reaches(frame.origin):
			plug.connect_power(true)
		else:
			plug.pull_out()
			pulled.emit()
