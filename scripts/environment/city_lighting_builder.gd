class_name CityLightingBuilder
extends RefCounted
## Turns ctx.light_points (street lamps, park / plaza / parking lamps,
## billboard floodlights) into night lighting. Runs last in the region build.
##
## Hundreds of lamps cannot all be real-time lights, so the points are handed
## to the shared CityLightPool, which drives a small fixed set of OmniLights
## (nearest to the camera, faded by distance) and only at night. Far lamps
## still read as lit through their emissive bulbs (lamp_glow.gdshader) and
## the lit windows (fake_interior.gdshader), both keyed to `city_night`.


func build(ctx: RegionBuildContext) -> void:
	var pool := CityLightPool.get_pool(ctx.region)
	if pool == null:
		return
	pool.add_points(ctx.region, ctx.light_points)
	ctx.stats["night_light_points"] = ctx.light_points.size()


## Bulb centre of a lamp piece in piece space (falls back to the top of it).
static func bulb_offset(lamp: KitLibrary.Piece) -> Vector3:
	for part: Array in lamp.parts:
		var mesh: Mesh = part[0]
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if m != null and (m.resource_name.contains("bulb") or m.resource_name == "" and m is ShaderMaterial):
				return (part[1] as Transform3D) * mesh.get_aabb().get_center()
	return Vector3(0, lamp.aabb.end.y - 0.35, 0)
