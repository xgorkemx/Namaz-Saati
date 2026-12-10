extends RegionRoot
## Real-city region built from an OpenStreetMap data package
## (tools/osm/osm_to_region.py → data/regions/<id>.json).
##
## The converter does the GIS work offline (projection, coastline, road
## buffering, terrain from the Copernicus DEM, triangulation); this script
## turns the package into meshes:
##   terrain-following ground layers (asphalt / pavement / pedestrian / park),
##   kerbs, quay walls, the sea → footprint-extruded buildings on the slope
##   with a procedural facade shader, clay hip roofs or parapets with roof
##   tanks, cumbas (bay windows) and balconies on street-facing walls → OSM 3D
##   building parts (domes, minarets) or generated mosque domes / minarets,
##   Galata Tower roof → bridges → trees, lamps, wall lights → map boundary
##   (shared edges with enabled neighbour regions stay open) → batching →
##   night lighting.
## Geometry is grouped into CHUNK-sized tiles (one mesh + one concave
## collider per tile and layer).
##
## Map data © OpenStreetMap contributors (ODbL). Terrain: Copernicus GLO-30 DEM.

const CHUNK := 200.0
const FACADE_SHADER := preload("res://assets/materials/shaders/osm_facade.gdshader")
const ROOF_SHADER := preload("res://assets/materials/shaders/roof_tiles.gdshader")
const RAILING_SHADER := preload("res://assets/materials/shaders/balcony_railing.gdshader")
const SEA_Y := 0.0
const FLOOR_H := 3.25
const KIND_IDS := {"building": 0, "commercial": 1, "utility": 2, "mosque": 3, "church": 4, "galata_tower": 5, "minaret": 4}
const DETAIL_RANGE := 320.0

## Istanbul plaster palette: cream, ochre, salmon, faded pink, pale yellow,
## stone grey, white, sage, terracotta, blue-grey.
const PALETTE := [
	Color(0.86, 0.8, 0.68), Color(0.82, 0.66, 0.44), Color(0.84, 0.6, 0.5), Color(0.82, 0.68, 0.64),
	Color(0.9, 0.82, 0.58), Color(0.7, 0.69, 0.66), Color(0.9, 0.88, 0.84), Color(0.66, 0.7, 0.6),
	Color(0.72, 0.46, 0.36), Color(0.6, 0.64, 0.68), Color(0.78, 0.74, 0.7), Color(0.88, 0.76, 0.6),
]
const STONE := Color(0.8, 0.76, 0.68)
const LEAD := Color(0.45, 0.48, 0.5)


## Per-tile mesh accumulator.
class Surf:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var colors := PackedColorArray()
	var custom := PackedFloat32Array()

	func tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		verts.append(a)
		verts.append(b)
		verts.append(c)
		normals.append(n)
		normals.append(n)
		normals.append(n)

	## Triangle with the winding fixed so its front faces along `n`
	## (Godot: clockwise seen from the front).
	func tri_facing(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> bool:
		if (c - a).cross(b - a).dot(n) < 0.0:
			tri(a, c, b, n)
			return true
		tri(a, b, c, n)
		return false

	func to_mesh(mat: Material, flags_uv := false, facade := false) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		var flags := 0
		if not colors.is_empty():
			arrays[Mesh.ARRAY_COLOR] = colors
		if flags_uv or facade:
			arrays[Mesh.ARRAY_TEX_UV] = uv
		if facade:
			arrays[Mesh.ARRAY_TEX_UV2] = uv2
			arrays[Mesh.ARRAY_CUSTOM0] = custom
			flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		m.surface_set_material(0, mat)
		return m


## Facade attributes shared by every wall quad of one building.
class Facade:
	var base := 0.0
	var height := 0.0 # facade height above base (eave / parapet top)
	var kind := 0
	var shop := 0.0
	var seed := 0.0
	var tint := Color.WHITE


var ctx: RegionBuildContext
var stats := {}
var kerb := 0.12
var _collision_faces: Dictionary = {} # Vector2i -> Surf (verts = faces)
var _rng := RandomNumberGenerator.new()
var _tiles: Dictionary = {} # "layer" -> {Vector2i: Surf}
var _building_base: Dictionary = {} # building index -> base height
# Terrain grid (output coords).
var _th := PackedFloat32Array()
var _tx0 := 0.0
var _tz0 := 0.0
var _ts := 10.0
var _tnx := 0
var _tnz := 0


func _build() -> void:
	ctx = RegionBuildContext.new()
	ctx.region = self
	ctx.data = data
	_rng.seed = 7741
	ctx.rng = _rng
	if definition == null:
		definition = WorldManager.get_region(data.get("id", ""))
	ctx.definition = definition
	ctx.ground_root = _child("Ground")
	ctx.buildings_root = _child("Buildings")
	ctx.props_root = _child("Props")
	ctx.vegetation_root = _child("Vegetation")
	ctx.lights_root = _child("Lights")
	ctx.collision = StaticCollisionBuilder.new(self, "WorldCollision")
	ctx.prop_batch = MeshBatcher.new()
	ctx.vegetation_batch = MeshBatcher.new()
	kerb = float(data.get("kerb", 0.12))
	_load_terrain()

	var t := Time.get_ticks_usec()
	_build_ground()
	stats["ground_ms"] = _lap(t)
	t = Time.get_ticks_usec()
	_build_water()
	_build_bridges()
	_build_buildings()
	_build_parts()
	_flush_tiles()
	stats["buildings_ms"] = _lap(t)
	t = Time.get_ticks_usec()
	_build_trees()
	_build_lamps()
	_flush_collision()

	var b: Dictionary = data.get("bounds", {"min": [-500, -500], "max": [500, 500]})
	var rect := Rect2(Vector2(b["min"][0], b["min"][1]), Vector2(b["max"][0] - b["min"][0], b["max"][1] - b["min"][1]))
	if definition:
		rect = definition.bounds
	BoundaryBuilder.build(self, rect, 320.0, 2.0, BoundaryBuilder.open_edges_for(definition))

	ctx.prop_batch.build(ctx.props_root, {"props_lamps": 280.0})
	ctx.vegetation_batch.build(ctx.vegetation_root, {"veg_": 320.0})
	CityLightingBuilder.new().build(ctx)
	stats["props_ms"] = _lap(t)
	stats["collision_shapes"] = ctx.collision.shape_count
	stats["light_points"] = ctx.light_points.size()
	stats.merge(ctx.stats)


# --- Terrain ----------------------------------------------------------------------

func _load_terrain() -> void:
	var tr: Variant = data.get("terrain")
	if typeof(tr) != TYPE_DICTIONARY:
		return
	_tx0 = tr["x0"]
	_tz0 = tr["z0"]
	_ts = tr["step"]
	_tnx = int(tr["nx"])
	_tnz = int(tr["nz"])
	_th = PackedFloat32Array(tr["h"])


## Ground height (street level) at a world XZ position.
func height_at(x: float, z: float) -> float:
	if _th.is_empty():
		return 0.0
	var fx := clampf((x - _tx0) / _ts, 0.0, _tnx - 1.001)
	var fz := clampf((z - _tz0) / _ts, 0.0, _tnz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var k := j * _tnx + i
	return lerpf(lerpf(_th[k], _th[k + 1], tx), lerpf(_th[k + _tnx], _th[k + _tnx + 1], tx), tz)


func _h2(p: Vector2) -> float:
	return height_at(p.x, p.y)


# --- Ground -------------------------------------------------------------------------

func _build_ground() -> void:
	var pedestrian := MaterialLibrary._triplanar("concrete_pavers", 0.55, Color(0.9, 0.84, 0.76))
	var layers := [
		["asphalt", 0.0, MaterialLibrary.get_material("asphalt")],
		["pavement", kerb, MaterialLibrary.get_material("concrete_plaza")],
		["pedestrian", kerb + 0.006, pedestrian],
		["park", kerb + 0.012, MaterialLibrary.get_material("grass")],
	]
	var ground: Dictionary = data.get("ground", {})
	var tris := 0
	for layer: Array in layers:
		var src: Dictionary = ground.get(layer[0], {})
		var tiles := _triangulated_to_tiles(src, layer[1])
		for key: Vector2i in tiles:
			_add_mesh(ctx.ground_root, "%s_%d_%d" % [layer[0], key.x, key.y], (tiles[key] as Surf).to_mesh(layer[2]), false)
			tris += (tiles[key] as Surf).verts.size() / 3
	stats["ground_tris"] = tris

	# Kerb faces along every asphalt ring (pavement edge, 12 cm step), split
	# every few metres so they follow the slope.
	var kerb_mat := MaterialLibrary._triplanar("concrete_pavers", 1.2, Color(0.78, 0.77, 0.74)).duplicate() as StandardMaterial3D
	kerb_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var tiles := {}
	var faces := 0
	for ring: Array in data.get("curbs", []):
		var n := ring.size() / 2
		for i in n:
			var j := (i + 1) % n
			var a := Vector2(ring[i * 2], ring[i * 2 + 1])
			var c := Vector2(ring[j * 2], ring[j * 2 + 1])
			var len := a.distance_to(c)
			if len < 0.02:
				continue
			var d := (c - a) / len
			var nrm := Vector3(d.y, 0, -d.x)
			var steps := maxi(1, ceili(len / 6.0))
			for s in steps:
				var p0 := a.lerp(c, float(s) / steps)
				var p1 := a.lerp(c, float(s + 1) / steps)
				var h0 := _h2(p0)
				var h1 := _h2(p1)
				var key := _tile((p0 + p1) * 0.5)
				var sf: Surf = tiles.get(key)
				if sf == null:
					sf = Surf.new()
					tiles[key] = sf
				var a0 := Vector3(p0.x, h0 - 0.05, p0.y)
				var c0 := Vector3(p1.x, h1 - 0.05, p1.y)
				var c1 := Vector3(p1.x, h1 + kerb, p1.y)
				var a1 := Vector3(p0.x, h0 + kerb, p0.y)
				sf.tri(a0, c0, c1, nrm)
				sf.tri(a0, c1, a1, nrm)
				_collide(key, PackedVector3Array([a0, c0, c1, a0, c1, a1]))
				faces += 1
	for key: Vector2i in tiles:
		_add_mesh(ctx.ground_root, "kerb_%d_%d" % [key.x, key.y], (tiles[key] as Surf).to_mesh(kerb_mat), false, 380.0)
	stats["kerb_faces"] = faces


## Pre-triangulated layer {v: [x, z, ...], i: [...]} → upward-facing
## terrain-following triangles grouped per tile (also fed to the collider).
func _triangulated_to_tiles(src: Dictionary, y: float) -> Dictionary:
	var v: Array = src.get("v", [])
	var idx: Array = src.get("i", [])
	var tiles := {}
	var pts := PackedVector3Array()
	pts.resize(v.size() / 2)
	for k in pts.size():
		var x: float = v[k * 2]
		var z: float = v[k * 2 + 1]
		pts[k] = Vector3(x, height_at(x, z) + y, z)
	for t in range(0, idx.size() - 2, 3):
		var a := pts[idx[t]]
		var b := pts[idx[t + 1]]
		var c := pts[idx[t + 2]]
		if (c.z - a.z) * (b.x - a.x) - (c.x - a.x) * (b.z - a.z) < 0.0:
			var tmp := b
			b = c
			c = tmp
		var n := (c - a).cross(b - a)
		n = n.normalized() if n.length_squared() > 1e-12 else Vector3.UP
		var key := _tile(Vector2((a.x + b.x + c.x) / 3.0, (a.z + b.z + c.z) / 3.0))
		var s: Surf = tiles.get(key)
		if s == null:
			s = Surf.new()
			tiles[key] = s
		s.tri(a, b, c, n)
		_collide(key, PackedVector3Array([a, b, c]))
	return tiles


# --- Sea, quay, bridges ---------------------------------------------------------

func _build_water() -> void:
	# The generic grass horizon plane would cover the sea around the district.
	for n in get_tree().get_nodes_in_group("horizon_backdrop"):
		(n as Node3D).visible = false
	if not get_tree().get_nodes_in_group("osm_sea").is_empty():
		_build_quay()
		return
	# One large water plane shared by every OSM region (the Golden Horn /
	# Bosphorus continue past the map frame) and a dark sea bed.
	var water := MeshInstance3D.new()
	water.name = "Sea"
	water.add_to_group("osm_sea")
	var plane := PlaneMesh.new()
	plane.size = Vector2(60000, 60000)
	plane.material = _water_material()
	water.mesh = plane
	water.position = Vector3(0, SEA_Y, 0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ctx.ground_root.add_child(water)
	var bed := MeshInstance3D.new()
	bed.name = "SeaBed"
	var bed_plane := PlaneMesh.new()
	bed_plane.size = Vector2(9000, 9000)
	var bed_mat := StandardMaterial3D.new()
	bed_mat.albedo_color = Color(0.03, 0.06, 0.07)
	bed_mat.roughness = 1.0
	bed_plane.material = bed_mat
	bed.mesh = bed_plane
	bed.position = Vector3(0, SEA_Y - 6.0, 0)
	bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ctx.ground_root.add_child(bed)
	ctx.collision.add_box(Vector3(0, SEA_Y - 6.5, 0), Vector3(4000, 1, 4000))
	_build_quay()


## Quay walls (stone face from below the water up to the pavement) with an
## invisible railing so people and cars stay on land.
func _build_quay() -> void:
	var stone := MaterialLibrary._triplanar("concrete_pavers", 0.7, Color(0.62, 0.6, 0.56)).duplicate() as StandardMaterial3D
	stone.cull_mode = BaseMaterial3D.CULL_DISABLED
	var s := Surf.new()
	var rail := StaticCollisionBuilder.new(self, "QuayRail", PhysicsLayers.BOUNDARY)
	for line: Array in data.get("quay", []):
		for i in range(0, line.size() / 2 - 1):
			var a := Vector2(line[i * 2], line[i * 2 + 1])
			var c := Vector2(line[i * 2 + 2], line[i * 2 + 3])
			var len := a.distance_to(c)
			if len < 0.05:
				continue
			var d := (c - a) / len
			var nrm := Vector3(d.y, 0, -d.x)
			var steps := maxi(1, ceili(len / 8.0))
			for k in steps:
				var p0 := a.lerp(c, float(k) / steps)
				var p1 := a.lerp(c, float(k + 1) / steps)
				var h0 := _h2(p0) + kerb
				var h1 := _h2(p1) + kerb
				var a0 := Vector3(p0.x, SEA_Y - 3.0, p0.y)
				var c0 := Vector3(p1.x, SEA_Y - 3.0, p1.y)
				var c1 := Vector3(p1.x, h1, p1.y)
				var a1 := Vector3(p0.x, h0, p0.y)
				s.tri(a0, c0, c1, nrm)
				s.tri(a0, c1, a1, nrm)
				var mid := (p0 + p1) * 0.5
				rail.add_box(Vector3(mid.x, (h0 + h1) * 0.5 + 0.6, mid.y), Vector3(len / steps + 0.3, 1.4, 0.3), Basis(Vector3.UP, atan2(-d.y, d.x)))
	if not s.verts.is_empty():
		_add_mesh(ctx.ground_root, "Quay", s.to_mesh(stone), false)


## Bridge decks over the water (Galata Bridge): deck, side faces, parapets
## with collision where no other deck continues sideways, and piers.
func _build_bridges() -> void:
	var bridges: Array = data.get("bridges", [])
	if bridges.is_empty():
		return
	var lines: Array = [] # [PackedVector2Array, width]
	for br: Dictionary in bridges:
		var p: Array = br["p"]
		var pts := PackedVector2Array()
		for i in range(0, p.size() - 1, 2):
			pts.append(Vector2(p[i], p[i + 1]))
		lines.append([pts, float(br["w"]), br["k"]])
	var deck_car := MaterialLibrary.get_material("asphalt")
	var deck_walk := MaterialLibrary._triplanar("concrete_pavers", 0.55, Color(0.86, 0.84, 0.8))
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color = Color(0.56, 0.56, 0.55)
	concrete.roughness = 0.85
	concrete.cull_mode = BaseMaterial3D.CULL_DISABLED
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.12, 0.2, 0.22)
	iron.metallic = 0.6
	iron.roughness = 0.4
	var top_car := Surf.new()
	var top_walk := Surf.new()
	var sides := Surf.new()
	var rails := Surf.new()
	var rail_col := StaticCollisionBuilder.new(self, "BridgeRails", PhysicsLayers.WORLD)
	for li in lines.size():
		var pts: PackedVector2Array = lines[li][0]
		var w: float = lines[li][1]
		var walk: bool = not ["primary", "secondary", "tertiary", "residential", "service", "unclassified", "primary_link"].has(lines[li][2])
		var top := top_walk if walk else top_car
		var dense := PackedVector2Array()
		for i in pts.size() - 1:
			var steps := maxi(1, ceili(pts[i].distance_to(pts[i + 1]) / 4.0))
			for s in steps:
				dense.append(pts[i].lerp(pts[i + 1], float(s) / steps))
		dense.append(pts[pts.size() - 1])
		var travelled := 0.0
		for i in dense.size() - 1:
			var a := dense[i]
			var c := dense[i + 1]
			var d := (c - a).normalized()
			var side := Vector2(-d.y, d.x) * (w * 0.5)
			var ya := maxf(_h2(a), 1.5) + 0.03
			var yc := maxf(_h2(c), 1.5) + 0.03
			var al := Vector3(a.x + side.x, ya, a.y + side.y)
			var ar := Vector3(a.x - side.x, ya, a.y - side.y)
			var cl := Vector3(c.x + side.x, yc, c.y + side.y)
			var cr := Vector3(c.x - side.x, yc, c.y - side.y)
			top.tri_facing(al, ar, cr, Vector3.UP)
			top.tri_facing(al, cr, cl, Vector3.UP)
			var key := _tile(a)
			_collide(key, PackedVector3Array([al, ar, cr, al, cr, cl]))
			for sgn: float in [1.0, -1.0]:
				var e0 := Vector3(a.x + side.x * sgn, ya, a.y + side.y * sgn)
				var e1 := Vector3(c.x + side.x * sgn, yc, c.y + side.y * sgn)
				var down := Vector3(0, -1.1, 0)
				sides.tri(e0, e1, e1 + down, Vector3(side.x * sgn, 0, side.y * sgn).normalized())
				sides.tri(e0, e1 + down, e0 + down, Vector3(side.x * sgn, 0, side.y * sgn).normalized())
				# Parapet only on an outer edge (no other deck right beside it).
				var probe := (a + c) * 0.5 + side.normalized() * sgn * (w * 0.5 + 1.0)
				if _on_other_deck(probe, lines, li):
					continue
				var up := Vector3(0, 1.0, 0)
				rails.tri(e0, e1, e1 + up, Vector3.UP)
				rails.tri(e0, e1 + up, e0 + up, Vector3.UP)
				var mid := (e0 + e1) * 0.5
				rail_col.add_box(mid + Vector3(0, 0.6, 0), Vector3(a.distance_to(c) + 0.2, 1.2, 0.25), Basis(Vector3.UP, atan2(-d.y, d.x)))
			# Piers every ~28 m where the deck is over the water.
			travelled += a.distance_to(c)
			if travelled > 28.0 and _h2(a) <= 1.55:
				travelled = 0.0
				var pier := BoxMesh.new()
				pier.size = Vector3(1.6, ya + 4.0 - 1.2, w * 0.8)
				pier.material = concrete
				var mi := MeshInstance3D.new()
				mi.mesh = pier
				mi.transform = Transform3D(Basis(Vector3.UP, atan2(-d.y, d.x)), Vector3(a.x, (ya - 1.2 - 4.0) * 0.5, a.y))
				ctx.ground_root.add_child(mi)
	_add_mesh(ctx.ground_root, "BridgeDeck", top_car.to_mesh(deck_car), true)
	if not top_walk.verts.is_empty():
		_add_mesh(ctx.ground_root, "BridgeWalk", top_walk.to_mesh(deck_walk), true)
	_add_mesh(ctx.ground_root, "BridgeSides", sides.to_mesh(concrete), true)
	if not rails.verts.is_empty():
		var rail_mat := iron.duplicate() as StandardMaterial3D
		rail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_add_mesh(ctx.ground_root, "BridgeRailings", rails.to_mesh(rail_mat), true)
	stats["bridges"] = lines.size()


func _on_other_deck(p: Vector2, lines: Array, self_index: int) -> bool:
	for li in lines.size():
		if li == self_index:
			continue
		var pts: PackedVector2Array = lines[li][0]
		var w: float = lines[li][1]
		for i in pts.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) <= w * 0.5 + 0.8:
				return true
	return false


func _water_material() -> Material:
	# Opaque: the sea reads by its reflections (sky, sun, SSR of the city),
	# not by seeing the bed. Wave normals scroll in world space.
	var w := ShaderMaterial.new()
	w.shader = load("res://assets/materials/shaders/sea_water.gdshader")
	w.set_shader_parameter("wave_a", _wave_texture(0.018, 7, 3.0))
	w.set_shader_parameter("wave_b", _wave_texture(0.045, 31, 2.2))
	return w


func _wave_texture(freq: float, noise_seed: int, bump: float) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.frequency = freq
	noise.seed = noise_seed
	noise.fractal_octaves = 4
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = bump
	tex.generate_mipmaps = true
	tex.width = 512
	tex.height = 512
	return tex


# --- Buildings ------------------------------------------------------------------

func _surf(layer: String, key: Vector2i) -> Surf:
	if not _tiles.has(layer):
		_tiles[layer] = {}
	var t: Dictionary = _tiles[layer]
	var s: Surf = t.get(key)
	if s == null:
		s = Surf.new()
		t[key] = s
	return s


## One facade quad: bottom edge a0-c0, top edge a1-c1 (a = start of the
## wall run, u0..u1 its metres along it). `run` is the wall length the
## window bays are spread over.
func _facade_quad(ws: Surf, f: Facade, a0: Vector3, c0: Vector3, c1: Vector3, a1: Vector3, nrm: Vector3,
		u0: float, u1: float, run: float, kind := -1) -> void:
	ws.tri(a0, c0, c1, nrm)
	ws.tri(a0, c1, a1, nrm)
	var b := f.base
	ws.uv.append_array(PackedVector2Array([Vector2(u0, a0.y - b), Vector2(u1, c0.y - b), Vector2(u1, c1.y - b),
		Vector2(u0, a0.y - b), Vector2(u1, c1.y - b), Vector2(u0, a1.y - b)]))
	var k := float(f.kind if kind < 0 else kind)
	for i in 6:
		ws.uv2.append(Vector2(f.seed, run))
		ws.colors.append(f.tint)
		ws.custom.append_array(PackedFloat32Array([f.height, k, f.shop, 0.0]))


func _build_buildings() -> void:
	var count := {"buildings": 0, "wall_quads": 0, "mosques": 0, "minarets": 0, "hip_roofs": 0, "cumbas": 0, "balconies": 0, "roof_tanks": 0}
	var lead := _lead_material()
	var stone := StandardMaterial3D.new()
	stone.albedo_color = STONE
	stone.roughness = 0.82
	var bi := -1
	for bd: Dictionary in data.get("buildings", []):
		bi += 1
		var p: Array = bd["p"]
		var n := p.size() / 2
		if n < 3:
			continue
		var pts := PackedVector2Array()
		pts.resize(n)
		var hmin := INF
		var hmax := -INF
		for i in n:
			pts[i] = Vector2(p[i * 2], p[i * 2 + 1])
			var hh := _h2(pts[i])
			hmin = minf(hmin, hh)
			hmax = maxf(hmax, hh)
		var base := hmin
		_building_base[bi] = base
		if bd.get("hp", 0):
			continue # drawn from its OSM 3D parts
		var area := 0.0
		for i in n:
			var j := (i + 1) % n
			area += pts[i].x * pts[j].y - pts[j].x * pts[i].y
		var flip := area < 0.0
		area = absf(area) * 0.5
		var kind: String = bd.get("k", "building")
		var kid: int = KIND_IDS.get(kind, 0)
		var seed := float(bd.get("s", 0)) / 997.0
		var height := float(bd.get("h", 12.0))
		var centroid := _centroid(pts)
		var tint: Color = PALETTE[int(seed * 9973.0) % PALETTE.size()]
		var shop := 1.0 if (kid == 1 or (kid == 0 and fmod(seed * 31.7, 1.0) < 0.62 and height > 6.0)) else 0.0
		var body := height
		match kind:
			"galata_tower":
				body = height - 11.5
				tint = Color(0.74, 0.69, 0.6)
			"mosque":
				tint = STONE
				if area > 110.0:
					body = maxf(6.0, height * 0.55)
			"church":
				tint = Color(0.76, 0.72, 0.65)
			"utility":
				tint = Color(0.62, 0.62, 0.6)
		tint = tint.lerp(Color(0.5, 0.5, 0.5), fmod(seed * 7.3, 1.0) * 0.18)
		# Flat eave level: the lowest corner gets the full height, the uphill
		# side a little less (hillside buildings in Beyoğlu do the same).
		var eave := base + body + 0.6 * (hmax - hmin)
		var hip: bool = bd.get("r", "") == "hip"
		var parapet := 0.0 if hip or kind == "galata_tower" or kind == "mosque" else 0.9
		var f := Facade.new()
		f.base = base
		f.height = eave + parapet - base
		f.kind = kid
		f.shop = shop
		f.seed = seed
		f.tint = tint

		var key := _tile(centroid)
		var ws := _surf("walls", key)
		var faces := PackedVector3Array()
		var street := {}
		for e: Variant in bd.get("f", []):
			street[int(e)] = true
		for i in n:
			var a := pts[i]
			var c := pts[(i + 1) % n]
			if flip:
				var tmp := a
				a = c
				c = tmp
			var len := a.distance_to(c)
			if len < 0.05:
				continue
			var d := (c - a) / len
			var nrm := Vector3(d.y, 0, -d.x)
			var top := eave + parapet
			var a0 := Vector3(a.x, _h2(a) - 0.6, a.y)
			var c0 := Vector3(c.x, _h2(c) - 0.6, c.y)
			var c1 := Vector3(c.x, top, c.y)
			var a1 := Vector3(a.x, top, a.y)
			_facade_quad(ws, f, a0, c0, c1, a1, nrm, 0.0, len, len)
			faces.append_array(PackedVector3Array([a0, c0, c1, a0, c1, a1]))
			count["wall_quads"] += 1
			if street.has(i) and (kid == 0 or kid == 1):
				_street_details(f, a, c, len, nrm, eave, key, i, count)
		# Roof.
		if kind == "galata_tower":
			pass
		elif hip:
			_hip_roof(pts, bd["ob"], eave, seed, key, faces)
			count["hip_roofs"] += 1
		else:
			var rs := _surf("roofs", key)
			var roof_col := _roof_color(seed, kind)
			var tri := Geometry2D.triangulate_polygon(pts)
			for t in range(0, tri.size() - 2, 3):
				var ra := Vector3(pts[tri[t]].x, eave, pts[tri[t]].y)
				var rb := Vector3(pts[tri[t + 1]].x, eave, pts[tri[t + 1]].y)
				var rc := Vector3(pts[tri[t + 2]].x, eave, pts[tri[t + 2]].y)
				if rs.tri_facing(ra, rb, rc, Vector3.UP):
					faces.append_array(PackedVector3Array([ra, rc, rb]))
				else:
					faces.append_array(PackedVector3Array([ra, rb, rc]))
				rs.colors.append_array(PackedColorArray([roof_col, roof_col, roof_col]))
			if parapet > 0.0:
				_parapet_inside(pts, flip, eave, parapet, tint, key)
				if area > 60.0 and fmod(seed * 19.3, 1.0) < 0.45:
					_roof_tank(centroid, eave, seed, key)
					count["roof_tanks"] += 1
		_collide(key, faces)
		count["buildings"] += 1

		match kind:
			"mosque":
				if area > 110.0:
					_add_mosque(pts, centroid, area, Vector3(0, base, 0), body, height, lead, stone, count)
			"galata_tower":
				_add_galata_roof(pts, centroid, base + body, lead, stone)

	stats.merge(count)


## Cumba (closed Ottoman bay window over the street) or balconies on one
## street-facing wall.
func _street_details(f: Facade, a: Vector2, c: Vector2, len: float, nrm: Vector3, eave: float,
		key: Vector2i, edge: int, count: Dictionary) -> void:
	var storeys := floori((eave - f.base - 0.9) / FLOOR_H)
	if storeys < 3 or len < 4.5:
		return
	var h := fmod(f.seed * 113.0 + edge * 0.618, 1.0)
	var d := (c - a) / len
	var out := Vector2(nrm.x, nrm.z)
	var ground := maxf(_h2(a), _h2(c))
	if h < 0.34 and len >= 7.0:
		# Cumba: from the first upper floor to just under the eave.
		var w := clampf(len * 0.42, 2.6, 4.8)
		var t0 := clampf(len * (0.3 + 0.4 * fmod(h * 7.0, 1.0)) - w * 0.5, 0.6, len - w - 0.6)
		var y0 := maxf(f.base + FLOOR_H * 1.15 + 0.2, ground + 3.4)
		var y1 := eave - 0.35
		if y1 - y0 < 4.5:
			return
		var depth := 0.85
		var p0 := a + d * t0
		var p1 := a + d * (t0 + w)
		var q0 := p0 + out * depth
		var q1 := p1 + out * depth
		var ws := _surf("walls", key)
		# Front, two sides (facade shader keeps the storey grid aligned).
		_facade_quad(ws, f, Vector3(q0.x, y0, q0.y), Vector3(q1.x, y0, q1.y), Vector3(q1.x, y1, q1.y), Vector3(q0.x, y1, q0.y), nrm, 0.0, w, w)
		var sn := Vector3(-d.x, 0, -d.y)
		_facade_quad(ws, f, Vector3(p0.x, y0, p0.y), Vector3(q0.x, y0, q0.y), Vector3(q0.x, y1, q0.y), Vector3(p0.x, y1, p0.y), sn, 0.0, depth, depth)
		var sp := Vector3(d.x, 0, d.y)
		_facade_quad(ws, f, Vector3(q1.x, y0, q1.y), Vector3(p1.x, y0, p1.y), Vector3(p1.x, y1, p1.y), Vector3(q1.x, y1, q1.y), sp, 0.0, depth, depth)
		# Corbelled soffit and a small lead cap.
		var det := _surf("detail", key)
		var under := f.tint * 0.7
		var b0 := Vector3(p0.x, y0, p0.y)
		var b1 := Vector3(p1.x, y0, p1.y)
		var b2 := Vector3(q1.x, y0, q1.y)
		var b3 := Vector3(q0.x, y0, q0.y)
		det.tri_facing(b0, b1, b2, Vector3.DOWN)
		det.tri_facing(b0, b2, b3, Vector3.DOWN)
		det.colors.append_array(PackedColorArray([under, under, under, under, under, under]))
		var capc := Color(0.4, 0.42, 0.44)
		var t0v := Vector3(p0.x, y1, p0.y)
		var t1v := Vector3(p1.x, y1, p1.y)
		var t2v := Vector3(q1.x + out.x * 0.12, y1, q1.y + out.y * 0.12)
		var t3v := Vector3(q0.x + out.x * 0.12, y1, q0.y + out.y * 0.12)
		det.tri_facing(t0v, t1v, t2v, Vector3.UP)
		det.tri_facing(t0v, t2v, t3v, Vector3.UP)
		det.colors.append_array(PackedColorArray([capc, capc, capc, capc, capc, capc]))
		count["cumbas"] += 1
	elif h < 0.58 and f.kind == 0 and len >= 5.0:
		# Balconies on alternate window bays of every upper storey.
		var bays := floori(len / 3.0)
		if bays < 1:
			return
		var bw := len / bays
		var det := _surf("detail", key)
		var rail := _surf("railing", key)
		var slab_col := Color(0.66, 0.65, 0.62)
		var parity := int(h * 10.0) % 2
		for b in bays:
			if bays > 1 and b % 2 != parity:
				continue
			var mid := a + d * ((b + 0.5) * bw)
			var half := d * (bw * 0.36)
			var e0 := mid - half
			var e1 := mid + half
			var o0 := e0 + out * 0.9
			var o1 := e1 + out * 0.9
			for s in range(1, storeys):
				var y := f.base + s * FLOOR_H + 0.05
				if y < ground + 3.0 or y > eave - 2.0:
					continue
				_box_strip(det, e0, e1, o0, o1, y - 0.14, y, slab_col)
				# Railing: front and both ends.
				_railing(rail, o0, o1, y)
				_railing(rail, e0, o0, y)
				_railing(rail, o1, e1, y)
				count["balconies"] += 1


func _railing(s: Surf, p0: Vector2, p1: Vector2, y: float) -> void:
	var len := p0.distance_to(p1)
	var a0 := Vector3(p0.x, y, p0.y)
	var a1 := Vector3(p1.x, y, p1.y)
	var up := Vector3(0, 1.0, 0)
	var n := Vector3(p1.y - p0.y, 0, p0.x - p1.x).normalized()
	s.tri(a0, a1, a1 + up, n)
	s.tri(a0, a1 + up, a0 + up, n)
	s.uv.append_array(PackedVector2Array([Vector2(0, 0), Vector2(len, 0), Vector2(len, 1), Vector2(0, 0), Vector2(len, 1), Vector2(0, 1)]))


## Slab between the wall edge e0-e1 and the outer edge o0-o1, y0..y1.
func _box_strip(s: Surf, e0: Vector2, e1: Vector2, o0: Vector2, o1: Vector2, y0: float, y1: float, col: Color) -> void:
	var tops: Array[Vector3] = [Vector3(e0.x, y1, e0.y), Vector3(e1.x, y1, e1.y), Vector3(o1.x, y1, o1.y), Vector3(o0.x, y1, o0.y)]
	var bots: Array[Vector3] = [Vector3(e0.x, y0, e0.y), Vector3(e1.x, y0, e1.y), Vector3(o1.x, y0, o1.y), Vector3(o0.x, y0, o0.y)]
	s.tri_facing(tops[0], tops[1], tops[2], Vector3.UP)
	s.tri_facing(tops[0], tops[2], tops[3], Vector3.UP)
	s.tri_facing(bots[0], bots[1], bots[2], Vector3.DOWN)
	s.tri_facing(bots[0], bots[2], bots[3], Vector3.DOWN)
	var nrm_count := 12
	for k: int in [1, 2, 3]:
		var j: int = (k + 1) % 4
		var n := Vector3(tops[j].z - tops[k].z, 0, tops[k].x - tops[j].x).normalized()
		var cen := (tops[0] + tops[1] + tops[2] + tops[3]) * 0.25
		if n.dot(((tops[k] + tops[j]) * 0.5 - cen)) < 0.0:
			n = -n
		s.tri_facing(bots[k], bots[j], tops[j], n)
		s.tri_facing(bots[k], tops[j], tops[k], n)
		nrm_count += 6
	for i in nrm_count:
		s.colors.append(col)


## Inner faces of the roof parapet (seen from above / from taller neighbours).
func _parapet_inside(pts: PackedVector2Array, flip: bool, eave: float, parapet: float, tint: Color, key: Vector2i) -> void:
	var s := _surf("detail", key)
	var col := tint * 0.85
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var c := pts[(i + 1) % n]
		if flip:
			var tmp := a
			a = c
			c = tmp
		if a.distance_squared_to(c) < 0.01:
			continue
		var d := (c - a).normalized()
		var inward := Vector3(-d.y, 0, d.x)
		var a0 := Vector3(a.x, eave, a.y)
		var c0 := Vector3(c.x, eave, c.y)
		s.tri_facing(a0, c0, c0 + Vector3(0, parapet, 0), inward)
		s.tri_facing(a0, c0 + Vector3(0, parapet, 0), a0 + Vector3(0, parapet, 0), inward)
		s.colors.append_array(PackedColorArray([col, col, col, col, col, col]))


## Rooftop water tank (a fixture of Istanbul roofs): a small box.
func _roof_tank(c: Vector2, eave: float, seed: float, key: Vector2i) -> void:
	var s := _surf("detail", key)
	var col := Color(0.85, 0.85, 0.82) if fmod(seed * 3.1, 1.0) < 0.6 else Color(0.12, 0.12, 0.13)
	var off := Vector2(fmod(seed * 41.0, 1.0) - 0.5, fmod(seed * 23.0, 1.0) - 0.5) * 3.0
	var p := c + off
	var r := 0.6
	_box_strip(s, p + Vector2(-r, -r), p + Vector2(r, -r), p + Vector2(-r, r), p + Vector2(r, r), eave, eave + 1.1, col)
	# Missing fourth side of the strip box (the wall edge) — close it.
	var a0 := Vector3(p.x - r, eave, p.y - r)
	var a1 := Vector3(p.x + r, eave, p.y - r)
	s.tri_facing(a0, a1, a1 + Vector3(0, 1.1, 0), Vector3(0, 0, -1))
	s.tri_facing(a0, a1 + Vector3(0, 1.1, 0), a0 + Vector3(0, 1.1, 0), Vector3(0, 0, -1))
	s.colors.append_array(PackedColorArray([col, col, col, col, col, col]))


## Clay hip roof: every footprint vertex (pushed out for the eave overhang)
## rises to the nearest point of the ridge along the long axis of the
## footprint's oriented bounding box — a true hip roof on rectangles and a
## good approximation on near-rectangles.
func _hip_roof(pts: PackedVector2Array, ob: Array, eave: float, seed: float, key: Vector2i, faces: PackedVector3Array) -> void:
	var c := Vector2(ob[0], ob[1])
	var u := Vector2(ob[2], ob[3]).normalized()
	var L: float = ob[4]
	var W: float = ob[5]
	var pitch := 0.48 + 0.14 * fmod(seed * 13.0, 1.0)
	var rise := W * 0.5 * pitch
	var r0 := c - u * maxf(0.0, (L - W) * 0.5)
	var r1 := c + u * maxf(0.0, (L - W) * 0.5)
	var ridge_y := eave + rise
	var n := pts.size()
	# Overhang: offset vertices along the corner bisector.
	var outer := PackedVector2Array()
	outer.resize(n)
	var cen := _centroid(pts)
	for i in n:
		var prev := pts[(i - 1 + n) % n]
		var cur := pts[i]
		var nxt := pts[(i + 1) % n]
		var n1 := (cur - prev).orthogonal().normalized()
		var n2 := (nxt - cur).orthogonal().normalized()
		var bis := (n1 + n2).normalized() if (n1 + n2).length_squared() > 1e-6 else n1
		if bis.dot(cur - cen) < 0.0:
			bis = -bis
		outer[i] = cur + bis * 0.4
	var rs := _surf("tiles", key)
	var soffit := _surf("detail", key)
	var tile := Color(0.62, 0.3, 0.2).lerp(Color(0.5, 0.34, 0.27), fmod(seed * 17.0, 1.0))
	var soff_col := Color(0.35, 0.3, 0.27)
	for i in n:
		var j := (i + 1) % n
		var a := outer[i]
		var b := outer[j]
		var ra := Geometry2D.get_closest_point_to_segment(a, r0, r1)
		var rb := Geometry2D.get_closest_point_to_segment(b, r0, r1)
		var A := Vector3(a.x, eave - 0.15, a.y)
		var B := Vector3(b.x, eave - 0.15, b.y)
		var RA := Vector3(ra.x, ridge_y, ra.y)
		var RB := Vector3(rb.x, ridge_y, rb.y)
		var edge := b - a
		var elen := edge.length()
		if elen < 0.05:
			continue
		var ed := edge / elen
		var nrm := (RA - A).cross(B - A).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		# UV: metres along the eave, metres up the slope.
		var slope_dir := Vector2(-ed.y, ed.x)
		if slope_dir.dot(cen - a) < 0.0:
			slope_dir = -slope_dir
		var va := sqrt(pow((ra - a).dot(slope_dir), 2.0) + rise * rise)
		var vb := sqrt(pow((rb - b).dot(slope_dir), 2.0) + rise * rise)
		var ua := (ra - a).dot(ed)
		var ub := elen + (rb - b).dot(ed)
		_tile_tri(rs, A, B, RB, nrm, Vector2(0, 0), Vector2(elen, 0), Vector2(ub, vb), tile, faces)
		if ra.distance_squared_to(rb) > 1e-4:
			_tile_tri(rs, A, RB, RA, nrm, Vector2(0, 0), Vector2(ub, vb), Vector2(ua, va), tile, faces)
		# Soffit under the overhang.
		var pa := Vector3(pts[i].x, eave - 0.15, pts[i].y)
		var pb := Vector3(pts[j].x, eave - 0.15, pts[j].y)
		soffit.tri_facing(pa, pb, B, Vector3.DOWN)
		soffit.tri_facing(pa, B, A, Vector3.DOWN)
		soffit.colors.append_array(PackedColorArray([soff_col, soff_col, soff_col, soff_col, soff_col, soff_col]))


func _tile_tri(s: Surf, a: Vector3, b: Vector3, c: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, col: Color, faces: PackedVector3Array) -> void:
	if (c - a).cross(b - a).dot(n) < 0.0:
		s.tri(a, c, b, n)
		s.uv.append_array(PackedVector2Array([ua, uc, ub]))
		faces.append_array(PackedVector3Array([a, c, b]))
	else:
		s.tri(a, b, c, n)
		s.uv.append_array(PackedVector2Array([ua, ub, uc]))
		faces.append_array(PackedVector3Array([a, b, c]))
	s.colors.append_array(PackedColorArray([col, col, col]))


func _roof_color(seed: float, kind: String) -> Color:
	if kind == "utility":
		return Color(0.36, 0.37, 0.38)
	var h := fmod(seed * 53.1, 1.0)
	if h < 0.6:
		return Color(0.44, 0.43, 0.41).lerp(Color(0.32, 0.32, 0.31), fmod(seed * 11.0, 1.0))
	return Color(0.24, 0.24, 0.25)


func _lead_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = LEAD
	m.metallic = 0.55
	m.roughness = 0.42
	return m


# --- OSM 3D building parts (domes, minarets, towers) ----------------------------

func _build_parts() -> void:
	var parts: Array = data.get("parts", [])
	var n_parts := 0
	for pd: Dictionary in parts:
		var p: Array = pd["p"]
		var n := p.size() / 2
		if n < 3:
			continue
		var pts := PackedVector2Array()
		pts.resize(n)
		var hmin := INF
		for i in n:
			pts[i] = Vector2(p[i * 2], p[i * 2 + 1])
			hmin = minf(hmin, _h2(pts[i]))
		var base: float = _building_base.get(int(pd.get("pb", -1)), hmin)
		var area := 0.0
		for i in n:
			var j := (i + 1) % n
			area += pts[i].x * pts[j].y - pts[j].x * pts[i].y
		var flip := area < 0.0
		var centroid := _centroid(pts)
		var radius := 0.0
		for q in pts:
			radius += q.distance_to(centroid)
		radius /= n
		var rs: String = pd.get("rs", "flat")
		var h0: float = pd["h0"]
		var h: float = pd["h"]
		var rh: float = pd.get("rh", -1.0)
		if rh < 0.0:
			rh = minf(radius, h - h0) if (rs == "dome" or rs == "onion") else 0.0
			if h0 < 0.5 and rh > 0.0:
				rh = minf(rh, h * 0.45) # türbe / şadırvan: walls (drum) under the dome
		rh = minf(rh, h - h0)
		var top := base + h - rh
		var y0 := base + h0
		var colour: String = pd.get("c", "")
		var metal: bool = pd.get("mt", "") == "metal" or colour in ["grey", "gray", "silver", "#808080"]
		var minaret: bool = pd.get("m", 0) == 1
		var f := Facade.new()
		f.base = base
		f.height = top - base
		f.kind = 6 if not minaret else 3
		f.seed = fmod(centroid.x * 0.013 + centroid.y * 0.007, 1.0)
		f.tint = _colour_hint(colour, STONE)
		var key := _tile(centroid)
		var faces := PackedVector3Array()
		if top - y0 > 0.05:
			var ws := _surf("walls", key)
			for i in n:
				var a := pts[i]
				var c := pts[(i + 1) % n]
				if flip:
					var tmp := a
					a = c
					c = tmp
				var len := a.distance_to(c)
				if len < 0.02:
					continue
				var d := (c - a) / len
				var nrm := Vector3(d.y, 0, -d.x)
				var bot := y0 if h0 > 0.01 else minf(_h2(a), _h2(c)) - 0.6
				var a0 := Vector3(a.x, bot, a.y)
				var c0 := Vector3(c.x, bot, c.y)
				var c1 := Vector3(c.x, top, c.y)
				var a1 := Vector3(a.x, top, a.y)
				_facade_quad(ws, f, a0, c0, c1, a1, nrm, 0.0, len, len)
				faces.append_array(PackedVector3Array([a0, c0, c1, a0, c1, a1]))
		var roof_col := LEAD if (metal or rs in ["dome", "onion", "pyramidal"]) else f.tint * 0.8
		match rs:
			"dome", "onion":
				_dome(pts, centroid, top, rh, radius, rs == "onion", roof_col, key)
			"pyramidal", "hipped", "gabled", "skillion":
				var cs := _surf("domes", key)
				var apex := Vector3(centroid.x, top + maxf(rh, 0.3), centroid.y)
				for i in n:
					var a := Vector3(pts[i].x, top, pts[i].y)
					var b := Vector3(pts[(i + 1) % n].x, top, pts[(i + 1) % n].y)
					var nrm := (apex - a).cross(b - a).normalized()
					if nrm.y < 0.0:
						nrm = -nrm
					cs.tri_facing(a, b, apex, nrm)
					cs.colors.append_array(PackedColorArray([roof_col, roof_col, roof_col]))
			_:
				var rsf := _surf("roofs", key)
				var tri := Geometry2D.triangulate_polygon(pts)
				for t in range(0, tri.size() - 2, 3):
					var ra := Vector3(pts[tri[t]].x, top, pts[tri[t]].y)
					var rb := Vector3(pts[tri[t + 1]].x, top, pts[tri[t + 1]].y)
					var rc := Vector3(pts[tri[t + 2]].x, top, pts[tri[t + 2]].y)
					rsf.tri_facing(ra, rb, rc, Vector3.UP)
					rsf.colors.append_array(PackedColorArray([roof_col, roof_col, roof_col]))
				if h0 > 0.01:
					# Underside of a raised part (balcony of a minaret, galleries).
					for t in range(0, tri.size() - 2, 3):
						var ua := Vector3(pts[tri[t]].x, y0, pts[tri[t]].y)
						var ub := Vector3(pts[tri[t + 1]].x, y0, pts[tri[t + 1]].y)
						var uc := Vector3(pts[tri[t + 2]].x, y0, pts[tri[t + 2]].y)
						rsf.tri_facing(ua, ub, uc, Vector3.DOWN)
						rsf.colors.append_array(PackedColorArray([roof_col, roof_col, roof_col]))
		if not faces.is_empty() and h0 < 3.0:
			_collide(key, faces)
		n_parts += 1
	stats["parts"] = n_parts


## Dome (or onion dome) over a footprint: the polygon is scaled towards its
## centre in rings; smooth ellipsoid normals.
func _dome(pts: PackedVector2Array, c: Vector2, top: float, rh: float, radius: float, onion: bool, col: Color, key: Vector2i) -> void:
	var s := _surf("domes", key)
	var rings := 9
	var n := pts.size()
	var prev := PackedVector3Array()
	var prev_n := PackedVector3Array()
	for k in rings + 1:
		var t := float(k) / rings * PI * 0.5
		var scale := cos(t)
		var lift := sin(t)
		if onion:
			scale *= 1.0 + 0.35 * sin(t * 2.0) * (1.0 - t / PI)
			lift = 1.0 - pow(1.0 - lift, 1.6)
		var ring := PackedVector3Array()
		var rn := PackedVector3Array()
		for i in n:
			var off := (pts[i] - c) * scale
			ring.append(Vector3(c.x + off.x, top + rh * lift, c.y + off.y))
			var hor := (pts[i] - c) / maxf(radius, 0.01)
			rn.append(Vector3(hor.x * cos(t) / maxf(radius, 0.01), sin(t) / maxf(rh, 0.01), hor.y * cos(t) / maxf(radius, 0.01)).normalized())
		if k > 0:
			for i in n:
				var j := (i + 1) % n
				var a: Vector3 = prev[i]
				var b: Vector3 = prev[j]
				var cc: Vector3 = ring[j]
				var d: Vector3 = ring[i]
				var outward := ((a + b + cc + d) * 0.25 - Vector3(c.x, top, c.y))
				var flip := (cc - a).cross(b - a).dot(outward) < 0.0
				_dome_tri(s, a, b, cc, prev_n[i], prev_n[j], rn[j], flip, col)
				_dome_tri(s, a, cc, d, prev_n[i], rn[j], rn[i], flip, col)
		prev = ring
		prev_n = rn


func _dome_tri(s: Surf, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, flip: bool, col: Color) -> void:
	if flip:
		s.verts.append_array(PackedVector3Array([a, c, b]))
		s.normals.append_array(PackedVector3Array([na, nc, nb]))
	else:
		s.verts.append_array(PackedVector3Array([a, b, c]))
		s.normals.append_array(PackedVector3Array([na, nb, nc]))
	s.colors.append_array(PackedColorArray([col, col, col]))


func _colour_hint(name: String, fallback: Color) -> Color:
	match name:
		"white":
			return Color(0.9, 0.89, 0.86)
		"grey", "gray", "silver":
			return Color(0.66, 0.66, 0.65)
		"brown":
			return Color(0.6, 0.48, 0.38)
		"beige", "yellow":
			return Color(0.84, 0.76, 0.6)
		"red":
			return Color(0.66, 0.36, 0.3)
	if name.begins_with("#") and name.length() == 7:
		return Color.html(name)
	return fallback


## Central dome on a drum, finial, and one or two minarets at the far corners
## (mosques without OSM 3D parts).
func _add_mosque(pts: PackedVector2Array, centroid: Vector2, area: float, base: Vector3, body: float, height: float, lead: Material, stone: Material, count: Dictionary) -> void:
	var inner := INF
	for i in pts.size():
		var a := pts[i]
		var c := pts[(i + 1) % pts.size()]
		inner = minf(inner, Geometry2D.get_closest_point_to_segment(centroid, a, c).distance_to(centroid))
	var r := clampf(minf(inner * 0.82, 0.18 * sqrt(area) + 2.0), 2.5, 22.0)
	var top := Vector3(centroid.x, base.y + body, centroid.y)
	var drum := CylinderMesh.new()
	drum.top_radius = r * 1.02
	drum.bottom_radius = r * 1.05
	drum.height = r * 0.28
	drum.radial_segments = 24
	drum.material = stone
	_add_node(drum, top + Vector3(0, drum.height * 0.5, 0), "Drum")
	var dome := SphereMesh.new()
	dome.radius = r
	dome.height = r
	dome.is_hemisphere = true
	dome.radial_segments = 32
	dome.rings = 12
	dome.material = lead
	_add_node(dome, top + Vector3(0, drum.height, 0), "Dome")
	var finial := CylinderMesh.new()
	finial.top_radius = 0.02
	finial.bottom_radius = 0.16
	finial.height = 2.2
	finial.material = _gold_material()
	_add_node(finial, top + Vector3(0, drum.height + r + 1.0, 0), "Finial")
	ctx.collision.add_shape(_sphere_shape(r), Transform3D(Basis.IDENTITY, top + Vector3(0, drum.height, 0)))
	count["mosques"] += 1

	var far := 0
	for i in pts.size():
		if pts[i].distance_squared_to(centroid) > pts[far].distance_squared_to(centroid):
			far = i
	var corners := [pts[far]]
	if area > 700.0:
		var opp := far
		for i in pts.size():
			if pts[i].distance_squared_to(pts[far]) > pts[opp].distance_squared_to(pts[far]):
				opp = i
		corners.append(pts[opp])
	var tall := clampf(height + 14.0 + sqrt(area) * 0.35, 18.0, 62.0)
	for corner: Vector2 in corners:
		var at := corner + (corner - centroid).normalized() * 1.2
		_add_minaret(Vector3(at.x, _h2(at) - 0.5, at.y), tall, lead, stone)
		count["minarets"] += 1


func _add_minaret(foot: Vector3, tall: float, lead: Material, stone: Material) -> void:
	var shaft := CylinderMesh.new()
	shaft.top_radius = 1.05
	shaft.bottom_radius = 1.3
	shaft.height = tall
	shaft.radial_segments = 12
	shaft.material = stone
	_add_node(shaft, foot + Vector3(0, tall * 0.5, 0), "Minaret")
	var balcony := CylinderMesh.new()
	balcony.top_radius = 1.85
	balcony.bottom_radius = 1.4
	balcony.height = 0.9
	balcony.radial_segments = 16
	balcony.material = stone
	_add_node(balcony, foot + Vector3(0, tall * 0.78, 0), "Serefe")
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.2
	cone.height = tall * 0.17
	cone.radial_segments = 12
	cone.material = lead
	_add_node(cone, foot + Vector3(0, tall + cone.height * 0.5, 0), "Spire")
	var shape := CylinderShape3D.new()
	shape.radius = 1.3
	shape.height = tall
	ctx.collision.add_shape(shape, Transform3D(Basis.IDENTITY, foot + Vector3(0, tall * 0.5, 0)))


## Galata Tower: gallery ring and the conical lead roof on the stone body.
func _add_galata_roof(pts: PackedVector2Array, centroid: Vector2, body_top: float, lead: Material, stone: Material) -> void:
	var r := 0.0
	for p in pts:
		r += p.distance_to(centroid)
	r /= pts.size()
	var top := Vector3(centroid.x, body_top, centroid.y)
	var gallery := CylinderMesh.new()
	gallery.top_radius = r + 1.1
	gallery.bottom_radius = r + 0.4
	gallery.height = 0.6
	gallery.radial_segments = 32
	gallery.material = stone
	_add_node(gallery, top + Vector3(0, -5.2, 0), "Gallery")
	var cap := CylinderMesh.new()
	cap.top_radius = r + 0.2
	cap.bottom_radius = r + 0.2
	cap.height = 0.5
	cap.radial_segments = 32
	cap.material = stone
	_add_node(cap, top + Vector3(0, 0.25, 0), "Cornice")
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = r + 0.25
	cone.height = 11.5
	cone.radial_segments = 32
	cone.material = lead
	_add_node(cone, top + Vector3(0, 0.5 + 5.75, 0), "Cone")
	var finial := CylinderMesh.new()
	finial.top_radius = 0.02
	finial.bottom_radius = 0.14
	finial.height = 2.0
	finial.material = _gold_material()
	_add_node(finial, top + Vector3(0, 12.9, 0), "Finial")


func _gold_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.85, 0.66, 0.3)
	m.metallic = 1.0
	m.roughness = 0.3
	return m


func _sphere_shape(r: float) -> SphereShape3D:
	var s := SphereShape3D.new()
	s.radius = r
	return s


## Turns the per-tile accumulators into meshes (walls, flat roofs, tiled hip
## roofs, domes, details, railings).
func _flush_tiles() -> void:
	var facade := ShaderMaterial.new()
	facade.shader = FACADE_SHADER
	# Rooms seen through the windows (interior mapping): the city kit's
	# one-point room renders (CC0, see ASSETS.md).
	facade.set_shader_parameter("room_a", load(KitLibrary.CITY_KIT + "T_lit_interior_1.png"))
	facade.set_shader_parameter("room_b", load(KitLibrary.CITY_KIT + "T_lit_interior_2.png"))
	facade.set_shader_parameter("room_c", load(KitLibrary.CITY_KIT + "T_dark_interior.png"))
	facade.set_shader_parameter("sign_atlas", load("res://assets/textures/signs/shop_signs_tr.png"))
	var roof_mat := StandardMaterial3D.new()
	roof_mat.vertex_color_use_as_albedo = true
	roof_mat.roughness = 0.86
	var tiles_mat := ShaderMaterial.new()
	tiles_mat.shader = ROOF_SHADER
	var dome_mat := StandardMaterial3D.new()
	dome_mat.vertex_color_use_as_albedo = true
	dome_mat.metallic = 0.5
	dome_mat.roughness = 0.42
	var detail_mat := StandardMaterial3D.new()
	detail_mat.vertex_color_use_as_albedo = true
	detail_mat.roughness = 0.85
	var rail_mat := ShaderMaterial.new()
	rail_mat.shader = RAILING_SHADER
	for layer: String in _tiles:
		var t: Dictionary = _tiles[layer]
		for key: Vector2i in t:
			var s: Surf = t[key]
			if s.verts.is_empty():
				continue
			var name := "%s_%d_%d" % [layer, key.x, key.y]
			match layer:
				"walls":
					_add_mesh(ctx.buildings_root, name, s.to_mesh(facade, false, true), true)
				"roofs":
					_add_mesh(ctx.buildings_root, name, s.to_mesh(roof_mat), true)
				"tiles":
					_add_mesh(ctx.buildings_root, name, s.to_mesh(tiles_mat, true), true)
				"domes":
					_add_mesh(ctx.buildings_root, name, s.to_mesh(dome_mat), true)
				"detail":
					_add_mesh(ctx.buildings_root, name, s.to_mesh(detail_mat), true, DETAIL_RANGE)
				"railing":
					_add_mesh(ctx.buildings_root, name, s.to_mesh(rail_mat, true), false, DETAIL_RANGE * 0.75)
	_tiles.clear()


# --- Trees, lamps, wall lights --------------------------------------------------

func _build_trees() -> void:
	var trees: Array = data.get("trees", [])
	var n := 0
	for i in range(0, trees.size() - 1, 2):
		var x: float = trees[i]
		var z: float = trees[i + 1]
		var pos := Vector3(x, height_at(x, z) + kerb, z)
		var key := _tile(Vector2(pos.x, pos.z))
		ctx.vegetation_batch.add_piece(VegetationLibrary.random(VegetationLibrary.STREET_TREES, _rng),
			VegetationLibrary.xform(pos, _rng, 0.75, 1.1), "veg_%d_%d" % [key.x, key.y])
		ctx.collision.add_box(pos + Vector3(0, 1.5, 0), Vector3(0.45, 3.0, 0.45))
		n += 1
	stats["trees"] = n


func _build_lamps() -> void:
	var lamp := KitLibrary.polyhaven("street_lamp_01")
	var bulb := CityLightingBuilder.bulb_offset(lamp) if lamp else Vector3(0, 5, 0)
	var lamps: Array = data.get("lamps", [])
	var n := 0
	for i in range(0, lamps.size() - 2, 3):
		var x: float = lamps[i]
		var z: float = lamps[i + 1]
		var pos := Vector3(x, height_at(x, z) + kerb, z)
		var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(lamps[i + 2])), pos)
		var key := _tile(Vector2(pos.x, pos.z))
		if lamp:
			ctx.prop_batch.add_piece(lamp, xf, "props_lamps_%d_%d" % [key.x, key.y])
		ctx.collision.add_box(pos + Vector3(0, 1.5, 0), Vector3(0.25, 3.0, 0.25))
		ctx.add_light(xf * bulb, "street_lamp")
		n += 1
	var wl: Array = data.get("wall_lights", [])
	for i in range(0, wl.size() - 2, 3):
		var x: float = wl[i]
		var z: float = wl[i + 2]
		ctx.add_light(Vector3(x, height_at(x, z) + float(wl[i + 1]), z), "street_lamp", Color(1.0, 0.8, 0.55), 0.8, 10.0)
	stats["lamps"] = n
	stats["wall_lights"] = wl.size() / 3


# --- Helpers ----------------------------------------------------------------------

func _exit_tree() -> void:
	for n in get_tree().get_nodes_in_group("horizon_backdrop"):
		(n as Node3D).visible = true


func _tile(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))


## Packed arrays are copy-on-write, so faces live inside a Surf (object
## member arrays are appended in place).
func _collide(key: Vector2i, faces: PackedVector3Array) -> void:
	var s: Surf = _collision_faces.get(key)
	if s == null:
		s = Surf.new()
		_collision_faces[key] = s
	s.verts.append_array(faces)


func _flush_collision() -> void:
	for key: Vector2i in _collision_faces:
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces((_collision_faces[key] as Surf).verts)
		ctx.collision.add_shape(shape, Transform3D.IDENTITY)
	_collision_faces.clear()


func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh, shadows: bool, vis_end := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_end > 0.0:
		mi.visibility_range_end = vis_end
		mi.visibility_range_end_margin = 20.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	parent.add_child(mi)
	return mi


func _add_node(mesh: Mesh, pos: Vector3, node_name: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	ctx.buildings_root.add_child(mi)


func _centroid(pts: PackedVector2Array) -> Vector2:
	var a := 0.0
	var c := Vector2.ZERO
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		var cr := p.x * q.y - q.x * p.y
		a += cr
		c += (p + q) * cr
	if absf(a) < 1e-6:
		for p in pts:
			c += p
		return c / pts.size()
	return c / (3.0 * a)


func _child(node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	add_child(n)
	return n


func _lap(t0: int) -> float:
	return snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)
