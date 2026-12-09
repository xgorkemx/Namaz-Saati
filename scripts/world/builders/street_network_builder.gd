class_name StreetNetworkBuilder
extends RefCounted
## Builds a grid street network from a region data package using the modular
## kit pieces: 4-way intersections on every grid node, 6 m road segments
## between them and "arms" that run from the outer intersections to the region
## edge, where they end in a connection point (stitched to the neighbouring
## region later) closed off by concrete barriers for now.
##
## Kit conventions (Quaternius Downtown City MegaKit):
## * Street_4Lane: 6 m long (X), 18 m wide incl. 3 m sidewalks; road surface
##   at y = -0.15, sidewalk top at y = 0.
## * Street_4WayIntersection: asphalt core spans ±9 m; crosswalk stripes reach
##   ±12.33 m and lie on top of the first road segment.


class StreetRun:
	## Unit direction along the street (world).
	var axis := Vector3.RIGHT
	## Centreline start point (world, y = 0).
	var start := Vector3.ZERO
	var length := 0.0
	var is_arm := false
	var connection_id := ""
	## "avenue" (main road: double yellow, 2 lanes per direction) or
	## "street" (side street: 1 lane per direction + kerbside parking).
	var line_class := "avenue"
	## Whether each end meets an intersection (approach markings / signals).
	var start_at_intersection := true
	var end_at_intersection := true

	func point_at(distance: float) -> Vector3:
		return start + axis * distance

	## Unit vector to the run's left/right side (perpendicular on XZ plane).
	func side_vector() -> Vector3:
		return Vector3(-axis.z, 0.0, axis.x)


var runs: Array[StreetRun] = []
var intersections: Array[Vector3] = []
## Connection points actually built: [{id, position: Vector3, direction: Vector3}]
var built_connections: Array[Dictionary] = []

var half_width := 9.0
var road_half_width := 6.0
var segment_length := 6.0
var intersection_half := 9.0
var preview_segments := 6

var _street_piece: KitLibrary.Piece
var _intersection_piece: KitLibrary.Piece
var _barrier_piece: KitLibrary.Piece


func build(data: Dictionary, connections: Array, batcher: MeshBatcher, collision: StaticCollisionBuilder) -> void:
	var street: Dictionary = data.get("street", {})
	half_width = street.get("half_width", half_width)
	road_half_width = street.get("road_half_width", road_half_width)
	segment_length = street.get("segment_length", segment_length)
	intersection_half = street.get("intersection_half", intersection_half)
	_street_piece = KitLibrary.city(street.get("piece", "Street_4Lane"))
	_intersection_piece = KitLibrary.city(street.get("intersection_piece", "Street_4WayIntersection"))
	_barrier_piece = KitLibrary.polyhaven(data.get("boundary", {}).get("barrier_piece", "concrete_road_barrier_02"))

	var grid: Dictionary = data["grid"]
	var lines_x: Array = grid["lines_x"]
	var lines_z: Array = grid["lines_z"]
	var classes_x: Array = grid.get("line_classes_x", [])
	var classes_z: Array = grid.get("line_classes_z", [])

	for x: float in lines_x:
		for z: float in lines_z:
			var p := Vector3(x, 0, z)
			intersections.append(p)
			var xf := Transform3D(Basis.IDENTITY, p)
			batcher.add_piece(_intersection_piece, xf, _chunk(p))
			collision.add_piece_trimesh(_intersection_piece, xf)

	# Streets between neighbouring intersections.
	for iz in lines_z.size():
		var z: float = lines_z[iz]
		for i in lines_x.size() - 1:
			var run := _add_run(Vector3(lines_x[i] + intersection_half, 0, z), Vector3.RIGHT,
				float(lines_x[i + 1]) - float(lines_x[i]) - intersection_half * 2.0, batcher, collision)
			run.line_class = _class_of(classes_z, iz)
	for ix in lines_x.size():
		var x: float = lines_x[ix]
		for i in lines_z.size() - 1:
			var run := _add_run(Vector3(x, 0, lines_z[i] + intersection_half), Vector3.BACK,
				float(lines_z[i + 1]) - float(lines_z[i]) - intersection_half * 2.0, batcher, collision)
			run.line_class = _class_of(classes_x, ix)

	# Arms from the outer intersections to each connection point.
	for c: Dictionary in connections:
		var end := Vector3(c["position"].x, 0, c["position"].y)
		var dir := Vector3(c["direction"].x, 0, c["direction"].y).normalized()
		var line_pos: float
		var arm_class := "avenue"
		if absf(dir.x) > 0.5:
			line_pos = _nearest_line(lines_x, end.x, -dir.x)
			if not lines_z.has(end.z):
				push_warning("Connection %s is not aligned with a street line" % c["id"])
			arm_class = _class_of(classes_z, lines_z.find(end.z))
		else:
			line_pos = _nearest_line(lines_z, end.z, -dir.z)
			if not lines_x.has(end.x):
				push_warning("Connection %s is not aligned with a street line" % c["id"])
			arm_class = _class_of(classes_x, lines_x.find(end.x))
		var start := end
		if absf(dir.x) > 0.5:
			start.x = line_pos + dir.x * intersection_half
		else:
			start.z = line_pos + dir.z * intersection_half
		var run := _add_run(start, dir, start.distance_to(end), batcher, collision)
		run.is_arm = true
		run.connection_id = c["id"]
		run.line_class = arm_class
		run.end_at_intersection = false
		var open: bool = c.get("open", false)
		built_connections.append({"id": c["id"], "position": end, "direction": dir, "open": open})
		# Connections whose neighbour region is enabled stay open; the
		# neighbour continues the road from the same point.
		if not open:
			_add_road_closure(end - dir * 0.9, dir, collision, batcher)
			_add_preview_road(end, dir, batcher)


func _add_run(start: Vector3, axis: Vector3, length: float, batcher: MeshBatcher, collision: StaticCollisionBuilder) -> StreetRun:
	var run := StreetRun.new()
	run.start = start
	run.axis = axis
	run.length = length
	runs.append(run)
	var count := int(round(length / segment_length))
	if absf(count * segment_length - length) > 0.05:
		push_warning("Street run of %.2f m is not a multiple of %.1f m" % [length, segment_length])
	var basis := Basis(Vector3.UP, atan2(-axis.z, axis.x))
	for k in count:
		var c := start + axis * (segment_length * (k + 0.5))
		var xf := Transform3D(basis, c)
		batcher.add_piece(_street_piece, xf, _chunk(c))
		collision.add_piece_trimesh(_street_piece, xf)
	return run


## Visual-only road stub beyond the region edge (no collision; outside the
## playable area) so closed connections read as "road continues, closed for
## construction" instead of ending in a void. Removed automatically once the
## neighbouring region is enabled, because the arm then has no closure.
func _add_preview_road(end: Vector3, dir: Vector3, batcher: MeshBatcher) -> void:
	var basis := Basis(Vector3.UP, atan2(-dir.z, dir.x))
	for k in preview_segments:
		var c := end + dir * (segment_length * (k + 0.5))
		batcher.add_piece(_street_piece, Transform3D(basis, c), "streets_preview")


## Barrier line across the road at a region edge that has no neighbour yet.
func _add_road_closure(center: Vector3, dir: Vector3, collision: StaticCollisionBuilder, batcher: MeshBatcher) -> void:
	var across := Vector3(-dir.z, 0, dir.x)
	var basis := Basis(Vector3.UP, atan2(-across.z, across.x))
	var n := 7
	var spacing := (road_half_width * 2.0 - 1.2) / (n - 1)
	for i in n:
		var p := center + across * (-road_half_width + 0.6 + spacing * i)
		p.y = -0.15
		var xf := Transform3D(basis, p)
		batcher.add_piece(_barrier_piece, xf, "props_barriers")
		collision.add_piece_box(_barrier_piece, xf)


static func _class_of(classes: Array, index: int) -> String:
	if index >= 0 and index < classes.size():
		return String(classes[index])
	return "avenue"


static func _nearest_line(lines: Array, from: float, toward_sign: float) -> float:
	var best := INF
	var best_val := 0.0
	for v: float in lines:
		var d := (v - from) * toward_sign
		if d >= 0.0 and d < best:
			best = d
			best_val = v
	return best_val


static func _chunk(p: Vector3) -> String:
	return "streets_%d_%d" % [floori(p.x / 74.0), floori(p.z / 74.0)]
