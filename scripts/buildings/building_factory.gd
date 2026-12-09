class_name BuildingFactory
extends RefCounted
## Chooses and builds the building for one lot (owner: City Architect).
## Phase 1 behaviour moved here unchanged from downtown_region.gd.

var gen: ModularBuildingGenerator


func _init(ctx: RegionBuildContext) -> void:
	gen = ModularBuildingGenerator.new(ctx.building_batch, ctx.collision, ctx.occluders_root)


func build_lot(ctx: RegionBuildContext, lot: BlockPlanner.Lot) -> Dictionary:
	var rng := ctx.rng
	var blocks: Dictionary = ctx.data.get("blocks", {})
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


func get_stats() -> Dictionary:
	return {"buildings_modular": gen.stats["buildings"], "buildings_prebuilt": gen.stats["prebuilt"], "facade_modules": gen.stats["modules"]}
