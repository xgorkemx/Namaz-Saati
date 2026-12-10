extends RegionRoot
## Real-city region built from an OpenStreetMap data package
## (tools/osm/osm_to_region.py → data/regions/<id>.json).
##
## The converter does the GIS work offline (projection, coastline, road
## buffering, triangulation); this script only turns the package into meshes:
##   ground layers (asphalt / pavement / pedestrian / park), kerbs, quay walls
##   and the sea → footprint-extruded buildings with a procedural facade
##   shader → mosque domes and minarets, Galata Tower roof → street trees,
##   lamps and wall lights → map boundary → batching → night lighting.
## Geometry is grouped into CHUNK-sized tiles (one mesh + one concave
## collider per tile and layer) so the whole district is a few hundred draws.
##
## Map data © OpenStreetMap contributors (ODbL).

const CHUNK := 200.0
const FACADE_SHADER := preload("res://assets/materials/shaders/osm_facade.gdshader")
const SEA_Y := -1.1
const KIND_IDS := {"building": 0, "commercial": 1, "utility": 2, "mosque": 3, "church": 4, "galata_tower": 5, "minaret": 4}

## Istanbul plaster palette: cream, ochre, salmon, faded pink, pale yellow,
## stone grey, white, sage, terracotta, blue-grey.
const PALETTE := [
	Color(0.86, 0.8, 0.68), Color(0.82, 0.66, 0.44), Color(0.84, 0.6, 0.5), Color(0.82, 0.68, 0.64),
	Color(0.9, 0.82, 0.58), Color(0.7, 0.69, 0.66), Color(0.9, 0.88, 0.84), Color(0.66, 0.7, 0.6),
	Color(0.72, 0.46, 0.36), Color(0.6, 0.64, 0.68), Color(0.78, 0.74, 0.7), Color(0.88, 0.76, 0.6),
]
const STONE := Color(0.8, 0.76, 0.68)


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

	func to_mesh(mat: Material, extra := false) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		var flags := 0
		if not colors.is_empty():
			arrays[Mesh.ARRAY_COLOR] = colors
		if extra:
			arrays[Mesh.ARRAY_TEX_UV] = uv
			arrays[Mesh.ARRAY_TEX_UV2] = uv2
			arrays[Mesh.ARRAY_CUSTOM0] = custom
			flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		m.surface_set_material(0, mat)
		return m


var ctx: RegionBuildContext
var stats := {}
var kerb := 0.12
var _collision_faces: Dictionary = {} # Vector2i -> Surf (verts = faces)
var _rng := RandomNumberGenerator.new()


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

	var t := Time.get_ticks_usec()
	_build_ground()
	stats["ground_ms"] = _lap(t)
	t = Time.get_ticks_usec()
	_build_water()
	_build_buildings()
	stats["buildings_ms"] = _lap(t)
	t = Time.get_ticks_usec()
	_build_trees()
	_build_lamps()
	_flush_collision()

	var b: Dictionary = data.get("bounds", {"min": [-500, -500], "max": [500, 500]})
	var rect := Rect2(Vector2(b["min"][0], b["min"][1]), Vector2(b["max"][0] - b["min"][0], b["max"][1] - b["min"][1]))
	if definition:
		rect = definition.bounds
	var closed: Array[int] = []
	BoundaryBuilder.build(self, rect, 80.0, 2.0, closed)

	ctx.prop_batch.build(ctx.props_root, {"props_lamps": 280.0})
	ctx.vegetation_batch.build(ctx.vegetation_root, {"veg_": 320.0})
	CityLightingBuilder.new().build(ctx)
	stats["props_ms"] = _lap(t)
	stats["collision_shapes"] = ctx.collision.shape_count
	stats["light_points"] = ctx.light_points.size()
	stats.merge(ctx.stats)


# --- Ground ---------------------------------------------------------------------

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
		var tiles := _triangulated_to_tiles(src, layer[1], true)
		for key: Vector2i in tiles:
			_add_mesh(ctx.ground_root, "%s_%d_%d" % [layer[0], key.x, key.y], (tiles[key] as Surf).to_mesh(layer[2]), false)
			tris += (tiles[key] as Surf).verts.size() / 3
	stats["ground_tris"] = tris

	# Kerb faces along every asphalt ring (pavement edge, 12 cm step).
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
			if a.distance_squared_to(c) < 0.0004:
				continue
			var key := _tile((a + c) * 0.5)
			var s: Surf = tiles.get(key)
			if s == null:
				s = Surf.new()
				tiles[key] = s
			var d := (c - a).normalized()
			var nrm := Vector3(d.y, 0, -d.x)
			var a0 := Vector3(a.x, -0.02, a.y)
			var c0 := Vector3(c.x, -0.02, c.y)
			var c1 := Vector3(c.x, kerb, c.y)
			var a1 := Vector3(a.x, kerb, a.y)
			s.tri(a0, c0, c1, nrm)
			s.tri(a0, c1, a1, nrm)
			_collide(key, PackedVector3Array([a0, c0, c1, a0, c1, a1]))
			faces += 1
	for key: Vector2i in tiles:
		_add_mesh(ctx.ground_root, "kerb_%d_%d" % [key.x, key.y], (tiles[key] as Surf).to_mesh(kerb_mat), false, 380.0)
	stats["kerb_faces"] = faces


## Pre-triangulated layer {v: [x, z, ...], i: [...]} → upward-facing triangles
## grouped per tile (also fed to the tile's collider).
func _triangulated_to_tiles(src: Dictionary, y: float, collide: bool) -> Dictionary:
	var v: Array = src.get("v", [])
	var idx: Array = src.get("i", [])
	var tiles := {}
	var pts := PackedVector3Array()
	pts.resize(v.size() / 2)
	for k in pts.size():
		pts[k] = Vector3(v[k * 2], y, v[k * 2 + 1])
	for t in range(0, idx.size() - 2, 3):
		var a := pts[idx[t]]
		var b := pts[idx[t + 1]]
		var c := pts[idx[t + 2]]
		# Godot front faces are clockwise seen from the front (here: from above).
		if (c.z - a.z) * (b.x - a.x) - (c.x - a.x) * (b.z - a.z) < 0.0:
			var tmp := b
			b = c
			c = tmp
		var key := _tile(Vector2((a.x + b.x + c.x) / 3.0, (a.z + b.z + c.z) / 3.0))
		var s: Surf = tiles.get(key)
		if s == null:
			s = Surf.new()
			tiles[key] = s
		s.tri(a, b, c, Vector3.UP)
		if collide:
			_collide(key, PackedVector3Array([a, b, c]))
	return tiles


# --- Sea and quay ---------------------------------------------------------------

func _build_water() -> void:
	# The generic grass horizon plane would cover the sea around the district.
	for n in get_tree().get_nodes_in_group("horizon_backdrop"):
		(n as Node3D).visible = false
	# One large water plane (the Golden Horn / Bosphorus continue past the map
	# frame) and a dark sea bed so the transparent water reads as deep.
	var water := MeshInstance3D.new()
	water.name = "Sea"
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
	bed.position = Vector3(0, -7.0, 0)
	bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ctx.ground_root.add_child(bed)
	ctx.collision.add_box(Vector3(0, -7.5, 0), Vector3(4000, 1, 4000))

	# Quay walls (stone face from below the water up to the pavement) with an
	# invisible railing so people and cars stay on land.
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
			var a0 := Vector3(a.x, SEA_Y - 2.0, a.y)
			var c0 := Vector3(c.x, SEA_Y - 2.0, c.y)
			var c1 := Vector3(c.x, kerb, c.y)
			var a1 := Vector3(a.x, kerb, a.y)
			s.tri(a0, c0, c1, nrm)
			s.tri(a0, c1, a1, nrm)
			var mid := (a + c) * 0.5
			rail.add_box(Vector3(mid.x, kerb + 0.6, mid.y), Vector3(len + 0.3, 1.4, 0.3), Basis(Vector3.UP, atan2(-d.y, d.x)))
	if not s.verts.is_empty():
		_add_mesh(ctx.ground_root, "Quay", s.to_mesh(stone), false)


func _water_material() -> Material:
	# Opaque: the sea reads by its reflections, not by seeing the bed.
	var w := StandardMaterial3D.new()
	w.albedo_color = Color(0.035, 0.085, 0.1)
	w.metallic = 0.1
	w.roughness = 0.06
	w.normal_enabled = true
	var noise := FastNoiseLite.new()
	noise.frequency = 0.02
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = 4.0
	tex.width = 512
	tex.height = 512
	w.normal_texture = tex
	w.normal_scale = 0.35
	w.uv1_triplanar = true
	w.uv1_world_triplanar = true
	w.uv1_scale = Vector3.ONE * 0.06
	w.cull_mode = BaseMaterial3D.CULL_DISABLED
	return w


# --- Buildings ------------------------------------------------------------------

func _build_buildings() -> void:
	var facade := ShaderMaterial.new()
	facade.shader = FACADE_SHADER
	var roof_mat := StandardMaterial3D.new()
	roof_mat.vertex_color_use_as_albedo = true
	roof_mat.roughness = 0.86
	var walls := {}
	var roofs := {}
	var lead := _lead_material()
	var stone := StandardMaterial3D.new()
	stone.albedo_color = STONE
	stone.roughness = 0.82
	var count := {"buildings": 0, "wall_quads": 0, "mosques": 0, "minarets": 0}
	for bd: Dictionary in data.get("buildings", []):
		var p: Array = bd["p"]
		var n := p.size() / 2
		if n < 3:
			continue
		var pts := PackedVector2Array()
		pts.resize(n)
		for i in n:
			pts[i] = Vector2(p[i * 2], p[i * 2 + 1])
		var area := 0.0
		for i in n:
			var j := (i + 1) % n
			area += pts[i].x * pts[j].y - pts[j].x * pts[i].y
		area *= 0.5
		if area < 0.0:
			pts.reverse()
			area = -area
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
		# Long-lived buildings drift in tone; keep neighbours distinct.
		tint = tint.lerp(Color(0.5, 0.5, 0.5), fmod(seed * 7.3, 1.0) * 0.18)

		var key := _tile(centroid)
		var ws: Surf = walls.get(key)
		if ws == null:
			ws = Surf.new()
			walls[key] = ws
		var faces := PackedVector3Array()
		for i in n:
			var a := pts[i]
			var c := pts[(i + 1) % n]
			var len := a.distance_to(c)
			if len < 0.05:
				continue
			var d := (c - a) / len
			var nrm := Vector3(d.y, 0, -d.x)
			var a0 := Vector3(a.x, -0.05, a.y)
			var c0 := Vector3(c.x, -0.05, c.y)
			var c1 := Vector3(c.x, body, c.y)
			var a1 := Vector3(a.x, body, a.y)
			ws.tri(a0, c0, c1, nrm)
			ws.tri(a0, c1, a1, nrm)
			ws.uv.append_array(PackedVector2Array([Vector2(0, 0), Vector2(len, 0), Vector2(len, body), Vector2(0, 0), Vector2(len, body), Vector2(0, body)]))
			for k in 6:
				ws.uv2.append(Vector2(seed, len))
				ws.colors.append(tint)
				ws.custom.append_array(PackedFloat32Array([body, float(kid), shop, float(i)]))
			faces.append_array(PackedVector3Array([a0, c0, c1, a0, c1, a1]))
			count["wall_quads"] += 1
		# Roof.
		if kind != "galata_tower":
			var rs: Surf = roofs.get(key)
			if rs == null:
				rs = Surf.new()
				roofs[key] = rs
			var roof_col := _roof_color(seed, kind)
			var tri := Geometry2D.triangulate_polygon(pts)
			for t in range(0, tri.size() - 2, 3):
				var ra := Vector3(pts[tri[t]].x, body, pts[tri[t]].y)
				var rb := Vector3(pts[tri[t + 1]].x, body, pts[tri[t + 1]].y)
				var rc := Vector3(pts[tri[t + 2]].x, body, pts[tri[t + 2]].y)
				if (rc.z - ra.z) * (rb.x - ra.x) - (rc.x - ra.x) * (rb.z - ra.z) < 0.0:
					var tmp := rb
					rb = rc
					rc = tmp
				rs.tri(ra, rb, rc, Vector3.UP)
				rs.colors.append_array(PackedColorArray([roof_col, roof_col, roof_col]))
				faces.append_array(PackedVector3Array([ra, rb, rc]))
		_collide(key, faces)
		count["buildings"] += 1

		match kind:
			"mosque":
				if area > 110.0:
					_add_mosque(pts, centroid, area, body, height, lead, stone, count)
			"galata_tower":
				_add_galata_roof(pts, centroid, body, lead, stone)

	for key: Vector2i in walls:
		_add_mesh(ctx.buildings_root, "walls_%d_%d" % [key.x, key.y], (walls[key] as Surf).to_mesh(facade, true), true)
	for key: Vector2i in roofs:
		_add_mesh(ctx.buildings_root, "roofs_%d_%d" % [key.x, key.y], (roofs[key] as Surf).to_mesh(roof_mat), true)
	stats.merge(count)


func _roof_color(seed: float, kind: String) -> Color:
	if kind == "utility":
		return Color(0.36, 0.37, 0.38)
	var h := fmod(seed * 53.1, 1.0)
	if h < 0.5:
		# Weathered terracotta tile.
		return Color(0.5, 0.25, 0.17).lerp(Color(0.42, 0.3, 0.25), fmod(seed * 17.0, 1.0))
	if h < 0.8:
		return Color(0.44, 0.43, 0.41).lerp(Color(0.32, 0.32, 0.31), fmod(seed * 11.0, 1.0))
	return Color(0.24, 0.24, 0.25)


func _lead_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.45, 0.48, 0.5)
	m.metallic = 0.55
	m.roughness = 0.42
	return m


## Central dome on a drum, finial, and one or two minarets at the far corners.
func _add_mosque(pts: PackedVector2Array, centroid: Vector2, area: float, body: float, height: float, lead: Material, stone: Material, count: Dictionary) -> void:
	var inner := INF
	for i in pts.size():
		var a := pts[i]
		var c := pts[(i + 1) % pts.size()]
		inner = minf(inner, Geometry2D.get_closest_point_to_segment(centroid, a, c).distance_to(centroid))
	var r := clampf(inner * 0.82, 2.5, 22.0)
	var base := Vector3(centroid.x, body, centroid.y)
	var drum := CylinderMesh.new()
	drum.top_radius = r * 1.02
	drum.bottom_radius = r * 1.05
	drum.height = r * 0.28
	drum.radial_segments = 24
	drum.material = stone
	_add_node(drum, base + Vector3(0, drum.height * 0.5, 0), "Drum")
	var dome := SphereMesh.new()
	dome.radius = r
	dome.height = r
	dome.is_hemisphere = true
	dome.radial_segments = 32
	dome.rings = 12
	dome.material = lead
	_add_node(dome, base + Vector3(0, drum.height, 0), "Dome")
	var finial := CylinderMesh.new()
	finial.top_radius = 0.02
	finial.bottom_radius = 0.16
	finial.height = 2.2
	finial.material = _gold_material()
	_add_node(finial, base + Vector3(0, drum.height + r + 1.0, 0), "Finial")
	ctx.collision.add_shape(_sphere_shape(r), Transform3D(Basis.IDENTITY, base + Vector3(0, drum.height, 0)))
	count["mosques"] += 1

	# Minarets at the footprint corner(s) farthest from the centre.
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
		_add_minaret(Vector3(at.x, 0, at.y), tall, lead, stone)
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
func _add_galata_roof(pts: PackedVector2Array, centroid: Vector2, body: float, lead: Material, stone: Material) -> void:
	var r := 0.0
	for p in pts:
		r += p.distance_to(centroid)
	r /= pts.size()
	var top := Vector3(centroid.x, body, centroid.y)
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


# --- Trees, lamps, wall lights --------------------------------------------------

func _build_trees() -> void:
	var trees: Array = data.get("trees", [])
	var n := 0
	for i in range(0, trees.size() - 1, 2):
		var pos := Vector3(trees[i], kerb, trees[i + 1])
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
		var pos := Vector3(lamps[i], kerb, lamps[i + 1])
		var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(lamps[i + 2])), pos)
		var key := _tile(Vector2(pos.x, pos.z))
		if lamp:
			ctx.prop_batch.add_piece(lamp, xf, "props_lamps_%d_%d" % [key.x, key.y])
		ctx.collision.add_box(pos + Vector3(0, 1.5, 0), Vector3(0.25, 3.0, 0.25))
		ctx.add_light(xf * bulb, "street_lamp")
		n += 1
	var wl: Array = data.get("wall_lights", [])
	for i in range(0, wl.size() - 2, 3):
		ctx.add_light(Vector3(wl[i], wl[i + 1], wl[i + 2]), "street_lamp", Color(1.0, 0.8, 0.55), 0.8, 10.0)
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
