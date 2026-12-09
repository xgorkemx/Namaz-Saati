class_name RoadFurnitureBuilder
extends RefCounted
## Traffic lights, road signs, extra lane markings (owner: Road Engineer).
## Runs after the street network is built. Register lit heads with
## ctx.add_light(..., "traffic_light", ...).


func build(_ctx: RegionBuildContext) -> void:
	pass
