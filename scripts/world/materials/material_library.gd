class_name MaterialLibrary
extends RefCounted
## Shared PBR materials by id, so every builder uses the same instances
## (consistent look + fewer material switches / draw calls).
##
## Ground sets are Poly Haven CC0 textures (diffuse / normal (GL) / ARM =
## AO-roughness-metal), world-space triplanar so any plane size tiles at real
## scale. Procedural details (traffic lights, poles, awnings) use the plain
## painted / metal materials below.

const PH := "res://assets/textures/polyhaven/"

## id -> [poly haven set, uv scale (repeats per metre), tint]
const GROUND := {
	"asphalt": ["asphalt_02", 0.18, Color(0.82, 0.82, 0.84)],
	"concrete_plaza": ["concrete_pavers", 0.42, Color(0.95, 0.93, 0.9)],
	"gravel": ["gravel_floor_02", 0.35, Color(0.92, 0.9, 0.86)],
	"grass": ["leafy_grass", 0.22, Color(0.86, 0.95, 0.8)],
}

static var _cache: Dictionary = {}


## Hook called by KitLibrary for every imported kit surface. Kit materials are
## already PBR (BaseColor / Normal / ORM); only the glass gets a cleaner,
## slightly reflective look so the towers read as glass in daylight.
static func remap(mat: Material, is_city_kit: bool) -> Material:
	if not is_city_kit and mat.resource_name == "street_lamp_01_bulb":
		if not _cache.has("lamp_glow"):
			var g := ShaderMaterial.new()
			g.shader = load("res://assets/materials/shaders/lamp_glow.gdshader")
			_cache["lamp_glow"] = g
		return _cache["lamp_glow"]
	if not is_city_kit or not (mat is BaseMaterial3D):
		return mat
	var m := mat as BaseMaterial3D
	if m.resource_name == "MI_Glass" and not _cache.has("glass_fixed_%d" % m.get_instance_id()):
		_cache["glass_fixed_%d" % m.get_instance_id()] = true
		m.albedo_color = Color(0.16, 0.21, 0.25, 0.42)
		m.metallic = 0.9
		m.roughness = 0.06
		m.clearcoat_enabled = false
	return mat


static func get_material(id: String) -> Material:
	if _cache.has(id):
		return _cache[id]
	var m: Material
	if GROUND.has(id):
		var g: Array = GROUND[id]
		m = _triplanar(g[0], g[1], g[2])
	else:
		match id:
			"paint_white":
				m = _flat(Color(0.93, 0.93, 0.9), 0.55)
			"paint_yellow":
				m = _flat(Color(0.95, 0.72, 0.12), 0.55)
			"metal_dark":
				m = _flat(Color(0.09, 0.1, 0.11), 0.42, 0.75)
			"metal_galvanized":
				m = _flat(Color(0.55, 0.57, 0.58), 0.38, 0.85)
			"plastic_black":
				m = _flat(Color(0.03, 0.03, 0.035), 0.5)
			"concrete_cast":
				m = _flat(Color(0.62, 0.61, 0.58), 0.85)
			"wood_bench":
				m = _flat(Color(0.42, 0.28, 0.17), 0.7)
			"water":
				var w := StandardMaterial3D.new()
				w.albedo_color = Color(0.1, 0.22, 0.27, 0.78)
				w.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				w.metallic = 0.3
				w.roughness = 0.04
				m = w
			"sign_blue":
				m = _flat(Color(0.05, 0.25, 0.55), 0.45)
			"sign_green":
				m = _flat(Color(0.03, 0.36, 0.2), 0.45)
			_:
				m = _flat(Color(0.5, 0.5, 0.5), 0.8)
	_cache[id] = m
	return m


## Street ground that can be wet after rain (wet_ground.gdshader, driven by
## the `city_wetness` global). Same Poly Haven set / scale / tint as the dry
## triplanar materials.
static func wet_ground(id: String, puddles := 1.0, darkening := 0.5) -> ShaderMaterial:
	var key := "wet_" + id
	if _cache.has(key):
		return _cache[key]
	var g: Array = GROUND[id]
	var base := PH + "%s/%s_" % [g[0], g[0]]
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/materials/shaders/wet_ground.gdshader")
	m.set_shader_parameter("tex_albedo", load(base + "diff_1k.jpg"))
	m.set_shader_parameter("tex_normal", load(base + "nor_gl_1k.jpg"))
	m.set_shader_parameter("tex_arm", load(base + "arm_1k.jpg"))
	m.set_shader_parameter("tint", g[2])
	m.set_shader_parameter("uv_scale", g[1])
	m.set_shader_parameter("puddle_amount", puddles)
	m.set_shader_parameter("darkening", darkening)
	_cache[key] = m
	return m


static func _flat(c: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = roughness
	m.metallic = metallic
	return m


static func _triplanar(set_id: String, scale: float, tint: Color) -> StandardMaterial3D:
	var base := PH + "%s/%s_" % [set_id, set_id]
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(base + "diff_1k.jpg")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(base + "nor_gl_1k.jpg")
	var arm: Texture2D = load(base + "arm_1k.jpg")
	m.ao_enabled = true
	m.ao_texture = arm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness_texture = arm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m
