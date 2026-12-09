class_name PlazaBuilder
extends RefCounted
## Pedestrian plazas / small squares on cells zoned "plaza"
## (owner: Environment Artist).


func build(ctx: RegionBuildContext, cell: BlockPlanner.Cell) -> void:
	ctx.reserve(cell.rect, "plaza")
	# Placeholder until implemented: walkable flat ground.
	ctx.add_flat_ground(cell.rect, MaterialLibrary.get_material("concrete_plaza"), 0.0, "Plaza_%d_%d" % [cell.index.x, cell.index.y])
