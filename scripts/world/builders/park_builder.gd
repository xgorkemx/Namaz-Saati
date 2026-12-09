class_name ParkBuilder
extends RefCounted
## City park on a cell zoned "park" (Environment Artist):
## lawn (Poly Haven PBR grass), gravel paths from every street side to a
## paved centre with a fountain, hedge/bush border with openings at the
## paths, scattered trees, ground cover, benches and lamps along the paths.
## Deterministic (region seed); trees keep clear of paths and of each other.

const PATH_W := 3.2
const EDGE := 2.0

var stats := {"trees": 0, "bushes": 0, "ground_cover": 0, "benches": 0, "lamps": 0}


func build(ctx: RegionBuildContext, cell: BlockPlanner.Cell) -> void:
	var r := cell.rect
	var rng := ctx.rng
	var center := r.get_center()
	var chunk := "park_%d_%d" % [cell.index.x, cell.index.y]
	ctx.reserve(r, "park")
	ctx.add_flat_ground(r, MaterialLibrary.get_material("grass"), 0.0, "Park_%d_%d" % [cell.index.x, cell.index.y])

	# Paths: centre -> middle of each street side.
	var paths: Array[Rect2] = []
	var plaza_half := clampf(minf(r.size.x, r.size.y) * 0.16, 4.0, 8.0)
	for side: int in cell.street_sides:
		var n: Vector3 = BlockPlanner.SIDE_NORMALS[side]
		var rect: Rect2
		if absf(n.x) > 0.5:
			var x0 := center.x if n.x > 0 else r.position.x
			var x1 := r.end.x if n.x > 0 else center.x
			rect = Rect2(x0, center.y - PATH_W * 0.5, x1 - x0, PATH_W)
		else:
			var z0 := center.y if n.z > 0 else r.position.y
			var z1 := r.end.y if n.z > 0 else center.y
			rect = Rect2(center.x - PATH_W * 0.5, z0, PATH_W, z1 - z0)
		paths.append(rect)
		_paint(ctx, rect, "gravel", 0.008, chunk)
	var plaza := Rect2(center - Vector2.ONE * plaza_half, Vector2.ONE * plaza_half * 2.0)
	_paint(ctx, plaza, "concrete_plaza", 0.012, chunk)
	paths.append(plaza)

	# Fountain (or a planted bed in small parks) at the centre.
	var c3 := Vector3(center.x, 0, center.y)
	if plaza_half >= 6.0:
		var f := ProcPieces.fountain(plaza_half - 2.2)
		ctx.prop_batch.add_piece(f, Transform3D(Basis.IDENTITY, c3), chunk)
		ctx.collision.add_box(c3 + Vector3.UP * 0.4, Vector3.ONE * (plaza_half - 2.2) * 1.6 * Vector3(1, 0, 1) + Vector3.UP * 0.8)
	else:
		for i in 5:
			var p := c3 + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
			ctx.vegetation_batch.add_piece(VegetationLibrary.random(VegetationLibrary.BUSHES, rng), VegetationLibrary.xform(p, rng, 0.9, 1.2), chunk)

	# Benches facing the paths, lamps alternating along them.
	var bench := _bench()
	var lamp := KitLibrary.polyhaven("street_lamp_01")
	for rect: Rect2 in paths.slice(0, paths.size() - 1):
		var horizontal := rect.size.x > rect.size.y
		var length := rect.size.x if horizontal else rect.size.y
		var along := Vector3.RIGHT if horizontal else Vector3.BACK
		var across := Vector3.BACK if horizontal else Vector3.RIGHT
		var start := Vector3(rect.position.x, 0, rect.position.y) + across * PATH_W * 0.5
		# Paths on the negative side run edge -> plaza, the others plaza -> edge.
		var from_edge := rect.position.x < center.x - 1.0 or rect.position.y < center.y - 1.0
		var t := 4.0 if from_edge else plaza_half + 3.0
		var t_end := length - plaza_half - 3.0 if from_edge else length - 4.0
		var k := 0
		while t < t_end:
			var side := 1.0 if k % 2 == 0 else -1.0
			var p := start + along * t + across * side * (PATH_W * 0.5 + 0.9)
			var face := Basis(Vector3.UP, atan2(-across.x * side, -across.z * side))
			if k % 3 == 1:
				var lp := start + along * t + across * side * (PATH_W * 0.5 + 0.4)
				MeshBatcher.spawn_instance(lamp, Transform3D(face, lp), ctx.props_root, 240.0)
				ctx.collision.add_box(lp + Vector3.UP * 1.9, Vector3(0.22, 3.8, 0.22))
				ctx.add_light(lp + Vector3.UP * (lamp.aabb.end.y - 0.35), "street_lamp")
				stats["lamps"] += 1
			else:
				ctx.prop_batch.add_piece(bench, Transform3D(face, p), chunk)
				ctx.collision.add_piece_box(bench, Transform3D(face, p))
				stats["benches"] += 1
			paths.append(Rect2(p.x - 1.4, p.z - 1.4, 2.8, 2.8))
			t += 7.0
			k += 1

	# Border: bushes along the edges, gaps where the paths leave the park.
	var border := r.grow(-1.0)
	var step := 2.6
	for edge in 4:
		var a: Vector2 = [border.position, Vector2(border.end.x, border.position.y), border.end, Vector2(border.position.x, border.end.y)][edge]
		var b: Vector2 = [Vector2(border.end.x, border.position.y), border.end, Vector2(border.position.x, border.end.y), border.position][edge]
		var n := int(a.distance_to(b) / step)
		for i in n:
			var q := a.lerp(b, (i + 0.5) / n)
			if _hits(paths, q, 1.2):
				continue
			var p := Vector3(q.x, 0, q.y)
			ctx.vegetation_batch.add_piece(VegetationLibrary.random(VegetationLibrary.BUSHES, rng), VegetationLibrary.xform(p, rng, 1.1, 1.5), chunk)
			stats["bushes"] += 1

	# Trees: dart throwing with spacing, clear of paths, plaza and border.
	var trees: Array[Vector2] = []
	var target := int(r.get_area() / 110.0)
	var inner := r.grow(-EDGE - 2.0)
	for attempt in target * 12:
		if trees.size() >= target:
			break
		var q := Vector2(rng.randf_range(inner.position.x, inner.end.x), rng.randf_range(inner.position.y, inner.end.y))
		if _hits(paths, q, 2.6):
			continue
		var ok := true
		for o: Vector2 in trees:
			if o.distance_to(q) < 6.5:
				ok = false
				break
		if not ok:
			continue
		trees.append(q)
		var p := Vector3(q.x, 0, q.y)
		ctx.vegetation_batch.add_piece(VegetationLibrary.random(VegetationLibrary.PARK_TREES, rng), VegetationLibrary.xform(p, rng, 0.9, 1.25), chunk)
		ctx.collision.add_box(p + Vector3.UP * 1.5, Vector3(0.45, 3.0, 0.45))
		stats["trees"] += 1

	# Ground cover clusters (grass tufts, flowers, ferns) on the lawn.
	var clusters := int(r.get_area() / 60.0)
	for i in clusters:
		var q := Vector2(rng.randf_range(r.position.x + 1.0, r.end.x - 1.0), rng.randf_range(r.position.y + 1.0, r.end.y - 1.0))
		if _hits(paths, q, 0.8):
			continue
		var kind: String = VegetationLibrary.GROUND_COVER[rng.randi() % VegetationLibrary.GROUND_COVER.size()]
		for j in rng.randi_range(3, 6):
			var p := Vector3(q.x + rng.randf_range(-1.2, 1.2), 0, q.y + rng.randf_range(-1.2, 1.2))
			ctx.vegetation_batch.add_piece(VegetationLibrary.piece(kind), VegetationLibrary.xform(p, rng, 0.7, 1.1), chunk)
			stats["ground_cover"] += 1
	ctx.stats["park_%d_%d" % [cell.index.x, cell.index.y]] = stats


static func _hits(rects: Array[Rect2], q: Vector2, margin: float) -> bool:
	for rr: Rect2 in rects:
		if rr.grow(margin).has_point(q):
			return true
	return false


## Flat surface layer (no collision of its own — the ground below has it).
static func _paint(ctx: RegionBuildContext, rect: Rect2, material_id: String, y: float, _chunk: String) -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = rect.size
	plane.material = MaterialLibrary.get_material(material_id)
	mi.mesh = plane
	mi.position = Vector3(rect.get_center().x, y, rect.get_center().y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ctx.ground_root.add_child(mi)


static func _bench() -> KitLibrary.Piece:
	return KitLibrary.polyhaven("modular_street_seating",
		["legs_single", "seat", "seat_back", "back_support_r", "back_support_l", "arm_rest_01", "crossbar", "suspended_support_01"],
		Vector3(-1.16, 0, 0))
