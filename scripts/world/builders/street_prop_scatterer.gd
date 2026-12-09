class_name StreetPropScatterer
extends RefCounted
## Dresses the street network: lamps, hydrants, bins, benches and planters on
## the sidewalks, manholes and drains on the road, bollards at crossings.
## Placement is deterministic (seeded) and keeps simple 1D spacing per
## sidewalk so props never overlap each other.

var stats := {}
## Transforms of every street lamp placed (CityLightingBuilder turns them
## into night light points).
var lamp_xforms: Array[Transform3D] = []

var _lamp: KitLibrary.Piece
var _hydrants: Array[KitLibrary.Piece] = []
var _bins: Array[KitLibrary.Piece] = []
var _bench: KitLibrary.Piece
var _planter: KitLibrary.Piece
var _shrubs: Array[KitLibrary.Piece] = []
var _bollard: KitLibrary.Piece
var _manhole: KitLibrary.Piece
var _drain: KitLibrary.Piece


func _init() -> void:
	_lamp = KitLibrary.polyhaven("street_lamp_01")
	_hydrants = [
		KitLibrary.polyhaven("fire_hydrant", ["fire_hydrant", "fire_hydrant_cap_01", "fire_hydrant_cap_02", "fire_hydrant_cap_03", "fire_hydrant_chain"], Vector3(-0.3, 0, 0)),
		KitLibrary.polyhaven("fire_hydrant", ["fire_hydrant_aged", "fire_hydrant_cap_01_aged", "fire_hydrant_cap_02_aged", "fire_hydrant_cap_03_aged", "fire_hydrant_chain_aged"], Vector3(0.3, 0, 0)),
	]
	_bins = [
		KitLibrary.polyhaven("metal_trash_can", ["metal_trash_can", "metal_trash_can_handle_left", "metal_trash_can_handle_right"], Vector3(0.5, 0, 0)),
		KitLibrary.polyhaven("metal_trash_can", ["metal_trash_can_rust", "metal_trash_can_rust_handle_left", "metal_trash_can_rust_handle_right"], Vector3(-0.5, 0, 0)),
	]
	_bench = KitLibrary.polyhaven("modular_street_seating",
		["legs_single", "seat", "seat_back", "back_support_r", "back_support_l", "arm_rest_01", "crossbar", "suspended_support_01"],
		Vector3(-1.16, 0, 0))
	_planter = KitLibrary.city("Sidewalk_Planter")
	_shrubs = [KitLibrary.polyhaven("shrub_04"), KitLibrary.polyhaven("shrub_03", ["shrub_03_a"]), KitLibrary.polyhaven("shrub_03", ["shrub_03_b"])]
	_bollard = KitLibrary.city("Prop_Bollard")
	_manhole = KitLibrary.city("Prop_ManholeCover")
	_drain = KitLibrary.city("Prop_Drain")


func scatter(network: StreetNetworkBuilder, cfg: Dictionary, rng: RandomNumberGenerator,
		parent: Node3D, batcher: MeshBatcher, collision: StaticCollisionBuilder, veg_batch: MeshBatcher = null) -> void:
	var lamp_spacing: float = cfg.get("lamp_spacing", 18.0)
	var detail_range: float = cfg.get("detail_visibility_range", 140.0)
	var curb := network.road_half_width
	var edge := network.half_width
	var tree_spacing: float = cfg.get("tree_spacing", 15.0)
	var count := {"trees": 0, "lamps": 0, "hydrants": 0, "bins": 0, "benches": 0, "planters": 0, "manholes": 0, "drains": 0, "bollards": 0}

	for run: StreetNetworkBuilder.StreetRun in network.runs:
		var chunk := "props_" + StreetNetworkBuilder._chunk(run.point_at(run.length * 0.5)).trim_prefix("streets_")
		for side_sign: float in [-1.0, 1.0]:
			var side := run.side_vector() * side_sign
			var to_road := -side
			var used: Array[Vector2] = [] # occupied [from, to] along the run
			# Street lamps on the curb, staggered between both sides.
			var t := 6.0 + (lamp_spacing * 0.5 if side_sign > 0.0 else 0.0)
			while t < run.length - 4.0:
				var p := run.point_at(t) + side * (curb + 0.55)
				var xf := Transform3D(_facing(to_road), p)
				MeshBatcher.spawn_instance(_lamp, xf, parent, detail_range * 1.8)
				lamp_xforms.append(xf)
				collision.add_box(p + Vector3.UP * 1.9, Vector3(0.22, 3.8, 0.22))
				used.append(Vector2(t - 1.2, t + 1.2))
				count["lamps"] += 1
				t += lamp_spacing
			# Street trees in grated pits between the lamps (Environment).
			if veg_batch != null and tree_spacing > 0.0:
				var tt := 7.5 + (0.0 if side_sign > 0.0 else tree_spacing * 0.5)
				var veg_chunk := "veg_" + chunk.trim_prefix("props_")
				while tt < run.length - 5.0:
					if _is_free(used, tt, 1.6):
						var p := run.point_at(tt) + side * (curb + 1.3)
						batcher.add_piece(ProcPieces.tree_pit(), Transform3D(Basis.IDENTITY, p), chunk)
						var tree := VegetationLibrary.random(VegetationLibrary.STREET_TREES, rng)
						veg_batch.add_piece(tree, VegetationLibrary.xform(p, rng, 0.72, 0.88), veg_chunk)
						collision.add_box(p + Vector3.UP * 1.5, Vector3(0.35, 3.0, 0.35))
						used.append(Vector2(tt - 1.0, tt + 1.0))
						count["trees"] += 1
					tt += tree_spacing
			# Planters with shrubs on the curb line.
			if rng.randf() < float(cfg.get("planter_chance", 0.5)):
				var tp := _free_spot(used, run.length, 2.4, rng)
				if tp >= 0.0:
					var p := run.point_at(tp) + side * (curb + 1.05)
					var basis := _facing(to_road)
					var xf := Transform3D(basis, p)
					batcher.add_piece(_planter, xf, chunk)
					collision.add_piece_box(_planter, xf)
					for i in 3:
						var shrub: KitLibrary.Piece = _shrubs[rng.randi() % _shrubs.size()]
						var sp := p + basis.x * (-0.55 + 0.55 * i) + Vector3.UP * 0.45
						var sb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(1.8, 2.6))
						MeshBatcher.spawn_instance(shrub, Transform3D(sb, sp), parent, detail_range)
					count["planters"] += 1
			# Fire hydrant on the curb.
			if rng.randf() < 0.7:
				var th := _free_spot(used, run.length, 1.0, rng)
				if th >= 0.0:
					var piece: KitLibrary.Piece = _hydrants[rng.randi() % _hydrants.size()]
					var xf := Transform3D(_facing(to_road), run.point_at(th) + side * (curb + 0.5))
					MeshBatcher.spawn_instance(piece, xf, parent, detail_range)
					collision.add_piece_box(piece, xf)
					count["hydrants"] += 1
			# Bins near the building line.
			for i in int(cfg.get("trash_per_side", 2)):
				var tb := _free_spot(used, run.length, 1.0, rng)
				if tb >= 0.0:
					var piece: KitLibrary.Piece = _bins[rng.randi() % _bins.size()]
					var xf := Transform3D(_facing(to_road), run.point_at(tb) + side * (edge - 0.55))
					MeshBatcher.spawn_instance(piece, xf, parent, detail_range)
					collision.add_piece_box(piece, xf)
					count["bins"] += 1
			# Bench against the building line, facing the street.
			if rng.randf() < float(cfg.get("bench_chance", 0.35)):
				var tb := _free_spot(used, run.length, 2.6, rng)
				if tb >= 0.0:
					var xf := Transform3D(_facing(to_road), run.point_at(tb) + side * (edge - 0.75))
					MeshBatcher.spawn_instance(_bench, xf, parent, detail_range)
					collision.add_piece_box(_bench, xf)
					count["benches"] += 1
			# Gutter drains and manholes (flush with the asphalt).
			var td := 9.0
			while td < run.length - 3.0:
				var p := run.point_at(td) + side * (curb - 0.35)
				p.y = -0.15
				batcher.add_piece(_drain, Transform3D(_facing(to_road), p), chunk)
				count["drains"] += 1
				td += 24.0
			if rng.randf() < float(cfg.get("manhole_chance", 0.25)) * 2.0:
				var p := run.point_at(rng.randf_range(4.0, run.length - 4.0)) + side * 3.0
				p.y = -0.15
				batcher.add_piece(_manhole, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p), chunk)
				count["manholes"] += 1

	# Bollards guarding the corners next to every crosswalk.
	for c: Vector3 in network.intersections:
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				for p: Vector3 in [c + Vector3(sx * (curb + 0.5), 0, sz * 10.6), c + Vector3(sx * 10.6, 0, sz * (curb + 0.5))]:
					var xf := Transform3D(Basis.IDENTITY, p)
					batcher.add_piece(_bollard, xf, "props_bollards")
					collision.add_piece_box(_bollard, xf)
					count["bollards"] += 1
	stats = count


## Basis whose local +Z points along `dir` (props face the street).
static func _facing(dir: Vector3) -> Basis:
	return Basis(Vector3.UP, atan2(dir.x, dir.z))


static func _is_free(used: Array[Vector2], t: float, half_size: float) -> bool:
	for u: Vector2 in used:
		if t + half_size > u.x and t - half_size < u.y:
			return false
	return true


## Random free position along a run (returns -1 if none found).
static func _free_spot(used: Array[Vector2], length: float, half_size: float, rng: RandomNumberGenerator) -> float:
	for attempt in 12:
		var t := rng.randf_range(3.0 + half_size, length - 3.0 - half_size)
		var ok := true
		for u in used:
			if t + half_size > u.x and t - half_size < u.y:
				ok = false
				break
		if ok:
			used.append(Vector2(t - half_size, t + half_size))
			return t
	return -1.0
