class_name MaterialLibrary
extends RefCounted
## Central PBR material registry (owner: Material Specialist, Phase 2).
## * remap(): called by KitLibrary for every imported kit / Poly Haven surface;
##   may return an upgraded material (must keep UV-compatibility).
## * get_material(id): shared materials for code-built geometry, ids:
##   "asphalt", "concrete_sidewalk", "concrete_plaza", "paving_stones",
##   "grass", "soil", "gravel", "glass_clear", "glass_tinted",
##   "metal_painted", "metal_brushed", "brick", "plaster", "wood".
##   Unknown ids return a neutral fallback so builders never crash.

static var _cache: Dictionary = {}


static func remap(mat: Material, _is_city_kit: bool) -> Material:
	return mat


static func get_material(id: String) -> Material:
	if _cache.has(id):
		return _cache[id]
	var m := StandardMaterial3D.new()
	m.resource_name = "Fallback_" + id
	m.albedo_color = Color(0.6, 0.6, 0.6)
	m.roughness = 0.85
	_cache[id] = m
	return m
