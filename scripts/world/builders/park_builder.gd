class_name ParkBuilder
extends RefCounted
## Parks / green space on cells zoned "park" (owner: Environment Artist).


func build(ctx: RegionBuildContext, cell: BlockPlanner.Cell) -> void:
	ctx.reserve(cell.rect, "park")
	# Placeholder until implemented: walkable flat ground.
	ctx.add_flat_ground(cell.rect, MaterialLibrary.get_material("grass"), 0.0, "Park_%d_%d" % [cell.index.x, cell.index.y])
