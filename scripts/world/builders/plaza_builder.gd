class_name PlazaBuilder
extends RefCounted
## Pedestrian square on a cell zoned "plaza" (Environment Artist):
## concrete pavers, a central fountain, a ring of trees in grated pits,
## benches facing the fountain, lamps on the corners, bollards along the
## street edges and a billboard on the back edge.

var stats := {"trees": 0, "benches": 0, "lamps": 0, "bollards": 0, "billboards": 0}


func build(ctx: RegionBuildContext, cell: BlockPlanner.Cell) -> void:
	var r := cell.rect
	var rng := ctx.rng
	var chunk := "plaza_%d_%d" % [cell.index.x, cell.index.y]
	ctx.reserve(r, "plaza")
	ctx.add_flat_ground(r, MaterialLibrary.get_material("concrete_plaza"), 0.0, "Plaza_%d_%d" % [cell.index.x, cell.index.y])
	var c := r.get_center()
	var c3 := Vector3(c.x, 0, c.y)
	var small := minf(r.size.x, r.size.y)

	# Fountain.
	var radius := clampf(small * 0.12, 2.5, 5.0)
	ctx.prop_batch.add_piece(ProcPieces.fountain(radius), Transform3D(Basis.IDENTITY, c3), chunk)
	ctx.collision.add_box(c3 + Vector3.UP * 0.4, Vector3(radius * 1.6, 0.8, radius * 1.6))

	# Ring of trees + benches between them, facing the fountain.
	var ring := radius + clampf(small * 0.18, 4.0, 9.0)
	var n := 8 if small >= 40.0 else 6
	var bench := ParkBuilder._bench()
	for i in n:
		var a := TAU * i / n + PI / n
		var dir := Vector3(cos(a), 0, sin(a))
		var p := c3 + dir * ring
		ctx.prop_batch.add_piece(ProcPieces.tree_pit(1.8), Transform3D(Basis.IDENTITY, p), chunk)
		ctx.vegetation_batch.add_piece(VegetationLibrary.random(VegetationLibrary.STREET_TREES, rng), VegetationLibrary.xform(p, rng, 0.85, 1.05), chunk)
		ctx.collision.add_box(p + Vector3.UP * 1.5, Vector3(0.4, 3.0, 0.4))
		stats["trees"] += 1
		var b := TAU * i / n
		var bdir := Vector3(cos(b), 0, sin(b))
		var bp := c3 + bdir * (ring - 1.0)
		var face := Basis(Vector3.UP, atan2(-bdir.x, -bdir.z))
		ctx.prop_batch.add_piece(bench, Transform3D(face, bp), chunk)
		ctx.collision.add_piece_box(bench, Transform3D(face, bp))
		stats["benches"] += 1

	# Tree-lined edges: a row of trees in pits 4.5 m inside every edge.
	var inner := r.grow(-4.5)
	for edge in 4:
		var a: Vector2 = [inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y)][edge]
		var b: Vector2 = [Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y), inner.position][edge]
		var count := int(a.distance_to(b) / 9.0)
		for i in range(1, count):
			var q := a.lerp(b, float(i) / count)
			var p := Vector3(q.x, 0, q.y)
			if p.distance_to(c3) < ring + 4.0:
				continue
			ctx.prop_batch.add_piece(ProcPieces.tree_pit(1.6), Transform3D(Basis.IDENTITY, p), chunk)
			ctx.vegetation_batch.add_piece(VegetationLibrary.random(VegetationLibrary.STREET_TREES, rng), VegetationLibrary.xform(p, rng, 0.8, 1.0), chunk)
			ctx.collision.add_box(p + Vector3.UP * 1.5, Vector3(0.4, 3.0, 0.4))
			stats["trees"] += 1
			if i % 2 == 0:
				var bp := p + (c3 - p).normalized() * 1.6
				var to_c := (c3 - bp).normalized()
				var bxf := Transform3D(Basis(Vector3.UP, atan2(to_c.x, to_c.z)), bp)
				ctx.prop_batch.add_piece(bench, bxf, chunk)
				ctx.collision.add_piece_box(bench, bxf)
				stats["benches"] += 1

	# Lamps on the corners (inset), registered for night lighting.
	var lamp := KitLibrary.polyhaven("street_lamp_01")
	for q: Vector2 in [r.position + Vector2(2.5, 2.5), Vector2(r.end.x - 2.5, r.position.y + 2.5), r.end - Vector2(2.5, 2.5), Vector2(r.position.x + 2.5, r.end.y - 2.5)]:
		var p := Vector3(q.x, 0, q.y)
		var to_c := (c3 - p).normalized()
		MeshBatcher.spawn_instance(lamp, Transform3D(Basis(Vector3.UP, atan2(to_c.x, to_c.z)), p), ctx.props_root, 240.0)
		ctx.collision.add_box(p + Vector3.UP * 1.9, Vector3(0.22, 3.8, 0.22))
		ctx.add_light(p + Vector3.UP * (lamp.aabb.end.y - 0.35), "street_lamp")
		stats["lamps"] += 1

	# Bollards along the street edges keep cars off the square.
	var bollard := KitLibrary.city("Prop_Bollard")
	var back_side := -1
	for side: int in [BlockPlanner.Side.NORTH, BlockPlanner.Side.SOUTH, BlockPlanner.Side.WEST, BlockPlanner.Side.EAST]:
		if not cell.street_sides.has(side):
			back_side = side
			continue
		var pts := _edge(r, side, 0.6)
		var length: float = pts[0].distance_to(pts[1])
		var count := int(length / 3.0)
		for i in count + 1:
			var q: Vector2 = pts[0].lerp(pts[1], float(i) / count)
			var xf := Transform3D(Basis.IDENTITY, Vector3(q.x, 0, q.y))
			ctx.prop_batch.add_piece(bollard, xf, chunk)
			ctx.collision.add_piece_box(bollard, xf)
			stats["bollards"] += 1

	# Billboard on the side away from the streets (or the north edge).
	if back_side < 0:
		back_side = BlockPlanner.Side.NORTH
	var bpts := _edge(r, back_side, 1.2)
	var mid: Vector2 = (bpts[0] + bpts[1]) * 0.5
	var inward := -(BlockPlanner.SIDE_NORMALS[back_side] as Vector3)
	var bxf := Transform3D(Basis(Vector3.UP, atan2(inward.x, inward.z)), Vector3(mid.x, 0, mid.y))
	ctx.prop_batch.add_piece(ProcPieces.billboard(CityAdverts.material(ctx.region, rng.randi())), bxf, chunk)
	ctx.collision.add_box(bxf.origin + Vector3.UP * 3.5, Vector3(0.5, 7.0, 0.5))
	ctx.add_light(bxf * Vector3(0, 10.4, 1.4), "billboard", Color(0.9, 0.95, 1.0), 2.0, 14.0, bxf.basis * Vector3(0, -0.6, -1).normalized())
	stats["billboards"] += 1
	ctx.stats[chunk] = stats


## Two end points of a cell edge, inset by `inset`.
static func _edge(r: Rect2, side: int, inset: float) -> Array[Vector2]:
	var g := r.grow(-inset)
	match side:
		BlockPlanner.Side.NORTH: return [g.position, Vector2(g.end.x, g.position.y)]
		BlockPlanner.Side.SOUTH: return [Vector2(g.position.x, g.end.y), g.end]
		BlockPlanner.Side.WEST: return [g.position, Vector2(g.position.x, g.end.y)]
		_: return [Vector2(g.end.x, g.position.y), g.end]
