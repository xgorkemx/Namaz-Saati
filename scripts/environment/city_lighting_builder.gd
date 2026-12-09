class_name CityLightingBuilder
extends RefCounted
## Turns ctx.light_points into actual lights (owner: City Lighting).
## Runs last in the region build. Must keep the number of real-time lights
## bounded (distance fade, pooling, emissive-only far away).


func build(_ctx: RegionBuildContext) -> void:
	pass
