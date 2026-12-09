class_name BuildingPalette
extends RefCounted
## Colour variants of the kit's facade pieces. A palette multiplies the
## albedo of named kit materials (MI_Trim = cream stone, MI_RedBrick,
## MI_Trim_MetalConcrete = tower cladding, MI_Trim_Green = storefront paint,
## MI_Glass). Tinted meshes are cached per (piece, palette) so every building
## with the same palette shares meshes and still batches into one MultiMesh.

const PALETTES := {
	"sandstone": {"MI_Trim": Color(1.0, 0.9, 0.76), "MI_Trim_Green": Color(0.55, 0.3, 0.22)},
	"grey_stone": {"MI_Trim": Color(0.8, 0.82, 0.84), "MI_RedBrick": Color(0.7, 0.62, 0.6), "MI_Trim_Green": Color(0.3, 0.32, 0.36)},
	"terracotta": {"MI_Trim": Color(1.0, 0.74, 0.6), "MI_RedBrick": Color(1.05, 0.82, 0.7), "MI_Trim_Green": Color(0.25, 0.3, 0.5)},
	"white_plaster": {"MI_Trim": Color(1.12, 1.12, 1.1), "MI_RedBrick": Color(0.95, 0.9, 0.9), "MI_Trim_Green": Color(0.12, 0.12, 0.13)},
	"dark_glass": {"MI_Trim_MetalConcrete": Color(0.5, 0.53, 0.58), "MI_Glass": Color(0.6, 0.75, 0.85)},
	"bronze_glass": {"MI_Trim_MetalConcrete": Color(0.78, 0.62, 0.46), "MI_Glass": Color(0.95, 0.75, 0.5)},
	"pale_glass": {"MI_Trim_MetalConcrete": Color(1.1, 1.1, 1.1), "MI_Glass": Color(0.8, 1.0, 1.05)},
}

## Which palettes suit which style (picked per building).
const FOR_STYLE := {
	"brick_classic": ["", "grey_stone", "terracotta", "white_plaster"],
	"brick_pale": ["", "sandstone", "grey_stone"],
	"trim_classic": ["", "sandstone", "grey_stone", "white_plaster", "terracotta"],
	"glass_tower": ["", "dark_glass", "bronze_glass", "pale_glass"],
	"residential": ["", "terracotta", "white_plaster", "sandstone"],
}

static var _pieces: Dictionary = {}
static var _materials: Dictionary = {}


static func pick(style_id: String, rng: RandomNumberGenerator) -> String:
	var options: Array = FOR_STYLE.get(style_id, [""])
	return options[rng.randi() % options.size()]


## Kit piece re-tinted with `palette_id` ("" = original colours).
static func piece(piece_name: String, palette_id := "") -> KitLibrary.Piece:
	var base := KitLibrary.city(piece_name)
	if base == null or palette_id == "" or not PALETTES.has(palette_id):
		return base
	var key := piece_name + "|" + palette_id
	if _pieces.has(key):
		return _pieces[key]
	var tints: Dictionary = PALETTES[palette_id]
	var out := KitLibrary.Piece.new()
	out.name = base.name
	out.aabb = base.aabb
	for part: Array in base.parts:
		var mesh: Mesh = part[0]
		var result: Mesh = mesh
		var needs := false
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s)
			if m != null and tints.has(m.resource_name):
				needs = true
		if needs and mesh is ArrayMesh:
			result = mesh.duplicate()
			for s in result.get_surface_count():
				var m := result.surface_get_material(s)
				if m != null and tints.has(m.resource_name):
					(result as ArrayMesh).surface_set_material(s, _tinted(m, tints[m.resource_name], palette_id))
		out.parts.append([result, part[1]])
	_pieces[key] = out
	return out


static func _tinted(m: Material, tint: Color, palette_id: String) -> Material:
	var key := "%d|%s" % [m.get_instance_id(), palette_id]
	if _materials.has(key):
		return _materials[key]
	var t: Material = m
	if m is BaseMaterial3D:
		var b := (m as BaseMaterial3D).duplicate() as BaseMaterial3D
		var c := b.albedo_color
		b.albedo_color = Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, c.a)
		t = b
	_materials[key] = t
	return t
