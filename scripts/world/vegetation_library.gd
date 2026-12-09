class_name VegetationLibrary
extends RefCounted
## Game-ready vegetation (Quaternius Stylized Nature MegaKit, CC0): trees
## ~3-6k triangles with alpha-tested leaf cards. (The Poly Haven trees are
## 1-5 million triangles each — film assets, not usable in a city.)
##
## Leaf materials are tuned once: alpha scissor, two-sided, slightly
## desaturated so they sit with the PBR city materials.

const DIR := "res://assets/vegetation/quaternius_nature/"
const STREET_TREES := ["CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_5"]
const PARK_TREES := ["CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_4", "CommonTree_5"]
const BUSHES := ["Bush_Common", "Bush_Common", "Bush_Common", "Bush_Common_Flowers"]
const GROUND_COVER := ["Grass_Common_Short", "Grass_Common_Tall", "Flower_3_Group", "Flower_4_Group", "Plant_1", "Fern_1"]

static var _tuned: Dictionary = {}


static func piece(name: String) -> KitLibrary.Piece:
	var p := KitLibrary.get_piece(DIR + name + ".gltf")
	if p != null and not _tuned.has(name):
		_tuned[name] = true
		for part: Array in p.parts:
			var mesh: Mesh = part[0]
			for s in mesh.get_surface_count():
				var m := mesh.surface_get_material(s) as BaseMaterial3D
				if m == null:
					continue
				m.vertex_color_use_as_albedo = false
				m.roughness = 0.85
				if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or "Leav" in m.resource_name or "Grass" in m.resource_name or "Flower" in m.resource_name:
					m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					m.alpha_scissor_threshold = 0.35
					m.cull_mode = BaseMaterial3D.CULL_DISABLED
					m.albedo_color = Color(0.86, 0.9, 0.84)
					m.backlight_enabled = true
					m.backlight = Color(0.18, 0.22, 0.12)
	return p


static func random(list: Array, rng: RandomNumberGenerator) -> KitLibrary.Piece:
	return piece(list[rng.randi() % list.size()])


## Random yaw + uniform scale transform.
static func xform(pos: Vector3, rng: RandomNumberGenerator, scale_min: float, scale_max: float) -> Transform3D:
	var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(scale_min, scale_max))
	return Transform3D(b, pos)
