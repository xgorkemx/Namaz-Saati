class_name ProcPieces
extends RefCounted
## Small code-built street objects (traffic signals, sign posts, road paint,
## tree pits, fountains, awnings...) packaged as KitLibrary.Piece, so they go
## through the same MeshBatcher (one MultiMesh per mesh per chunk) as the kit
## pieces. Every mesh/material is cached and shared between all instances.
##
## These are simple but real models built from primitives with PBR materials
## (MaterialLibrary) — used where no free game-ready asset exists (the free
## city kit has no traffic signals or sign posts).

static var _cache: Dictionary = {}


## Part helpers ---------------------------------------------------------------

static func _box(size: Vector3, material_id: String) -> Mesh:
	var key := "box|%s|%s" % [size, material_id]
	if not _cache.has(key):
		var m := BoxMesh.new()
		m.size = size
		m.material = MaterialLibrary.get_material(material_id)
		_cache[key] = m
	return _cache[key]


static func _cyl(radius_top: float, radius_bottom: float, height: float, material_id: String, segments := 12) -> Mesh:
	var key := "cyl|%s|%s|%s|%s|%d" % [radius_top, radius_bottom, height, material_id, segments]
	if not _cache.has(key):
		var m := CylinderMesh.new()
		m.top_radius = radius_top
		m.bottom_radius = radius_bottom
		m.height = height
		m.radial_segments = segments
		m.rings = 1
		m.material = MaterialLibrary.get_material(material_id)
		_cache[key] = m
	return _cache[key]


static func _quad(size: Vector2, material_id: String) -> Mesh:
	var key := "quad|%s|%s" % [size, material_id]
	if not _cache.has(key):
		var m := PlaneMesh.new()
		m.size = size
		m.material = MaterialLibrary.get_material(material_id)
		_cache[key] = m
	return _cache[key]


static func _piece(name: String, parts: Array) -> KitLibrary.Piece:
	var p := KitLibrary.Piece.new()
	p.name = name
	p.parts = parts
	var first := true
	for part: Array in parts:
		var a: AABB = (part[1] as Transform3D) * (part[0] as Mesh).get_aabb()
		p.aabb = a if first else p.aabb.merge(a)
		first = false
	return p


static func _at(x: float, y: float, z: float, basis := Basis.IDENTITY) -> Transform3D:
	return Transform3D(basis, Vector3(x, y, z))


## Traffic signal -------------------------------------------------------------

## Lens material: lamp 0 = red, 1 = amber, 2 = green; phase 0 = east-west
## approaches, 1 = north-south (offset by half a cycle). Driven entirely by the
## shader clock, so hundreds of signals cost no script time.
static func signal_lens_material(lamp: int, phase: int) -> ShaderMaterial:
	var key := "lens|%d|%d" % [lamp, phase]
	if not _cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = load("res://assets/materials/shaders/traffic_signal_lens.gdshader")
		m.set_shader_parameter("lamp", lamp)
		m.set_shader_parameter("phase_offset", 0.0 if phase == 0 else 0.5)
		_cache[key] = m
	return _cache[key]


static func _lens(lamp: int, phase: int) -> Mesh:
	var key := "lensmesh|%d|%d" % [lamp, phase]
	if not _cache.has(key):
		var m := CylinderMesh.new()
		m.top_radius = 0.105
		m.bottom_radius = 0.105
		m.height = 0.04
		m.radial_segments = 14
		m.rings = 1
		m.material = signal_lens_material(lamp, phase)
		_cache[key] = m
	return _cache[key]


## Three-aspect signal head; local +Z = the side drivers see.
static func _signal_head_parts(origin: Vector3, basis: Basis, phase: int) -> Array:
	var out: Array = []
	var lens_basis := basis * Basis(Vector3.RIGHT, PI * 0.5)
	out.append([_box(Vector3(0.36, 1.02, 0.26), "plastic_black"), Transform3D(basis, origin)])
	out.append([_box(Vector3(0.62, 1.28, 0.025), "plastic_black"), Transform3D(basis, origin + basis.z * -0.14)])
	for i in 3:
		var y := 0.31 - i * 0.31
		var p := origin + basis * Vector3(0, y, 0.135)
		out.append([_lens(i, phase), Transform3D(lens_basis, p)])
		# Visor above each lens.
		out.append([_box(Vector3(0.3, 0.025, 0.18), "plastic_black"), Transform3D(basis, origin + basis * Vector3(0, y + 0.13, 0.2))])
	return out


## Mast-arm traffic signal standing at the far-right corner of an approach.
## Local frame: pole at origin, arm along local -X over the road, heads face +Z
## (towards approaching traffic). `arm_length` ~ distance to the centre line.
static func traffic_signal(phase: int, arm_length := 7.0) -> KitLibrary.Piece:
	var key := "signal|%d|%s" % [phase, arm_length]
	if _cache.has(key):
		return _cache[key]
	var parts: Array = []
	parts.append([_cyl(0.1, 0.13, 6.2, "metal_dark"), _at(0, 3.1, 0)])
	parts.append([_cyl(0.22, 0.24, 0.5, "metal_dark"), _at(0, 0.25, 0)]) # base
	var arm_basis := Basis(Vector3.FORWARD, PI * 0.5) # cylinder axis -> X
	parts.append([_cyl(0.065, 0.09, arm_length, "metal_dark", 8), _at(-arm_length * 0.5, 5.9, 0, arm_basis)])
	# Two heads over the travel lanes + one near-side head on the pole.
	for x: float in [-arm_length + 1.6, -arm_length * 0.5 + 0.4]:
		parts.append_array(_signal_head_parts(Vector3(x, 5.2, 0.05), Basis.IDENTITY, phase))
	parts.append_array(_signal_head_parts(Vector3(0, 3.0, 0.32), Basis.IDENTITY, phase))
	# Push button box for pedestrians.
	parts.append([_box(Vector3(0.14, 0.22, 0.1), "paint_yellow"), _at(0, 1.1, 0.14)])
	var p := _piece("TrafficSignal", parts)
	_cache[key] = p
	return p


## Street-name sign on its own post: two crossed blades at 3 m.
static func street_name_sign(color_id := "sign_green") -> KitLibrary.Piece:
	var key := "namesign|" + color_id
	if _cache.has(key):
		return _cache[key]
	var parts: Array = []
	parts.append([_cyl(0.04, 0.04, 3.3, "metal_galvanized", 8), _at(0, 1.65, 0)])
	parts.append([_box(Vector3(1.1, 0.22, 0.02), color_id), _at(0.4, 3.15, 0)])
	parts.append([_box(Vector3(0.02, 0.22, 1.1), color_id), _at(0, 2.9, 0.4)])
	var p := _piece("StreetNameSign", parts)
	_cache[key] = p
	return p


## Road paint -----------------------------------------------------------------

## Flat white paint stripe lying on the asphalt (y = road surface + 2 cm).
## Local X = across the road.
static func paint_bar(length: float, width: float, material_id := "paint_white") -> KitLibrary.Piece:
	var key := "bar|%s|%s|%s" % [length, width, material_id]
	if _cache.has(key):
		return _cache[key]
	var p := _piece("PaintBar", [[_quad(Vector2(length, width), material_id), _at(0, 0.0, 0)]])
	_cache[key] = p
	return p


## Parking bay outline (two side lines + back line), local Z = bay depth.
static func parking_bay(width: float, depth: float) -> KitLibrary.Piece:
	var key := "bay|%s|%s" % [width, depth]
	if _cache.has(key):
		return _cache[key]
	var line := 0.12
	var parts: Array = [
		[_quad(Vector2(line, depth), "paint_white"), _at(-width * 0.5, 0, 0)],
		[_quad(Vector2(line, depth), "paint_white"), _at(width * 0.5, 0, 0)],
	]
	var p := _piece("ParkingBay", parts)
	_cache[key] = p
	return p


## Vegetation helpers ---------------------------------------------------------

## Square tree pit: steel grate frame with gravel infill, flush with sidewalk.
static func tree_pit(size := 1.4) -> KitLibrary.Piece:
	var key := "pit|%s" % size
	if _cache.has(key):
		return _cache[key]
	var b := 0.07
	var parts: Array = [
		[_quad(Vector2(size, size), "gravel"), _at(0, 0.006, 0)],
		[_box(Vector3(size, 0.03, b), "metal_dark"), _at(0, 0.0, size * 0.5)],
		[_box(Vector3(size, 0.03, b), "metal_dark"), _at(0, 0.0, -size * 0.5)],
		[_box(Vector3(b, 0.03, size), "metal_dark"), _at(size * 0.5, 0.0, 0)],
		[_box(Vector3(b, 0.03, size), "metal_dark"), _at(-size * 0.5, 0.0, 0)],
	]
	var p := _piece("TreePit", parts)
	_cache[key] = p
	return p


## Round fountain: cast-stone basin, water surface and a central column.
static func fountain(radius := 4.0) -> KitLibrary.Piece:
	var key := "fountain|%s" % radius
	if _cache.has(key):
		return _cache[key]
	var parts: Array = [
		[_cyl(radius, radius + 0.15, 0.55, "concrete_cast", 32), _at(0, 0.275, 0)],
		[_cyl(radius - 0.35, radius - 0.35, 0.02, "water", 32), _at(0, 0.5, 0)],
		[_cyl(0.55, 0.75, 1.4, "concrete_cast", 16), _at(0, 1.2, 0)],
		[_cyl(1.3, 1.1, 0.25, "concrete_cast", 20), _at(0, 1.95, 0)],
		[_cyl(1.1, 1.1, 0.02, "water", 20), _at(0, 2.07, 0)],
		[_cyl(0.18, 0.25, 0.9, "concrete_cast", 10), _at(0, 2.5, 0)],
	]
	var p := _piece("Fountain", parts)
	_cache[key] = p
	return p


## Shop awning (sloped canvas), local +Z = street side, width along X.
static func awning(width: float, color: Color) -> KitLibrary.Piece:
	var key := "awning|%s|%s" % [width, color]
	if _cache.has(key):
		return _cache[key]
	var mat_id := "awning_%s" % color.to_html(false)
	if not MaterialLibrary._cache.has(mat_id):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.9
		MaterialLibrary._cache[mat_id] = m
	var depth := 1.3
	var slope := Basis(Vector3.RIGHT, deg_to_rad(22.0))
	var parts: Array = [
		[_box(Vector3(width, 0.04, depth), mat_id), Transform3D(slope, Vector3(0, 2.85, depth * 0.5))],
		[_box(Vector3(width, 0.28, 0.03), mat_id), _at(0, 2.48, depth * 0.93)],
	]
	var p := _piece("Awning", parts)
	_cache[key] = p
	return p


## Rooftop water tank on a steel stand (classic city skyline detail).
static func water_tank() -> KitLibrary.Piece:
	if _cache.has("water_tank"):
		return _cache["water_tank"]
	var parts: Array = []
	for sx: float in [-0.9, 0.9]:
		for sz: float in [-0.9, 0.9]:
			parts.append([_cyl(0.07, 0.07, 2.0, "metal_dark", 6), _at(sx, 1.0, sz)])
	parts.append([_cyl(1.45, 1.45, 3.0, "wood_bench", 16), _at(0, 3.5, 0)])
	parts.append([_cyl(0.05, 1.55, 0.8, "metal_dark", 16), _at(0, 5.4, 0)])
	var p := _piece("WaterTank", parts)
	_cache["water_tank"] = p
	return p


## Concrete balcony slab with a metal railing, local +Z = outward.
static func balcony(width: float) -> KitLibrary.Piece:
	var key := "balcony|%s" % width
	if _cache.has(key):
		return _cache[key]
	var depth := 1.1
	var parts: Array = [
		[_box(Vector3(width, 0.16, depth), "concrete_cast"), _at(0, 0.0, depth * 0.5)],
		[_box(Vector3(width, 0.05, 0.05), "metal_dark"), _at(0, 1.0, depth - 0.03)],
		[_box(Vector3(0.05, 0.05, depth), "metal_dark"), _at(-width * 0.5 + 0.03, 1.0, depth * 0.5)],
		[_box(Vector3(0.05, 0.05, depth), "metal_dark"), _at(width * 0.5 - 0.03, 1.0, depth * 0.5)],
	]
	var n := int(width / 0.12)
	var bar := _box(Vector3(0.02, 0.92, 0.02), "metal_dark")
	for i in n + 1:
		parts.append([bar, _at(-width * 0.5 + 0.03 + i * (width - 0.06) / n, 0.54, depth - 0.03)])
	var p := _piece("Balcony", parts)
	_cache[key] = p
	return p


## Roadside billboard on a steel post; the panel uses an emissive-at-night
## advert material. Local +Z = viewing side.
static func billboard(material: Material) -> KitLibrary.Piece:
	var key := "billboard|%d" % material.get_instance_id()
	if _cache.has(key):
		return _cache[key]
	var panel := QuadMesh.new()
	panel.size = Vector2(6.0, 3.0)
	panel.material = material
	var parts: Array = [
		[_cyl(0.18, 0.22, 7.0, "metal_galvanized", 10), _at(0, 3.5, -0.3)],
		[_box(Vector3(6.3, 3.3, 0.25), "metal_dark"), _at(0, 8.5, -0.15)],
		[panel, _at(0, 8.5, 0.0)],
		[_box(Vector3(6.3, 0.08, 0.9), "metal_galvanized"), _at(0, 6.8, 0.35)], # catwalk
	]
	var p := _piece("Billboard", parts)
	_cache[key] = p
	return p


## Plain box piece (penthouses, rooftop plant rooms...).
static func box_piece(size: Vector3, material_id: String) -> KitLibrary.Piece:
	var key := "boxp|%s|%s" % [size, material_id]
	if not _cache.has(key):
		_cache[key] = _piece("Box", [[_box(size, material_id), Transform3D.IDENTITY]])
	return _cache[key]


## Rooftop antenna mast with a red aircraft warning light at the top.
static func mast(height: float) -> KitLibrary.Piece:
	var key := "mast|%s" % height
	if _cache.has(key):
		return _cache[key]
	if not MaterialLibrary._cache.has("warning_red"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.8, 0.05, 0.03)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.05, 0.02)
		m.emission_energy_multiplier = 3.0
		MaterialLibrary._cache["warning_red"] = m
	var light := SphereMesh.new()
	light.radius = 0.18
	light.height = 0.36
	light.radial_segments = 8
	light.rings = 4
	light.material = MaterialLibrary._cache["warning_red"]
	var p := _piece("Mast", [
		[_cyl(0.06, 0.14, height, "metal_galvanized", 6), _at(0, height * 0.5, 0)],
		[light, _at(0, height + 0.1, 0)],
	])
	_cache[key] = p
	return p
