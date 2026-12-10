class_name ShipModels
extends RefCounted
## Procedural ships for the Golden Horn / Bosphorus sea traffic.
##
## Contract (the traffic system relies on it):
##  - origin at the waterline at the hull centre, bow toward -Z, +Y up, metres;
##  - every returned Node3D has metadata "length" and "beam" (float) and
##    "ship_kind" (String);
##  - each ship is one MeshInstance3D (child "Mesh") with a few surfaces;
##    meshes are cached per variant and shared by all instances.
##
## Everything is built from code (lofted hull sections, boxes, cylinders) with
## generic colours only: no logos, no names, no real liveries. Night lights
## (navigation lights, ferry window glow) use the night_glow shader, driven by
## the global uniform city_night.

const GLOW_SHADER_PATH := "res://assets/materials/shaders/night_glow.gdshader"

## Colours of the glow surfaces: [colour, energy].
const GLOW := {
	"glow_warm": [Color(1.0, 0.78, 0.45), 2.2],
	"glow_red": [Color(1.0, 0.08, 0.05), 9.0],
	"glow_green": [Color(0.1, 1.0, 0.35), 9.0],
	"glow_white": [Color(1.0, 0.97, 0.9), 9.0],
}

const WHITE := Color(0.93, 0.93, 0.9)
const WOOD := Color(0.5, 0.34, 0.2)
const DECK_WOOD := Color(0.56, 0.44, 0.3)

static var _mesh_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}


## Public API -----------------------------------------------------------------

## Classic double-ended city ferry (vapur), ~70 m x 14 m.
static func build_ferry(ship_seed: int) -> Node3D:
	var v := posmod(ship_seed, 2)
	var key := "ferry%d" % v
	if not _mesh_cache.has(key):
		_mesh_cache[key] = _make_ferry(v)
	return _instance("Ferry", "ferry", key)


## Small wooden fishing boat (7-12 m), colours and fittings vary by seed.
static func build_fishing_boat(ship_seed: int) -> Node3D:
	var v := posmod(ship_seed, 12)
	var key := "fishing%d" % v
	if not _mesh_cache.has(key):
		_mesh_cache[key] = _make_fishing_boat(v)
	return _instance("FishingBoat", "fishing_boat", key)


## Distant container ship or bulk carrier, 120-180 m, bridge aft.
static func build_cargo_ship(ship_seed: int) -> Node3D:
	var v := posmod(ship_seed, 6)
	var key := "cargo%d" % v
	if not _mesh_cache.has(key):
		_mesh_cache[key] = _make_cargo_ship(v)
	return _instance("CargoShip", "cargo_ship", key)


## Small 8 m motorboat with a cuddy cabin and an outboard engine.
static func build_motorboat(ship_seed: int) -> Node3D:
	var v := posmod(ship_seed, 4)
	var key := "motor%d" % v
	if not _mesh_cache.has(key):
		_mesh_cache[key] = _make_motorboat(v)
	return _instance("Motorboat", "motorboat", key)


static func _instance(node_name: String, kind: String, key: String) -> Node3D:
	var entry: Array = _mesh_cache[key]
	var root := Node3D.new()
	root.name = node_name
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = entry[0]
	root.add_child(mi)
	root.set_meta("length", float(entry[1]))
	root.set_meta("beam", float(entry[2]))
	root.set_meta("ship_kind", kind)
	return root


## Mesh accumulator --------------------------------------------------------------

class _Surf:
	extends RefCounted
	var v: Array = []
	var n: Array = []
	var c: Array = []
	var u: Array = []


## Collects triangles per surface name; one ArrayMesh surface per name.
## Triangles are wound from the supplied normals (Godot front faces are
## clockwise), so callers never have to care about vertex order.
class _MB:
	extends RefCounted
	var surfaces: Dictionary = {}

	func surf(key: String) -> _Surf:
		if not surfaces.has(key):
			surfaces[key] = _Surf.new()
		return surfaces[key]

	func tri(key: String, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
			col: Color, ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO) -> void:
		var face := (b - a).cross(c - a)
		if face.length_squared() < 1e-12:
			return
		var s := surf(key)
		if face.dot(na + nb + nc) > 0.0:
			s.v.append_array([a, c, b])
			s.n.append_array([na, nc, nb])
			s.u.append_array([ua, uc, ub])
		else:
			s.v.append_array([a, b, c])
			s.n.append_array([na, nb, nc])
			s.u.append_array([ua, ub, uc])
		s.c.append_array([col, col, col])

	func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, nrm: Vector3, col: Color) -> void:
		tri(key, a, b, c, nrm, nrm, nrm, col)
		tri(key, a, c, d, nrm, nrm, nrm, col)

	func quad4(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
			na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3, col: Color) -> void:
		tri(key, a, b, c, na, nb, nc, col)
		tri(key, a, c, d, na, nc, nd, col)

	func tri_count() -> int:
		var t := 0
		for key: String in surfaces:
			t += (surfaces[key] as _Surf).v.size() / 3
		return t


static func _finish(mb: _MB) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var order := ["paint", "matte", "flag", "glow_warm", "glow_red", "glow_green", "glow_white"]
	for key: String in order:
		if not mb.surfaces.has(key):
			continue
		var s: _Surf = mb.surfaces[key]
		if s.v.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(s.v)
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(s.n)
		arrays[Mesh.ARRAY_COLOR] = PackedColorArray(s.c)
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(s.u)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var idx := mesh.get_surface_count() - 1
		mesh.surface_set_name(idx, key)
		mesh.surface_set_material(idx, _material(key))
	return mesh


## Materials -----------------------------------------------------------------------

static func _material(key: String) -> Material:
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m: Material
	if key == "paint" or key == "matte":
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.vertex_color_is_srgb = true
		sm.roughness = 0.5 if key == "paint" else 0.92
		m = sm
	elif key == "flag":
		var fm := StandardMaterial3D.new()
		fm.albedo_texture = _flag_texture()
		fm.cull_mode = BaseMaterial3D.CULL_DISABLED
		fm.roughness = 0.85
		m = fm
	else:
		var gm := ShaderMaterial.new()
		gm.shader = load(GLOW_SHADER_PATH) as Shader
		var g: Array = GLOW.get(key, GLOW["glow_warm"])
		gm.set_shader_parameter("color", g[0])
		gm.set_shader_parameter("energy", g[1])
		m = gm
	_mat_cache[key] = m
	return m


## Small red flag with a white crescent and star (simplified proportions).
static func _flag_texture() -> ImageTexture:
	var w := 72
	var h := 48
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var red := Color(0.86, 0.04, 0.08)
	var white := Color(1, 1, 1)
	var star := PackedVector2Array()
	var sc := Vector2(0.93, 0.5)
	for i in 10:
		var ang := PI + TAU * float(i) / 10.0
		var r := 0.125 if i % 2 == 0 else 0.05
		star.append(sc + Vector2(cos(ang), sin(ang)) * r)
	for y in h:
		for x in w:
			# Coordinates in units of the flag height.
			var p := Vector2(x + 0.5, y + 0.5) / float(h)
			var c := red
			if p.distance_to(Vector2(0.5, 0.5)) < 0.25 and p.distance_to(Vector2(0.5625, 0.5)) >= 0.2:
				c = white
			elif Geometry2D.is_point_in_polygon(p, star):
				c = white
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Geometry helpers ----------------------------------------------------------------

static func _box(mb: _MB, xf: Transform3D, size: Vector3, col: Color, key := "paint") -> void:
	var h := size * 0.5
	var nb := xf.basis.inverse().transposed()
	for axis in 3:
		for sgn: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = sgn
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = h[(axis + 1) % 3]
			var w := Vector3.ZERO
			w[(axis + 2) % 3] = h[(axis + 2) % 3]
			var c := n * h[axis]
			mb.quad(key, xf * (c - u - w), xf * (c + u - w), xf * (c + u + w), xf * (c - u + w),
					(nb * n).normalized(), col)


static func _boxc(mb: _MB, center: Vector3, size: Vector3, col: Color, key := "paint") -> void:
	_box(mb, Transform3D(Basis.IDENTITY, center), size, col, key)


## Cylinder along local +Y from 0 to h.
static func _cyl(mb: _MB, xf: Transform3D, r0: float, r1: float, h: float, segs: int, col: Color,
		caps := true, key := "paint") -> void:
	var nb := xf.basis.inverse().transposed()
	var slope := (r0 - r1) / h
	var up := (nb * Vector3.UP).normalized()
	for i in segs:
		var a0 := TAU * float(i) / segs
		var a1 := TAU * float(i + 1) / segs
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var p00 := xf * (d0 * r0)
		var p10 := xf * (d1 * r0)
		var p01 := xf * (d0 * r1 + Vector3(0, h, 0))
		var p11 := xf * (d1 * r1 + Vector3(0, h, 0))
		var n0 := (nb * (d0 + Vector3(0, slope, 0))).normalized()
		var n1 := (nb * (d1 + Vector3(0, slope, 0))).normalized()
		mb.quad4(key, p00, p10, p11, p01, n0, n1, n1, n0, col)
		if caps:
			mb.tri(key, xf * Vector3(0, h, 0), p01, p11, up, up, up, col)
			mb.tri(key, xf.origin, p00, p10, -up, -up, -up, col)


static func _ellipsoid(mb: _MB, c: Vector3, r: Vector3, col: Color, segs := 8, rings := 4, key := "paint") -> void:
	for j in rings:
		var l0 := -PI * 0.5 + PI * float(j) / rings
		var l1 := -PI * 0.5 + PI * float(j + 1) / rings
		for i in segs:
			var o0 := TAU * float(i) / segs
			var o1 := TAU * float(i + 1) / segs
			var u00 := Vector3(cos(l0) * cos(o0), sin(l0), cos(l0) * sin(o0))
			var u10 := Vector3(cos(l0) * cos(o1), sin(l0), cos(l0) * sin(o1))
			var u01 := Vector3(cos(l1) * cos(o0), sin(l1), cos(l1) * sin(o0))
			var u11 := Vector3(cos(l1) * cos(o1), sin(l1), cos(l1) * sin(o1))
			mb.quad4(key, c + u00 * r, c + u10 * r, c + u11 * r, c + u01 * r,
					(u00 / r).normalized(), (u10 / r).normalized(), (u11 / r).normalized(), (u01 / r).normalized(), col)


## Torus around `axis` (life rings, tyre fenders). Alternates col_a/col_b by quarter.
static func _torus(mb: _MB, c: Vector3, axis: Vector3, big_r: float, small_r: float, col_a: Color, col_b: Color,
		segs := 12, sides := 5) -> void:
	var nax := axis.normalized()
	var ref := Vector3.UP if absf(nax.y) < 0.9 else Vector3.RIGHT
	var u := nax.cross(ref).normalized()
	var w := nax.cross(u).normalized()
	for i in segs:
		var col := col_a if (i * 4 / segs) % 2 == 0 else col_b
		var t0 := TAU * float(i) / segs
		var t1 := TAU * float(i + 1) / segs
		var r0 := u * cos(t0) + w * sin(t0)
		var r1 := u * cos(t1) + w * sin(t1)
		for j in sides:
			var f0 := TAU * float(j) / sides
			var f1 := TAU * float(j + 1) / sides
			var n00 := r0 * cos(f0) + nax * sin(f0)
			var n10 := r1 * cos(f0) + nax * sin(f0)
			var n01 := r0 * cos(f1) + nax * sin(f1)
			var n11 := r1 * cos(f1) + nax * sin(f1)
			mb.quad4("paint", c + r0 * big_r + n00 * small_r, c + r1 * big_r + n10 * small_r,
					c + r1 * big_r + n11 * small_r, c + r0 * big_r + n01 * small_r, n00, n10, n11, n01, col)


## Flat vertical panel (windows, doors) just in front of a wall facing `normal`.
static func _panel(mb: _MB, center: Vector3, normal: Vector3, w: float, h: float,
		key := "glow_warm", col := Color(1, 1, 1)) -> void:
	var right := Vector3.UP.cross(normal).normalized() * (w * 0.5)
	var up := Vector3(0, h * 0.5, 0)
	var c := center + normal * 0.03
	mb.quad(key, c - right - up, c + right - up, c + right + up, c - right + up, normal, col)


## Small glowing light fixture.
static func _light(mb: _MB, pos: Vector3, size: float, key: String) -> void:
	_boxc(mb, pos, Vector3(size, size, size), Color(1, 1, 1), key)


## Rounded rectangle outline in the XZ plane, returned as Vector2(x, z).
static func _rrect(cx: float, cz: float, hw: float, hl: float, r: float, seg := 5) -> PackedVector2Array:
	r = minf(r, minf(hw, hl))
	var cs := [Vector2(hw - r, hl - r), Vector2(-(hw - r), hl - r), Vector2(-(hw - r), -(hl - r)), Vector2(hw - r, -(hl - r))]
	var pts := PackedVector2Array()
	for k in 4:
		for i in seg + 1:
			var ang := PI * 0.5 * (k + float(i) / seg)
			var p := Vector2(cx, cz) + (cs[k] as Vector2) + Vector2(cos(ang), sin(ang)) * r
			if pts.is_empty() or pts[pts.size() - 1].distance_to(p) > 1e-3:
				pts.append(p)
	if pts.size() > 2 and pts[0].distance_to(pts[pts.size() - 1]) < 1e-3:
		pts.remove_at(pts.size() - 1)
	return pts


## Vertical extrusion of a convex outline from y0 to y1.
static func _prism(mb: _MB, outline: PackedVector2Array, y0: float, y1: float, col: Color, top_col: Color,
		top := true, bottom := false, key := "paint") -> void:
	var n := outline.size()
	var cen := Vector2.ZERO
	for p in outline:
		cen += p
	cen /= n
	var en: Array = []
	for i in n:
		var p := outline[i]
		var q := outline[(i + 1) % n]
		var d := q - p
		var nn := Vector3(d.y, 0, -d.x).normalized()
		var mid := (p + q) * 0.5 - cen
		if nn.x * mid.x + nn.z * mid.y < 0.0:
			nn = -nn
		en.append(nn)
	for i in n:
		var p := outline[i]
		var q := outline[(i + 1) % n]
		var e: Vector3 = en[i]
		var ep: Vector3 = en[(i - 1 + n) % n]
		var enx: Vector3 = en[(i + 1) % n]
		var na := (e + ep).normalized() if e.dot(ep) > 0.75 else e
		var nb := (e + enx).normalized() if e.dot(enx) > 0.75 else e
		mb.quad4(key, Vector3(p.x, y0, p.y), Vector3(q.x, y0, q.y), Vector3(q.x, y1, q.y), Vector3(p.x, y1, p.y),
				na, nb, nb, na, col)
		if top:
			mb.tri(key, Vector3(cen.x, y1, cen.y), Vector3(p.x, y1, p.y), Vector3(q.x, y1, q.y),
					Vector3.UP, Vector3.UP, Vector3.UP, top_col)
		if bottom:
			mb.tri(key, Vector3(cen.x, y0, cen.y), Vector3(p.x, y0, p.y), Vector3(q.x, y0, q.y),
					Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, col)


static func _outline3(outline: PackedVector2Array, y: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for p in outline:
		out.append(Vector3(p.x, y, p.y))
	return out


## Thin double-sided vertical band of height h along a polyline (bulwarks, rails).
static func _strip(mb: _MB, pts: PackedVector3Array, h: float, col: Color, closed: bool, key := "paint") -> void:
	var count := pts.size() if closed else pts.size() - 1
	var up := Vector3(0, h, 0)
	for i in count:
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var d := b - a
		if d.length() < 1e-3:
			continue
		var n := d.cross(Vector3.UP).normalized()
		mb.quad(key, a, b, b + up, a + up, n, col)
		mb.quad(key, a, b, b + up, a + up, -n, col)


## Lofts a hull from half cross-sections. `section.call(z)` returns an Array of
## Vector2(x >= 0, y) running from the keel (x = 0) up to the deck edge; all
## sections must have the same point count. seg_cols colours each segment
## between consecutive section points. Returns the deck-edge loop.
static func _hull(mb: _MB, z0: float, z1: float, n: int, section: Callable, seg_cols: Array,
		deck_col: Color, transom: bool, transom_col: Color) -> PackedVector3Array:
	var rows: Array = []
	var mrows: Array = []
	for s in n + 1:
		var t := float(s) / float(n)
		var z := lerpf(z0, z1, (1.0 - cos(PI * t)) * 0.5)
		var sec: Array = section.call(z)
		var row: Array = []
		var mrow: Array = []
		for p: Vector2 in sec:
			row.append(Vector3(p.x, p.y, z))
			mrow.append(Vector3(-p.x, p.y, z))
		rows.append(row)
		mrows.append(mrow)
	_grid(mb, rows, seg_cols, 1.0)
	_grid(mb, mrows, seg_cols, -1.0)
	var last := (rows[0] as Array).size() - 1
	for s in n:
		var a: Vector3 = rows[s][last]
		var b: Vector3 = rows[s + 1][last]
		var am: Vector3 = mrows[s][last]
		var bm: Vector3 = mrows[s + 1][last]
		mb.quad("matte", a, b, bm, am, Vector3.UP, deck_col)
	if transom:
		var poly: Array = (rows[n] as Array).duplicate()
		for j in range(last, 0, -1):
			poly.append(mrows[n][j])
		var cen := Vector3.ZERO
		for p: Vector3 in poly:
			cen += p
		cen /= poly.size()
		var nz := Vector3(0, 0, signf(z1 - z0))
		for i in poly.size():
			mb.tri("paint", cen, poly[i], poly[(i + 1) % poly.size()], nz, nz, nz, transom_col)
	var edge := PackedVector3Array()
	for s in n + 1:
		edge.append(rows[s][last])
	for s in range(n, -1, -1):
		edge.append(mrows[s][last])
	return edge


## Smooth quad grid over rows[station][point]; normals from finite differences,
## oriented so the mid-ship normal points to `side` on X.
static func _grid(mb: _MB, rows: Array, seg_cols: Array, side: float) -> void:
	var ns := rows.size()
	var nj := (rows[0] as Array).size()
	var normals: Array = []
	for s in ns:
		var nrow: Array = []
		for j in nj:
			var ds: Vector3 = rows[mini(s + 1, ns - 1)][j] - rows[maxi(s - 1, 0)][j]
			var dj: Vector3 = rows[s][mini(j + 1, nj - 1)] - rows[s][maxi(j - 1, 0)]
			nrow.append(ds.cross(dj))
		normals.append(nrow)
	var ref: Vector3 = normals[int(ns / 2.0)][int(nj / 2.0)]
	var sgn := 1.0 if ref.x * side >= 0.0 else -1.0
	for s in ns:
		for j in nj:
			var nn: Vector3 = normals[s][j] * sgn
			normals[s][j] = nn.normalized() if nn.length_squared() > 1e-10 else Vector3(side, 0, 0)
	for s in ns - 1:
		for j in nj - 1:
			mb.quad4("paint", rows[s][j], rows[s + 1][j], rows[s + 1][j + 1], rows[s][j + 1],
					normals[s][j], normals[s + 1][j], normals[s + 1][j + 1], normals[s][j + 1], seg_cols[j])


## Superellipse quarter from the keel (0, keel) to the waterline (ww, 0).
static func _bilge(pts: Array, ww: float, keel: float, count: int, expo: float) -> void:
	for k in count:
		var t := float(k) / float(count - 1) * PI * 0.5
		pts.append(Vector2(ww * pow(maxf(sin(t), 0.0), expo), keel * pow(maxf(cos(t), 0.0), expo)))


static func _last_y(section: Callable, z: float) -> float:
	var sec: Array = section.call(z)
	return (sec[sec.size() - 1] as Vector2).y


static func _last_x(section: Callable, z: float) -> float:
	var sec: Array = section.call(z)
	return (sec[sec.size() - 1] as Vector2).x


## Ferry (vapur) -------------------------------------------------------------------

static func _make_ferry(v: int) -> Array:
	var mb := _MB.new()
	var hl := 35.0
	var hb := 7.0
	var dark := Color(0.07, 0.075, 0.085) if v == 0 else Color(0.07, 0.09, 0.15)
	var strake := Color(0.6, 0.61, 0.62)
	var deck := Color(0.46, 0.42, 0.36)
	var upper_deck := Color(0.52, 0.48, 0.42)
	var roof := Color(0.76, 0.76, 0.73)
	var cream := Color(0.9, 0.83, 0.6)
	var black := Color(0.06, 0.06, 0.06)
	var ring := Color(0.95, 0.35, 0.08)

	var section := func(z: float) -> Array:
		var a := absf(z) / hl
		var wd := hb * pow(maxf(0.0, 1.0 - pow(a, 3.2)), 0.42)
		var uw := minf(a / 0.94, 1.0)
		var ww := hb * 0.9 * pow(maxf(0.0, 1.0 - pow(uw, 2.4)), 0.5)
		var keel := -3.0 * (1.0 - pow(a, 5.0))
		var yd := 2.2 + 0.45 * a * a
		var pts: Array = []
		_bilge(pts, ww, keel, 6, 0.6667)
		pts.append(Vector2(lerpf(ww, wd, 0.55), 1.0))
		pts.append(Vector2(lerpf(ww, wd, 0.62), 1.25))
		pts.append(Vector2(wd, yd))
		return pts
	var seg_cols := [dark, dark, dark, dark, dark, dark, strake, WHITE]
	var edge := _hull(mb, -hl, hl, 44, section, seg_cols, deck, false, WHITE)
	_strip(mb, edge, 1.0, WHITE, true)

	# Main deck saloon (its ends stay open under the upper deck overhang).
	_prism(mb, _rrect(0, 0, 6.2, 25.0, 4.0), 2.0, 4.8, WHITE, WHITE, false)
	for side: float in [-1.0, 1.0]:
		var z := -21.0
		while z <= 21.01:
			_panel(mb, Vector3(side * 6.2, 3.55, z), Vector3(side, 0, 0), 1.05, 1.0)
			z += 1.5
	for zs: float in [-1.0, 1.0]:
		for x: float in [-1.5, 1.5]:
			_panel(mb, Vector3(x, 3.55, zs * 25.0), Vector3(0, 0, zs), 1.0, 1.0)
		_panel(mb, Vector3(0, 3.2, zs * 25.0), Vector3(0, 0, zs), 1.0, 2.0, "paint", Color(0.35, 0.33, 0.3))

	# Upper deck slab overhanging the open ends, with posts and a railing.
	var slab := _rrect(0, 0, 6.9, 31.0, 5.5, 6)
	_prism(mb, slab, 4.8, 5.1, WHITE, upper_deck, true, true)
	_strip(mb, _outline3(slab, 5.1), 1.0, WHITE, true)
	for zs: float in [-1.0, 1.0]:
		for x: float in [-4.3, -1.5, 1.5, 4.3]:
			_cyl(mb, Transform3D(Basis.IDENTITY, Vector3(x, 2.3, zs * 29.3)), 0.09, 0.09, 2.5, 6, WHITE, false)

	# Upper saloon.
	var upper := _rrect(0, 0, 5.6, 19.5, 3.5)
	_prism(mb, upper, 5.1, 7.5, WHITE, roof)
	_strip(mb, _outline3(upper, 7.5), 0.9, WHITE, true)
	for side: float in [-1.0, 1.0]:
		var z := -16.5
		while z <= 16.51:
			_panel(mb, Vector3(side * 5.6, 6.35, z), Vector3(side, 0, 0), 1.0, 1.05)
			z += 1.5
	for zs: float in [-1.0, 1.0]:
		for x: float in [-1.0, 1.0]:
			_panel(mb, Vector3(x, 6.35, zs * 19.5), Vector3(0, 0, zs), 1.0, 1.05)

	# Wheelhouses at both ends (double-ended ferry).
	for zs: float in [-1.0, 1.0]:
		var zc := zs * 16.0
		_boxc(mb, Vector3(0, 8.6, zc), Vector3(5.4, 2.2, 3.4), WHITE)
		_boxc(mb, Vector3(0, 9.8, zc), Vector3(5.9, 0.2, 3.9), roof)
		for x: float in [-1.95, -0.65, 0.65, 1.95]:
			_panel(mb, Vector3(x, 9.0, zc + zs * 1.7), Vector3(0, 0, zs), 1.1, 0.8)
		for x: float in [-1.0, 1.0]:
			_panel(mb, Vector3(x, 9.0, zc - zs * 1.7), Vector3(0, 0, -zs), 1.0, 0.8)
		for side: float in [-1.0, 1.0]:
			for dz: float in [-0.8, 0.8]:
				_panel(mb, Vector3(side * 2.7, 9.0, zc + dz), Vector3(side, 0, 0), 1.0, 0.8)
		var mast_h := 5.4 if zs < 0.0 else 4.2
		_cyl(mb, Transform3D(Basis.IDENTITY, Vector3(0, 9.9, zc)), 0.1, 0.06, mast_h, 6, WHITE, false)
		_boxc(mb, Vector3(0, 9.9 + mast_h * 0.7, zc), Vector3(2.2, 0.08, 0.08), WHITE)
		_light(mb, Vector3(0, 9.9 + mast_h + 0.12, zc), 0.3, "glow_white")
	# Sidelights on the bow wheelhouse, stern light at the aft end.
	_light(mb, Vector3(-2.78, 9.3, -17.2), 0.3, "glow_red")
	_light(mb, Vector3(2.78, 9.3, -17.2), 0.3, "glow_green")
	_light(mb, Vector3(0, 3.6, hl - 0.6), 0.3, "glow_white")

	# Funnel: cream with a black top, slightly oval.
	var fb := Basis.from_scale(Vector3(1.0, 1.0, 1.45))
	_cyl(mb, Transform3D(fb, Vector3(0, 7.5, 0)), 1.25, 1.18, 5.4, 16, cream, false)
	_cyl(mb, Transform3D(fb, Vector3(0, 12.9, 0)), 1.2, 1.2, 1.3, 16, black, true)
	_boxc(mb, Vector3(0, 7.8, 0), Vector3(3.2, 0.6, 4.6), roof)

	# Life rings on the upper deck railing.
	for side: float in [-1.0, 1.0]:
		for z: float in [-22.0, -10.0, 10.0, 22.0]:
			_torus(mb, Vector3(side * 6.95, 5.6, z), Vector3(side, 0, 0), 0.33, 0.07, ring, WHITE, 12, 5)
	# Benches on the open main deck ends and on the top deck.
	for zs: float in [-1.0, 1.0]:
		for zr: float in [26.2, 27.8]:
			var yd := _last_y(section, zs * zr)
			for x: float in [-2.2, 2.2]:
				_boxc(mb, Vector3(x, yd + 0.22, zs * zr), Vector3(2.4, 0.44, 0.3), WOOD, "matte")
				_boxc(mb, Vector3(x, yd + 0.46, zs * zr), Vector3(2.6, 0.08, 0.5), WOOD, "matte")
				_boxc(mb, Vector3(x, yd + 0.75, zs * (zr + 0.25)), Vector3(2.6, 0.5, 0.07), WOOD, "matte")
	for side: float in [-1.0, 1.0]:
		for z: float in [-9.5, -5.5, 5.5, 9.5]:
			_boxc(mb, Vector3(side * 3.0, 7.75, z), Vector3(0.3, 0.5, 2.6), WOOD, "matte")
			_boxc(mb, Vector3(side * 3.0, 8.0, z), Vector3(0.5, 0.08, 2.8), WOOD, "matte")
			_boxc(mb, Vector3(side * 2.75, 8.3, z), Vector3(0.07, 0.5, 2.8), WOOD, "matte")
		# Life-raft canisters.
		for z: float in [-12.0, 12.0]:
			var xf := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(side * 4.7, 7.9, z - 0.8))
			_cyl(mb, xf, 0.35, 0.35, 1.6, 8, WHITE, true)
	return [_finish(mb), hl * 2.0, hb * 2.0]


## Fishing boat (balikci teknesi) --------------------------------------------------

static func _make_fishing_boat(v: int) -> Array:
	var mb := _MB.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * (v + 1)
	var length := rng.randf_range(7.0, 12.0)
	var hl := length * 0.5
	var hb := length * 0.165
	var palette := [WHITE, Color(0.1, 0.3, 0.72), Color(0.78, 0.12, 0.1), Color(0.1, 0.5, 0.26),
			Color(0.35, 0.66, 0.86), Color(0.92, 0.74, 0.12)]
	var main: Color = palette[v % 6]
	var stripe: Color = palette[(v % 6 + 1 + rng.randi() % 5) % 6]
	if main == WHITE and stripe == WHITE:
		stripe = palette[1]
	var bottom := Color(0.5, 0.13, 0.1) if rng.randf() < 0.6 else Color(0.14, 0.15, 0.18)
	var boot := Color(0.1, 0.1, 0.11)
	var has_house := v < 6
	var transom := rng.randf() < 0.5
	var draft := 0.35 + 0.03 * length
	var fb := 0.55 + 0.035 * length
	var bow_rise := 0.5 + 0.05 * length

	var section := func(z: float) -> Array:
		var a := z / hl
		var ab := maxf(-a, 0.0)
		var st := maxf(a, 0.0)
		var wd: float
		var ww: float
		var keel: float
		if a < 0.0:
			wd = hb * (1.0 - pow(ab, 1.9))
			ww = hb * 0.85 * (1.0 - pow(minf(ab / 0.88, 1.0), 1.7))
			keel = -draft * (1.0 - pow(ab, 3.0))
		elif transom:
			wd = hb * (1.0 - 0.4 * pow(st, 2.2))
			ww = hb * 0.8 * (1.0 - 0.6 * pow(st, 2.0))
			keel = -draft * (1.0 - 0.5 * pow(st, 3.0))
		else:
			wd = hb * (1.0 - pow(st, 2.2))
			ww = hb * 0.85 * (1.0 - pow(minf(st / 0.9, 1.0), 2.0))
			keel = -draft * (1.0 - pow(st, 3.0))
		var yd := fb + bow_rise * ab * ab + 0.2 * st * st
		var pts: Array = []
		_bilge(pts, ww, keel, 5, 0.85)
		pts.append(Vector2(lerpf(ww, wd, 0.3), 0.12))
		pts.append(Vector2(lerpf(ww, wd, 0.92), yd - 0.32))
		pts.append(Vector2(lerpf(ww, wd, 0.97), yd - 0.14))
		pts.append(Vector2(wd, yd))
		return pts
	var seg_cols := [bottom, bottom, bottom, bottom, boot, main, stripe, WOOD]
	var edge := _hull(mb, -hl, hl, 26, section, seg_cols, DECK_WOOD, transom, main)
	_strip(mb, edge, 0.16, WOOD, transom)

	# Raised stem post (and stern post on double-enders).
	_boxc(mb, Vector3(0, _last_y(section, -hl) + 0.15, -hl + 0.06), Vector3(0.1, 0.5, 0.2), stripe)
	if not transom:
		_boxc(mb, Vector3(0, _last_y(section, hl) + 0.12, hl - 0.06), Vector3(0.1, 0.4, 0.2), stripe)

	var mast_z := -hl * 0.4
	var deck_mast := _last_y(section, mast_z)
	var mast_h := 2.6 + 0.15 * length
	if has_house:
		var zc := hl * 0.18
		var yd := _last_y(section, zc)
		var w := hb * 1.15
		var d := clampf(length * 0.17, 1.3, 2.0)
		var hh := 1.55
		var house_col := WHITE if rng.randf() < 0.7 else main.lerp(WHITE, 0.6)
		_boxc(mb, Vector3(0, yd + hh * 0.5, zc), Vector3(w, hh, d), house_col)
		_boxc(mb, Vector3(0, yd + hh + 0.05, zc), Vector3(w + 0.3, 0.1, d + 0.45), stripe)
		for x: float in [-w * 0.22, w * 0.22]:
			_panel(mb, Vector3(x, yd + hh * 0.68, zc - d * 0.5), Vector3(0, 0, -1), w * 0.36, 0.45)
		for side: float in [-1.0, 1.0]:
			_panel(mb, Vector3(side * w * 0.5, yd + hh * 0.68, zc), Vector3(side, 0, 0), d * 0.5, 0.45)
		_panel(mb, Vector3(0, yd + hh * 0.45, zc + d * 0.5), Vector3(0, 0, 1), 0.6, 1.2, "paint", Color(0.3, 0.25, 0.2))
		_light(mb, Vector3(-w * 0.5 - 0.05, yd + hh - 0.15, zc - d * 0.35), 0.12, "glow_red")
		_light(mb, Vector3(w * 0.5 + 0.05, yd + hh - 0.15, zc - d * 0.35), 0.12, "glow_green")
		# Small searchlight / horn on the roof.
		_boxc(mb, Vector3(0, yd + hh + 0.2, zc - d * 0.2), Vector3(0.25, 0.2, 0.3), Color(0.2, 0.2, 0.2))
	else:
		# Open boat: engine box, thwarts and a tiller.
		var ze := hl * 0.25
		var ye := _last_y(section, ze)
		_boxc(mb, Vector3(0, ye + 0.25, ze), Vector3(0.8, 0.5, 1.0), main.lerp(WHITE, 0.5))
		for zt: float in [-hl * 0.15, hl * 0.6]:
			var hw := _last_x(section, zt)
			_boxc(mb, Vector3(0, _last_y(section, zt) - 0.15, zt), Vector3(hw * 2.0 - 0.1, 0.06, 0.3), WOOD, "matte")
		_boxc(mb, Vector3(0, _last_y(section, hl * 0.85) + 0.3, hl * 0.85), Vector3(0.06, 0.06, 0.9), WOOD, "matte")
		_light(mb, Vector3(-hb * 0.45, _last_y(section, -hl * 0.7) + 0.1, -hl * 0.7), 0.1, "glow_red")
		_light(mb, Vector3(hb * 0.45, _last_y(section, -hl * 0.7) + 0.1, -hl * 0.7), 0.1, "glow_green")
		mast_h *= 0.8

	# Mast with crossbar, all-round white light and a small flag at the top.
	_cyl(mb, Transform3D(Basis.IDENTITY, Vector3(0, deck_mast - 0.1, mast_z)), 0.06, 0.035, mast_h, 6, WOOD, false, "matte")
	_boxc(mb, Vector3(0, deck_mast + mast_h * 0.7, mast_z), Vector3(1.2, 0.05, 0.05), WOOD, "matte")
	var top := Vector3(0, deck_mast + mast_h - 0.12, mast_z)
	_light(mb, top + Vector3(0, 0.2, 0), 0.14, "glow_white")
	var fw := 0.55 + 0.03 * length
	var fh := fw * 0.667
	var fl := [Vector3(0, 0, 0), Vector3(0.04, 0, fw * 0.5), Vector3(-0.02, 0, fw)]
	for i in 2:
		var a: Vector3 = top + (fl[i] as Vector3)
		var b: Vector3 = top + (fl[i + 1] as Vector3)
		var ua := Vector2(i * 0.5, 0)
		var ub := Vector2((i + 1) * 0.5, 0)
		var dn := Vector3(0, -fh, 0)
		mb.tri("flag", a, b, b + dn, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Color(1, 1, 1), ua, ub, ub + Vector2(0, 1))
		mb.tri("flag", a, b + dn, a + dn, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Color(1, 1, 1), ua, ub + Vector2(0, 1), ua + Vector2(0, 1))

	# Nets piled aft with a line of floats, buoys and tyre fenders.
	var net_cols := [Color(0.13, 0.3, 0.2), Color(0.14, 0.24, 0.5), Color(0.72, 0.28, 0.1)]
	var net: Color = net_cols[rng.randi() % 3]
	var zn := hl * 0.62
	var yn := _last_y(section, zn)
	var nw := _last_x(section, zn)
	_ellipsoid(mb, Vector3(-nw * 0.15, yn, zn), Vector3(nw * 0.55, 0.28, length * 0.06), net, 8, 4, "matte")
	_ellipsoid(mb, Vector3(nw * 0.25, yn, zn + length * 0.04), Vector3(nw * 0.45, 0.22, length * 0.05), net.darkened(0.2), 7, 3, "matte")
	for i in 5:
		var fx := -nw * 0.5 + nw * 0.25 * i
		_ellipsoid(mb, Vector3(fx, yn + 0.26 - absf(fx) * 0.2, zn + 0.1 * (i % 2)), Vector3(0.07, 0.07, 0.07),
				Color(0.95, 0.45, 0.05), 5, 3)
	var buoy_cols := [Color(0.95, 0.4, 0.05), WHITE, Color(0.85, 0.1, 0.08)]
	for i in 2 + rng.randi() % 2:
		var zb := -hl * 0.15 + 0.45 * i
		var xb := (0.35 if i % 2 == 0 else -0.4) * _last_x(section, zb)
		_ellipsoid(mb, Vector3(xb, _last_y(section, zb) + 0.15, zb), Vector3(0.18, 0.18, 0.18), buoy_cols[i % 3], 7, 4)
	for side: float in [-1.0, 1.0]:
		for zf: float in [-hl * 0.25, hl * 0.3]:
			var xw := _last_x(section, zf)
			_torus(mb, Vector3(side * (xw + 0.08), _last_y(section, zf) - 0.4, zf), Vector3(side, 0, 0), 0.2, 0.07,
					Color(0.06, 0.06, 0.06), Color(0.09, 0.09, 0.09), 8, 4)
	_light(mb, Vector3(0, _last_y(section, hl * 0.97) + 0.25, hl * 0.95), 0.1, "glow_white")
	return [_finish(mb), length, hb * 2.0]


## Cargo ship -----------------------------------------------------------------------

static func _make_cargo_ship(v: int) -> Array:
	var mb := _MB.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 104729 * (v + 3)
	var length := snappedf(rng.randf_range(120.0, 180.0), 1.0)
	var hl := length * 0.5
	var beam := snappedf(length * 0.155, 0.5)
	var hb := beam * 0.5
	var bulk := v % 3 == 2
	var hull_cols := [Color(0.1, 0.14, 0.25), Color(0.08, 0.08, 0.09), Color(0.42, 0.1, 0.08),
			Color(0.1, 0.25, 0.18), Color(0.25, 0.3, 0.36), Color(0.5, 0.25, 0.1)]
	var hull_col: Color = hull_cols[rng.randi() % hull_cols.size()]
	var red := Color(0.5, 0.13, 0.1)
	var boot := Color(0.08, 0.08, 0.08)
	var deck_col := Color(0.35, 0.36, 0.33) if rng.randf() < 0.5 else Color(0.42, 0.22, 0.16)
	var draft := rng.randf_range(7.0, 9.0)
	var fb := 6.0

	var section := func(z: float) -> Array:
		var a := z / hl
		var ab := maxf(-a, 0.0)
		var st := maxf(a, 0.0)
		var wd: float
		var ww: float
		var keel: float
		if a < 0.0:
			wd = hb * pow(maxf(0.0, 1.0 - pow(ab, 3.0)), 0.75)
			ww = hb * 0.98 * pow(maxf(0.0, 1.0 - pow(minf(ab / 0.96, 1.0), 2.6)), 0.6)
			keel = -draft * (1.0 - pow(ab, 8.0))
		else:
			wd = hb * (1.0 - 0.18 * pow(st, 3.0))
			ww = hb * 0.98 * (1.0 - 0.55 * pow(st, 2.5))
			keel = -draft * (1.0 - 0.75 * pow(st, 3.5))
		var yd := fb + 2.8 * pow(ab, 5.0) + 0.6 * pow(st, 3.0)
		var pts: Array = []
		_bilge(pts, ww, keel, 6, 0.4)
		pts.append(Vector2(lerpf(ww, wd, 0.15), 0.9))
		pts.append(Vector2(wd, yd))
		return pts
	var seg_cols := [red, red, red, red, red, boot, hull_col]
	var edge := _hull(mb, -hl, hl, 56, section, seg_cols, deck_col, true, hull_col)
	_strip(mb, edge, 1.2, hull_col, true)

	# Accommodation block and bridge aft.
	var tiers := 5 if length < 150.0 else 6
	var acc_z := hl - 17.0
	var acc_d := 12.0
	var acc_w := beam * 0.8
	var acc_top := fb + tiers * 2.8
	_boxc(mb, Vector3(0, (fb + acc_top) * 0.5, acc_z), Vector3(acc_w, acc_top - fb, acc_d), WHITE)
	for t in tiers:
		var wy := fb + t * 2.8 + 1.6
		var x := -acc_w * 0.5 + 1.5
		while x < acc_w * 0.5 - 1.0:
			_panel(mb, Vector3(x, wy, acc_z - acc_d * 0.5), Vector3(0, 0, -1), 1.2, 1.0)
			x += 2.2
		for side: float in [-1.0, 1.0]:
			var z := acc_z - acc_d * 0.5 + 1.5
			while z < acc_z + acc_d * 0.5 - 1.0:
				_panel(mb, Vector3(side * acc_w * 0.5, wy, z), Vector3(side, 0, 0), 1.2, 1.0)
				z += 2.4
	var br_z := acc_z - acc_d * 0.5 + 3.0
	_boxc(mb, Vector3(0, acc_top + 1.4, br_z), Vector3(beam, 2.8, 6.0), WHITE)
	_boxc(mb, Vector3(0, acc_top + 2.9, br_z), Vector3(beam + 0.6, 0.2, 6.6), Color(0.7, 0.7, 0.68))
	var bx := -beam * 0.5 + 1.2
	while bx < beam * 0.5 - 0.8:
		_panel(mb, Vector3(bx, acc_top + 1.7, br_z - 3.0), Vector3(0, 0, -1), 1.6, 1.2)
		bx += 1.9
	_light(mb, Vector3(-beam * 0.5 - 0.2, acc_top + 1.8, br_z - 2.0), 0.5, "glow_red")
	_light(mb, Vector3(beam * 0.5 + 0.2, acc_top + 1.8, br_z - 2.0), 0.5, "glow_green")
	# Radar mast and masthead light.
	_cyl(mb, Transform3D(Basis.IDENTITY, Vector3(0, acc_top + 3.0, br_z)), 0.25, 0.18, 6.0, 6, WHITE, false)
	_boxc(mb, Vector3(0, acc_top + 7.0, br_z), Vector3(4.0, 0.25, 0.4), WHITE)
	_light(mb, Vector3(0, acc_top + 9.3, br_z), 0.6, "glow_white")
	# Funnel: generic colour with a light band and a black top.
	var fun_cols := [Color(0.7, 0.15, 0.1), Color(0.15, 0.3, 0.6), Color(0.85, 0.7, 0.4), Color(0.2, 0.45, 0.3)]
	var fun_col: Color = fun_cols[rng.randi() % fun_cols.size()]
	var fbas := Basis.from_scale(Vector3(1.0, 1.0, 1.5))
	var fz := acc_z + acc_d * 0.5 - 3.0
	_cyl(mb, Transform3D(fbas, Vector3(0, acc_top, fz)), 2.4, 2.2, 4.0, 10, fun_col, false)
	_cyl(mb, Transform3D(fbas, Vector3(0, acc_top + 4.0, fz)), 2.2, 2.15, 1.2, 10, WHITE, false)
	_cyl(mb, Transform3D(fbas, Vector3(0, acc_top + 5.2, fz)), 2.15, 2.1, 2.0, 10, fun_col, false)
	_cyl(mb, Transform3D(fbas, Vector3(0, acc_top + 7.2, fz)), 2.1, 2.1, 1.2, 10, Color(0.06, 0.06, 0.06), true)
	# Foremast and stern light.
	var fm_z := -hl + 9.0
	var fm_y := _last_y(section, fm_z)
	_cyl(mb, Transform3D(Basis.IDENTITY, Vector3(0, fm_y, fm_z)), 0.3, 0.2, 11.0, 6, Color(0.9, 0.75, 0.2), false)
	_light(mb, Vector3(0, fm_y + 11.3, fm_z), 0.6, "glow_white")
	_light(mb, Vector3(0, fb + 1.6, hl + 0.1), 0.5, "glow_white")

	var cargo_z0 := -hl + 16.0
	var cargo_z1 := acc_z - acc_d * 0.5 - 2.0
	if not bulk:
		var box_cols := [Color(0.62, 0.15, 0.1), Color(0.15, 0.3, 0.55), Color(0.2, 0.45, 0.3), Color(0.8, 0.45, 0.12),
				Color(0.55, 0.55, 0.55), Color(0.85, 0.85, 0.82), Color(0.4, 0.12, 0.12), Color(0.12, 0.45, 0.5),
				Color(0.75, 0.65, 0.2)]
		var bay := 13.1
		var nbays := int((cargo_z1 - cargo_z0) / bay)
		var rows := int((beam - 1.6) / 2.5)
		for b in nbays:
			var zc := cargo_z1 - bay * 0.5 - b * bay
			var w_here := _last_x(section, zc - 6.0) * 2.0
			var rows_here := mini(rows, int((w_here - 1.6) / 2.5))
			var xs := -float(rows_here - 1) * 2.5 * 0.5
			_boxc(mb, Vector3(0, fb + 0.5, zc), Vector3(rows_here * 2.5 + 0.4, 1.0, 12.6), Color(0.25, 0.28, 0.26))
			var base := rng.randi_range(1, 5)
			if b == nbays - 1:
				base = mini(base, 2)
			for r in rows_here:
				var tiers_here := clampi(base + rng.randi_range(-1, 1), 0, 5)
				for t in tiers_here:
					var c: Color = box_cols[rng.randi() % box_cols.size()]
					c = c.darkened(rng.randf_range(0.0, 0.2))
					_boxc(mb, Vector3(xs + r * 2.5, fb + 1.0 + 2.6 * t + 1.3, zc), Vector3(2.44, 2.55, 12.1), c)
	else:
		# Bulk carrier: hatch covers and deck cranes.
		var hatch_col := Color(0.45, 0.12, 0.1) if rng.randf() < 0.5 else Color(0.2, 0.32, 0.25)
		var nh := 5 if length < 150.0 else 7
		var step := (cargo_z1 - cargo_z0) / nh
		for i in nh:
			var zc := cargo_z0 + step * (i + 0.5)
			var hw := _last_x(section, zc - step * 0.3)
			_boxc(mb, Vector3(0, fb + 0.9, zc), Vector3(hw * 1.2, 1.8, step * 0.72), hatch_col)
			_boxc(mb, Vector3(0, fb + 1.9, zc), Vector3(hw * 1.1, 0.25, step * 0.66), hatch_col.darkened(0.15))
			if i > 0 and i % 2 == 0 or i == 1:
				var cz := zc - step * 0.5
				var crane_col := Color(0.85, 0.7, 0.2)
				_cyl(mb, Transform3D(Basis.IDENTITY, Vector3(0, fb, cz)), 0.9, 0.8, 12.0, 8, crane_col, true)
				_boxc(mb, Vector3(0, fb + 12.5, cz), Vector3(2.4, 2.0, 2.4), crane_col)
				var jib := Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(0, fb + 12.5, cz - 6.5))
				_box(mb, jib, Vector3(0.7, 0.7, 15.0), crane_col)
	return [_finish(mb), length, beam]


## Motorboat ---------------------------------------------------------------------------

static func _make_motorboat(v: int) -> Array:
	var mb := _MB.new()
	var length := 8.0
	var hl := length * 0.5
	var hb := 1.3
	var stripes := [Color(0.08, 0.14, 0.35), Color(0.75, 0.1, 0.1), Color(0.1, 0.5, 0.55), Color(0.08, 0.08, 0.08)]
	var stripe: Color = stripes[v]
	var bottom := Color(0.12, 0.2, 0.38) if v % 2 == 0 else Color(0.5, 0.12, 0.1)
	var section := func(z: float) -> Array:
		var a := z / hl
		var ab := maxf(-a, 0.0)
		var st := maxf(a, 0.0)
		var wd: float
		var ww: float
		var keel: float
		if a < 0.0:
			wd = hb * pow(maxf(0.0, 1.0 - pow(ab, 2.0)), 0.6)
			ww = hb * 0.9 * pow(maxf(0.0, 1.0 - pow(minf(ab / 0.8, 1.0), 2.0)), 0.6)
			keel = -0.5 * (1.0 - pow(ab, 2.5))
		else:
			wd = hb * (1.0 - 0.1 * st * st)
			ww = hb * 0.9 * (1.0 - 0.1 * st * st)
			keel = -0.5 * (1.0 - 0.15 * st)
		var yd := 0.85 + 0.35 * ab * ab
		return [Vector2(0, keel), Vector2(ww * 0.55, keel * 0.45), Vector2(ww * 0.95, -0.03),
				Vector2(lerpf(ww, wd, 0.5), 0.25), Vector2(wd * 0.99, yd - 0.18), Vector2(wd, yd)]
	var seg_cols := [bottom, bottom, WHITE, WHITE, stripe]
	var edge := _hull(mb, -hl, hl, 22, section, seg_cols, Color(0.85, 0.84, 0.8), true, WHITE)
	_strip(mb, edge, 0.08, Color(0.75, 0.75, 0.78), true)

	# Cuddy cabin forward with portholes.
	var cab := _rrect(0, -1.6, 0.95, 1.3, 0.9, 4)
	var yc := _last_y(section, -1.6)
	_prism(mb, cab, yc - 0.1, yc + 0.45, WHITE, WHITE)
	for side: float in [-1.0, 1.0]:
		_panel(mb, Vector3(side * 0.95, yc + 0.22, -1.6), Vector3(side, 0, 0), 0.5, 0.16)
	# Windscreen, console, seats and the outboard engine.
	var yd := _last_y(section, 0.0)
	var glass := Color(0.12, 0.16, 0.2)
	_box(mb, Transform3D(Basis(Vector3.RIGHT, -0.6), Vector3(0, yd + 0.55, -0.15)), Vector3(1.9, 0.5, 0.04), glass)
	_boxc(mb, Vector3(0.45, yd + 0.4, 0.35), Vector3(0.7, 0.8, 0.6), WHITE)
	for x: float in [-0.5, 0.5]:
		_boxc(mb, Vector3(x, yd + 0.2, 1.35), Vector3(0.6, 0.4, 0.6), Color(0.9, 0.88, 0.8))
	_boxc(mb, Vector3(0, yd + 0.2, 3.1), Vector3(2.0, 0.4, 0.6), Color(0.9, 0.88, 0.8))
	_boxc(mb, Vector3(0, yd + 0.15, hl + 0.3), Vector3(0.45, 0.65, 0.6), Color(0.15, 0.15, 0.16))
	_boxc(mb, Vector3(0, yd - 0.55, hl + 0.32), Vector3(0.14, 0.9, 0.25), Color(0.25, 0.25, 0.27))
	# Navigation lights and a stern light pole.
	var yb := _last_y(section, -hl + 0.9)
	_light(mb, Vector3(-0.45, yb + 0.06, -hl + 0.9), 0.08, "glow_red")
	_light(mb, Vector3(0.45, yb + 0.06, -hl + 0.9), 0.08, "glow_green")
	_cyl(mb, Transform3D(Basis.IDENTITY, Vector3(0.7, yd, hl - 0.4)), 0.025, 0.025, 1.0, 5, Color(0.75, 0.75, 0.78), false)
	_light(mb, Vector3(0.7, yd + 1.05, hl - 0.4), 0.09, "glow_white")
	return [_finish(mb), length, hb * 2.0]


## Debug helper: triangle count of a cached ship mesh.
static func triangle_count(ship: Node3D) -> int:
	var mi := ship.get_node_or_null("Mesh") as MeshInstance3D
	if mi == null or mi.mesh == null:
		return 0
	var t := 0
	for i in mi.mesh.get_surface_count():
		t += (mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return t
