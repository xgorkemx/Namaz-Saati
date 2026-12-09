class_name BoundaryBuilder
extends RefCounted
## Invisible walls on every region edge that does not touch an enabled
## neighbour. When a neighbour region is enabled later its shared edge opens
## automatically, so existing regions never need editing.

static func build(parent: Node3D, bounds: Rect2, wall_height: float, thickness: float, open_edges: Array[int]) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "MapBoundary"
	body.collision_layer = PhysicsLayers.BOUNDARY
	body.collision_mask = 0
	parent.add_child(body)
	var cy := wall_height * 0.5 - 2.0
	var w := bounds.size.x + thickness * 2.0
	var d := bounds.size.y + thickness * 2.0
	var c := bounds.get_center()
	var walls := {
		BlockPlanner.Side.NORTH: [Vector3(c.x, cy, bounds.position.y - thickness * 0.5), Vector3(w, wall_height, thickness)],
		BlockPlanner.Side.SOUTH: [Vector3(c.x, cy, bounds.end.y + thickness * 0.5), Vector3(w, wall_height, thickness)],
		BlockPlanner.Side.WEST: [Vector3(bounds.position.x - thickness * 0.5, cy, c.y), Vector3(thickness, wall_height, d)],
		BlockPlanner.Side.EAST: [Vector3(bounds.end.x + thickness * 0.5, cy, c.y), Vector3(thickness, wall_height, d)],
	}
	for side: int in walls:
		if open_edges.has(side):
			continue
		var shape := BoxShape3D.new()
		shape.size = walls[side][1]
		var cs := CollisionShape3D.new()
		cs.name = "Wall_%s" % BlockPlanner.Side.keys()[side]
		cs.shape = shape
		cs.position = walls[side][0]
		body.add_child(cs)
	return body


## Which edges of `def` touch an enabled neighbour region (those stay open).
static func open_edges_for(def: RegionDefinition) -> Array[int]:
	var out: Array[int] = []
	if def == null:
		return out
	for nid in def.neighbors:
		var n: RegionDefinition = WorldManager.get_region(nid)
		if n == null or not n.enabled:
			continue
		var a := def.bounds
		var b := n.bounds
		if is_equal_approx(b.end.y, a.position.y): out.append(BlockPlanner.Side.NORTH)
		elif is_equal_approx(b.position.y, a.end.y): out.append(BlockPlanner.Side.SOUTH)
		elif is_equal_approx(b.end.x, a.position.x): out.append(BlockPlanner.Side.WEST)
		elif is_equal_approx(b.position.x, a.end.x): out.append(BlockPlanner.Side.EAST)
	return out
