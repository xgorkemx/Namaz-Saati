extends RegionRoot
## Downtown core (Phase 1): grid of 4-lane avenues, modular mid/high-rise
## blocks, street furniture and map boundary. Everything is generated from
## data/regions/downtown_core.json with a fixed seed, so the layout is stable
## between runs and can be tuned from data.

var network := StreetNetworkBuilder.new()
var planner := BlockPlanner.new()
var buildings: Array[Dictionary] = []
var stats := {}


func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(data.get("seed", 1))
	if definition == null:
		definition = WorldManager.get_region(data.get("id", ""))

	var streets_root := _child("Streets")
	var buildings_root := _child("Buildings")
	var props_root := _child("Props")
	var occluders := _child("Occluders")
	var ground_root := _child("Ground")

	var collision := StaticCollisionBuilder.new(self, "WorldCollision")
	var street_batch := MeshBatcher.new()
	var building_batch := MeshBatcher.new()
	var prop_batch := MeshBatcher.new()

	# 1) Streets, intersections, connection arms.
	var connections: Array = definition.connections if definition else []
	network.build(data, connections, street_batch, collision)

	# 2) Blocks and lots.
	planner.plan(data, rng)
	var ground_mat := KitLibrary.make_triplanar_material("Concrete", 0.3, Color(0.86, 0.85, 0.83))
	for cell: BlockPlanner.Cell in planner.cells:
		_add_cell_ground(cell, ground_root, ground_mat, collision)

	# 3) Buildings.
	var gen := ModularBuildingGenerator.new(building_batch, collision, occluders)
	var blocks: Dictionary = data.get("blocks", {})
	for lot: BlockPlanner.Lot in planner.lots:
		buildings.append(_build_lot(lot, blocks, gen, rng))

	# 4) Street furniture.
	var scatter := StreetPropScatterer.new()
	scatter.scatter(network, data.get("props", {}), rng, props_root, prop_batch, collision)

	# 5) Map edge.
	var bdata: Dictionary = data.get("boundary", {})
	var bounds := definition.bounds if definition else Rect2(-111, -111, 222, 222)
	BoundaryBuilder.build(self, bounds, bdata.get("wall_height", 60.0), bdata.get("wall_thickness", 2.0), BoundaryBuilder.open_edges_for(definition))

	var detail_range: float = data.get("props", {}).get("detail_visibility_range", 140.0)
	street_batch.build(streets_root)
	building_batch.build(buildings_root)
	prop_batch.build(props_root, {"props_": detail_range, "props_bollards": detail_range, "props_barriers": 400.0})

	stats = {
		"street_runs": network.runs.size(),
		"intersections": network.intersections.size(),
		"cells": planner.cells.size(),
		"lots": planner.lots.size(),
		"buildings_modular": gen.stats["buildings"],
		"buildings_prebuilt": gen.stats["prebuilt"],
		"facade_modules": gen.stats["modules"],
		"props": scatter.stats,
		"collision_shapes": collision.shape_count,
	}


func _build_lot(lot: BlockPlanner.Lot, blocks: Dictionary, gen: ModularBuildingGenerator, rng: RandomNumberGenerator) -> Dictionary:
	var is_core := lot.cell.is_core
	# Occasionally use a pre-assembled kit building when it fits the lot.
	if rng.randf() < float(blocks.get("prebuilt_chance", 0.0)):
		var horizontal := lot.front in [BlockPlanner.Side.NORTH, BlockPlanner.Side.SOUTH]
		var frontage := lot.rect.size.x if horizontal else lot.rect.size.y
		var depth := lot.rect.size.y if horizontal else lot.rect.size.x
		var fits: Array[String] = []
		for pname: String in BuildingStyles.PREBUILT:
			var info: Dictionary = BuildingStyles.PREBUILT[pname]
			if info["width"] + 0.5 <= frontage and info["depth"] <= depth and info["width"] >= frontage - 6.0:
				fits.append(pname)
		if not fits.is_empty():
			return gen.place_prebuilt(lot.id, fits[rng.randi() % fits.size()], lot.rect, lot.front)

	var style_weights: Dictionary = blocks.get("core_styles" if is_core else "ring_styles", {"brick_classic": 1.0})
	var style_id := BuildingStyles.pick_weighted(style_weights, rng)
	var range_floors: Array = blocks.get("core_floors" if is_core else "ring_floors", [3, 6])
	var bias: float = BuildingStyles.STYLES[style_id].get("floors_bias", 0.0)
	var lo := int(range_floors[0])
	var hi := int(range_floors[1])
	var floors := clampi(int(round(lerpf(rng.randi_range(lo, hi), hi, bias))), lo, hi + 2)
	# Narrow lots stay lower so towers keep plausible proportions.
	var min_side := minf(lot.rect.size.x, lot.rect.size.y)
	if min_side < 12.0:
		floors = mini(floors, 6)
	return gen.generate(lot.id, lot.rect, lot.front, lot.street_sides, floors, style_id, rng)


func _add_cell_ground(cell: BlockPlanner.Cell, parent: Node3D, mat: Material, collision: StaticCollisionBuilder) -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = cell.rect.size
	plane.material = mat
	mi.mesh = plane
	mi.name = "Cell_%d_%d" % [cell.index.x, cell.index.y]
	mi.position = Vector3(cell.rect.get_center().x, -0.002, cell.rect.get_center().y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	collision.add_box(Vector3(mi.position.x, -0.5, mi.position.z), Vector3(cell.rect.size.x, 1.0, cell.rect.size.y))


func _child(n: String) -> Node3D:
	var node := Node3D.new()
	node.name = n
	add_child(node)
	return node
