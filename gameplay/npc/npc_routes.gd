class_name NpcRoutes
extends RefCounted

# Place graph used by every simulation level. Navigation meshes only refine movement within one leg.
const CACHE := 2048
var places := {}
var links: Array[Dictionary] = []
var regions := {}
var searches := 0
var _edges := {}
var _cache := {}


func add(site: NpcSite) -> bool:
	for id: Variant in site.places:
		if places.has(id):
			return false
	for id: String in site.places:
		places[id] = site.places[id].duplicate(true)
		places[id].region = site.region
		_edges[id] = []
	for source in site.links:
		var link := {"door": "", "permission": ""}
		link.merge(source, true)
		_edges[link.a].append(links.size())
		_edges[link.b].append(links.size())
		links.append(link)
	_cache.clear()
	return true


func neighbours(place: String) -> Array:
	return _edges.get(place, []).map(func(i: int) -> String: return other(i, place))


func other(index: int, place: String) -> String:
	var link := links[index]
	return link.b if link.a == place else link.a


# Where a link meets a place. Remote ends have no coordinates.
func entry(index: int, place: String) -> Variant:
	var link := links[index]
	return link.get("at_a" if link.a == place else "at_b")


func locate(point: Vector3, region: String) -> String:
	for id: String in places:
		var place: Dictionary = places[id]
		if (
				place.region == region and place.has("min")
				and point.x >= place.min.x and point.y >= place.min.y and point.z >= place.min.z
				and point.x <= place.max.x and point.y <= place.max.y and point.z <= place.max.z
		):
			return id
	return ""


# Shortest path avoiding the given link indices. Results are shared, so treat them as read-only.
func path(from: String, to: String, avoid: Array = []) -> Dictionary:
	if not places.has(from) or not places.has(to):
		return {"ok": false, "links": [], "metres": INF}
	var key := "%s>%s%s" % [from, to, str(avoid) if avoid else ""]
	if _cache.has(key):
		return _cache[key]
	searches += 1
	var cost := {from: 0.0}
	var via := {}
	var pending := [from]
	var done := {}
	while pending:
		var here: String = pending[0]
		for place: String in pending:
			if cost[place] < cost[here]:
				here = place
		pending.erase(here)
		if here == to:
			break
		done[here] = true
		for index: int in _edges[here]:
			var next := other(index, here)
			var total: float = cost[here] + links[index].metres
			if index in avoid or done.has(next) or total >= cost.get(next, INF):
				continue
			if not cost.has(next):
				pending.append(next)
			cost[next] = total
			via[next] = index
	var result := {"ok": cost.has(to), "links": [], "metres": cost.get(to, INF)}
	var cursor := to
	while result.ok and cursor != from:
		result.links.push_front(via[cursor])
		cursor = other(via[cursor], cursor)
	if _cache.size() >= CACHE:
		_cache.clear()
	_cache[key] = result
	return result
