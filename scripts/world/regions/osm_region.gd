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

## Facade kit (Blender, tools/blender/buildings/build_facade_kit.py): one-bay
## 3D modules instanced along the street walls near the camera. Beyond the
## kit range the same walls are flat quads drawn by the facade shader.
const KIT_SCENE := "res://assets/models/buildings/facade_kit.glb"
const KIT_SHADER := preload("res://assets/materials/shaders/facade_kit.gdshader")
const KIT_W := 3.0
const KIT_HG := 3.75
const KIT_TILE := 100.0
## Kit range per view-distance setting (0 = kit off, flat facades only).
const KIT_RANGES := [0.0, 150.0, 200.0, 260.0]
const KIT_TYPES := ["u_a", "u_b", "u_balcony", "u_bay"]
## Wall colours of the styles that are not plastered (others use PALETTE).
const KIT_TINTS := {
	"ahsap": [Color(0.72, 0.55, 0.3), Color(0.5, 0.2, 0.16), Color(0.45, 0.52, 0.56), Color(0.86, 0.84, 0.8),
		Color(0.4, 0.28, 0.2), Color(0.36, 0.45, 0.36), Color(0.82, 0.68, 0.36), Color(0.62, 0.4, 0.3)],
	"tugla": [Color(0.56, 0.26, 0.2), Color(0.62, 0.32, 0.22), Color(0.48, 0.24, 0.2), Color(0.66, 0.42, 0.3)],
	"han": [Color(0.78, 0.74, 0.66), Color(0.7, 0.66, 0.6), Color(0.82, 0.76, 0.64), Color(0.66, 0.64, 0.6)],
	"modern": [Color(0.9, 0.9, 0.88), Color(0.28, 0.29, 0.31), Color(0.78, 0.74, 0.68), Color(0.55, 0.57, 0.58),
		Color(0.7, 0.5, 0.36)],
	"ofis": [Color(0.7, 0.7, 0.68), Color(0.62, 0.64, 0.66), Color(0.76, 0.72, 0.66)],
	"brutal": [Color(0.66, 0.65, 0.62), Color(0.6, 0.6, 0.58), Color(0.7, 0.67, 0.62)],
}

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

	func to_mesh(mat: Material, flags_uv := false, facade := false, with_uv2 := false) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		var flags := 0
		if not colors.is_empty():
			arrays[Mesh.ARRAY_COLOR] = colors
		if flags_uv or facade:
			arrays[Mesh.ARRAY_TEX_UV] = uv
		if with_uv2:
			arrays[Mesh.ARRAY_TEX_UV2] = uv2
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
var _street_walls: Array = [] # [a, c, nrm, base, eave, ground, seed, building index]
## Midpoints of washing lines strung across streets: [position, street direction].
var laundry_spots: Array = []
var _shop_fronts: Array = [] # [a, c, outward normal, ground, seed]
var _night_pools: NightLightDecals
static var _kit_meshes: Dictionary = {} # "style__module" -> Mesh
var _kit: Dictionary = {} # Vector2i (KIT_TILE) -> {module name: PackedFloat32Array (MultiMesh buffer)}
var _kit_nodes: Array[GeometryInstance3D] = [] # shown inside the kit range
var _far_nodes: Array[GeometryInstance3D] = [] # flat facades shown beyond it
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
	_load_kit()
	_build_buildings()
	_build_parts()
	_build_laundry_and_flags()
	_flush_tiles()
	_flush_kit()
	stats["buildings_ms"] = _lap(t)
	t = Time.get_ticks_usec()
	_build_trees()
	_build_lamps()
	var tc := Time.get_ticks_usec()
	_flush_collision()
	stats["collision_ms"] = _lap(tc)
	# Street life: simit carts, tea gardens, moored fishing boats.
	stats["street_life"] = IstanbulPropsPlacer.populate(self, ctx.props_root)

	var b: Dictionary = data.get("bounds", {"min": [-500, -500], "max": [500, 500]})
	var rect := Rect2(Vector2(b["min"][0], b["min"][1]), Vector2(b["max"][0] - b["min"][0], b["max"][1] - b["min"][1]))
	if definition:
		rect = definition.bounds
	BoundaryBuilder.build(self, rect, 320.0, 2.0, BoundaryBuilder.open_edges_for(definition))

	tc = Time.get_ticks_usec()
	ctx.prop_batch.build(ctx.props_root, {"props_lamps": 280.0})
	ctx.vegetation_batch.build(ctx.vegetation_root, {"veg_": 320.0})
	CityLightingBuilder.new().build(ctx)
	stats["batches_lights_ms"] = _lap(tc)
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
	# Asphalt and pavers can be wet after rain (wet_ground.gdshader).
	var pedestrian: ShaderMaterial = MaterialLibrary.wet_ground("concrete_plaza", 0.7, 0.4).duplicate()
	pedestrian.set_shader_parameter("uv_scale", 0.55)
	pedestrian.set_shader_parameter("tint", Color(0.9, 0.84, 0.76))
	# Road paint (lane lines, zebra crossings): cut out of the asphalt layer by
	# the converter, so it lies exactly in the road surface.
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.86, 0.86, 0.82)
	paint.roughness = 0.62
	var layers := [
		["asphalt", 0.0, MaterialLibrary.wet_ground("asphalt", 1.0, 0.55)],
		["marking", 0.0, paint],
		["pavement", kerb, MaterialLibrary.wet_ground("concrete_plaza", 0.6, 0.4)],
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
	var count := {"buildings": 0, "wall_quads": 0, "mosques": 0, "minarets": 0, "hip_roofs": 0, "cumbas": 0, "balconies": 0, "roof_tanks": 0,
		"cornices": 0, "pilasters": 0, "penthouses": 0, "roof_clutter": 0, "kit_walls": 0, "kit_modules": 0}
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
		# Ground floor level: the highest ground along the street-facing walls
		# (or of the whole footprint), so the pavement of a sloping street never
		# cuts into the shop fronts and windows. Below it the walls continue
		# down to the terrain as a stone base (osm_facade.gdshader, v < 0).
		var base := -INF
		for e: Variant in bd.get("f", []):
			var ei := int(e)
			if ei >= 0 and ei < n:
				base = maxf(base, maxf(_h2(pts[ei]), _h2(pts[(ei + 1) % n])))
		if base == -INF:
			base = hmax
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
		var eave := maxf(base, hmax - 2.0) + body
		# Facade kit: style, wall colour and the common vertical scale of its floors.
		var style := ""
		var kit_s := 1.0
		var kit_floors := 0
		if (kid == 0 or kid == 1) and not _kit_meshes.is_empty() and eave - base >= 3.0:
			kit_floors = maxi(0, roundi((eave - base - KIT_HG) / FLOOR_H))
			kit_s = (eave - base) / (KIT_HG + kit_floors * FLOOR_H)
			style = _kit_style(kid, kit_floors + 1, area, seed)
			if KIT_TINTS.has(style):
				var tl: Array = KIT_TINTS[style]
				tint = tl[int(seed * 7919.0) % tl.size()]
				tint = tint.lerp(Color(0.5, 0.5, 0.5), fmod(seed * 7.3, 1.0) * 0.1)
			# The palette is authored in sRGB; the wall shaders take linear colour.
			tint = tint.srgb_to_linear()
		var kit_door := true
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
			var kit_wall := style != "" and street.has(i) and len >= 1.9
			if kit_wall:
				# Always drawn: the stone base under the ground floor and the
				# parapet band. Between them: kit modules near, a flat quad far,
				# and a shadow-only quad (set back behind the window recesses).
				var ab := Vector3(a.x, base, a.y)
				var cb := Vector3(c.x, base, c.y)
				var ae := Vector3(a.x, eave, a.y)
				var ce := Vector3(c.x, eave, c.y)
				_facade_quad(ws, f, a0, c0, cb, ab, nrm, 0.0, len, len)
				if parapet > 0.0:
					_facade_quad(ws, f, ae, ce, c1, a1, nrm, 0.0, len, len)
				var kkey := Vector2i(floori(centroid.x / KIT_TILE), floori(centroid.y / KIT_TILE))
				var back := -nrm * 0.05
				_facade_quad(_surf("walls_far", kkey), f, ab + back, cb + back, ce + back, ae + back, nrm, 0.0, len, len)
				var ext := Vector3(d.x, 0, d.y) * 0.35
				back = -nrm * 0.34
				var ss := _surf("walls_shadow", kkey)
				ss.tri(ab + back - ext, cb + back + ext, ce + back + ext, nrm)
				ss.tri(ab + back - ext, ce + back + ext, ae + back - ext, nrm)
				count["kit_modules"] += _kit_wall(style, f, a, c, len, nrm, kit_s, kit_floors, kkey, i, kit_door)
				count["kit_walls"] += 1
				kit_door = false
			else:
				_facade_quad(ws, f, a0, c0, c1, a1, nrm, 0.0, len, len)
			faces.append_array(PackedVector3Array([a0, c0, c1, a0, c1, a1]))
			count["wall_quads"] += 1
			if street.has(i) and (kid == 0 or kid == 1):
				if not kit_wall:
					_street_details(f, a, c, len, nrm, eave, key, i, count)
				_street_walls.append([a, c, nrm, base, eave, maxf(_h2(a), _h2(c)), fmod(seed * 131.0 + i * 0.381, 1.0), bi])
				if shop > 0.5 and len > 2.0:
					_shop_fronts.append([a, c, nrm, minf(_h2(a), _h2(c)), fmod(seed * 17.0 + i * 0.13, 1.0), base])
				if kid == 0 and not kit_wall and fmod(seed * 47.3, 1.0) < 0.45 and len > 4.0 and body > 9.0:
					_pilasters(a, c, len, nrm, maxf(_h2(a), _h2(c)), eave - (0.55 if parapet > 0.0 else 0.6), tint, key)
					count["pilasters"] += 2
		# Mouldings that break the extruded-box silhouette: a projecting
		# cornice at the roof line and a ledge over the ground floor.
		if (kid == 0 or kid == 1) and body > 6.0:
			_cornice(pts, flip, eave, hip, tint, key)
			count["cornices"] += 1
			# Shop buildings: the concrete canopy (saçak) over the shop fronts;
			# others: a string course.
			var gtop := base + (KIT_HG * kit_s if style != "" else FLOOR_H * 1.15)
			if shop > 0.5:
				_ledge(pts, flip, gtop - 0.12, 0.62, 0.14, Color(0.62, 0.61, 0.58).lerp(tint, 0.25), key)
			else:
				_ledge(pts, flip, gtop + 0.02, 0.18, 0.24, tint.lerp(Color(0.9, 0.88, 0.84), 0.3) * 0.92, key)
		# Roof.
		if kind == "galata_tower":
			pass
		elif hip:
			_hip_roof(pts, bd["ob"], eave, seed, key, faces)
			count["hip_roofs"] += 1
			if fmod(seed * 29.9, 1.0) < 0.6:
				_hip_chimneys(bd["ob"], eave, seed, key)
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
				var roof_y := eave
				var roof_poly := pts
				if (kid == 0 or kid == 1) and area > 120.0 and body > 11.0 and fmod(seed * 61.7, 1.0) < 0.35:
					var pent := _penthouse(pts, f, eave, key, faces)
					if not pent.is_empty():
						roof_poly = pent
						roof_y = f.base + _penthouse_top(eave - f.base)
						count["penthouses"] += 1
				if area > 60.0 and fmod(seed * 19.3, 1.0) < 0.45 and roof_poly == pts:
					_roof_tank(centroid, eave, seed, key)
					count["roof_tanks"] += 1
				if kid == 0 or kid == 1:
					count["roof_clutter"] += _roof_clutter(roof_poly, roof_y, seed, key)
		_collide(key, faces)
		count["buildings"] += 1

		match kind:
			"mosque":
				if area > 110.0:
					_add_mosque(pts, centroid, area, Vector3(0, base, 0), body, height, lead, stone, count)
			"galata_tower":
				_add_galata_roof(pts, centroid, base + body, lead, stone)

	stats.merge(count)


# --- Facade kit -------------------------------------------------------------------

static func _load_kit() -> void:
	if not _kit_meshes.is_empty() or not ResourceLoader.exists(KIT_SCENE):
		return
	var scene: PackedScene = load(KIT_SCENE)
	if scene == null:
		return
	var root := scene.instantiate()
	var mat := ShaderMaterial.new()
	mat.shader = KIT_SHADER
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for si in mi.mesh.get_surface_count():
			mi.mesh.surface_set_material(si, mat)
		_kit_meshes[String(mi.name)] = mi.mesh
	root.free()


## Architectural style of one building (stable: from its seed, size and use).
func _kit_style(kind_id: int, storeys: int, area: float, seed: float) -> String:
	var pool: Array
	if storeys <= 3 and area < 170.0:
		pool = ["ahsap", "ahsap", "sivali", "sivali", "tugla", "neoosmanli", "levanten", "ahsap"]
	elif kind_id == 1:
		pool = ["han", "han", "ofis", "modern", "levanten", "artnouveau", "brutal", "apartman80"]
	elif storeys >= 8:
		pool = ["ofis", "modern", "apartman80", "apartman60", "brutal", "modern", "apartman80"]
	else:
		pool = ["levanten", "levanten", "artnouveau", "apartman60", "apartman60", "apartman80", "apartman80",
			"sivali", "sivali", "neoosmanli", "tugla", "modern", "han", "artnouveau"]
	return pool[int(fmod(seed * 53.17, 1.0) * pool.size()) % pool.size()]


func _kit_hash(i: int, j: int, seed: float) -> float:
	var v := sin(float(i) * 12.9898 + float(j) * 78.233 + seed * 437.58) * 43758.5453
	return v - floorf(v)


## Instances the kit modules of one street wall (a -> c, outward `nrm`).
## Columns keep one type over the height (window / balcony / bay window), in a
## symmetric rhythm picked per wall. Returns the number of modules.
func _kit_wall(style: String, f: Facade, a: Vector2, c: Vector2, len: float, nrm: Vector3, scale_y: float,
		floors: int, kkey: Vector2i, edge: int, door: bool) -> int:
	var bays := maxi(1, roundi(len / KIT_W))
	var sx := len / (bays * KIT_W)
	# Modules run from c towards a so that (x, up, outward) is right-handed.
	var dir := Vector3(a.x - c.x, 0, a.y - c.y) / len
	var has_bal := _kit_meshes.has(style + "__u_balcony")
	var has_bay := _kit_meshes.has(style + "__u_bay")
	var h := fmod(f.seed * 113.0 + edge * 0.618, 1.0)
	var mode := int(h * 5.0)
	var mid := (bays - 1) / 2
	var cols := PackedInt32Array()
	cols.resize(bays)
	for i in bays:
		var m := mini(i, bays - 1 - i)
		var t := 0
		match mode:
			0: t = 1 if m % 2 == 1 else 0
			1: t = 2 if m == mid and bays >= 2 else 0
			2: t = 3 if m == mid else (1 if m % 2 == 1 else 0)
			3: t = 2 if (bays < 4 or m > 0) else 0
			_: t = 2 if m % 2 == mid % 2 else 0
		if t == 3 and (not has_bay or floors < 1 or sx < 0.8):
			t = 2
		if t == 2 and not has_bal:
			t = 0
		cols[i] = t
	var sparse_balconies := fmod(h * 3.7, 1.0) < 0.3
	var door_col := int(fmod(h * 29.0, 1.0) * bays) if door else -1
	var n := 0
	if not _kit.has(kkey):
		_kit[kkey] = {}
	var tile: Dictionary = _kit[kkey]
	for i in bays:
		var o := Vector3(c.x, f.base, c.y) + dir * (i * KIT_W * sx)
		for level in floors + 1:
			var mod := ""
			var y := 0.0
			if level == 0:
				mod = "g_door" if i == door_col else ("g_shop" if f.shop > 0.5 else "g_plain")
			else:
				y = (KIT_HG + (level - 1) * FLOOR_H) * scale_y
				var t := cols[i]
				if t == 2 and sparse_balconies and (level + int(h * 7.0)) % 2 == 1:
					t = 0
				if t == 0 and _kit_hash(i + edge * 31, level, f.seed) < 0.2:
					t = 1
				mod = KIT_TYPES[t]
			var name := style + "__" + mod
			var buf: PackedFloat32Array = tile.get(name, PackedFloat32Array())
			var rnd := _kit_hash(i * 7 + edge * 131, level * 3 + 1, f.seed)
			# MultiMesh buffer: 3x4 transform rows (basis x = dir * sx, y = up * scale, z = nrm), then custom rgba.
			buf.append_array(PackedFloat32Array([
				dir.x * sx, 0.0, nrm.x, o.x,
				0.0, scale_y, 0.0, o.y + y,
				dir.z * sx, 0.0, nrm.z, o.z,
				f.tint.r, f.tint.g, f.tint.b, rnd]))
			tile[name] = buf
			n += 1
	return n


func _flush_kit() -> void:
	for kkey: Vector2i in _kit:
		var tile: Dictionary = _kit[kkey]
		for name: String in tile:
			var buf: PackedFloat32Array = tile[name]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = _kit_meshes[name]
			mm.instance_count = buf.size() / 16
			mm.buffer = buf
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "kit_%d_%d_%s" % [kkey.x, kkey.y, name]
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ctx.buildings_root.add_child(mmi)
			_kit_nodes.append(mmi)
	_kit.clear()
	_apply_kit_range()
	if not GameSettings.settings_applied.is_connected(_apply_kit_range):
		GameSettings.settings_applied.connect(_apply_kit_range)


## Kit modules inside the range, flat facades beyond it (they overlap by a
## fade band; the flat quads sit 5 cm behind the modules).
func _apply_kit_range() -> void:
	var r: float = KIT_RANGES[clampi(int(GameSettings.gfx.get("view", 3)), 0, 3)]
	for g in _kit_nodes:
		g.visible = r > 0.0
		g.visibility_range_end = r
		g.visibility_range_end_margin = 20.0
		g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for g in _far_nodes:
		g.visibility_range_begin = maxf(0.0, r - 30.0)
		g.visibility_range_begin_margin = 15.0 if r > 0.0 else 0.0
		g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if r > 0.0 \
			else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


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


# --- Breaking the box: mouldings, roof storeys, rooftop clutter -----------------

## Footprint pushed out by `dist` (mitred corners), same vertex order.
func _outline(pts: PackedVector2Array, flip: bool, dist: float) -> PackedVector2Array:
	var n := pts.size()
	var sg := -1.0 if flip else 1.0
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		var prev := pts[(i - 1 + n) % n]
		var cur := pts[i]
		var nxt := pts[(i + 1) % n]
		var n1 := (cur - prev).orthogonal().normalized() * sg
		var n2 := (nxt - cur).orthogonal().normalized() * sg
		var m := n1 + n2
		if m.length_squared() < 1e-6:
			m = n1
		m = m.normalized()
		out[i] = cur + m * dist / maxf(0.5, m.dot(n1))
	return out


## One band of a moulding: a quad with its front along `n`.
func _ring_quad(s: Surf, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3, col: Color) -> void:
	s.tri_facing(p0, p1, p2, n)
	s.tri_facing(p0, p2, p3, n)
	s.colors.append_array(PackedColorArray([col, col, col, col, col, col]))


## Profiled cornice: bed moulding, corona (front face + soffit) and a
## weathered top sloping back to the wall. Under hip roofs it is shallower.
func _cornice(pts: PackedVector2Array, flip: bool, eave: float, hip: bool, tint: Color, key: Vector2i) -> void:
	var proj := 0.26 if hip else 0.42
	var y_bed := eave - (0.78 if hip else 0.72)
	var y0 := eave - (0.62 if hip else 0.55)
	var y1 := eave - (0.3 if hip else 0.18)
	var bed := _outline(pts, flip, proj * 0.4)
	var outer := _outline(pts, flip, proj)
	var s := _surf("roofs", key)
	var col := tint.lerp(Color(0.93, 0.91, 0.86), 0.45)
	var shade := col * 0.82
	var n := pts.size()
	var sg := -1.0 if flip else 1.0
	for i in n:
		var j := (i + 1) % n
		var a := pts[i]
		var c := pts[j]
		if a.distance_squared_to(c) < 0.25:
			continue
		var on := (c - a).orthogonal().normalized() * sg
		var nrm := Vector3(on.x, 0, on.y)
		var ba := bed[i]
		var bc := bed[j]
		var oa := outer[i]
		var oc := outer[j]
		# Bed moulding (sloped face down to the wall) under the corona.
		_ring_quad(s, Vector3(a.x, y_bed, a.y), Vector3(c.x, y_bed, c.y), Vector3(bc.x, y0, bc.y), Vector3(ba.x, y0, ba.y), (nrm - Vector3.UP * 0.5).normalized(), shade)
		# Corona soffit, face and sloping top.
		_ring_quad(s, Vector3(ba.x, y0, ba.y), Vector3(bc.x, y0, bc.y), Vector3(oc.x, y0, oc.y), Vector3(oa.x, y0, oa.y), Vector3.DOWN, shade)
		_ring_quad(s, Vector3(oa.x, y0, oa.y), Vector3(oc.x, y0, oc.y), Vector3(oc.x, y1, oc.y), Vector3(oa.x, y1, oa.y), nrm, col)
		var top_n := (nrm * 0.12 + Vector3.UP * proj).normalized()
		_ring_quad(s, Vector3(oa.x, y1, oa.y), Vector3(oc.x, y1, oc.y), Vector3(c.x, y1 + 0.12, c.y), Vector3(a.x, y1 + 0.12, a.y), top_n, col)


## Ledge over the ground floor (the shop fascia / first-floor string course).
func _ledge(pts: PackedVector2Array, flip: bool, y: float, depth: float, thick: float, col: Color, key: Vector2i) -> void:
	var outer := _outline(pts, flip, depth)
	var s := _surf("detail", key)
	var n := pts.size()
	var sg := -1.0 if flip else 1.0
	var y1 := y + thick
	for i in n:
		var j := (i + 1) % n
		var a := pts[i]
		var c := pts[j]
		if a.distance_squared_to(c) < 0.04:
			continue
		# Uphill walls bury the ledge: skip where the street is above it.
		if minf(_h2(a), _h2(c)) > y - 2.6:
			continue
		var on := (c - a).orthogonal().normalized() * sg
		var nrm := Vector3(on.x, 0, on.y)
		var oa := outer[i]
		var oc := outer[j]
		_ring_quad(s, Vector3(a.x, y, a.y), Vector3(c.x, y, c.y), Vector3(oc.x, y, oc.y), Vector3(oa.x, y, oa.y), Vector3.DOWN, col * 0.8)
		_ring_quad(s, Vector3(oa.x, y, oa.y), Vector3(oc.x, y, oc.y), Vector3(oc.x, y1, oc.y), Vector3(oa.x, y1, oa.y), nrm, col)
		_ring_quad(s, Vector3(oa.x, y1, oa.y), Vector3(oc.x, y1, oc.y), Vector3(c.x, y1 + 0.03, c.y), Vector3(a.x, y1 + 0.03, a.y), Vector3.UP, col * 0.9)


## Flat pilasters framing a street facade at both ends.
func _pilasters(a: Vector2, c: Vector2, len: float, nrm: Vector3, y0: float, y1: float, tint: Color, key: Vector2i) -> void:
	var s := _surf("detail", key)
	var d := (c - a) / len
	var out := Vector2(nrm.x, nrm.z)
	var col := tint.lerp(Color(0.92, 0.9, 0.85), 0.35)
	var half_w := 0.32
	for t: float in [half_w, len - half_w]:
		var m := a + d * t
		var cen := Vector3(m.x + out.x * 0.07, (y0 + y1) * 0.5, m.y + out.y * 0.07)
		_obox(s, cen, Vector3(d.x, 0, d.y) * half_w, Vector3(0, (y1 - y0) * 0.5, 0), nrm * 0.07, col, 3)


## Oriented box from its centre and three half-extent vectors.
## `skip` bits: 1 = -ay face (bottom), 2 = -az face (back).
func _obox(s: Surf, c: Vector3, ax: Vector3, ay: Vector3, az: Vector3, col: Color, skip := 0) -> void:
	for ai in 3:
		var axis: Array = [[ax, ay, az], [ay, az, ax], [az, ax, ay]][ai]
		var n: Vector3 = axis[0]
		var u: Vector3 = axis[1]
		var v: Vector3 = axis[2]
		for sgn: float in [1.0, -1.0]:
			if sgn < 0.0 and ((ai == 1 and skip & 1) or (ai == 2 and skip & 2)):
				continue
			var fc := c + n * sgn
			var nn := n.normalized() * sgn
			s.tri_facing(fc - u - v, fc + u - v, fc + u + v, nn)
			s.tri_facing(fc - u - v, fc + u + v, fc - u + v, nn)
			for k in 6:
				s.colors.append(col)


## Penthouse top (metres above the building base) aligned to the storey grid
## so the facade shader puts one row of windows in it.
func _penthouse_top(v_eave: float) -> float:
	var k := ceilf(v_eave / FLOOR_H - 0.2)
	return (k + 1.0) * FLOOR_H + 0.9


## Set-back roof storey (çatı katı) on a flat roof. Returns its footprint.
func _penthouse(pts: PackedVector2Array, f: Facade, eave: float, key: Vector2i, faces: PackedVector3Array) -> PackedVector2Array:
	var inset := Geometry2D.offset_polygon(pts, -2.0, Geometry2D.JOIN_MITER)
	if inset.size() != 1:
		return PackedVector2Array()
	var q: PackedVector2Array = inset[0]
	var qa := 0.0
	for i in q.size():
		var j := (i + 1) % q.size()
		qa += q[i].x * q[j].y - q[j].x * q[i].y
	if absf(qa) * 0.5 < 40.0:
		return PackedVector2Array()
	var qflip := qa < 0.0
	var top := f.base + _penthouse_top(eave - f.base)
	var pf := Facade.new()
	pf.base = f.base
	pf.height = top - f.base
	pf.kind = f.kind
	pf.shop = 0.0
	pf.seed = fmod(f.seed + 0.37, 1.0)
	pf.tint = f.tint.lerp(Color(0.92, 0.9, 0.86), 0.25)
	var ws := _surf("walls", key)
	for i in q.size():
		var a := q[i]
		var c := q[(i + 1) % q.size()]
		if qflip:
			var tmp := a
			a = c
			c = tmp
		var len := a.distance_to(c)
		if len < 0.05:
			continue
		var d := (c - a) / len
		var nrm := Vector3(d.y, 0, -d.x)
		var a0 := Vector3(a.x, eave, a.y)
		var c0 := Vector3(c.x, eave, c.y)
		var c1 := Vector3(c.x, top, c.y)
		var a1 := Vector3(a.x, top, a.y)
		_facade_quad(ws, pf, a0, c0, c1, a1, nrm, 0.0, len, len)
		faces.append_array(PackedVector3Array([a0, c0, c1, a0, c1, a1]))
	var rs := _surf("roofs", key)
	var roof_col := Color(0.4, 0.39, 0.37)
	var tri := Geometry2D.triangulate_polygon(q)
	for t in range(0, tri.size() - 2, 3):
		var ra := Vector3(q[tri[t]].x, top, q[tri[t]].y)
		var rb := Vector3(q[tri[t + 1]].x, top, q[tri[t + 1]].y)
		var rc := Vector3(q[tri[t + 2]].x, top, q[tri[t + 2]].y)
		if rs.tri_facing(ra, rb, rc, Vector3.UP):
			faces.append_array(PackedVector3Array([ra, rc, rb]))
		else:
			faces.append_array(PackedVector3Array([ra, rb, rc]))
		rs.colors.append_array(PackedColorArray([roof_col, roof_col, roof_col]))
	return q


## Istanbul roofscape: satellite dishes (all aimed the same way, south-south-
## east and ~40° up), solar water heaters facing south, chimneys and TV
## aerials. Returns how many pieces were placed.
func _roof_clutter(poly: PackedVector2Array, y: float, seed: float, key: Vector2i) -> int:
	var inset := Geometry2D.offset_polygon(poly, -1.1)
	if inset.size() != 1:
		return 0
	var q: PackedVector2Array = inset[0]
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in q:
		lo = lo.min(p)
		hi = hi.max(p)
	var s := _surf("detail", key)
	var placed := 0
	var used: Array[Vector2] = []
	var h := seed
	var items: Array[int] = []
	if fmod(seed * 7.77, 1.0) < 0.65:
		items.append(0)
		if fmod(seed * 3.3, 1.0) < 0.5:
			items.append(0)
	if fmod(seed * 5.51, 1.0) < 0.4:
		items.append(1)
	if fmod(seed * 9.13, 1.0) < 0.5:
		items.append(2)
	if fmod(seed * 2.71, 1.0) < 0.3:
		items.append(3)
	for item in items:
		for attempt in 6:
			h = fmod(h * 97.31 + 0.1234, 1.0)
			var h2 := fmod(h * 31.7 + 0.37, 1.0)
			var p := Vector2(lerpf(lo.x, hi.x, h), lerpf(lo.y, hi.y, h2))
			if not Geometry2D.is_point_in_polygon(p, q):
				continue
			var clear := true
			for o in used:
				if o.distance_to(p) < 1.6:
					clear = false
					break
			if not clear:
				continue
			used.append(p)
			match item:
				0:
					_sat_dish(s, Vector3(p.x, y, p.y), 0.32 + 0.18 * h2)
				1:
					_solar_heater(s, Vector3(p.x, y, p.y))
				2:
					_chimney(s, Vector3(p.x, y, p.y), 1.0 + h2, h)
				3:
					_aerial(s, Vector3(p.x, y, p.y), h2)
			placed += 1
			break
	return placed


func _sat_dish(s: Surf, foot: Vector3, r: float) -> void:
	var grey := Color(0.82, 0.82, 0.8)
	_obox(s, foot + Vector3(0, 0.45, 0), Vector3(0.03, 0, 0), Vector3(0, 0.45, 0), Vector3(0, 0, 0.03), Color(0.3, 0.3, 0.32))
	var az := deg_to_rad(20.0)
	var el := deg_to_rad(40.0)
	var dir := Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el))
	var right := dir.cross(Vector3.UP).normalized()
	var up := right.cross(dir).normalized()
	var c := foot + Vector3(0, 0.95, 0) + dir * 0.05
	var seg := 10
	var depth := r * 0.28
	var apex := c - dir * depth
	for i in seg:
		var t0 := TAU * i / seg
		var t1 := TAU * (i + 1) / seg
		var p0 := c + (right * cos(t0) + up * sin(t0)) * r
		var p1 := c + (right * cos(t1) + up * sin(t1)) * r
		s.tri_facing(apex, p0, p1, dir)
		s.tri_facing(apex, p0, p1, -dir)
		s.colors.append_array(PackedColorArray([grey, grey, grey, grey * 0.85, grey * 0.85, grey * 0.85]))
	# LNB arm.
	_obox(s, c + dir * r * 0.45, dir * r * 0.45, right * 0.015, up * 0.015, Color(0.2, 0.2, 0.22))


func _solar_heater(s: Surf, foot: Vector3) -> void:
	# Collector tilted 40° towards the south (+Z), its tank along the top edge.
	var tilt := deg_to_rad(40.0)
	var slope := Vector3(0, sin(tilt), -cos(tilt)) # up the panel
	var nrm := Vector3(0, cos(tilt), sin(tilt))
	var c := foot + Vector3(0, 0.15, 0) + slope * 0.95
	_obox(s, c, Vector3(1.0, 0, 0), slope * 0.95, nrm * 0.04, Color(0.06, 0.08, 0.14))
	var frame := Color(0.55, 0.56, 0.58)
	var top := foot + Vector3(0, 0.15, 0) + slope * 1.9
	for x: float in [-0.9, 0.9]:
		var leg_h := top.y - foot.y
		_obox(s, Vector3(top.x + x, foot.y + leg_h * 0.5, top.z), Vector3(0.025, 0, 0), Vector3(0, leg_h * 0.5, 0), Vector3(0, 0, 0.025), frame)
	var tank := top + Vector3(0, 0.22, 0) + nrm * 0.12
	_obox(s, tank, Vector3(1.05, 0, 0), Vector3(0, 0.24, 0), Vector3(0, 0, 0.24), Color(0.88, 0.88, 0.86))


func _chimney(s: Surf, foot: Vector3, tall: float, h: float) -> void:
	var col := Color(0.55, 0.32, 0.24) if h < 0.5 else Color(0.72, 0.7, 0.66)
	_obox(s, foot + Vector3(0, tall * 0.5, 0), Vector3(0.28, 0, 0), Vector3(0, tall * 0.5, 0), Vector3(0, 0, 0.28), col)
	_obox(s, foot + Vector3(0, tall + 0.05, 0), Vector3(0.36, 0, 0), Vector3(0, 0.05, 0), Vector3(0, 0, 0.36), col * 0.8)
	_obox(s, foot + Vector3(0, tall + 0.18, 0), Vector3(0.12, 0, 0), Vector3(0, 0.08, 0), Vector3(0, 0, 0.12), Color(0.25, 0.25, 0.26))


func _aerial(s: Surf, foot: Vector3, h: float) -> void:
	var col := Color(0.42, 0.43, 0.45)
	var tall := 2.2 + h
	_obox(s, foot + Vector3(0, tall * 0.5, 0), Vector3(0.025, 0, 0), Vector3(0, tall * 0.5, 0), Vector3(0, 0, 0.025), col)
	var dir := Vector3(sin(h * 6.0), 0, cos(h * 6.0))
	var side := Vector3(dir.z, 0, -dir.x)
	_obox(s, foot + Vector3(0, tall - 0.1, 0), dir * 0.8, Vector3(0, 0.015, 0), side * 0.015, col)
	for k in 5:
		var off := dir * (-0.7 + k * 0.35)
		var w := 0.45 - k * 0.06
		_obox(s, foot + Vector3(0, tall - 0.1, 0) + off, side * w, Vector3(0, 0.012, 0), dir * 0.012, col)


## Chimneys rising through a hip roof near its ridge.
func _hip_chimneys(ob: Array, eave: float, seed: float, key: Vector2i) -> void:
	var c := Vector2(ob[0], ob[1])
	var u := Vector2(ob[2], ob[3]).normalized()
	var L: float = ob[4]
	var W: float = ob[5]
	var pitch := 0.48 + 0.14 * fmod(seed * 13.0, 1.0)
	var rise := W * 0.5 * pitch
	var s := _surf("detail", key)
	var count := 1 + int(fmod(seed * 3.7, 1.0) < 0.5)
	for k in count:
		var t := (fmod(seed * (11.0 + k * 7.0), 1.0) - 0.5) * maxf(0.0, L - W * 0.6)
		var side := (fmod(seed * (5.0 + k), 1.0) - 0.5) * W * 0.25
		var p := c + u * t + u.orthogonal() * side
		# Roof surface height above p: the hip falls off away from the ridge.
		var y_roof := eave + rise * (1.0 - absf(side) / (W * 0.5))
		var tall := (y_roof - eave) + 0.9
		var col := Color(0.55, 0.32, 0.24) if fmod(seed * 17.0 + k, 1.0) < 0.6 else Color(0.74, 0.72, 0.68)
		var ax := Vector3(u.x, 0, u.y)
		var az := Vector3(-u.y, 0, u.x)
		_obox(s, Vector3(p.x, eave + tall * 0.5, p.y), ax * 0.3, Vector3(0, tall * 0.5, 0), az * 0.3, col)
		_obox(s, Vector3(p.x, eave + tall + 0.05, p.y), ax * 0.38, Vector3(0, 0.05, 0), az * 0.38, col * 0.8)


# --- Washing lines and Turkish flags ------------------------------------------------

const CLOTH_SHADER := preload("res://assets/materials/shaders/cloth_line.gdshader")
const LAUNDRY_COLORS := [
	Color(0.92, 0.92, 0.9), Color(0.9, 0.9, 0.86), Color(0.55, 0.72, 0.9), Color(0.85, 0.2, 0.2),
	Color(0.95, 0.8, 0.25), Color(0.9, 0.55, 0.7), Color(0.18, 0.22, 0.4), Color(0.35, 0.6, 0.35),
	Color(0.95, 0.6, 0.3), Color(0.6, 0.45, 0.75), Color(0.3, 0.3, 0.32), Color(0.5, 0.7, 0.75),
]


## Lines strung across narrow streets between facing apartments, lines on
## brackets outside windows, flags on balcony poles and the odd big flag
## hung down a facade. All placement is seeded, not data.
func _build_laundry_and_flags() -> void:
	var n := _street_walls.size()
	if n == 0:
		return
	var count := {"laundry_lines": 0, "laundry_pieces": 0, "flags": 0, "facade_flags": 0}
	# Grid of wall midpoints for the facing-wall search.
	var cell := 16.0
	var grid := {}
	for wi in n:
		var w: Array = _street_walls[wi]
		var m: Vector2 = (w[0] + w[1]) * 0.5
		var gk := Vector2i(floori(m.x / cell), floori(m.y / cell))
		if not grid.has(gk):
			grid[gk] = []
		grid[gk].append(wi)
	var paired := {}
	for wi in n:
		var w: Array = _street_walls[wi]
		var a: Vector2 = w[0]
		var c: Vector2 = w[1]
		var nrm: Vector3 = w[2]
		var base: float = w[3]
		var eave: float = w[4]
		var ground: float = w[5]
		var h: float = w[6]
		var len := a.distance_to(c)
		if len < 3.0:
			continue
		var d := (c - a) / len
		var out := Vector2(nrm.x, nrm.z)
		var m := (a + c) * 0.5
		# 1) Across the street.
		if h < 0.3 and not paired.has(wi):
			var best := -1
			var best_along := INF
			var gk := Vector2i(floori(m.x / cell), floori(m.y / cell))
			for gx in range(-1, 2):
				for gz in range(-1, 2):
					for oi: int in grid.get(gk + Vector2i(gx, gz), []):
						if oi == wi or paired.has(oi):
							continue
						var o: Array = _street_walls[oi]
						if o[7] == w[7]:
							continue
						var on: Vector3 = o[2]
						if nrm.dot(on) > -0.9:
							continue
						var om: Vector2 = (o[0] + o[1]) * 0.5
						var v := om - m
						var along := v.dot(out)
						if along < 3.5 or along > 12.0:
							continue
						var lat := absf(v.dot(d))
						var olen: float = (o[0] as Vector2).distance_to(o[1])
						if lat > minf(len, olen) * 0.5 - 0.8:
							continue
						if along < best_along:
							best_along = along
							best = oi
			if best >= 0:
				var o: Array = _street_walls[best]
				paired[wi] = true
				paired[best] = true
				var y_lo := maxf(ground, o[5]) + 4.2
				var y_hi := minf(eave, o[4]) - 1.2
				var lines := 1 + int(fmod(h * 37.0, 1.0) < 0.5) + int(fmod(h * 53.0, 1.0) < 0.25)
				for li in lines:
					var y := y_lo + FLOOR_H * (li + floorf(fmod(h * 11.0, 1.0) * 2.0))
					if y > y_hi:
						break
					var t := clampf(len * 0.5 + (fmod(h * (7.0 + li * 3.0), 1.0) - 0.5) * len * 0.5, 0.8, len - 0.8)
					var p0 := a + d * t + out * 0.08
					var p1 := p0 + out * (best_along - 0.16)
					count["laundry_pieces"] += _wash_line(Vector3(p0.x, y, p0.y), Vector3(p1.x, y - 0.3, p1.y), fmod(h * 97.0 + li * 0.37, 1.0))
					laundry_spots.append([Vector3((p0.x + p1.x) * 0.5, y, (p0.y + p1.y) * 0.5), Vector3(nrm.z, 0, -nrm.x)])
					_rope_bracket(Vector3(p0.x, y, p0.y), nrm)
					count["laundry_lines"] += 1
		# 2) Bracket line outside a window (parallel to the wall).
		var storeys := floori((eave - base - 0.9) / FLOOR_H)
		if h > 0.3 and h < 0.52 and storeys >= 3 and len >= 4.0:
			var s := 1 + int(fmod(h * 19.0, 1.0) * (storeys - 2))
			var y := base + s * FLOOR_H + 0.55
			if y > ground + 3.8 and y < eave - 1.0:
				var w_len := minf(len - 1.0, 2.2 + 1.6 * fmod(h * 29.0, 1.0))
				var t0 := clampf(len * fmod(h * 41.0, 1.0) - w_len * 0.5, 0.5, len - w_len - 0.5)
				var p0 := a + d * t0 + out * 0.5
				var p1 := p0 + d * w_len
				count["laundry_pieces"] += _wash_line(Vector3(p0.x, y + 1.5, p0.y), Vector3(p1.x, y + 1.5, p1.y), fmod(h * 71.0, 1.0))
				for e: Vector2 in [p0, p1]:
					var wall := e - out * 0.5
					var det := _surf("detail", _tile(e))
					_obox(det, Vector3((wall.x + e.x) * 0.5, y + 1.5, (wall.y + e.y) * 0.5), Vector3(out.x, 0, out.y) * 0.27,
						Vector3(0, 0.02, 0), Vector3(d.x, 0, d.y) * 0.02, Color(0.3, 0.3, 0.32))
				count["laundry_lines"] += 1
		# 3) Flag on a balcony pole.
		if h > 0.52 and h < 0.6 and storeys >= 2:
			var s := 1 + int(fmod(h * 23.0, 1.0) * mini(storeys - 1, 3))
			var y := base + s * FLOOR_H + 1.0
			if y > ground + 3.6 and y < eave - 1.5:
				var t := clampf(len * fmod(h * 61.0, 1.0), 0.6, len - 0.6)
				var foot := a + d * t
				_pole_flag(Vector3(foot.x, y, foot.y), nrm, Vector3(d.x, 0, d.y), 0.7 + 0.3 * fmod(h * 5.0, 1.0), h * 40.0)
				_keep_sample("flag_sample", Vector3(foot.x, y, foot.y), nrm)
				count["flags"] += 1
		# 4) Large flag hung down the facade.
		if h > 0.985 and len >= 7.0 and storeys >= 4:
			var G := 2.0 if len < 12.0 else 3.0
			var top := eave - 1.0
			if top - G * 1.5 > ground + 3.8:
				# Hoist on the viewer's left: wall u may run either way.
				var along := Vector3(d.x, 0, d.y)
				var t := len * 0.5 - G * 0.75
				if along.dot((-nrm).cross(Vector3.UP)) < 0.0:
					along = -along
					t = len * 0.5 + G * 0.75
				var c0 := a + d * t + out * 0.06
				_facade_flag(Vector3(c0.x, top, c0.y), nrm, along, G, h * 17.0)
				count["facade_flags"] += 1
	_street_walls.clear()
	stats.merge(count)


## Remembers the example nearest the region spawn (for preview shots / tests):
## stats[name] = [position, facing].
func _keep_sample(name: String, p: Vector3, facing: Vector3) -> void:
	var sp: Array = data.get("player_spawn", {}).get("position", [0, 0, 0])
	var spawn := Vector2(float(sp[0]), float(sp[2]))
	var d := Vector2(p.x, p.z).distance_to(spawn)
	if not stats.has(name) or d < float(stats[name + "_d"]):
		stats[name] = [p, facing]
		stats[name + "_d"] = d


## A sagging rope from p0 to p1 hung with laundry. Returns pieces hung.
func _wash_line(p0: Vector3, p1: Vector3, h: float) -> int:
	var key := _tile(Vector2((p0.x + p1.x) * 0.5, (p0.z + p1.z) * 0.5))
	var s := _surf("cloth", key)
	var span := Vector2(p1.x - p0.x, p1.z - p0.z)
	var L := span.length()
	if L < 1.0:
		return 0
	var dir := Vector3(span.x, 0, span.y) / L
	var side := Vector3(dir.z, 0, -dir.x)
	var sag := 0.04 * L + 0.1
	var rope_col := Color(0.55, 0.55, 0.52)
	var segs := 8
	for k in segs:
		var u0 := float(k) / segs
		var u1 := float(k + 1) / segs
		var q0 := _rope_point(p0, p1, sag, u0)
		var q1 := _rope_point(p0, p1, sag, u1)
		_cloth_quad(s, q0, q1, q1 - Vector3(0, 0.025, 0), q0 - Vector3(0, 0.025, 0), side, rope_col, 4.0, 0.0, Vector2(u0, 0), Vector2(u1, 1))
	# Laundry along it.
	var x := 0.3 + fmod(h * 3.1, 1.0) * 0.4
	var pieces := 0
	var r := h
	while x < L - 0.5:
		r = fmod(r * 87.13 + 0.271, 1.0)
		var kind := int(r * 6.0)
		var w := 0.5
		var hh := 0.6
		var t := 0.0
		match kind:
			0:
				w = 0.55 + 0.25 * r
				hh = 0.75
				t = 1.0 # shirt
			1:
				w = 0.42
				hh = 0.95
				t = 2.0 # trousers
			2:
				w = 1.1 + 0.6 * r
				hh = 1.1 + 0.4 * r
				t = 0.0 # sheet
			3:
				w = 0.5
				hh = 0.85
				t = 5.0 # striped towel
			4:
				w = 0.18
				hh = 0.3
				t = 0.0 # socks
			_:
				w = 0.45 + 0.2 * r
				hh = 0.55
				t = 0.0 # towel
		if x + w > L - 0.3:
			break
		if fmod(r * 13.0, 1.0) > 0.15:
			var col: Color = LAUNDRY_COLORS[int(fmod(r * 7919.0, 1.0) * LAUNDRY_COLORS.size())]
			var u0 := x / L
			var u1 := (x + w) / L
			var q0 := _rope_point(p0, p1, sag, u0)
			var q1 := _rope_point(p0, p1, sag, u1)
			_cloth_quad(s, q0, q1, q1 - Vector3(0, hh, 0), q0 - Vector3(0, hh, 0), side, col, t, r * 6.28, Vector2(0, 0), Vector2(1, 1))
			pieces += 1
		x += w + 0.08 + 0.25 * fmod(r * 5.7, 1.0)
	return pieces


func _rope_point(p0: Vector3, p1: Vector3, sag: float, u: float) -> Vector3:
	return p0.lerp(p1, u) - Vector3(0, sag * 4.0 * u * (1.0 - u), 0)


## Quad a-b (top edge, left to right) c-d (bottom edge, right to left) for the
## cloth shader: UV from uv0 (top-left) to uv1 (bottom-right), UV2 = (type, phase).
func _cloth_quad(s: Surf, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color, type: float, phase: float, uv0: Vector2, uv1: Vector2) -> void:
	s.tri(a, b, c, n)
	s.tri(a, c, d, n)
	s.uv.append_array(PackedVector2Array([uv0, Vector2(uv1.x, uv0.y), uv1, uv0, uv1, Vector2(uv0.x, uv1.y)]))
	for k in 6:
		s.uv2.append(Vector2(type, phase))
		s.colors.append(col)


func _rope_bracket(p: Vector3, nrm: Vector3) -> void:
	var det := _surf("detail", _tile(Vector2(p.x, p.z)))
	_obox(det, p - nrm * 0.04, nrm * 0.06, Vector3(0, 0.04, 0), Vector3(nrm.z, 0, -nrm.x) * 0.03, Color(0.3, 0.3, 0.32))


## Turkish flag on a pole slanting out of a balcony / window (35° up).
## G = flag width (m).
func _pole_flag(foot: Vector3, nrm: Vector3, along: Vector3, G: float, phase: float) -> void:
	var th := deg_to_rad(35.0)
	var P := (nrm * cos(th) + Vector3.UP * sin(th)).normalized()
	var D := (nrm * sin(th) - Vector3.UP * cos(th)).normalized()
	var pole_len := G + 0.7
	var tip := foot + P * pole_len
	var det := _surf("detail", _tile(Vector2(foot.x, foot.z)))
	_obox(det, foot + P * pole_len * 0.5, P * pole_len * 0.5, along * 0.018, P.cross(along).normalized() * 0.018, Color(0.85, 0.85, 0.82))
	# Gold finial.
	_obox(det, tip + P * 0.05, P * 0.05, along * 0.035, P.cross(along).normalized() * 0.035, Color(0.8, 0.62, 0.2))
	var s := _surf("cloth", _tile(Vector2(foot.x, foot.z)))
	# Hoist along the pole from the tip; fly hangs along D. 8 strips so it waves.
	var top := tip - P * 0.04
	var bot := top - P * G
	var L := 1.5 * G
	var strips := 8
	for k in strips:
		var u0 := float(k) / strips
		var u1 := float(k + 1) / strips
		_cloth_quad(s, top + D * L * u0, top + D * L * u1, bot + D * L * u1, bot + D * L * u0, along, Color.WHITE, 3.0, phase,
			Vector2(u0, 0), Vector2(u1, 1))


## Big flag hung flat down a facade from under the cornice (hoist on the left).
func _facade_flag(top_left: Vector3, nrm: Vector3, along: Vector3, G: float, phase: float) -> void:
	var s := _surf("cloth", _tile(Vector2(top_left.x, top_left.z)))
	var L := 1.5 * G
	# Hung landscape: length along the wall, width downwards.
	var strips := 6
	for k in strips:
		var u0 := float(k) / strips
		var u1 := float(k + 1) / strips
		var a := top_left + along * L * u0
		var b := top_left + along * L * u1
		_cloth_quad(s, a, b, b - Vector3(0, G, 0), a - Vector3(0, G, 0), nrm, Color.WHITE, 6.0, phase, Vector2(u0, 0), Vector2(u1, 1))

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
		if minaret and h > 15.0:
			_ezan_mark(Vector3(centroid.x, base + h * 0.78, centroid.y))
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
	# Drum windows, weight turrets and the alem: one combined mesh.
	var axis := 0.0
	var longest := 0.0
	for i in pts.size():
		var e := pts[(i + 1) % pts.size()] - pts[i]
		if e.length_squared() > longest:
			longest = e.length_squared()
			axis = atan2(e.y, e.x)
	_add_node(_mosque_detail_mesh(r, drum.height, axis, lead, stone), top, "MosqueDetail")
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
	var t := float(roundi(tall * 0.5) * 2)
	_add_node(_minaret_mesh(t, lead, stone), foot, "Minaret")
	_ezan_mark(foot + Vector3(0, _serefe_y(t) + 1.0, 0))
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
	var cloth_mat := ShaderMaterial.new()
	cloth_mat.shader = CLOTH_SHADER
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
				"walls_far":
					_far_nodes.append(_add_mesh(ctx.buildings_root, name, s.to_mesh(facade, false, true), true))
				"walls_shadow":
					var proxy := _add_mesh(ctx.buildings_root, name, s.to_mesh(detail_mat), true)
					proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
					_kit_nodes.append(proxy)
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
				"cloth":
					_add_mesh(ctx.buildings_root, name, s.to_mesh(cloth_mat, true, false, true), true, DETAIL_RANGE * 0.8)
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
	_night_pools = NightLightDecals.new()
	_night_pools.name = "NightLightPools"
	ctx.lights_root.add_child(_night_pools)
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
		_night_pools.add_pool(xf * bulb, pos.y, 10.0, Color(1.0, 0.76, 0.46), 1.4)
		n += 1
	var wl: Array = data.get("wall_lights", [])
	for i in range(0, wl.size() - 2, 3):
		var x: float = wl[i]
		var z: float = wl[i + 2]
		ctx.add_light(Vector3(x, height_at(x, z) + float(wl[i + 1]), z), "street_lamp", Color(1.0, 0.8, 0.55), 0.8, 10.0)
		_night_pools.add_pool(Vector3(x, 0, z), height_at(x, z), 6.5, Color(1.0, 0.8, 0.55), 1.0)
	# Streets OSM maps without lamps (most of Beyoğlu's lanes, İstiklal):
	# facade-mounted fixtures every ~24 m where no mapped lamp is near.
	var lit := {}
	for lp: Dictionary in ctx.light_points:
		var q: Vector3 = lp["position"]
		lit[Vector2i(floori(q.x / 12.0), floori(q.z / 12.0))] = true
	var filler := 0
	for rd: Dictionary in data.get("roads", []):
		if not (rd.get("k", "") in ["pedestrian", "living_street", "residential", "primary", "secondary", "tertiary", "unclassified"]):
			continue
		var rp: Array = rd["p"]
		var carry := 12.0
		for k in range(0, rp.size() - 2, 2):
			var p0 := Vector2(rp[k], rp[k + 1])
			var p1 := Vector2(rp[k + 2], rp[k + 3])
			var seg := p0.distance_to(p1)
			var t := carry
			while t < seg:
				var q := p0.lerp(p1, t / seg)
				var cell := Vector2i(floori(q.x / 12.0), floori(q.y / 12.0))
				var near := false
				for dx in range(-1, 2):
					for dz in range(-1, 2):
						if lit.has(cell + Vector2i(dx, dz)):
							near = true
				if not near:
					var gy := height_at(q.x, q.y)
					ctx.add_light(Vector3(q.x, gy + 5.0, q.y), "street_lamp", Color(1.0, 0.82, 0.58), 0.9, 12.0)
					_night_pools.add_pool(Vector3(q.x, 0, q.y), gy, 8.0, Color(1.0, 0.8, 0.55), 1.0)
					lit[cell] = true
					filler += 1
				t += 24.0
			carry = t - seg
	stats["filler_lights"] = filler
	# Shop windows spill light onto the pavement (warm or cool white).
	for sf: Array in _shop_fronts:
		var a: Vector2 = sf[0]
		var c: Vector2 = sf[1]
		var nrm: Vector3 = sf[2]
		var g: float = sf[3]
		# Only where the shop floor is at street level (not buried uphill).
		if g > float(sf[5]) + 1.6:
			continue
		var h: float = sf[4]
		var col := Color(1.0, 0.86, 0.66) if h < 0.65 else Color(0.82, 0.9, 1.0)
		_night_pools.add_spill(Vector3(a.x, g, a.y), Vector3(c.x, g, c.y), nrm, g, 5.0, col, 1.1)
	_shop_fronts.clear()
	stats["lamps"] = n
	stats["wall_lights"] = wl.size() / 3
	stats["night_pools"] = _night_pools.count()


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


# --- Ottoman minaret / mosque details (procedural combined meshes) -------------

var _minaret_meshes: Dictionary = {} # quantised height (int) -> ArrayMesh
var _ezan_marks: Dictionary = {} # Vector2i (5 m grid) -> Marker3D
var _crescent: ArrayMesh
var _alem_gold: Material
var _glow_mat: Material
var _window_mat: Material


## Height of the (lowest) şerefe balcony floor on a minaret of height t.
func _serefe_y(t: float) -> float:
	return t * 0.74


## Ezan loudspeaker marker (EzanSystem looks the group up). One per minaret:
## OSM minarets come in several parts, the tallest part wins.
func _ezan_mark(pos: Vector3) -> void:
	var key := Vector2i(roundi(pos.x / 5.0), roundi(pos.z / 5.0))
	var m: Marker3D = _ezan_marks.get(key)
	if m != null:
		if m.position.y < pos.y:
			m.position = pos
		return
	m = Marker3D.new()
	m.name = "EzanSpeaker"
	m.position = pos
	m.add_to_group("ezan_speaker")
	ctx.buildings_root.add_child(m)
	_ezan_marks[key] = m


func _cyl(top_r: float, bot_r: float, h: float, seg: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top_r
	c.bottom_radius = bot_r
	c.height = h
	c.radial_segments = seg
	c.rings = 0
	return c


func _sph(r: float, seg: int, rings: int, hemi := false) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r if hemi else r * 2.0
	s.is_hemisphere = hemi
	s.radial_segments = seg
	s.rings = rings
	return s


func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


## Cylinder from y0 to y0 + h (the primitive is centred on its origin).
func _put_cyl(st: SurfaceTool, top_r: float, bot_r: float, y0: float, h: float, seg: int, rot := 0.0) -> void:
	if h <= 0.01:
		return
	st.append_from(_cyl(top_r, bot_r, h, seg), 0, Transform3D(Basis(Vector3.UP, rot), Vector3(0, y0 + h * 0.5, 0)))


func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _commit(st: SurfaceTool, mat: Material, mesh: ArrayMesh) -> void:
	st.set_material(mat)
	st.commit(mesh)


func _gold() -> Material:
	if _alem_gold == null:
		_alem_gold = _gold_material()
	return _alem_gold


func _night_glow() -> Material:
	if _glow_mat == null:
		var m := ShaderMaterial.new()
		m.shader = load("res://assets/materials/shaders/night_glow.gdshader")
		m.set_shader_parameter("color", Color(1.0, 0.86, 0.58))
		m.set_shader_parameter("energy", 4.0)
		_glow_mat = m
	return _glow_mat


func _dark_window() -> Material:
	if _window_mat == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.06, 0.065, 0.075)
		m.roughness = 0.35
		m.metallic = 0.2
		_window_mat = m
	return _window_mat


## Flat two-sided crescent of unit outer radius in the XY plane, horns up:
## outer circle (R = 1) minus inner circle (0.8 R, centre raised 0.35 R).
func _crescent_mesh() -> ArrayMesh:
	if _crescent != null:
		return _crescent
	var big_r := 1.0
	var small_r := 0.8
	var d := 0.35
	var hy := (big_r * big_r - small_r * small_r + d * d) / (2.0 * d)
	var hx := sqrt(maxf(big_r * big_r - hy * hy, 0.0))
	var a0 := atan2(hy, hx) # outer arc start (right horn)
	var b0 := atan2(hy - d, hx) # inner arc start
	var seg := 16
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tans := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for side in 2:
		var nz := 1.0 if side == 0 else -1.0
		var first := verts.size()
		for k in seg + 1:
			var u := float(k) / seg
			var pa := a0 - u * (PI + 2.0 * a0)
			var pb := b0 - u * (PI + 2.0 * b0)
			verts.append(Vector3(cos(pa) * big_r, sin(pa) * big_r, 0.0))
			verts.append(Vector3(cos(pb) * small_r, d + sin(pb) * small_r, 0.0))
			for q in 2:
				norms.append(Vector3(0, 0, nz))
				tans.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 1.0]))
				uvs.append(Vector2(u, float(q)))
		for k in seg:
			var o := first + k * 2
			# Outer o, inner o + 1, next outer o + 2, next inner o + 3.
			if side == 0:
				idx.append_array(PackedInt32Array([o, o + 2, o + 1, o + 1, o + 2, o + 3]))
			else:
				idx.append_array(PackedInt32Array([o, o + 1, o + 2, o + 1, o + 3, o + 2]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TANGENT] = tans
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	_crescent = ArrayMesh.new()
	_crescent.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return _crescent


## Alem (gilded finial): rod, two spheres and the crescent, rod foot at `at`.
func _alem(st: SurfaceTool, at: Vector3, s: float, yaw: float) -> void:
	st.append_from(_cyl(0.035 * s, 0.06 * s, 1.5 * s, 6), 0, Transform3D(Basis.IDENTITY, at + Vector3(0, 0.75 * s, 0)))
	st.append_from(_sph(0.2 * s, 10, 5), 0, Transform3D(Basis.IDENTITY, at + Vector3(0, 0.5 * s, 0)))
	st.append_from(_sph(0.14 * s, 8, 4), 0, Transform3D(Basis.IDENTITY, at + Vector3(0, 0.95 * s, 0)))
	var cr := 0.36 * s
	var b := Basis(Vector3.UP, yaw).scaled(Vector3(cr, cr, cr))
	st.append_from(_crescent_mesh(), 0, Transform3D(b, at + Vector3(0, 1.5 * s + cr * 0.92, 0)))


## Şerefe balcony with its floor at y: stepped (muqarnas-like) corbel, floor
## slab, railing band, top moulding and a night light ring.
func _serefe(stone: SurfaceTool, glow: SurfaceTool, y: float, r: float) -> void:
	_put_cyl(stone, r + 0.42, r - 0.02, y - 1.5, 0.8, 16)
	_put_cyl(stone, r + 0.9, r + 0.3, y - 0.72, 0.72, 16)
	_put_cyl(stone, r + 1.0, r + 1.0, y, 0.18, 16)
	_put_cyl(stone, r + 0.9, r + 0.9, y + 0.18, 0.95, 16)
	_put_cyl(stone, r + 1.0, r + 0.96, y + 1.13, 0.12, 16)
	_put_cyl(glow, r + 0.95, r + 0.95, y + 0.86, 0.1, 16)


## One combined mesh per (quantised) minaret height, origin at the foot:
## square kaide, octagonal transition, 16-sided body, one or two şerefes,
## petek, lead külah and a gilded alem. Surfaces: stone, lead, gold, glow.
func _minaret_mesh(t: float, lead: Material, stone: Material) -> ArrayMesh:
	var key := int(t)
	if _minaret_meshes.has(key):
		return _minaret_meshes[key]
	var ss := _new_st()
	var sl := _new_st()
	var sg := _new_st()
	var sn := _new_st()
	var rb := clampf(0.9 + t * 0.012, 1.1, 1.7)
	var kw := rb * 2.4
	var kh := clampf(t * 0.1, 2.5, 6.0)
	# Kaide: plinth, square base, cap moulding.
	ss.append_from(_box(kw + 0.35, 0.5, kw + 0.35), 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.25, 0)))
	ss.append_from(_box(kw, kh, kw), 0, Transform3D(Basis.IDENTITY, Vector3(0, kh * 0.5, 0)))
	ss.append_from(_box(kw + 0.26, 0.22, kw + 0.26), 0, Transform3D(Basis.IDENTITY, Vector3(0, kh + 0.11, 0)))
	# Octagonal transition (flats aligned with the kaide faces).
	var oct := 1.0 / cos(PI / 8.0)
	var th := clampf(t * 0.04, 1.2, 2.5)
	_put_cyl(ss, rb * 1.06 * oct, kw * 0.5 * oct, kh + 0.22, th, 8, PI / 8.0)
	var y := kh + 0.22 + th
	var two := t > 44.0
	var y1 := _serefe_y(t)
	var r1 := rb * 0.9
	_put_cyl(ss, r1, rb, y, y1 - y, 16)
	_serefe(ss, sn, y1, r1)
	var y_top := y1 + 1.25
	var rp := rb * 0.78
	if two:
		var y2 := t * 0.86
		var r2 := rb * 0.84
		_put_cyl(ss, r2, r1 * 0.98, y_top, y2 - y_top, 16)
		_serefe(ss, sn, y2, r2)
		y_top = y2 + 1.25
		rp = rb * 0.72
	# Petek (narrower upper shaft) and its top moulding.
	_put_cyl(ss, rp, rp, y_top, maxf(t - y_top, 0.5), 16)
	var yc := maxf(t, y_top + 0.5)
	_put_cyl(ss, rp + 0.22, rp + 0.08, yc, 0.32, 16)
	# Külah (lead cone).
	var ch := t * 0.2
	_put_cyl(sl, 0.0, rp + 0.14, yc + 0.32, ch, 16)
	var s := clampf(t / 40.0, 0.6, 1.4)
	_alem(sg, Vector3(0, yc + 0.32 + ch - 0.25 * s, 0), s, 0.0)
	var mesh := ArrayMesh.new()
	_commit(ss, stone, mesh)
	_commit(sl, lead, mesh)
	_commit(sg, _gold(), mesh)
	_commit(sn, _night_glow(), mesh)
	_minaret_meshes[key] = mesh
	return mesh


## Extra mosque parts around the dome, origin at the drum foot: 12 arched drum
## windows, 4 octagonal weight turrets with lead caps on the diagonals, and the
## alem on the dome. Surfaces: windows, stone, lead, gold.
func _mosque_detail_mesh(r: float, drum_h: float, axis: float, lead: Material, stone: Material) -> ArrayMesh:
	var sw := _new_st()
	var ss := _new_st()
	var sl := _new_st()
	var sg := _new_st()
	var w := clampf(drum_h * 0.3, 0.3, 1.6)
	var wh := drum_h * 0.36
	var wy := drum_h * 0.4
	var depth := 0.24
	var rw := r * 1.035
	var pane := _box(w, wh, depth)
	var arch := _cyl(w * 0.5, w * 0.5, depth, 10)
	for i in 12:
		var a := axis + (i + 0.5) * TAU / 12.0
		var b := Basis(Vector3.UP, PI * 0.5 - a)
		var out := Vector3(cos(a), 0, sin(a)) * rw
		sw.append_from(pane, 0, Transform3D(b, out + Vector3(0, wy, 0)))
		sw.append_from(arch, 0, Transform3D(b * Basis(Vector3.RIGHT, PI * 0.5), out + Vector3(0, wy + wh * 0.5, 0)))
	var tr := clampf(r * 0.085, 0.35, 1.5)
	var tower := _cyl(tr, tr * 1.05, tr * 2.6, 8)
	var ring := _cyl(tr * 1.18, tr * 1.1, tr * 0.25, 8)
	var cap := _sph(tr * 1.12, 10, 4, true)
	for k in 4:
		var a := axis + PI * 0.25 + k * PI * 0.5
		var p := Vector3(cos(a), 0, sin(a)) * r * 1.12
		ss.append_from(tower, 0, Transform3D(Basis.IDENTITY, p + Vector3(0, tr * 1.3, 0)))
		ss.append_from(ring, 0, Transform3D(Basis.IDENTITY, p + Vector3(0, tr * 2.6 + tr * 0.125, 0)))
		sl.append_from(cap, 0, Transform3D(Basis.IDENTITY, p + Vector3(0, tr * 2.85, 0)))
		sg.append_from(_cyl(0.015, 0.05, tr * 0.9, 5), 0, Transform3D(Basis.IDENTITY, p + Vector3(0, tr * 3.97 + tr * 0.45 - 0.1, 0)))
	var s := clampf(r / 7.0, 0.7, 2.2)
	_alem(sg, Vector3(0, drum_h + r - 0.2 * s, 0), s, axis)
	var mesh := ArrayMesh.new()
	_commit(sw, _dark_window(), mesh)
	_commit(ss, stone, mesh)
	_commit(sl, lead, mesh)
	_commit(sg, _gold(), mesh)
	return mesh
