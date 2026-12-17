extends RefCounted
## Map data, rail graph and shortest-path routing.

const Route = preload("res://scripts/route.gd")

var map: Dictionary
var majors := {}          # code -> station dictionary
var adj := {}             # node -> [[other node, edge index, km]]

func load_map() -> void:
	map = JSON.parse_string(FileAccess.get_file_as_string("res://data/map.json"))
	for m in map.majors:
		majors[m.code] = m
	for i in map.edges.size():
		var e = map.edges[i]
		var a := int(e[0])
		var b := int(e[1])
		var d := 0.0
		for k in range(1, e[2].size()):
			d += km(e[2][k - 1], e[2][k])
		adj.get_or_add(a, []).append([b, i, d])
		adj.get_or_add(b, []).append([a, i, d])

static func km(a, b) -> float:
	var dx: float = (b[0] - a[0]) * 111.32 * cos(deg_to_rad((a[1] + b[1]) * 0.5))
	var dy: float = (b[1] - a[1]) * 110.57
	return sqrt(dx * dx + dy * dy)

## Dijkstra between two station codes. Returns {points, km, approx_km} or {} if unreachable.
func find_path(from: String, to: String) -> Dictionary:
	if not majors.has(from) or not majors.has(to) or from == to:
		return {}
	var src := int(majors[from].node)
	var dst := int(majors[to].node)
	var dist := {src: 0.0}
	var prev := {}
	var open := [[0.0, src]]
	while not open.is_empty():
		var best := 0
		for i in range(1, open.size()):
			if open[i][0] < open[best][0]:
				best = i
		var cur = open[best]
		open[best] = open[-1]
		open.pop_back()
		var n: int = cur[1]
		if n == dst:
			break
		if cur[0] > dist[n]:
			continue
		for link in adj.get(n, []):
			var nd: float = cur[0] + link[2]
			if nd < dist.get(link[0], INF):
				dist[link[0]] = nd
				prev[link[0]] = [n, link[1], link[2]]
				open.append([nd, link[0]])
	if not prev.has(dst):
		return {}
	var legs := []
	var at := dst
	while at != src:
		legs.append([prev[at], at])
		at = prev[at][0]
	legs.reverse()
	var pts := []
	var approx := 0.0
	for leg in legs:
		var e = map.edges[int(leg[0][1])]
		var line: Array = e[2].duplicate()
		if int(e[0]) != leg[0][0]:
			line.reverse()
		if int(e[3]) == 1:
			approx += leg[0][2]
		for p in line:
			if pts.is_empty() or pts[-1] != p:
				pts.append(p)
	return {"points": pts, "km": dist[dst], "approx_km": approx}

func build_route(from: String, to: String):
	var path := find_path(from, to)
	if path.is_empty():
		return null
	var r := Route.new()
	r.build(path.points)
	r.place_stations(map.halts, majors, majors[from], majors[to])
	r.find_rivers(map.rivers)
	r.index_coast(map.coast)
	return r
