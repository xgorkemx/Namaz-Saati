class_name BosphorusBridge
extends Node3D
## The 15 Temmuz Şehitler Köprüsü (Bosphorus Bridge, Ortaköy – Beylerbeyi)
## as one procedural landmark: two portal towers, main cables with back-stays,
## inclined (zig-zag) hangers, the aerodynamic box-girder deck with barriers,
## lane markings and collision (drivable), and the night LED lines.
##
## Geometry from OpenStreetMap (data/osm/bosphorus_bridge.json, © OSM
## contributors, ODbL): the bridge outline gives the deck axis, ends and width;
## the two tower footprints give the tower positions (1077 m apart here, the
## published main span is 1074 m). Heights are the published ones: towers
## 165 m above the sea, ~64 m navigational clearance; deck end heights default
## to the approach level and can be matched to the land with `end_heights`.
## World frame: metres, X = east, Z = south, origin 41.0295 N 28.979 E.

const LAT0 := 41.0295
const LON0 := 28.979
const KY := 110574.0
const TOWER_TOP := 165.0
const CLEARANCE := 64.0
const GIRDER_DEPTH := 3.0
const LEG_OFFSET := 16.5 # tower legs / cable planes either side of the axis
const HANGER_STEP := 18.0
const SAMPLE := 10.0
## Deck heights where the bridge meets the land (west, east): the levels the
## converter grades the road bed to (`--grade-bridge`, printed as "bridge ends
## graded" / terrain.bridge_end_levels in istanbul_ortakoy / _beylerbeyi) + 3 cm.
const LAND_END_HEIGHTS := Vector2(33.38, 34.29)

## Deck surface height at the west (Ortaköy) and east (Beylerbeyi) ends;
## NAN = default approach level.
@export var end_heights := Vector2(NAN, NAN)

var axis_a := Vector2.ZERO # west end (x, z)
var axis_b := Vector2.ZERO # east end
var towers: Array[Vector2] = []
var deck_width := 31.0
var _len := 0.0
var _dir := Vector2.ZERO
var _side := Vector2.ZERO
var _t_tower := PackedFloat32Array() # axis distance of the towers


func build(data_path := "res://data/osm/bosphorus_bridge.json") -> bool:
	if not _read(data_path):
		return false
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.78, 0.8, 0.8)
	steel.metallic = 0.6
	steel.roughness = 0.45
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color(0.17, 0.17, 0.18)
	asphalt.roughness = 0.88
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.92, 0.92, 0.88)
	paint.roughness = 0.6
	var cable := StandardMaterial3D.new()
	cable.albedo_color = Color(0.55, 0.57, 0.58)
	cable.metallic = 0.8
	cable.roughness = 0.35
	var glow := ShaderMaterial.new()
	glow.shader = load("res://assets/materials/shaders/night_glow.gdshader")
	glow.set_shader_parameter("color", Color(0.62, 0.78, 1.0))
	glow.set_shader_parameter("energy", 7.0)

	var st_steel := _st(steel)
	var st_road := _st(asphalt)
	var st_paint := _st(paint)
	var st_cable := _st(cable)
	var st_glow := _st(glow)
	_build_deck(st_steel, st_road, st_paint)
	_build_towers(st_steel, st_glow)
	_build_cables(st_cable, st_glow)
	var mesh := ArrayMesh.new()
	for s: SurfaceTool in [st_steel, st_road, st_paint, st_cable, st_glow]:
		s.generate_normals()
		s.commit(mesh)
	var mi := MeshInstance3D.new()
	mi.name = "Bridge"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)
	_build_hangers(cable)
	_build_collision()
	add_to_group("bosphorus_bridge")
	return true


## Deck surface ends, world space (where the land roads must meet it).
func deck_end_points() -> Array[Vector3]:
	return [_axis3(0.0, 0.0), _axis3(_len, 0.0)]


# --- Data ------------------------------------------------------------------------

func _read(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("BosphorusBridge: missing %s" % path)
		return false
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	var outline: Array[Vector2] = []
	var feet: Array[Vector2] = []
	var seen := {}
	for e: Dictionary in d.get("elements", []):
		if e.get("type") != "way" or not e.has("geometry"):
			continue
		var pts: Array[Vector2] = []
		for g: Dictionary in e["geometry"]:
			pts.append(_proj(float(g["lat"]), float(g["lon"])))
		var tags: Dictionary = e.get("tags", {})
		if tags.get("man_made") == "bridge":
			outline = pts
		elif pts.size() >= 4:
			# Untagged closed quads: the tower footprints (duplicated ways).
			var c := Vector2.ZERO
			for i in pts.size() - 1:
				c += pts[i]
			c /= pts.size() - 1
			var key := Vector2i(roundi(c.x), roundi(c.y))
			if not seen.has(key):
				seen[key] = true
				feet.append(c)
	if outline.size() < 4 or feet.size() != 2:
		push_warning("BosphorusBridge: unexpected OSM data (outline %d, towers %d)" % [outline.size(), feet.size()])
		return false
	# The outline is a long thin polygon. Ends = centres of the two groups of points at either extreme along the
	# longest direction.
	var far_a := outline[0]
	var far_b := outline[0]
	for p in outline:
		if p.distance_to(outline[0]) > far_b.distance_to(outline[0]):
			far_b = p
	for p in outline:
		if p.distance_to(far_b) > far_a.distance_to(far_b):
			far_a = p
	var dir := (far_b - far_a).normalized()
	var n := outline.size() - 1
	var ga: Array[Vector2] = []
	var gb: Array[Vector2] = []
	for i in n:
		var t := (outline[i] - far_a).dot(dir)
		(ga if t < (far_b - far_a).length() * 0.5 else gb).append(outline[i])
	axis_a = _mean(ga)
	axis_b = _mean(gb)
	if axis_a.x > axis_b.x:
		var tmp := axis_a
		axis_a = axis_b
		axis_b = tmp
	deck_width = clampf(_spread(ga), 24.0, 40.0)
	_len = axis_a.distance_to(axis_b)
	_dir = (axis_b - axis_a) / _len
	_side = Vector2(-_dir.y, _dir.x)
	towers = feet
	towers.sort_custom(func(p: Vector2, q: Vector2) -> bool: return (p - axis_a).dot(_dir) < (q - axis_a).dot(_dir))
	_t_tower = PackedFloat32Array([(towers[0] - axis_a).dot(_dir), (towers[1] - axis_a).dot(_dir)])
	return true


func _proj(lat: float, lon: float) -> Vector2:
	var kx := cos(deg_to_rad(LAT0)) * 111320.0
	return Vector2((lon - LON0) * kx, -(lat - LAT0) * KY)


static func _mean(pts: Array[Vector2]) -> Vector2:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	return c / maxf(1.0, pts.size())


static func _spread(pts: Array[Vector2]) -> float:
	var m := 0.0
	for p in pts:
		for q in pts:
			m = maxf(m, p.distance_to(q))
	return m


# --- Profile ---------------------------------------------------------------------

## Deck surface height at axis distance t: eases from the end levels up to
## the clearance + girder at mid-span.
func deck_y(t: float) -> float:
	var ya := 58.0 if is_nan(end_heights.x) else end_heights.x
	var yb := 58.0 if is_nan(end_heights.y) else end_heights.y
	var mid := CLEARANCE + GIRDER_DEPTH + 1.5
	var u := clampf(t / _len, 0.0, 1.0)
	# Each half eases from its land level (zero grade, flush with the graded
	# road bed) to the crown (zero grade at mid-span); max grade ≈ 6.8 %.
	if u <= 0.5:
		return ya + (mid - ya) * smoothstep(0.0, 1.0, 2.0 * u)
	return yb + (mid - yb) * smoothstep(0.0, 1.0, 2.0 * (1.0 - u))


func _axis3(t: float, s: float, dy := 0.0) -> Vector3:
	var p := axis_a + _dir * t + _side * s
	return Vector3(p.x, deck_y(t) + dy, p.y)


## Main-cable height at axis distance t (parabola over the main span, slightly
## sagging back-stays down to the deck ends).
func cable_y(t: float) -> float:
	var t0 := _t_tower[0]
	var t1 := _t_tower[1]
	if t >= t0 and t <= t1:
		var u := (t - t0) / (t1 - t0)
		var low := deck_y((t0 + t1) * 0.5) + 3.0
		return low + (TOWER_TOP - low) * pow(2.0 * u - 1.0, 2.0)
	var end_t := 0.0 if t < t0 else _len
	var tw := t0 if t < t0 else t1
	var u2 := absf(t - end_t) / absf(tw - end_t)
	var y_end := deck_y(end_t) + 1.0
	var straight := lerpf(y_end, TOWER_TOP, u2)
	return straight - 6.0 * sin(u2 * PI)


# --- Geometry --------------------------------------------------------------------

func _st(m: Material) -> SurfaceTool:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(m)
	return s


static func _quad(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	s.add_vertex(a)
	s.add_vertex(b)
	s.add_vertex(c)
	s.add_vertex(a)
	s.add_vertex(c)
	s.add_vertex(d)


## Square prism from a to b (half size r), e.g. cables, beams, hangers.
static func _beam(s: SurfaceTool, a: Vector3, b: Vector3, rx: float, ry := -1.0) -> void:
	if ry < 0.0:
		ry = rx
	var f := (b - a).normalized()
	var up := Vector3.UP if absf(f.y) < 0.95 else Vector3.RIGHT
	var x := f.cross(up).normalized() * rx
	var y := x.cross(f).normalized() * ry
	var ca := [a + x + y, a - x + y, a - x - y, a + x - y]
	var cb := [b + x + y, b - x + y, b - x - y, b + x - y]
	for i in 4:
		var j := (i + 1) % 4
		_quad(s, ca[i], ca[j], cb[j], cb[i])


func _build_deck(st_steel: SurfaceTool, st_road: SurfaceTool, st_paint: SurfaceTool) -> void:
	var hw := deck_width * 0.5
	var steps := int(ceil(_len / SAMPLE))
	for i in steps:
		var t0 := _len * i / steps
		var t1 := _len * (i + 1) / steps
		# Road surface.
		_quad(st_road, _axis3(t0, -hw + 1.2), _axis3(t1, -hw + 1.2), _axis3(t1, hw - 1.2), _axis3(t0, hw - 1.2))
		# Aerodynamic box girder: sloping sides, flat soffit.
		for sgn: float in [-1.0, 1.0]:
			var top0 := _axis3(t0, sgn * hw, -0.3)
			var top1 := _axis3(t1, sgn * hw, -0.3)
			var low0 := _axis3(t0, sgn * (hw - 4.0), -GIRDER_DEPTH)
			var low1 := _axis3(t1, sgn * (hw - 4.0), -GIRDER_DEPTH)
			if sgn > 0.0:
				_quad(st_steel, top0, low0, low1, top1)
			else:
				_quad(st_steel, top1, low1, low0, top0)
			# Walkway strip + edge railing and crash barrier.
			var w0 := _axis3(t0, sgn * hw, -0.15)
			var w1 := _axis3(t1, sgn * hw, -0.15)
			var r0 := _axis3(t0, sgn * (hw - 1.2), 0.0)
			var r1 := _axis3(t1, sgn * (hw - 1.2), 0.0)
			if sgn > 0.0:
				_quad(st_steel, r0, r1, w1, w0)
			else:
				_quad(st_steel, w0, w1, r1, r0)
			_beam(st_steel, _axis3(t0, sgn * (hw - 0.1), 1.1), _axis3(t1, sgn * (hw - 0.1), 1.1), 0.06, 0.06)
			_beam(st_steel, _axis3(t0, sgn * (hw - 1.4), 0.45), _axis3(t1, sgn * (hw - 1.4), 0.45), 0.12, 0.45)
			# Edge line.
			_quad(st_paint, _axis3(t0, sgn * (hw - 2.0), 0.03), _axis3(t1, sgn * (hw - 2.0), 0.03),
				_axis3(t1, sgn * (hw - 2.2), 0.03), _axis3(t0, sgn * (hw - 2.2), 0.03))
		_quad(st_steel, _axis3(t0, hw - 4.0, -GIRDER_DEPTH), _axis3(t1, hw - 4.0, -GIRDER_DEPTH),
			_axis3(t1, -hw + 4.0, -GIRDER_DEPTH), _axis3(t0, -hw + 4.0, -GIRDER_DEPTH))
		# Median barrier.
		_beam(st_steel, _axis3(t0, 0.0, 0.45), _axis3(t1, 0.0, 0.45), 0.25, 0.45)
		# Dashed lane lines (3 lanes each way).
		for lane: float in [-8.4, -4.6, 4.6, 8.4]:
			var dash_a := t0
			var dash_b := t0 + 3.0
			_quad(st_paint, _axis3(dash_a, lane - 0.08, 0.03), _axis3(dash_b, lane - 0.08, 0.03),
				_axis3(dash_b, lane + 0.08, 0.03), _axis3(dash_a, lane + 0.08, 0.03))
	# End faces of the girder.
	for t: float in [0.0, _len]:
		_quad(st_steel, _axis3(t, -hw, -0.3), _axis3(t, hw, -0.3), _axis3(t, hw - 4.0, -GIRDER_DEPTH), _axis3(t, -hw + 4.0, -GIRDER_DEPTH))


func _build_towers(st: SurfaceTool, st_glow: SurfaceTool) -> void:
	for k in 2:
		var t := _t_tower[k]
		var base_y := -4.0
		for sgn: float in [-1.0, 1.0]:
			var p := axis_a + _dir * t + _side * (sgn * LEG_OFFSET)
			# Tapered leg as stacked prisms (7 x 5 m at the foot, 4 x 3 m at the top).
			var h0 := base_y
			for seg in 6:
				var h1 := lerpf(base_y, TOWER_TOP + 1.5, float(seg + 1) / 6.0)
				var w := lerpf(3.5, 2.0, (h0 + h1) * 0.5 / TOWER_TOP)
				var dd := lerpf(2.5, 1.5, (h0 + h1) * 0.5 / TOWER_TOP)
				_oriented_box(st, Vector3(p.x, h0, p.y), Vector3(p.x, h1, p.y), w, dd)
				h0 = h1
			# Vertical LED line on the outer face.
			var o := p + _side * sgn * 2.3
			_beam(st_glow, Vector3(o.x, deck_y(t) + 4.0, o.y), Vector3(o.x, TOWER_TOP, o.y), 0.12)
		# Portal cross beams: under the deck, mid height and at the top.
		for hy: float in [deck_y(t) - GIRDER_DEPTH - 2.5, 112.0, TOWER_TOP - 2.0]:
			var a := axis_a + _dir * t - _side * LEG_OFFSET
			var b := axis_a + _dir * t + _side * LEG_OFFSET
			_beam(st, Vector3(a.x, hy, a.y), Vector3(b.x, hy, b.y), 1.6, 2.4)
		var ga := axis_a + _dir * t - _side * LEG_OFFSET
		var gb := axis_a + _dir * t + _side * LEG_OFFSET
		_beam(st_glow, Vector3(ga.x, TOWER_TOP + 0.6, ga.y), Vector3(gb.x, TOWER_TOP + 0.6, gb.y), 0.15)


## Box between two heights, its long side across the deck.
func _oriented_box(st: SurfaceTool, a: Vector3, b: Vector3, half_side: float, half_dir: float) -> void:
	var sx := Vector3(_side.x, 0, _side.y) * half_side
	var dx := Vector3(_dir.x, 0, _dir.y) * half_dir
	var lo := [a + sx + dx, a - sx + dx, a - sx - dx, a + sx - dx]
	var hi := [b + sx + dx, b - sx + dx, b - sx - dx, b + sx - dx]
	for i in 4:
		var j := (i + 1) % 4
		_quad(st, lo[i], hi[i], hi[j], lo[j])
	_quad(st, hi[0], hi[1], hi[2], hi[3])


func _cable_point(t: float, sgn: float) -> Vector3:
	var p := axis_a + _dir * t + _side * (sgn * LEG_OFFSET)
	return Vector3(p.x, cable_y(t), p.y)


func _build_cables(st: SurfaceTool, st_glow: SurfaceTool) -> void:
	for sgn: float in [-1.0, 1.0]:
		var prev := _cable_point(0.0, sgn)
		var steps := int(ceil(_len / 12.0))
		for i in range(1, steps + 1):
			var t := _len * i / steps
			# Land exactly on the tower tops.
			for tt in _t_tower:
				if t > tt and _len * (i - 1) / steps < tt:
					var top := _cable_point(tt, sgn)
					_beam(st, prev, top, 0.45)
					_beam(st_glow, prev + Vector3.UP * 0.5, top + Vector3.UP * 0.5, 0.1)
					prev = top
			var p := _cable_point(t, sgn)
			_beam(st, prev, p, 0.45)
			_beam(st_glow, prev + Vector3.UP * 0.5, p + Vector3.UP * 0.5, 0.1)
			prev = p


## Inclined hangers in the main span (zig-zag), one MultiMesh.
func _build_hangers(mat: Material) -> void:
	var xforms: Array[Transform3D] = []
	var t0 := _t_tower[0] + HANGER_STEP
	var flip := 1.0
	var t := t0
	while t < _t_tower[1] - HANGER_STEP * 0.5:
		for sgn: float in [-1.0, 1.0]:
			var top := _cable_point(t, sgn)
			var bot := _axis3(t + flip * HANGER_STEP * 0.5, sgn * (LEG_OFFSET - 0.3), 0.2)
			var len := top.distance_to(bot)
			if len < 1.0:
				continue
			var y := (top - bot) / len
			var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
			var z := x.cross(y)
			xforms.append(Transform3D(Basis(x, y * len, z), (top + bot) * 0.5))
		flip = -flip
		t += HANGER_STEP
	var box := BoxMesh.new()
	box.size = Vector3(0.18, 1.0, 0.18)
	box.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Hangers"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "Collision"
	var faces := PackedVector3Array()
	var hw := deck_width * 0.5
	var steps := int(ceil(_len / SAMPLE))
	for i in steps:
		var t0 := _len * i / steps
		var t1 := _len * (i + 1) / steps
		var a := _axis3(t0, -hw, 0.0)
		var b := _axis3(t1, -hw, 0.0)
		var c := _axis3(t1, hw, 0.0)
		var d := _axis3(t0, hw, 0.0)
		faces.append_array([a, b, c, a, c, d])
		# Barriers as vertical walls along both edges and the median.
		for s: float in [-hw + 1.4, 0.0, hw - 1.4]:
			var l0 := _axis3(t0, s, 0.0)
			var l1 := _axis3(t1, s, 0.0)
			var u0 := _axis3(t0, s, 1.2)
			var u1 := _axis3(t1, s, 1.2)
			faces.append_array([l0, l1, u1, l0, u1, u0])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	for k in 2:
		for sgn: float in [-1.0, 1.0]:
			var p := axis_a + _dir * _t_tower[k] + _side * (sgn * LEG_OFFSET)
			var leg := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(5.0, TOWER_TOP, 5.0)
			leg.shape = bs
			leg.position = Vector3(p.x, TOWER_TOP * 0.5 - 4.0, p.y)
			body.add_child(leg)
	add_child(body)
