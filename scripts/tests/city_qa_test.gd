extends Node
## City QA for the generated regions (Phase 2). Loads every region near the
## origin and checks:
##  1. road network connectivity — every run ends at an intersection or a
##     connection point; open connections are matched by the neighbour region;
##     all intersections of all regions form one connected graph;
##  2. drivable lanes — downward rays every 2 m on every lane centre hit the
##     asphalt (no holes, no obstacles standing in a lane);
##  3. overlaps — building footprints vs. each other and vs. street corridors;
##  4. walkability — every metre of every sidewalk has a gap a 0.3 m capsule
##     fits through (props never wall the pavement off).
##   godot --headless --path . res://scenes/tests/city_qa_test.tscn

const ROAD_Y := -0.15

var _fail := 0


func _ready() -> void:
	await get_tree().process_frame
	var root := Node3D.new()
	add_child(root)
	var target := Node3D.new()
	root.add_child(target)
	WorldManager.attach(root, target)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var regions: Array = WorldManager.loaded_regions.values()
	print("QA regions=", WorldManager.loaded_regions.keys())
	_check_connectivity(regions)
	_check_lanes(regions, root.get_world_3d().direct_space_state)
	_check_overlaps(regions)
	_check_sidewalks(regions, root.get_world_3d().direct_space_state)
	print("QA SUMMARY failures=", _fail)
	get_tree().quit(1 if _fail > 0 else 0)


func _result(name: String, ok: bool, detail := "") -> void:
	if not ok:
		_fail += 1
	print("QA %s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _key(p: Vector3) -> String:
	return "%d,%d" % [roundi(p.x), roundi(p.z)]


func _check_connectivity(regions: Array) -> void:
	var nodes: Dictionary = {} # key -> Array of neighbour keys
	var dangling: Array = []
	var unmatched: Array = []
	var conn_points: Dictionary = {} # key -> [region id, open]
	for r in regions:
		for c: Dictionary in r.network.built_connections:
			conn_points[_key(c["position"]) + "|" + r.name] = c["open"]
	for r in regions:
		var net: StreetNetworkBuilder = r.network
		var ih: float = net.intersection_half
		var inter: Dictionary = {}
		for p: Vector3 in net.intersections:
			inter[_key(p)] = true
			if not nodes.has(_key(p)):
				nodes[_key(p)] = []
		for run: StreetNetworkBuilder.StreetRun in net.runs:
			var a := run.start - run.axis * ih
			var a_key := _key(a)
			if not inter.has(a_key):
				dangling.append("%s start %s" % [r.name, a_key])
				continue
			var b_key: String
			if run.is_arm:
				var end := run.point_at(run.length)
				b_key = _key(end)
				var open := false
				for c: Dictionary in net.built_connections:
					if c["id"] == run.connection_id:
						open = c["open"]
				if open:
					# The neighbour must have a connection at the same point.
					var found := false
					for other in regions:
						if other != r and conn_points.has(b_key + "|" + other.name):
							found = true
					if not found:
						unmatched.append("%s %s" % [r.name, run.connection_id])
				if not nodes.has(b_key):
					nodes[b_key] = []
			else:
				b_key = _key(run.point_at(run.length) + run.axis * ih)
				if not inter.has(b_key):
					dangling.append("%s end %s" % [r.name, b_key])
					continue
			nodes[a_key].append(b_key)
			nodes[b_key].append(a_key)
	# Flood fill over intersections + connection points (shared keys join regions).
	var start: String = nodes.keys()[0]
	var seen := {start: true}
	var stack := [start]
	while not stack.is_empty():
		var k: String = stack.pop_back()
		for n: String in nodes[k]:
			if not seen.has(n):
				seen[n] = true
				stack.append(n)
	var total_inter := 0
	var reached := 0
	for r in regions:
		for p: Vector3 in r.network.intersections:
			total_inter += 1
			if seen.has(_key(p)):
				reached += 1
	_result("road_runs_end_at_intersections", dangling.is_empty(), str(dangling.slice(0, 5)))
	_result("open_connections_matched", unmatched.is_empty(), str(unmatched))
	_result("network_connected", reached == total_inter, "%d/%d intersections reachable from %s" % [reached, total_inter, start])


func _check_lanes(regions: Array, space: PhysicsDirectSpaceState3D) -> void:
	var samples := 0
	var bad: Array = []
	for r in regions:
		for run: StreetNetworkBuilder.StreetRun in r.network.runs:
			var offsets := [-4.5, -1.5, 1.5, 4.5] if run.line_class == "avenue" else [-1.5, 1.5]
			var s := run.side_vector()
			var t := 1.0
			# Closed connections end in a deliberate barrier line (map edge).
			var limit := run.length - 0.5
			if run.is_arm:
				for c: Dictionary in r.network.built_connections:
					if c["id"] == run.connection_id and not c["open"]:
						limit = run.length - 2.5
			while t < limit:
				for o: float in offsets:
					var p := run.point_at(t) + s * o
					var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.5, p + Vector3.DOWN * 2.0)
					var hit := space.intersect_ray(q)
					samples += 1
					if hit.is_empty() or absf(hit.position.y - ROAD_Y) > 0.06:
						bad.append([_key(p), hit.get("position", null)])
				t += 2.0
	_result("lanes_clear_and_continuous", bad.is_empty(), "%d samples, %d bad %s" % [samples, bad.size(), str(bad.slice(0, 5))])


func _check_overlaps(regions: Array) -> void:
	var rects: Array = []
	for r in regions:
		for b: Dictionary in r.buildings:
			rects.append([r.name + ":" + str(b["id"]), (b["rect"] as Rect2).grow(-0.05)])
	var pairs: Array = []
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if (rects[i][1] as Rect2).intersects(rects[j][1]):
				pairs.append([rects[i][0], rects[j][0]])
	_result("buildings_do_not_overlap", pairs.is_empty(), "%d buildings, %d overlaps %s" % [rects.size(), pairs.size(), str(pairs.slice(0, 3))])
	var on_street: Array = []
	for r in regions:
		var hw: float = r.network.half_width
		var corridors: Array[Rect2] = []
		for run: StreetNetworkBuilder.StreetRun in r.network.runs:
			var a := run.start
			var b := run.point_at(run.length)
			var lo := Vector2(minf(a.x, b.x), minf(a.z, b.z))
			var hi := Vector2(maxf(a.x, b.x), maxf(a.z, b.z))
			var side := Vector2(absf(run.side_vector().x), absf(run.side_vector().z)) * hw
			corridors.append(Rect2(lo - side, hi - lo + side * 2.0).grow(-0.1))
		for p: Vector3 in r.network.intersections:
			corridors.append(Rect2(p.x - hw, p.z - hw, hw * 2, hw * 2).grow(-0.1))
		for item: Array in rects:
			for c: Rect2 in corridors:
				if (item[1] as Rect2).intersects(c):
					on_street.append(item[0])
					break
	_result("buildings_clear_of_streets", on_street.is_empty(), str(on_street.slice(0, 5)))


func _check_sidewalks(regions: Array, space: PhysicsDirectSpaceState3D) -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = PhysicsLayers.WORLD
	var stations := 0
	var blocked: Array = []
	for r in regions:
		var curb: float = r.network.road_half_width
		var edge: float = r.network.half_width
		for run: StreetNetworkBuilder.StreetRun in r.network.runs:
			for side_sign: float in [-1.0, 1.0]:
				var s := run.side_vector() * side_sign
				var t := 0.5
				while t < run.length:
					stations += 1
					var free := false
					var o := curb + 0.45
					while o <= edge - 0.35:
						var p := run.point_at(t) + s * o + Vector3.UP * 0.95
						q.transform = Transform3D(Basis.IDENTITY, p)
						if space.intersect_shape(q, 1).is_empty():
							free = true
							break
						o += 0.25
					if not free:
						blocked.append(_key(run.point_at(t) + s * 7.5))
					t += 1.0
	_result("sidewalks_walkable", blocked.is_empty(), "%d stations, %d blocked %s" % [stations, blocked.size(), str(blocked.slice(0, 6))])
