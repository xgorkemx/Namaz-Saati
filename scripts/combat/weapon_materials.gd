class_name WeaponMaterials
extends RefCounted
## PBR materials for weapons. The source gun pack only has flat colours; here
## each source material is mapped to a physically based finish:
##
## * steel (blued / parkerized / stainless): metallic, roughness + scratch
##   normal from Poly Haven "Blue Metal Plate" (CC0), object-space triplanar
##   at ~6 tiles per metre so the wear reads at gun scale;
## * polymer: dielectric, stippled grip texture from seamless noise;
## * wood: Poly Haven "Lacquered Cherry Wood" (CC0) with clear coat;
## * scope glass: dark coated lens with strong reflection.

const METAL := "res://assets/textures/polyhaven/blue_metal_plate/blue_metal_plate_"
const WOOD := "res://assets/textures/polyhaven/lacquered_cherry_wood/lacquered_cherry_wood_"

## source material name -> [kind, colour, roughness]
const MAP := {
	"Metal": ["steel", Color(0.075, 0.078, 0.085), 0.42],
	"DarkMetal": ["steel", Color(0.05, 0.052, 0.056), 0.48],
	"LightMetal": ["steel", Color(0.36, 0.37, 0.38), 0.32],
	"Black": ["polymer", Color(0.035, 0.036, 0.04), 0.62],
	"Black2": ["polymer", Color(0.022, 0.022, 0.025), 0.66],
	"Main": ["polymer", Color(0.045, 0.048, 0.052), 0.6],
	"MainDark": ["polymer", Color(0.03, 0.032, 0.036), 0.64],
	"MainLight": ["steel", Color(0.09, 0.095, 0.1), 0.45],
	"Grey": ["polymer", Color(0.1, 0.1, 0.105), 0.6],
	"Green": ["polymer", Color(0.16, 0.19, 0.12), 0.62],
	"Wood": ["wood", Color(0.72, 0.56, 0.45), 0.4],
	"DarkWood": ["wood", Color(0.5, 0.38, 0.3), 0.42],
	"Glass": ["glass", Color(0.02, 0.05, 0.1), 0.05],
}

static var _cache: Dictionary = {}
static var _stipple: NoiseTexture2D


static func for_source(source_name: String) -> Material:
	var key := source_name if MAP.has(source_name) else "Metal"
	if _cache.has(key):
		return _cache[key]
	var spec: Array = MAP[key]
	var m := StandardMaterial3D.new()
	m.resource_name = "weapon_" + key
	m.albedo_color = spec[1]
	m.roughness = spec[2]
	match spec[0]:
		"steel":
			m.metallic = 0.92
			m.metallic_specular = 0.6
			m.roughness_texture = load(METAL + "arm_1k.jpg")
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			m.roughness = float(spec[2]) * 1.5
			m.normal_enabled = true
			m.normal_texture = load(METAL + "nor_gl_1k.jpg")
			m.normal_scale = 0.55
			_triplanar(m, 6.0)
		"polymer":
			m.metallic = 0.0
			m.metallic_specular = 0.45
			m.normal_enabled = true
			m.normal_texture = _stipple_texture()
			m.normal_scale = 0.35
			_triplanar(m, 9.0)
		"wood":
			m.albedo_texture = load(WOOD + "diff_1k.jpg")
			m.roughness_texture = load(WOOD + "arm_1k.jpg")
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			m.normal_enabled = true
			m.normal_texture = load(WOOD + "nor_gl_1k.jpg")
			m.normal_scale = 0.6
			m.clearcoat_enabled = true
			m.clearcoat = 0.6
			m.clearcoat_roughness = 0.25
			_triplanar(m, 3.0)
		"glass":
			m.metallic = 0.6
			m.roughness = 0.04
			m.emission_enabled = true
			m.emission = Color(0.05, 0.1, 0.18)
			m.emission_energy_multiplier = 0.3
	_cache[key] = m
	return m


static func _triplanar(m: StandardMaterial3D, tiles_per_metre: float) -> void:
	m.uv1_triplanar = true
	m.uv1_world_triplanar = false
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE * tiles_per_metre


## Fine seamless noise used as a stippled grip normal map.
static func _stipple_texture() -> NoiseTexture2D:
	if _stipple:
		return _stipple
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.frequency = 0.09
	n.seed = 7
	_stipple = NoiseTexture2D.new()
	_stipple.width = 256
	_stipple.height = 256
	_stipple.seamless = true
	_stipple.as_normal_map = true
	_stipple.bump_strength = 6.0
	_stipple.noise = n
	return _stipple
