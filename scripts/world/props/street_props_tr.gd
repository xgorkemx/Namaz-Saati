class_name StreetPropsTR
extends RefCounted
## Istanbul street props built entirely in code: the red simit cart and tea
## garden (cay bahcesi) furniture - low tables, stools, tulip tea glasses,
## parasols and a counter with a samovar and a double teapot.
##
## Every prop is one MeshInstance3D (vertex-coloured ArrayMesh, one surface per
## material) plus one StaticBody3D with simple box shapes. Meshes, materials
## and shapes are cached per variant, so hundreds of instances share a handful
## of resources. Frame: origin on the ground, the street/customer side faces -Z.

## Ground footprints (X by Z, metres) for placers.
const CART_FOOTPRINT := Vector2(1.75, 0.8) # umbrella canopy (some variants) is 1.7 m wide overhead
const SET_FOOTPRINT := Vector2(1.35, 1.35)
const GARDEN_CELL := 1.75 # spacing of the table sets inside a garden
const GARDEN_MIN_SIZE := Vector2(2.5, 3.2)

const CART_VARIANTS := 8
const SET_VARIANTS := 16

const M_PAINT := 0
const M_METAL := 1
const M_GLASS := 2
const M_SIMIT := 3
const M_GLOW := 4

const _GLOW_SHADER := "res://assets/materials/shaders/night_glow.gdshader"

const CHROME := Color(0.8, 0.81, 0.84)
const DARK := Color(0.07, 0.07, 0.08)
const PORCELAIN := Color(0.95, 0.95, 0.93)

static var _meshes: Dictionary = {} # key -> [ArrayMesh, collision boxes]
static var _materials: Array = []
static var _shapes: Dictionary = {}


## Geometry accumulator --------------------------------------------------------

class Surf:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()


class Builder:
	var surfs: Array = []
	var boxes: Array = [] # [Transform3D, Vector3 size] collision boxes

	func _init() -> void:
		for i in 5:
			surfs.append(Surf.new())

	## Planar quad p0..p3 (in order around its edge); `facing` is the outward
	## normal used to pick the winding (Godot front faces are clockwise).
	func quad(m: int, p: Array, nr: Array, col: Color, facing: Vector3, uvs: Array = []) -> void:
		var s: Surf = surfs[m]
		var base := s.v.size()
		for k in 4:
			s.v.append(p[k])
			s.n.append(nr[k])
			s.c.append(col)
			s.uv.append(uvs[k] if uvs.size() == 4 else Vector2.ZERO)
		var d0: Vector3 = p[2] - p[0]
		var d1: Vector3 = p[3] - p[1]
		var order := [0, 2, 1, 0, 3, 2] if d0.cross(d1).dot(facing) > 0.0 else [0, 1, 2, 0, 2, 3]
		for o: int in order:
			s.idx.append(base + o)

	func box(m: int, xf: Transform3D, size: Vector3, col: Color) -> void:
		var h := size * 0.5
		var nb := xf.basis.inverse().transposed()
		for axis in 3:
			for sgn: float in [-1.0, 1.0]:
				var nn := Vector3.ZERO
				nn[axis] = sgn
				var u := Vector3.ZERO
				u[(axis + 1) % 3] = h[(axis + 1) % 3]
				var w := Vector3.ZERO
				w[(axis + 2) % 3] = h[(axis + 2) % 3]
				var cc := nn * h[axis]
				var wn := (nb * nn).normalized()
				quad(m, [xf * (cc - u - w), xf * (cc + u - w), xf * (cc + u + w), xf * (cc - u + w)],
						[wn, wn, wn, wn], col, wn,
						[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])

	## Axis-aligned box at `center` (inside frame `xf`).
	func bx(m: int, xf: Transform3D, center: Vector3, size: Vector3, col: Color, basis := Basis.IDENTITY) -> void:
		box(m, xf * Transform3D(basis, center), size, col)

	## Surface of revolution around local Y; `prof` = (radius, y) points.
	## `stripe` (alpha > 0) colours every other segment; `both` adds back faces.
	func lathe(m: int, xf: Transform3D, prof: PackedVector2Array, segs: int, col: Color,
			flat := false, stripe := Color(0, 0, 0, 0), band_cols: Array = [], both := false, a0 := 0.0) -> void:
		var nb := xf.basis.inverse().transposed()
		for j in prof.size() - 1:
			var p0 := prof[j]
			var p1 := prof[j + 1]
			if p0.x <= 0.0001 and p1.x <= 0.0001:
				continue
			var d := p1 - p0
			var n2 := Vector2(d.y, -d.x).normalized()
			var bc: Color = band_cols[j] if j < band_cols.size() else col
			for i in segs:
				var aa := a0 + TAU * i / segs
				var ab := a0 + TAU * (i + 1) / segs
				var am := (aa + ab) * 0.5
				var ca := Vector2(cos(aa), sin(aa))
				var cb := Vector2(cos(ab), sin(ab))
				var pts := [
					xf * Vector3(p0.x * ca.x, p0.y, p0.x * ca.y),
					xf * Vector3(p0.x * cb.x, p0.y, p0.x * cb.y),
					xf * Vector3(p1.x * cb.x, p1.y, p1.x * cb.y),
					xf * Vector3(p1.x * ca.x, p1.y, p1.x * ca.y),
				]
				var fm := (nb * Vector3(n2.x * cos(am), n2.y, n2.x * sin(am))).normalized()
				var nr: Array
				if flat:
					nr = [fm, fm, fm, fm]
				else:
					var na := (nb * Vector3(n2.x * ca.x, n2.y, n2.x * ca.y)).normalized()
					var nbb := (nb * Vector3(n2.x * cb.x, n2.y, n2.x * cb.y)).normalized()
					nr = [na, nbb, nbb, na]
				var qc := stripe if (stripe.a > 0.0 and i % 2 == 1) else bc
				var u0 := float(i) / segs
				var u1 := float(i + 1) / segs
				quad(m, pts, nr, qc, fm, [Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, 1), Vector2(u0, 1)])
				if both:
					quad(m, pts, [-nr[0], -nr[1], -nr[2], -nr[3]], qc.darkened(0.2), -fm)

	func torus(m: int, xf: Transform3D, big_r: float, small_r: float, rings: int, segs: int, col: Color) -> void:
		var nb := xf.basis.inverse().transposed()
		for i in rings:
			for j in segs:
				var p: Array = []
				var nr: Array = []
				var uvs: Array = []
				for k in 4:
					var ii := i + (1 if (k == 1 or k == 2) else 0)
					var jj := j + (1 if k >= 2 else 0)
					var a := TAU * ii / rings
					var b := TAU * jj / segs
					var dir := Vector3(cos(b) * cos(a), sin(b), cos(b) * sin(a))
					p.append(xf * (Vector3(cos(a), 0.0, sin(a)) * big_r + dir * small_r))
					nr.append((nb * dir).normalized())
					uvs.append(Vector2(3.0 * ii / rings, float(jj) / segs))
				var fn: Vector3 = (nr[0] + nr[1] + nr[2] + nr[3]).normalized()
				quad(m, p, nr, col, fn, uvs)

	func collide(center: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
		boxes.append([Transform3D(basis, center), size])

	func commit(mats: Array) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for i in surfs.size():
			var s: Surf = surfs[i]
			if s.v.is_empty():
				continue
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = s.v
			arr[Mesh.ARRAY_NORMAL] = s.n
			arr[Mesh.ARRAY_COLOR] = s.c
			arr[Mesh.ARRAY_TEX_UV] = s.uv
			arr[Mesh.ARRAY_INDEX] = s.idx
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.surface_set_material(mesh.get_surface_count() - 1, mats[i])
		return mesh


## Public API ------------------------------------------------------------------

## Red Istanbul simit cart: wheeled cabinet, glass display case with stacked
## simits, handle and support legs, night bulb on top, umbrella on some
## variants. Long side (1.1 m, along X) faces the street (-Z).
static func build_simit_cart(seed: int) -> Node3D:
	var v := posmod(seed, CART_VARIANTS)
	var key := "cart|%d" % v
	if not _meshes.has(key):
		var b := Builder.new()
		_cart_geometry(b, v)
		_meshes[key] = [b.commit(_mats()), b.boxes]
	return _instantiate("SimitCart", key, 200.0)


## Tea garden set: low wooden table, 2-4 low stools (plastic or wood/straw),
## tulip tea glasses on saucers, sometimes a sugar bowl or a backgammon board.
static func build_cay_garden_set(seed: int) -> Node3D:
	var v := posmod(seed, SET_VARIANTS)
	var key := "set|%d" % v
	if not _meshes.has(key):
		var b := Builder.new()
		_set_geometry(b, v)
		_meshes[key] = [b.commit(_mats()), b.boxes]
	return _instantiate("CayGardenSet", key, 140.0)


## Tea garden filling a width (X) x depth (Z) rectangle centred on the origin:
## table sets on a GARDEN_CELL grid under parasols, planters at the street
## corners and a tea counter (samovar + double teapot) along the back (+Z).
static func build_cay_garden(width: float, depth: float, seed: int) -> Node3D:
	var w := maxf(width, GARDEN_MIN_SIZE.x)
	var d := maxf(depth, GARDEN_MIN_SIZE.y)
	var root := Node3D.new()
	root.name = "CayGarden"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, snappedf(w, 0.1), snappedf(d, 0.1)])
	var back := 1.2 # strip along +Z reserved for the counter
	var front := 0.45 # strip along -Z for planters
	var cols := maxi(1, int(w / GARDEN_CELL))
	var rows := maxi(1, int((d - back - front) / GARDEN_CELL))
	var gx0 := -cols * GARDEN_CELL * 0.5 + GARDEN_CELL * 0.5
	var zc := (-d * 0.5 + front + d * 0.5 - back) * 0.5
	var gz0 := zc - rows * GARDEN_CELL * 0.5 + GARDEN_CELL * 0.5
	for r in rows:
		for c in cols:
			var s := build_cay_garden_set(seed * 131 + r * 17 + c * 3)
			s.position = Vector3(gx0 + c * GARDEN_CELL + rng.randf_range(-0.1, 0.1), 0.0,
					gz0 + r * GARDEN_CELL + rng.randf_range(-0.1, 0.1))
			s.rotation.y = rng.randf_range(-0.3, 0.3)
			root.add_child(s)
	var key := "garden|%s|%s|%d" % [snappedf(w, 0.1), snappedf(d, 0.1), seed]
	if not _meshes.has(key):
		var b := Builder.new()
		_garden_geometry(b, rng, w, d, cols, rows, gx0, gz0, back)
		_meshes[key] = [b.commit(_mats()), b.boxes]
	var extras := _instantiate("Extras", key, 250.0)
	root.add_child(extras)
	return root


## Instancing ------------------------------------------------------------------

static func _instantiate(node_name: String, key: String, view_dist: float) -> Node3D:
	var entry: Array = _meshes[key]
	var root := Node3D.new()
	root.name = node_name
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = entry[0]
	mi.visibility_range_end = view_dist
	root.add_child(mi)
	var boxes: Array = entry[1]
	if not boxes.is_empty():
		var body := StaticBody3D.new()
		body.name = "Collision"
		body.collision_layer = PhysicsLayers.WORLD
		body.collision_mask = 0
		for bx: Array in boxes:
			var cs := CollisionShape3D.new()
			cs.shape = _box_shape(bx[1])
			cs.transform = bx[0]
			body.add_child(cs)
		root.add_child(body)
	return root


static func _box_shape(size: Vector3) -> BoxShape3D:
	var key := str(size.snappedf(0.01))
	if not _shapes.has(key):
		var s := BoxShape3D.new()
		s.size = size
		_shapes[key] = s
	return _shapes[key]


## Materials -------------------------------------------------------------------

static func _mats() -> Array:
	if _materials.is_empty():
		var paint := StandardMaterial3D.new()
		paint.vertex_color_use_as_albedo = true
		paint.vertex_color_is_srgb = true
		paint.roughness = 0.62
		var metal := StandardMaterial3D.new()
		metal.vertex_color_use_as_albedo = true
		metal.vertex_color_is_srgb = true
		metal.metallic = 0.85
		metal.roughness = 0.3
		var glass := StandardMaterial3D.new()
		glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glass.albedo_color = Color(0.86, 0.93, 0.96, 0.2)
		glass.roughness = 0.05
		glass.metallic_specular = 0.9
		var simit := StandardMaterial3D.new()
		simit.vertex_color_use_as_albedo = true
		simit.vertex_color_is_srgb = true
		simit.albedo_texture = _simit_texture()
		simit.roughness = 0.78
		var glow := ShaderMaterial.new()
		glow.shader = load(_GLOW_SHADER)
		glow.set_shader_parameter("color", Color(1.0, 0.8, 0.5))
		glow.set_shader_parameter("energy", 4.0)
		_materials = [paint, metal, glass, simit, glow]
	return _materials


## Golden-brown crust with scattered sesame seeds (tiles 3x around a simit).
static func _simit_texture() -> Texture2D:
	var img := Image.create(64, 32, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var crust := Color(0.66, 0.36, 0.13)
	for y in 32:
		# Top of the tube (v ~ 0.25) is darker/baked, the inside rim paler.
		var bake := 0.5 + 0.5 * sin(TAU * y / 32.0)
		for x in 64:
			var c := crust.darkened(0.18 * bake + 0.08 * rng.randf()).lightened(0.05 * rng.randf())
			img.set_pixel(x, y, c)
	var seed_col := Color(0.93, 0.8, 0.52)
	for i in 300:
		var x := rng.randi() % 64
		var y := rng.randi() % 32
		var c := seed_col.darkened(rng.randf() * 0.15)
		img.set_pixel(x, y, c)
		img.set_pixel((x + 1) % 64, y, c.darkened(0.1))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _sphere_prof(r: float, n: int, y0 := 0.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in n + 1:
		var t := PI * k / n
		out.append(Vector2(maxf(r * sin(t), 0.0), y0 - r * cos(t)))
	return out


## Simit cart ------------------------------------------------------------------

static func _cart_geometry(b: Builder, variant: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * (variant + 1)
	var red := Color(0.7, 0.05, 0.06).lerp(Color(0.86, 0.1, 0.08), rng.randf())
	var trim := Color(0.93, 0.9, 0.84) if variant % 2 == 0 else Color(0.95, 0.78, 0.25)
	var o := Transform3D.IDENTITY
	var cl := 1.1 # cabinet length (X)
	var cw := 0.62 # cabinet width (Z)
	# Cabinet with a trim band on both long sides and chrome edges.
	b.bx(M_PAINT, o, Vector3(0, 0.62, 0), Vector3(cl, 0.5, cw), red)
	for sz: float in [-1.0, 1.0]:
		b.bx(M_PAINT, o, Vector3(0, 0.66, sz * (cw * 0.5 + 0.004)), Vector3(cl * 0.9, 0.07, 0.008), trim)
		b.bx(M_PAINT, o, Vector3(0, 0.52, sz * (cw * 0.5 + 0.004)), Vector3(cl * 0.9, 0.02, 0.008), trim)
	b.bx(M_METAL, o, Vector3(0, 0.375, 0), Vector3(cl + 0.02, 0.03, cw + 0.02), CHROME)
	b.bx(M_METAL, o, Vector3(0, 0.885, 0), Vector3(cl + 0.03, 0.03, cw + 0.03), CHROME)
	# Glass display case.
	var ch := 0.43
	var cy := 0.9 + ch * 0.5
	var gl := cl - 0.06
	var gw := cw - 0.06
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bx(M_PAINT, o, Vector3(sx * gl * 0.5, cy, sz * gw * 0.5), Vector3(0.035, ch, 0.035), red)
	b.bx(M_GLASS, o, Vector3(0, cy, -gw * 0.5), Vector3(gl, ch, 0.006), Color.WHITE)
	b.bx(M_GLASS, o, Vector3(0, cy, gw * 0.5), Vector3(gl, ch, 0.006), Color.WHITE)
	b.bx(M_GLASS, o, Vector3(-gl * 0.5, cy, 0), Vector3(0.006, ch, gw), Color.WHITE)
	b.bx(M_GLASS, o, Vector3(gl * 0.5, cy, 0), Vector3(0.006, ch, gw), Color.WHITE)
	b.bx(M_METAL, o, Vector3(0, 0.905, 0), Vector3(gl - 0.03, 0.01, gw - 0.03), CHROME) # tray
	# Roof slab + hipped top, trim edge.
	b.bx(M_PAINT, o, Vector3(0, 1.345, 0), Vector3(cl + 0.04, 0.03, cw + 0.04), red)
	b.bx(M_PAINT, o, Vector3(0, 1.365, 0), Vector3(cl + 0.05, 0.012, cw + 0.05), trim)
	var pyr := Transform3D(Basis.from_scale(Vector3(cl + 0.02, 1.0, cw + 0.02)), Vector3(0, 1.37, 0))
	b.lathe(M_PAINT, pyr, PackedVector2Array([Vector2(0.7071, 0.0), Vector2(0.0, 0.16)]), 4, red, true, Color(0, 0, 0, 0), [], false, PI * 0.25)
	# Night bulb on a short stem at the apex.
	b.bx(M_METAL, o, Vector3(0, 1.56, 0), Vector3(0.02, 0.08, 0.02), CHROME)
	b.lathe(M_GLOW, Transform3D(Basis.IDENTITY, Vector3(0, 1.64, 0)), _sphere_prof(0.045, 4), 6, Color.WHITE)
	# Simits piled in the case (3 x 2 piles).
	var simit_col := Color(1, 1, 1)
	for px: float in [-0.3, 0.0, 0.3]:
		for pz: float in [-0.125, 0.125]:
			var count := 2 + rng.randi() % 4
			for k in count:
				var tilt := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.14))
				var pos := Vector3(px + rng.randf_range(-0.02, 0.02), 0.935 + k * 0.042, pz + rng.randf_range(-0.015, 0.015))
				b.torus(M_SIMIT, Transform3D(tilt * Basis(Vector3.UP, rng.randf() * TAU), pos), 0.074, 0.023, 9, 5,
						simit_col * rng.randf_range(0.82, 1.05))
	# Wheels on an axle (axis along Z), slightly towards the -X end.
	var wx := -0.12
	var wr := 0.29
	var wheel := PackedVector2Array([Vector2(0, -0.018), Vector2(0.19, -0.018), Vector2(0.22, -0.028), Vector2(wr, -0.028),
			Vector2(wr, 0.028), Vector2(0.22, 0.028), Vector2(0.19, 0.018), Vector2(0, 0.018)])
	var wcols := [red, DARK, DARK, DARK, DARK, DARK, red]
	for sz: float in [-1.0, 1.0]:
		var wxf := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(wx, wr, sz * (cw * 0.5 + 0.05)))
		b.lathe(M_PAINT, wxf, wheel, 12, DARK, false, Color(0, 0, 0, 0), wcols)
		b.bx(M_METAL, o, Vector3(wx, 0.33, sz * (cw * 0.5 - 0.02)), Vector3(0.03, 0.09, 0.02), CHROME)
	b.bx(M_METAL, o, Vector3(wx, wr, 0), Vector3(0.03, 0.03, cw + 0.14), CHROME)
	# Support legs at the handle end.
	for sz: float in [-1.0, 1.0]:
		b.bx(M_METAL, o, Vector3(cl * 0.5 - 0.06, 0.19, sz * (cw * 0.5 - 0.06)), Vector3(0.03, 0.37, 0.03), CHROME)
		b.bx(M_PAINT, o, Vector3(cl * 0.5 - 0.06, 0.015, sz * (cw * 0.5 - 0.06)), Vector3(0.05, 0.03, 0.05), DARK)
	# Push handle.
	for sz: float in [-1.0, 1.0]:
		b.bx(M_METAL, o, Vector3(cl * 0.5 + 0.15, 0.8, sz * 0.22), Vector3(0.3, 0.025, 0.025), CHROME)
	b.bx(M_PAINT, o, Vector3(cl * 0.5 + 0.3, 0.8, 0), Vector3(0.035, 0.035, 0.5), DARK)
	b.collide(Vector3(0, 0.7, 0), Vector3(cl + 0.04, 1.4, cw + 0.16))
	b.collide(Vector3(cl * 0.5 + 0.16, 0.8, 0), Vector3(0.32, 0.08, 0.5))
	# Umbrella on some variants: pole at the back -X corner.
	if variant % 4 != 0:
		var canopy: Color = [Color(0.85, 0.08, 0.07), Color(0.92, 0.85, 0.68), Color(0.12, 0.28, 0.6)][variant % 3]
		var stripe := Color(0.97, 0.96, 0.92) if variant % 3 != 1 else Color(0, 0, 0, 0)
		var pole := Vector3(-cl * 0.5 + 0.03, 0.0, cw * 0.5 + 0.03)
		b.bx(M_METAL, o, pole + Vector3(0, 1.25, 0), Vector3(0.03, 1.7, 0.03), CHROME)
		b.lathe(M_PAINT, Transform3D(Basis.IDENTITY, pole + Vector3(0, 1.86, 0)),
				PackedVector2Array([Vector2(0.85, 0.0), Vector2(0.0, 0.26)]), 8, canopy, true, stripe, [], true)
		b.lathe(M_METAL, Transform3D(Basis.IDENTITY, pole + Vector3(0, 2.12, 0)), _sphere_prof(0.025, 3), 5, CHROME)
		b.collide(pole + Vector3(0, 1.25, 0), Vector3(0.06, 1.7, 0.06))


## Tea garden set --------------------------------------------------------------

## One tulip glass of tea on a saucer, spoon inside. `xf` = saucer base.
static func _tea_glass(b: Builder, xf: Transform3D, tea: Color) -> void:
	b.lathe(M_PAINT, xf, PackedVector2Array([Vector2(0, 0), Vector2(0.04, 0), Vector2(0.055, 0.011),
			Vector2(0.05, 0.012), Vector2(0, 0.007)]), 8, PORCELAIN)
	b.lathe(M_PAINT, xf, PackedVector2Array([Vector2(0, 0.01), Vector2(0.019, 0.01), Vector2(0.0205, 0.017),
			Vector2(0.0145, 0.045), Vector2(0.021, 0.074), Vector2(0.0205, 0.084), Vector2(0, 0.084)]), 8, tea)
	b.lathe(M_GLASS, xf, PackedVector2Array([Vector2(0, 0.008), Vector2(0.021, 0.008), Vector2(0.023, 0.017),
			Vector2(0.0165, 0.045), Vector2(0.0235, 0.075), Vector2(0.0215, 0.1)]), 8, Color.WHITE)
	b.box(M_METAL, xf * Transform3D(Basis(Vector3.BACK, 0.22), Vector3(0.01, 0.07, 0.0)), Vector3(0.004, 0.11, 0.0025), CHROME)


static func _stool(b: Builder, t: Transform3D, plastic: bool, col: Color, wood: Color) -> void:
	var h := 0.34
	if plastic:
		b.bx(M_PAINT, t, Vector3(0, h - 0.015, 0), Vector3(0.3, 0.03, 0.3), col)
		for s: float in [-1.0, 1.0]:
			b.bx(M_PAINT, t, Vector3(0, h - 0.055, s * 0.14), Vector3(0.28, 0.05, 0.015), col)
			b.bx(M_PAINT, t, Vector3(s * 0.14, h - 0.055, 0), Vector3(0.015, 0.05, 0.28), col)
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				b.bx(M_PAINT, t, Vector3(sx * 0.125, (h - 0.03) * 0.5, sz * 0.125), Vector3(0.035, h - 0.03, 0.035), col)
	else:
		# Wooden frame with a woven straw seat.
		b.bx(M_PAINT, t, Vector3(0, h - 0.02, 0), Vector3(0.29, 0.035, 0.29), col)
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				b.bx(M_PAINT, t, Vector3(sx * 0.13, h * 0.5, sz * 0.13), Vector3(0.035, h, 0.035), wood)
		for s: float in [-1.0, 1.0]:
			b.bx(M_PAINT, t, Vector3(0, 0.1, s * 0.13), Vector3(0.24, 0.02, 0.02), wood)
			b.bx(M_PAINT, t, Vector3(s * 0.13, h - 0.02, 0), Vector3(0.02, 0.04, 0.3), wood)


static func _set_geometry(b: Builder, variant: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 104729 * (variant + 3)
	var o := Transform3D.IDENTITY
	var wood := Color(0.5, 0.31, 0.16).lerp(Color(0.3, 0.17, 0.09), rng.randf())
	var plastic := rng.randf() < 0.6
	var plastic_cols := [Color(0.78, 0.08, 0.08), Color(0.1, 0.3, 0.72), Color(0.82, 0.08, 0.1), Color(0.12, 0.45, 0.25)]
	var base_col: Color = plastic_cols[rng.randi() % plastic_cols.size()]
	var straw := Color(0.8, 0.66, 0.38)
	# Low table.
	var th := 0.48
	var top := Color(0.62, 0.42, 0.24).lerp(wood, 0.5) if rng.randf() < 0.5 else wood.lightened(0.1)
	b.bx(M_PAINT, o, Vector3(0, th - 0.015, 0), Vector3(0.52, 0.03, 0.52), top)
	for s: float in [-1.0, 1.0]:
		b.bx(M_PAINT, o, Vector3(0, th - 0.055, s * 0.22), Vector3(0.44, 0.05, 0.02), wood)
		b.bx(M_PAINT, o, Vector3(s * 0.22, th - 0.055, 0), Vector3(0.02, 0.05, 0.44), wood)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bx(M_PAINT, o, Vector3(sx * 0.215, (th - 0.03) * 0.5, sz * 0.215), Vector3(0.035, th - 0.03, 0.035), wood)
	b.collide(Vector3(0, th * 0.5, 0), Vector3(0.52, th, 0.52))
	# Stools on 2-4 sides.
	var dirs: Array = [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(1, 0, 0)]
	if rng.randf() < 0.5:
		dirs = [Vector3(-1, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 0, 1)]
	var count := 2 + rng.randi() % 3
	var tea := Color(0.5, 0.1, 0.03).lerp(Color(0.68, 0.24, 0.05), rng.randf())
	for i in count:
		var dir: Vector3 = dirs[i]
		var side := Vector3(dir.z, 0, -dir.x)
		var yaw := rng.randf_range(-0.3, 0.3)
		var pos := dir * rng.randf_range(0.47, 0.55) + side * rng.randf_range(-0.06, 0.06)
		var col := base_col
		if plastic and rng.randf() < 0.25:
			col = plastic_cols[rng.randi() % plastic_cols.size()]
		_stool(b, Transform3D(Basis(Vector3.UP, yaw), pos), plastic, col if plastic else straw, wood)
		b.collide(pos + Vector3(0, 0.17, 0), Vector3(0.3, 0.34, 0.3), Basis(Vector3.UP, yaw))
		# A glass of tea in front of every seat.
		var gp := dir * 0.16 + side * rng.randf_range(-0.09, 0.09) + Vector3(0, th, 0)
		_tea_glass(b, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), gp), tea)
	# Centre of the table: backgammon board and/or sugar bowl.
	var r := rng.randf()
	if r < 0.3:
		b.bx(M_PAINT, o, Vector3(0, th + 0.017, 0.0), Vector3(0.34, 0.035, 0.22), Color(0.35, 0.2, 0.1))
		for s: float in [-1.0, 1.0]:
			b.bx(M_PAINT, o, Vector3(s * 0.085, th + 0.0352, 0.0), Vector3(0.15, 0.002, 0.19), Color(0.82, 0.68, 0.45))
	if r > 0.2:
		var sugar := PORCELAIN if rng.randf() < 0.5 else CHROME
		var m := M_PAINT if sugar == PORCELAIN else M_METAL
		var sp := Vector3(0.12, th, 0.12) if r < 0.3 else Vector3(0, th, 0)
		b.lathe(m, Transform3D(Basis.IDENTITY, sp), PackedVector2Array([Vector2(0, 0), Vector2(0.03, 0), Vector2(0.04, 0.035),
				Vector2(0.036, 0.045), Vector2(0.012, 0.055), Vector2(0.012, 0.066), Vector2(0, 0.066)]), 8, sugar)


## Tea garden extras -----------------------------------------------------------

static func _garden_geometry(b: Builder, rng: RandomNumberGenerator, w: float, d: float,
		cols: int, rows: int, gx0: float, gz0: float, back: float) -> void:
	var o := Transform3D.IDENTITY
	var canopy_sets := [
		[Color(0.92, 0.89, 0.8), Color(0, 0, 0, 0)],
		[Color(0.72, 0.07, 0.07), Color(0.95, 0.93, 0.88)],
		[Color(0.13, 0.36, 0.22), Color(0.93, 0.9, 0.8)],
		[Color(0.12, 0.17, 0.38), Color(0, 0, 0, 0)],
	]
	var cs: Array = canopy_sets[rng.randi() % canopy_sets.size()]
	# Parasols on odd grid corners (each shades up to four sets).
	var half := GARDEN_CELL * 0.5
	var spots: Array = []
	for i in range(1, cols + 1, 2):
		for j in range(1, rows + 1, 2):
			spots.append(Vector3(gx0 - half + mini(i, cols) * GARDEN_CELL, 0, gz0 - half + mini(j, rows) * GARDEN_CELL))
	for k in spots.size():
		var p: Vector3 = spots[k]
		var top := 2.3 + 0.06 * (k % 3) # staggered so neighbouring canopies never z-fight
		b.lathe(M_PAINT, Transform3D(Basis.IDENTITY, p), PackedVector2Array([Vector2(0, 0.07), Vector2(0.24, 0.07), Vector2(0.26, 0.0), Vector2(0, 0)]), 8, DARK)
		b.bx(M_METAL, o, p + Vector3(0, top * 0.5 + 0.1, 0), Vector3(0.045, top + 0.1, 0.045), CHROME)
		b.lathe(M_PAINT, Transform3D(Basis.IDENTITY, p + Vector3(0, top - 0.3, 0)),
				PackedVector2Array([Vector2(1.5, 0.0), Vector2(1.5, 0.14), Vector2(0.0, 0.52)]), 8, cs[0], true, cs[1], [], true)
		b.lathe(M_GLOW, Transform3D(Basis.IDENTITY, p + Vector3(0.09, top - 0.22, 0)), _sphere_prof(0.04, 4), 6, Color.WHITE)
		b.collide(p + Vector3(0, top * 0.5, 0), Vector3(0.1, top, 0.1))
		b.collide(p + Vector3(0, 0.035, 0), Vector3(0.5, 0.07, 0.5))
	# Tea counter along the back edge.
	var cx := clampf(w * 0.5 - 1.05, -w * 0.5 + 0.85, w * 0.5 - 0.85)
	var cz := d * 0.5 - back * 0.5
	var c0 := Transform3D(Basis.IDENTITY, Vector3(cx, 0, cz))
	var body_col: Color = [Color(0.42, 0.24, 0.12), Color(0.12, 0.32, 0.3), Color(0.55, 0.12, 0.1)][rng.randi() % 3]
	b.bx(M_PAINT, c0, Vector3(0, 0.46, 0), Vector3(1.5, 0.92, 0.55), body_col)
	b.bx(M_PAINT, c0, Vector3(0, 0.05, -0.27), Vector3(1.46, 0.1, 0.02), DARK) # kick plate
	for s: float in [-1.0, 0.0, 1.0]:
		b.bx(M_PAINT, c0, Vector3(s * 0.5, 0.48, -0.28), Vector3(0.43, 0.6, 0.01), body_col.lightened(0.12)) # panels
	b.bx(M_METAL, c0, Vector3(0, 0.94, 0), Vector3(1.6, 0.04, 0.62), CHROME)
	b.collide(Vector3(cx, 0.48, cz), Vector3(1.6, 0.96, 0.62))
	# Samovar.
	var brass := CHROME if rng.randf() < 0.5 else Color(0.85, 0.62, 0.3)
	var sv := c0 * Transform3D(Basis.IDENTITY, Vector3(0.45, 0.96, 0.05))
	b.lathe(M_METAL, sv, PackedVector2Array([Vector2(0, 0), Vector2(0.12, 0), Vector2(0.12, 0.03), Vector2(0.07, 0.06),
			Vector2(0.07, 0.1), Vector2(0.15, 0.13), Vector2(0.165, 0.3), Vector2(0.14, 0.4), Vector2(0.06, 0.43),
			Vector2(0.06, 0.47), Vector2(0.1, 0.49), Vector2(0.03, 0.52), Vector2(0.03, 0.6), Vector2(0, 0.6)]), 10, brass)
	for s: float in [-1.0, 1.0]:
		b.bx(M_METAL, sv, Vector3(s * 0.19, 0.33, 0), Vector3(0.05, 0.02, 0.03), brass)
	b.bx(M_METAL, sv, Vector3(0, 0.17, -0.18), Vector3(0.025, 0.025, 0.07), brass) # tap
	b.bx(M_PAINT, sv, Vector3(0, 0.15, -0.21), Vector3(0.02, 0.04, 0.02), DARK)
	# Double teapot (caydanlik) on a gas ring.
	var tp := c0 * Transform3D(Basis.IDENTITY, Vector3(-0.05, 0.96, 0.08))
	b.lathe(M_PAINT, tp, PackedVector2Array([Vector2(0, 0.04), Vector2(0.11, 0.04), Vector2(0.11, 0.0), Vector2(0, 0)]), 8, DARK)
	b.lathe(M_METAL, tp, PackedVector2Array([Vector2(0, 0.04), Vector2(0.11, 0.04), Vector2(0.12, 0.06), Vector2(0.12, 0.17),
			Vector2(0.09, 0.2), Vector2(0.065, 0.205), Vector2(0.075, 0.24), Vector2(0.08, 0.28), Vector2(0.06, 0.31),
			Vector2(0.02, 0.32), Vector2(0.02, 0.34), Vector2(0, 0.34)]), 10, CHROME)
	b.bx(M_METAL, tp, Vector3(0, 0.15, -0.15), Vector3(0.02, 0.02, 0.09), CHROME, Basis(Vector3.RIGHT, -0.6))
	b.bx(M_METAL, tp, Vector3(0, 0.27, -0.1), Vector3(0.015, 0.015, 0.06), CHROME, Basis(Vector3.RIGHT, -0.5))
	b.bx(M_PAINT, tp, Vector3(0, 0.25, 0.13), Vector3(0.02, 0.12, 0.02), DARK)
	# Round tray with glasses ready to serve.
	var tr := c0 * Transform3D(Basis.IDENTITY, Vector3(-0.48, 0.96, -0.04))
	b.lathe(M_METAL, tr, PackedVector2Array([Vector2(0, 0), Vector2(0.17, 0), Vector2(0.18, 0.015), Vector2(0, 0.008)]), 10, CHROME)
	var tea := Color(0.55, 0.12, 0.04)
	for k in 4:
		var a := TAU * k / 4.0 + 0.4
		_tea_glass(b, tr * Transform3D(Basis.IDENTITY, Vector3(cos(a) * 0.1, 0.008, sin(a) * 0.1)), tea)
	# Planters with geraniums at the street corners.
	if w >= 3.0:
		var pot := Color(0.62, 0.32, 0.2) if rng.randf() < 0.6 else Color(0.7, 0.7, 0.68)
		for s: float in [-1.0, 1.0]:
			var pp := Vector3(s * (w * 0.5 - 0.55), 0, -d * 0.5 + 0.25)
			b.bx(M_PAINT, o, pp + Vector3(0, 0.21, 0), Vector3(0.9, 0.42, 0.36), pot)
			var bush := Transform3D(Basis.from_scale(Vector3(0.43, 0.28, 0.17)), pp + Vector3(0, 0.4, 0))
			b.lathe(M_PAINT, bush, _sphere_prof(1.0, 4).slice(2), 7, Color(0.2, 0.4, 0.14), true)
			for f in 5:
				var fp := pp + Vector3(rng.randf_range(-0.33, 0.33), 0.55 + rng.randf() * 0.1, rng.randf_range(-0.1, 0.1))
				b.bx(M_PAINT, o, fp, Vector3(0.06, 0.05, 0.06), Color(0.85, 0.1, 0.12))
			b.collide(pp + Vector3(0, 0.3, 0), Vector3(0.9, 0.6, 0.36))
