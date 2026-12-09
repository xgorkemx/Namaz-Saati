class_name ParkingLotBuilder
extends RefCounted
## Surface parking lots on cells zoned "parking" (owner: Road Engineer).


func build(ctx: RegionBuildContext, cell: BlockPlanner.Cell) -> void:
	ctx.reserve(cell.rect, "parking")
	# Placeholder until implemented: walkable flat ground.
	ctx.add_flat_ground(cell.rect, MaterialLibrary.get_material("asphalt"), 0.0, "Parking_%d_%d" % [cell.index.x, cell.index.y])
