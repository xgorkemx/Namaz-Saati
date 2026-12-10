class_name RoadGraph
extends RefCounted
## GPS road graph built by tools/map/build_map.py from the OpenStreetMap car
## roads of the loaded Istanbul regions (data/istanbul/map.json → graph).
## Nodes are world X/Z positions (metres); edges carry their length and the
## road geometry between the two junctions. A* finds the shortest route.

const CELL := 100.0

var nodes := PackedVector2Array()
## adjacency[i] = Array of [neighbour, cost, edge_index]
var adjacency: Array = []
var edge_points: Array[PackedVector2Array] = []
var component := PackedInt32Array()
var _grid := {}


func load_from(graph: Dictionary) -> bool:
	var raw_nodes: Array = graph.get("nodes", [])
	if raw_nodes.is_empty():
		return false
	nodes.resize(raw_nodes.size())
	adjacency.resize(raw_nodes.size())
	for i in raw_nodes.size():
		nodes[i] = Vector2(raw_nodes[i][0], raw_nodes[i][1])
		adjacency[i] = []
		var key := _cell(nodes[i])
		if not _grid.has(key):
			_grid[key] = PackedInt32Array()
		_grid[key].append(i)
	for e: Array in graph.get("edges", []):
		var a := int(e[0])
		var b := int(e[1])
		var cost := float(e[2])
		var flat: Array = e[3] if e.size() > 3 else []
		var pts := PackedVector2Array()
		for k in range(0, flat.size() - 1, 2):
			pts.append(Vector2(flat[k], flat[k + 1]))
		if pts.is_empty():
			pts = PackedVector2Array([nodes[a], nodes[b]])
		var idx := edge_points.size()
		edge_points.append(pts)
		adjacency[a].append([b, cost, idx])
		adjacency[b].append([a, cost, idx])
	_label_components()
	return true


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func _label_components() -> void:
	component.resize(nodes.size())
	component.fill(-1)
	var c := 0
	for s in nodes.size():
		if component[s] != -1:
			continue
		var stack := [s]
		component[s] = c
		while not stack.is_empty():
			var n: int = stack.pop_back()
			for e: Array in adjacency[n]:
				if component[e[0]] == -1:
					component[e[0]] = c
					stack.append(e[0])
		c += 1


## Nearest node to `p` (optionally only in component `comp`), or -1.
func nearest_node(p: Vector2, comp := -1, max_radius := 600.0) -> int:
	var best := -1
	var best_d := INF
	var c := _cell(p)
	var r := 0
	while r * CELL <= max_radius + CELL:
		for x in range(c.x - r, c.x + r + 1):
			for y in range(c.y - r, c.y + r + 1):
				if maxi(absi(x - c.x), absi(y - c.y)) != r:
					continue
				for i in _grid.get(Vector2i(x, y), PackedInt32Array()):
					if comp >= 0 and component[i] != comp:
						continue
					var d := p.distance_squared_to(nodes[i])
					if d < best_d:
						best_d = d
						best = i
		# A node found in ring r is only certainly the closest after ring r+1.
		if best >= 0 and sqrt(best_d) < r * CELL:
			break
		r += 1
	return best


## Nearest node of `comp` to `p` with no radius limit (linear scan).
func nearest_in_component(p: Vector2, comp: int) -> int:
	var best := -1
	var best_d := INF
	for i in nodes.size():
		if component[i] == comp:
			var d := p.distance_squared_to(nodes[i])
			if d < best_d:
				best_d = d
				best = i
	return best


## Route from `from` to `to` (world X/Z). Returns
## { points: PackedVector2Array, length: float, offroad: PackedVector2Array }
## `offroad` is the straight remainder when the target cannot be reached by
## road (a street network not connected inside the mapped area).
func find_route(from: Vector2, to: Vector2) -> Dictionary:
	var result := {"points": PackedVector2Array(), "length": 0.0, "offroad": PackedVector2Array()}
	var s := nearest_node(from)
	var t := nearest_node(to)
	if s < 0 or t < 0:
		return result
	if component[t] != component[s]:
		var t2 := nearest_in_component(to, component[s])
		if t2 < 0:
			return result
		result.offroad = PackedVector2Array([nodes[t2], to])
		t = t2
	var path := _astar(s, t)
	if path.is_empty():
		return result
	var pts := PackedVector2Array([from])
	var length := from.distance_to(nodes[s])
	for k in range(path.size() - 1):
		var a: int = path[k]
		var b: int = path[k + 1]
		var seg := _edge_between(a, b)
		var geo: PackedVector2Array = edge_points[seg[1]]
		if geo[0].distance_squared_to(nodes[a]) > geo[geo.size() - 1].distance_squared_to(nodes[a]):
			geo = geo.duplicate()
			geo.reverse()
		for p in geo:
			if pts[pts.size() - 1].distance_squared_to(p) > 0.01:
				pts.append(p)
		length += float(seg[0])
	if result.offroad.is_empty():
		pts.append(to)
		length += nodes[t].distance_to(to)
	else:
		length += to.distance_to(nodes[t])
	result.points = pts
	result.length = length
	return result


func _edge_between(a: int, b: int) -> Array:
	var best: Array = [INF, -1]
	for e: Array in adjacency[a]:
		if e[0] == b and e[1] < best[0]:
			best = [e[1], e[2]]
	return best


func _astar(s: int, t: int) -> PackedInt32Array:
	var goal := nodes[t]
	var g := {s: 0.0}
	var came := {}
	var closed := {}
	# Binary heap of [f, node].
	var heap: Array = [[nodes[s].distance_to(goal), s]]
	while not heap.is_empty():
		var cur: Array = _heap_pop(heap)
		var n: int = cur[1]
		if n == t:
			var path := PackedInt32Array([t])
			while came.has(n):
				n = came[n]
				path.append(n)
			path.reverse()
			return path
		if closed.has(n):
			continue
		closed[n] = true
		var gn: float = g[n]
		for e: Array in adjacency[n]:
			var m: int = e[0]
			if closed.has(m):
				continue
			var ng: float = gn + float(e[1])
			if ng < float(g.get(m, INF)):
				g[m] = ng
				came[m] = n
				_heap_push(heap, [ng + nodes[m].distance_to(goal), m])
	return PackedInt32Array()


static func _heap_push(h: Array, item: Array) -> void:
	h.append(item)
	var i := h.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if h[p][0] <= h[i][0]:
			break
		var tmp: Array = h[p]
		h[p] = h[i]
		h[i] = tmp
		i = p


static func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]
	var last: Array = h.pop_back()
	if not h.is_empty():
		h[0] = last
		var i := 0
		var n := h.size()
		while true:
			var l := 2 * i + 1
			var r := l + 1
			var m := i
			if l < n and h[l][0] < h[m][0]:
				m = l
			if r < n and h[r][0] < h[m][0]:
				m = r
			if m == i:
				break
			var tmp: Array = h[m]
			h[m] = h[i]
			h[i] = tmp
			i = m
	return top
