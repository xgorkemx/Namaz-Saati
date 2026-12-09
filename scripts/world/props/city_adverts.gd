class_name CityAdverts
extends RefCounted
## Poster art for billboards, rendered once from UI nodes into a texture
## (SubViewport, UPDATE_ONCE). Fictional Port Solano brands only — no real
## trademarks. One material per design, shared by every billboard using it.

const DESIGNS := [
	{"brand": "SOLANO COLA", "line": "Serin kal.", "a": Color(0.75, 0.05, 0.08), "b": Color(0.35, 0.0, 0.02), "fg": Color(1, 0.96, 0.9)},
	{"brand": "VISTA MOBİL", "line": "Şehir hep yanında", "a": Color(0.05, 0.35, 0.75), "b": Color(0.02, 0.08, 0.3), "fg": Color(0.95, 0.98, 1)},
	{"brand": "PORT SOLANO BANK", "line": "Geleceğe yatırım", "a": Color(0.05, 0.4, 0.28), "b": Color(0.0, 0.12, 0.1), "fg": Color(0.95, 0.88, 0.55)},
	{"brand": "NOVA RADYO 98.4", "line": "Gece boyu müzik", "a": Color(0.55, 0.1, 0.6), "b": Color(0.1, 0.02, 0.2), "fg": Color(1, 0.85, 0.3)},
	{"brand": "KORU OTEL", "line": "Sahile 5 dakika", "a": Color(0.9, 0.55, 0.2), "b": Color(0.45, 0.15, 0.05), "fg": Color(1, 1, 1)},
]

static var _materials: Dictionary = {}


## Material for design `seed % DESIGNS.size()`. `host` must be in the scene
## tree (the SubViewport renders while it is attached).
static func material(host: Node, seed: int) -> Material:
	var i := absi(seed) % DESIGNS.size()
	if _materials.has(i) and is_instance_valid((_materials[i] as ShaderMaterial).get_meta("viewport", null)):
		return _materials[i]
	var d: Dictionary = DESIGNS[i]
	var vp := SubViewport.new()
	vp.name = "Advert_%d" % i
	vp.size = Vector2i(1024, 512)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.transparent_bg = false
	var bg := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, d["a"])
	grad.set_color(1, d["b"])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 1)
	gt.width = 256
	gt.height = 128
	bg.texture = gt
	bg.size = Vector2(1024, 512)
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	vp.add_child(bg)
	var brand := Label.new()
	brand.text = d["brand"]
	brand.add_theme_font_size_override("font_size", 112 if String(d["brand"]).length() < 12 else 78)
	brand.add_theme_color_override("font_color", d["fg"])
	brand.add_theme_constant_override("outline_size", 6)
	brand.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.35))
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	brand.position = Vector2(0, 150)
	brand.size = Vector2(1024, 160)
	vp.add_child(brand)
	var line := Label.new()
	line.text = d["line"]
	line.add_theme_font_size_override("font_size", 52)
	line.add_theme_color_override("font_color", (d["fg"] as Color).darkened(0.08))
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.position = Vector2(0, 330)
	line.size = Vector2(1024, 80)
	vp.add_child(line)
	host.add_child(vp)
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/materials/shaders/advert_panel.gdshader")
	m.set_shader_parameter("poster", vp.get_texture())
	m.set_meta("viewport", vp)
	_materials[i] = m
	return m
