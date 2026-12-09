class_name ParkingLotBuilder
extends RefCounted
## Surface parking lot on a cell zoned "parking" (Road Engineer):
## PBR asphalt, double-loaded rows of 2.6 x 5.2 m bays along 6.5 m aisles
## (rows run parallel to the cell's long side), painted bay lines, parked
## cars in part of the bays, lamps on the aisle centre line and a planted
## edge strip with trees on the long sides.

const BAY_W := 2.6
const BAY_D := 5.2
const AISLE := 6.5
const MARGIN := 2.5

var stats := {"bays": 0, "cars": 0, "lamps": 0, "trees": 0}


func build(ctx: RegionBuildContext, cell: BlockPlanner.Cell) -> void:
	var r := cell.rect
	var rng := ctx.rng
	var chunk := "props_lot_%d_%d" % [cell.index.x, cell.index.y]
	ctx.reserve(r, "parking")
	ctx.add_flat_ground(r, MaterialLibrary.get_material("asphalt"), 0.0, "Parking_%d_%d" % [cell.index.x, cell.index.y])
	var cfg := RegionBuildContext.load_config("roads")
	var occupancy: float = cfg.get("parking_lot_occupancy", 0.6)
	var cars := RoadFurnitureBuilder.new()
	cars._build_car_variants(cfg)

	# Local frame: u along the long side, v across it.
	var long_x := r.size.x >= r.size.y
	var u_len := (r.size.x if long_x else r.size.y) - MARGIN * 2.0
	var v_len := (r.size.y if long_x else r.size.x) - MARGIN * 2.0
	var origin := Vector3(r.position.x + MARGIN, 0, r.position.y + MARGIN)
	var u_dir := Vector3.RIGHT if long_x else Vector3.BACK
	var v_dir := Vector3.BACK if long_x else Vector3.RIGHT
	var module := BAY_D * 2.0 + AISLE # bay row, aisle, bay row
	var modules := maxi(1, int(v_len / module))
	var v0 := (v_len - modules * module) * 0.5
	var bays_per_row := int(u_len / BAY_W)
	var u0 := (u_len - bays_per_row * BAY_W) * 0.5
	var bay_piece := ProcPieces.parking_bay(BAY_W, BAY_D)
	var lamp := KitLibrary.polyhaven("street_lamp_01")
	var ground_y := 0.012

	for m in modules:
		var mv := v0 + m * module
		for row in 2:
			# Row 0 bays face +v (towards the aisle), row 1 face -v.
			var bay_v := mv + BAY_D * 0.5 if row == 0 else mv + BAY_D + AISLE + BAY_D * 0.5
			var facing := v_dir if row == 0 else -v_dir
			for i in bays_per_row + 1:
				# Bay separator lines (n + 1 lines for n bays).
				var lu := u0 + i * BAY_W
				var lp := origin + u_dir * lu + v_dir * bay_v
				lp.y = ground_y
				var line_basis := Basis(u_dir, Vector3.UP, u_dir.cross(Vector3.UP))
				ctx.street_batch.add_piece(ProcPieces.paint_bar(0.12, BAY_D), Transform3D(line_basis, lp), chunk)
			for i in bays_per_row:
				stats["bays"] += 1
				if rng.randf() > occupancy or cars._car_variants.is_empty():
					continue
				var p := origin + u_dir * (u0 + (i + 0.5) * BAY_W) + v_dir * bay_v
				var car: KitLibrary.Piece = cars._car_variants[rng.randi() % cars._car_variants.size()]
				# Front towards the aisle, small random offsets for realism.
				var basis := Basis(Vector3.UP, atan2(facing.x, facing.z) + rng.randf_range(-0.05, 0.05))
				var xf := Transform3D(basis, p + facing * rng.randf_range(-0.25, 0.1))
				ctx.prop_batch.add_piece(car, xf, chunk)
				ctx.collision.add_box(xf * car.aabb.get_center(), car.aabb.size * Vector3(0.95, 0.9, 0.97), basis)
				stats["cars"] += 1
		# Lamps along the aisle centre.
		var aisle_v := mv + BAY_D + AISLE * 0.5
		var lu := 6.0
		while lu < u_len - 4.0:
			var p := origin + u_dir * lu + v_dir * aisle_v
			MeshBatcher.spawn_instance(lamp, Transform3D(Basis.IDENTITY, p), ctx.props_root, 240.0)
			ctx.collision.add_box(p + Vector3.UP * 1.9, Vector3(0.22, 3.8, 0.22))
			ctx.add_light(p + Vector3.UP * (lamp.aabb.end.y - 0.35), "street_lamp")
			stats["lamps"] += 1
			lu += 16.0

	# Trees in the margins of the long sides.
	for side_v: float in [MARGIN * 0.5, v_len + MARGIN * 1.5]:
		var lu := 4.0
		while lu < u_len:
			var p := origin + u_dir * lu + v_dir * (side_v - MARGIN)
			ctx.prop_batch.add_piece(ProcPieces.tree_pit(1.4), Transform3D(Basis.IDENTITY, p), chunk)
			ctx.vegetation_batch.add_piece(VegetationLibrary.random(VegetationLibrary.STREET_TREES, rng),
				VegetationLibrary.xform(p, rng, 0.7, 0.85), "veg_lot_%d_%d" % [cell.index.x, cell.index.y])
			ctx.collision.add_box(p + Vector3.UP * 1.5, Vector3(0.4, 3.0, 0.4))
			stats["trees"] += 1
			lu += 10.0
	ctx.stats["parking_%d_%d" % [cell.index.x, cell.index.y]] = stats
