class_name IstanbulPropsPlacer
extends RefCounted
## Places Istanbul street life props on a built OSM region: simit carts on
## wide pavements, pedestrian streets and plazas; çay bahçeleri (tea gardens)
## in front of cafés, on plazas, in parks and along the quay promenade; and
## fishing boats moored along the quay walls.
##
## Spots come from the region's data package (asphalt / pedestrian / park /
## sea ground triangles, building footprints with their street-facing edges,
## quay lines, bridges, trees, lamps, spawns), so placement is deterministic.
## Every candidate is checked against roads, buildings, obstacles, slope, the
## player spawn and (when the region is in the tree) a physics overlap query.
##
## Usage (once, after the region is built, e.g. at the end of OsmRegion._build()):
##   var counts := IstanbulPropsPlacer.populate(self, ctx.props_root)
##
## Prop builders are loaded at runtime so this file parses without them:
##   StreetPropsTR (res://scripts/world/props/street_props_tr.gd)
##   ShipModels    (res://scripts/world/sea/ship_models.gd)
## When a builder is missing, simple placeholder boxes are used instead.

const STREET_PROPS_PATH := "res://scripts/world/props/street_props_tr.gd"
const SHIP_MODELS_PATH := "res://scripts/world/sea/ship_models.gd"
## Ferry berths / sea traffic loops to keep moored boats away from (optional).
const SEA_TRAFFIC_PATH := "res://scripts/world/sea/sea_traffic.gd"
const SEA_Y := 0.0

const CART_SIZE := Vector2(1.6, 0.9) # width (local X) x depth (local Z)
const CART_SPACING := 85.0
const CART_MAX := 48
const GARDEN_SPACING := 75.0
const GARDEN_MAX := 14
const GARDEN_SIZES := [Vector2(9.0, 6.0), Vector2(7.0, 5.0), Vector2(5.5, 4.0)]
const BOAT_MAX := 16
const BOAT_CLUSTER_SPACING := 130.0
const SPAWN_CLEAR := 14.0
const CAFE_WORDS := ["kahve", "çay", "cay ", "cafe", "café", "kafe", "coffee", "kıraathane", "çayevi", "nargile", "teras"]
const FISH_WORDS := ["balık", "balik", "balıkçı"]
const CELL := 16.0

var _region: Node
var _data: Dictionary
var _kerb := 0.12
var _space: PhysicsDirectSpaceState3D
var _ctx: Variant = null
var _street_script: Script
var _ship_script: Script

# Ground triangle layers: {"v": PackedVector2Array, "grid": {Vector2i: Array[int]}}
var _asphalt: Dictionary
var _pedestrian: Dictionary
var _park: Dictionary
var _sea: Dictionary
# Building footprints.
var _bpolys: Array[PackedVector2Array] = []
var _brects: Array[Rect2] = []
var _bgrid: Dictionary = {} # Vector2i -> Array[int]
# Point obstacles (trees, lamps) and line obstacles (steps, bridges, quay).
var _obst: Dictionary = {} # Vector2i -> PackedVector2Array
var _steps: Array = [] # [a, b, half width]
var _bridges: Array = [] # [a, b, half width]
var _quay_segs: Array = [] # [a, b]
var _quay_grid: Dictionary = {} # Vector2i -> Array[int]
var _avoid: Array[Vector2] = [] # spawns / anchors
var _sea_zones: Array = [] # [centre: Vector2, radius: float] from SeaTraffic
var _spawn := Vector2.ZERO
# Placed props: kind -> Array[Vector2] (for spacing) and occupied rects.
var _placed: Dictionary = {"cart": [], "garden": [], "boat": []}
var _occupied: Array = [] # [center, half extents, fwd] for prop-prop overlap
var _samples: Array = []
var _reject: Dictionary = {}
var _timing: Dictionary = {}
var _fronts: Array = []
var _ray_hits := 0


## Populates `parent` with props for `region` (an OSM region node with a
## `data` package and `height_at(x, z)`). Returns counts:
## {simit_carts, cay_gardens, fishing_boats, samples: [{kind, position,
## facing, size}], rejected: {...}, ms, builders: {...}}.
static func populate(region: Node, parent: Node3D) -> Dictionary:
	var p := IstanbulPropsPlacer.new()
	return p._run(region, parent)


func _run(region: Node, parent: Node3D) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	_region = region
	var d: Variant = region.get("data")
	_data = d if typeof(d) == TYPE_DICTIONARY else {}
	var out := {"simit_carts": 0, "cay_gardens": 0, "fishing_boats": 0, "samples": [], "rejected": {}}
	if not _data.has("ground") or not _data.has("buildings") or not region.has_method("height_at"):
		return out
	_kerb = float(_data.get("kerb", 0.12))
	_ctx = region.get("ctx")
	if parent.is_inside_tree():
		_space = parent.get_world_3d().direct_space_state
	_street_script = _load_script(STREET_PROPS_PATH)
	_ship_script = _load_script(SHIP_MODELS_PATH)
	var tl := Time.get_ticks_usec()
	_index()
	_timing["index_ms"] = _lap(tl)

	var root := Node3D.new()
	root.name = "IstanbulProps"
	parent.add_child(root)
	var carts := Node3D.new()
	carts.name = "SimitCarts"
	root.add_child(carts)
	var gardens := Node3D.new()
	gardens.name = "CayGardens"
	root.add_child(gardens)
	var boats := Node3D.new()
	boats.name = "FishingBoats"
	root.add_child(boats)

	# Boats first (water only), then gardens (bigger, rarer), then carts.
	tl = Time.get_ticks_usec()
	out["fishing_boats"] = _place_boats(boats)
	_timing["boats_ms"] = _lap(tl)
	tl = Time.get_ticks_usec()
	out["cay_gardens"] = _place_gardens(gardens)
	_timing["gardens_ms"] = _lap(tl)
	tl = Time.get_ticks_usec()
	out["simit_carts"] = _place_carts(carts)
	_timing["carts_ms"] = _lap(tl)
	out["timing"] = _timing
	out["ground_ray_hits"] = _ray_hits
	out["samples"] = _samples
	out["rejected"] = _reject
	out["builders"] = {"street_props": _street_script != null, "ship_models": _ship_script != null}
	out["ms"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	return out


static func _lap(t0: int) -> float:
	return snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)


## Loads a builder script; null when it is missing or does not parse.
static func _load_script(path: String) -> Script:
	if not ResourceLoader.exists(path):
		return null
	var s := load(path) as Script
	if s == null or not s.can_instantiate():
		return null
	return s


## True when `script` defines the static builder `method`.
static func _has_builder(script: Script, method: String) -> bool:
	if script == null:
		return false
	for m: Dictionary in script.get_script_method_list():
		if m.get("name", "") == method:
			return true
	return false


# --- Spatial index ------------------------------------------------------------------

func _index() -> void:
	var ground: Dictionary = _data["ground"]
	_asphalt = _tri_layer(ground.get("asphalt", {}))
	_pedestrian = _tri_layer(ground.get("pedestrian", {}))
	_park = _tri_layer(ground.get("park", {}))
	_sea = _tri_layer(_data.get("sea", {}))

	var bi := 0
	for bd: Dictionary in _data.get("buildings", []):
		var p: Array = bd["p"]
		var pts := PackedVector2Array()
		for i in range(0, p.size() - 1, 2):
			pts.append(Vector2(p[i], p[i + 1]))
		var r := Rect2(pts[0], Vector2.ZERO) if pts.size() > 0 else Rect2()
		for q in pts:
			r = r.expand(q)
		_bpolys.append(pts)
		_brects.append(r)
		for k in _cells(r):
			if not _bgrid.has(k):
				_bgrid[k] = []
			_bgrid[k].append(bi)
		bi += 1

	var trees: Array = _data.get("trees", [])
	for i in range(0, trees.size() - 1, 2):
		_add_obstacle(Vector2(trees[i], trees[i + 1]))
	var lamps: Array = _data.get("lamps", [])
	for i in range(0, lamps.size() - 2, 3):
		_add_obstacle(Vector2(lamps[i], lamps[i + 1]))

	for rd: Dictionary in _data.get("roads", []):
		if rd.get("k", "") != "steps":
			continue
		var rp: Array = rd["p"]
		for k in range(0, rp.size() - 3, 2):
			_steps.append([Vector2(rp[k], rp[k + 1]), Vector2(rp[k + 2], rp[k + 3]), float(rd.get("w", 3.0)) * 0.5])
	for br: Dictionary in _data.get("bridges", []):
		var bp: Array = br["p"]
		for k in range(0, bp.size() - 3, 2):
			_bridges.append([Vector2(bp[k], bp[k + 1]), Vector2(bp[k + 2], bp[k + 3]), float(br.get("w", 10.0)) * 0.5])
	for line: Array in _data.get("quay", []):
		for i in range(0, line.size() / 2 - 1):
			var a := Vector2(line[i * 2], line[i * 2 + 1])
			var c := Vector2(line[i * 2 + 2], line[i * 2 + 3])
			if a.distance_to(c) < 0.05:
				continue
			var qi := _quay_segs.size()
			_quay_segs.append([a, c])
			for k in _cells(Rect2(a, Vector2.ZERO).expand(c).grow(2.0)):
				if not _quay_grid.has(k):
					_quay_grid[k] = []
				_quay_grid[k].append(qi)

	var traffic := _load_script(SEA_TRAFFIC_PATH)
	if _has_builder(traffic, "reserved_zones"):
		var z: Variant = traffic.call("reserved_zones")
		if typeof(z) == TYPE_ARRAY:
			_sea_zones = z
	var sp: Array = _data.get("player_spawn", {}).get("position", [0, 0, 0])
	_spawn = Vector2(float(sp[0]), float(sp[2]))
	_avoid.append(_spawn)
	for vs: Dictionary in _data.get("vehicle_spawns", []):
		var vp: Array = vs.get("position", [0, 0, 0])
		_avoid.append(Vector2(float(vp[0]), float(vp[2])))
	for an: Variant in _data.get("test_anchors", {}).values():
		if typeof(an) == TYPE_DICTIONARY and an.has("position"):
			var ap: Array = an["position"]
			_avoid.append(Vector2(float(ap[0]), float(ap[2])))


func _tri_layer(src: Dictionary) -> Dictionary:
	var v: Array = src.get("v", [])
	var idx: Array = src.get("i", [])
	var pts := PackedVector2Array()
	pts.resize(v.size() / 2)
	for k in pts.size():
		pts[k] = Vector2(v[k * 2], v[k * 2 + 1])
	var tris := PackedInt32Array(idx)
	var grid := {}
	for t in range(0, tris.size() - 2, 3):
		var a := pts[tris[t]]
		var r := Rect2(a, Vector2.ZERO).expand(pts[tris[t + 1]]).expand(pts[tris[t + 2]])
		for k in _cells(r):
			if not grid.has(k):
				grid[k] = []
			grid[k].append(t)
	return {"v": pts, "i": tris, "grid": grid}


func _cells(r: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(floori(r.position.x / CELL), floori(r.end.x / CELL) + 1):
		for z in range(floori(r.position.y / CELL), floori(r.end.y / CELL) + 1):
			out.append(Vector2i(x, z))
	return out


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func _in_layer(layer: Dictionary, p: Vector2) -> bool:
	var list: Variant = (layer["grid"] as Dictionary).get(_cell(p))
	if list == null:
		return false
	var v: PackedVector2Array = layer["v"]
	var tris: PackedInt32Array = layer["i"]
	for t: int in list:
		if Geometry2D.point_is_inside_triangle(p, v[tris[t]], v[tris[t + 1]], v[tris[t + 2]]):
			return true
	return false


func _in_building(p: Vector2) -> bool:
	var list: Variant = _bgrid.get(_cell(p))
	if list == null:
		return false
	for bi: int in list:
		if _brects[bi].has_point(p) and Geometry2D.is_point_in_polygon(p, _bpolys[bi]):
			return true
	return false


func _add_obstacle(p: Vector2) -> void:
	var k := _cell(p)
	if not _obst.has(k):
		_obst[k] = PackedVector2Array()
	var arr: PackedVector2Array = _obst[k]
	arr.append(p)
	_obst[k] = arr


func _near_obstacle(p: Vector2, r: float) -> bool:
	var c := _cell(p)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var arr: Variant = _obst.get(c + Vector2i(dx, dz))
			if arr == null:
				continue
			for q: Vector2 in arr:
				if q.distance_squared_to(p) < r * r:
					return true
	return false


func _quay_dist(p: Vector2) -> float:
	var best := INF
	var c := _cell(p)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for qi: int in _quay_grid.get(c + Vector2i(dx, dz), []):
				var s: Array = _quay_segs[qi]
				best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, s[0], s[1])))
	return best


static func _seg_dist(p: Vector2, segs: Array) -> float:
	var best := INF
	for s: Array in segs:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, s[0], s[1])) - float(s[2]))
	return best


func _h(p: Vector2) -> float:
	return float(_region.call("height_at", p.x, p.y))


# --- Deterministic hashing ------------------------------------------------------------

static func _hash_i(a: int, b: int = 0, c: int = 0) -> int:
	var h := (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return h & 0x7fffffff


static func _hash_p(p: Vector2, salt: int = 0) -> float:
	return float(_hash_i(roundi(p.x * 10.0), roundi(p.y * 10.0), salt) % 100000) / 100000.0


# --- Footprint checks ----------------------------------------------------------------

## Corners and interior samples (about every `step` metres) of a rectangle
## centred at `c`, local -Z along `fwd`, size w (across) x d (along fwd),
## grown by `margin` on every side.
static func _rect_samples(c: Vector2, fwd: Vector2, w: float, d: float, margin: float, step := 1.25) -> PackedVector2Array:
	var side := Vector2(-fwd.y, fwd.x)
	var hw := w * 0.5 + margin
	var hd := d * 0.5 + margin
	var nx := maxi(1, ceili(hw * 2.0 / step))
	var nz := maxi(1, ceili(hd * 2.0 / step))
	var out := PackedVector2Array()
	for i in nx + 1:
		for j in nz + 1:
			out.append(c + side * lerpf(-hw, hw, float(i) / nx) + fwd * lerpf(-hd, hd, float(j) / nz))
	return out


func _reject_why(why: String) -> bool:
	_reject[why] = int(_reject.get(why, 0)) + 1
	return false


## Land footprint test (carts, gardens). `allow_park` lets tea gardens sit on
## grass. Returns false (and counts the reason) on any failing check.
func _land_ok(c: Vector2, fwd: Vector2, w: float, d: float, margin: float, max_slope: float, allow_park: bool) -> bool:
	for a: Vector2 in _avoid:
		if a.distance_to(c) < SPAWN_CLEAR + maxf(w, d) * 0.5:
			return _reject_why("spawn")
	if _ctx != null and _ctx.has_method("is_reserved") and _ctx.is_reserved(Vector3(c.x, 0, c.y), maxf(w, d) * 0.5):
		return _reject_why("reserved")
	if _seg_dist(c, _steps) < maxf(w, d) * 0.5 + 1.0:
		return _reject_why("steps")
	if _seg_dist(c, _bridges) < maxf(w, d) * 0.5 + 4.0:
		return _reject_why("bridge")
	var near_quay := _quay_dist(c) < Vector2(w, d).length() * 0.5 + margin + 1.5
	var hmin := INF
	var hmax := -INF
	for p in _rect_samples(c, fwd, w, d, margin):
		if _in_layer(_asphalt, p):
			return _reject_why("road")
		if _in_building(p):
			return _reject_why("building")
		if _in_layer(_sea, p):
			return _reject_why("sea")
		if not allow_park and _in_layer(_park, p):
			return _reject_why("park")
		if near_quay and _quay_dist(p) < 1.2:
			return _reject_why("quay_edge")
		var hh := _h(p)
		hmin = minf(hmin, hh)
		hmax = maxf(hmax, hh)
	if hmax - hmin > max_slope:
		return _reject_why("slope")
	if _near_obstacle(c, Vector2(w, d).length() * 0.5 + 0.6):
		return _reject_why("tree_lamp")
	if _overlaps_placed(c, fwd, w, d, 1.0):
		return _reject_why("prop_overlap")
	return true


func _overlaps_placed(c: Vector2, fwd: Vector2, w: float, d: float, gap: float) -> bool:
	var r := Vector2(w, d).length() * 0.5 + gap
	for o: Array in _occupied:
		if (o[0] as Vector2).distance_to(c) < r + float(o[1]):
			return true
	return false


## Physics overlap above the ground: buildings, trees, lamps, rails and any
## prop with a collider (other placers). Skipped when no world is available.
func _physics_clear(c: Vector2, fwd: Vector2, w: float, d: float, y_lo: float, y_hi: float) -> bool:
	if _space == null:
		return true
	var box := BoxShape3D.new()
	box.size = Vector3(w, maxf(0.2, y_hi - y_lo), d)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(_basis_facing(fwd), Vector3(c.x, (y_lo + y_hi) * 0.5, c.y))
	q.collision_mask = PhysicsLayers.WORLD
	q.collide_with_areas = false
	if not _space.intersect_shape(q, 1).is_empty():
		return _reject_why("physics")
	return true


## Ground height under `p`: a short ray onto the world collider (ground and
## kerbs; starts below shop canopies), else terrain + kerb.
func _ground_y(p: Vector2) -> float:
	var h := _h(p)
	if _space != null:
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, h + 2.2, p.y), Vector3(p.x, h - 3.0, p.y), PhysicsLayers.WORLD)
		var hit := _space.intersect_ray(q)
		if not hit.is_empty():
			_ray_hits += 1
			return (hit["position"] as Vector3).y
	return h + _kerb + (0.006 if _in_layer(_pedestrian, p) else 0.0)


## Basis whose local -Z points along `fwd` (XZ).
static func _basis_facing(fwd: Vector2) -> Basis:
	return Basis(Vector3.UP, atan2(-fwd.x, -fwd.y))


# --- Shop fronts (recomputed from the data, the region clears its own list) -------

func _shop_fronts_cached() -> Array:
	if _fronts.is_empty():
		_fronts = _shop_fronts(false)
	return _fronts


## [a, c, outward normal (Vector2), building index, is corner at a, is corner at c, café]
func _shop_fronts(only_cafes: bool) -> Array:
	var out: Array = []
	var bi := -1
	for bd: Dictionary in _data.get("buildings", []):
		bi += 1
		if bd.get("hp", 0):
			continue
		var kind: String = bd.get("k", "building")
		if kind != "building" and kind != "commercial":
			continue
		var nm := String(bd.get("n", "")).to_lower()
		var cafe := false
		for wd: String in CAFE_WORDS:
			if nm.contains(wd):
				cafe = true
		if only_cafes and not cafe:
			continue
		var seed := float(bd.get("s", 0)) / 997.0
		var height := float(bd.get("h", 12.0))
		var shop := kind == "commercial" or (fmod(seed * 31.7, 1.0) < 0.62 and height > 6.0)
		if not shop and not cafe:
			continue
		var pts: PackedVector2Array = _bpolys[bi]
		var n := pts.size()
		if n < 3:
			continue
		var area := 0.0
		for i in n:
			var j := (i + 1) % n
			area += pts[i].x * pts[j].y - pts[j].x * pts[i].y
		var flip := area < 0.0
		var street := {}
		for e: Variant in bd.get("f", []):
			street[int(e)] = true
		for i: int in street:
			if i >= n:
				continue
			var a := pts[i]
			var c := pts[(i + 1) % n]
			var prev_street := street.has((i - 1 + n) % n)
			var next_street := street.has((i + 1) % n)
			if flip:
				var tmp := a
				a = c
				c = tmp
				var t2 := prev_street
				prev_street = next_street
				next_street = t2
			var len := a.distance_to(c)
			if len < 2.5:
				continue
			var dd := (c - a) / len
			var nrm := Vector2(dd.y, -dd.x)
			if _in_building((a + c) * 0.5 + nrm * 0.4):
				continue # party wall / inner courtyard
			out.append([a, c, nrm, bi, prev_street, next_street, cafe])
	return out


## Free distance from `p` along `dir` until a road (asphalt), building or sea.
## Returns [distance, hit kind] with kind "road" | "building" | "sea" | "open".
func _probe(p: Vector2, dir: Vector2, max_d: float) -> Array:
	var t := 0.3
	while t <= max_d:
		var q := p + dir * t
		if _in_layer(_asphalt, q):
			return [t, "road"]
		if _in_building(q):
			return [t, "building"]
		if _in_layer(_sea, q):
			return [t, "sea"]
		t += 0.3
	return [max_d, "open"]


# --- Simit carts --------------------------------------------------------------------

func _place_carts(holder: Node3D) -> int:
	# Candidates are scored cheaply up front and resolved (probing the
	# pavement depth / open space) only when their turn comes.
	var cands: Array = [] # [score, point, wall normal or ZERO, "wall" | "plaza"]
	var w := CART_SIZE.x
	var d := CART_SIZE.y
	# 1) Shop fronts: kerb side of wide pavements, own side of pedestrian streets;
	#    near building corners when both sides face a street.
	for sf: Array in _shop_fronts_cached():
		var a: Vector2 = sf[0]
		var c: Vector2 = sf[1]
		var nrm: Vector2 = sf[2]
		var len := a.distance_to(c)
		var dd := (c - a) / len
		var spots: Array = [] # [t along wall, corner bonus]
		if sf[4] and len > 3.0:
			spots.append([1.6, 2.0])
		if sf[5] and len > 3.0:
			spots.append([len - 1.6, 2.0])
		if len > 4.0 and _hash_p(a, 11) < 0.35:
			spots.append([len * 0.5, 0.0])
		for sp: Array in spots:
			var base := a + dd * float(sp[0])
			var score := float(sp[1]) + _hash_p(base, 3) * 1.5
			if _in_layer(_pedestrian, base + nrm * 2.0):
				score += 1.0
			cands.append([score, base, nrm, "wall"])
	# 2) Plazas: open pedestrian ground with free space all around.
	for p: Vector2 in _lattice(_pedestrian, 14.0):
		cands.append([2.2 + _hash_p(p, 5) * 1.5, p, Vector2.ZERO, "plaza"])
	cands.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])

	var placed := 0
	for cd: Array in cands:
		if placed >= CART_MAX:
			break
		var base: Vector2 = cd[1]
		if _too_close(base, "cart", CART_SPACING - 10.0):
			continue
		var c := base
		var fwd: Vector2 = cd[2]
		if cd[3] == "wall":
			var pr := _probe(base + fwd * 0.05, fwd, 12.0)
			var depth: float = pr[0]
			match pr[1]:
				"road":
					if depth < 3.2:
						continue
					c = base + fwd * (depth - 0.55 - d * 0.5) # at the kerb, passage behind
				"building", "open":
					if depth < 4.6:
						continue
					c = base + fwd * (0.7 + d * 0.5) # against the shop, street stays free
				_:
					continue
		else:
			fwd = _open_dir(base)
			if fwd == Vector2.ZERO:
				continue
		if _too_close(c, "cart", CART_SPACING) or _too_close(c, "garden", 25.0):
			continue
		if not _land_ok(c, fwd, w, d, 0.35, 0.45, false):
			continue
		var y := _ground_y(c)
		if not _physics_clear(c, fwd, w + 0.4, d + 0.4, y + 0.3, y + 2.1):
			continue
		var seed := _hash_i(roundi(c.x * 10.0), roundi(c.y * 10.0), 77)
		var node := _make_cart(seed)
		if node == null:
			continue
		node.name = "SimitCart_%d" % placed
		_attach(holder, node, c, fwd, y, 180.0)
		_add_box_collider(node)
		_register("cart", c, fwd, w, d, y)
		placed += 1
	return placed


## Sample points every `step` m inside a ground layer (cells holding its
## triangles only), deterministic.
func _lattice(layer: Dictionary, step: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var keys: Array = (layer["grid"] as Dictionary).keys()
	keys.sort()
	var sub := maxi(1, roundi(CELL / step))
	for k: Vector2i in keys:
		for i in sub:
			for j in sub:
				var p := Vector2((k.x + (i + 0.5) / sub) * CELL, (k.y + (j + 0.5) / sub) * CELL)
				if _in_layer(layer, p):
					out.append(p)
	return out


## Facing for a prop on open ground: toward the nearest edge of the open
## area (the passers-by), or ZERO when the spot is not open enough (< 4.5 m
## free in most directions).
func _open_dir(p: Vector2) -> Vector2:
	var best := Vector2.ZERO
	var best_d := INF
	var free := 0
	for k in 8:
		var dir := Vector2.from_angle(k * TAU / 8.0)
		var pr := _probe(p, dir, 9.0)
		if float(pr[0]) >= 4.5:
			free += 1
		if float(pr[0]) < best_d:
			best_d = pr[0]
			best = dir
	if free < 6:
		return Vector2.ZERO
	return best


func _too_close(c: Vector2, kind: String, dist: float) -> bool:
	for q: Vector2 in _placed[kind]:
		if q.distance_to(c) < dist:
			return true
	return false


# --- Tea gardens --------------------------------------------------------------------

func _place_gardens(holder: Node3D) -> int:
	# [score, point, direction, category, size or ZERO]; resolved lazily.
	var cands: Array = []
	var fronts := _shop_fronts_cached()
	# 1) In front of cafés (OSM names) and 5) some ordinary shops.
	for sf: Array in fronts:
		var a: Vector2 = sf[0]
		if sf[6]:
			cands.append([10.0 + _hash_p(a, 25) * 2.0, sf, Vector2.ZERO, "cafe", Vector2.ZERO])
		elif _hash_p(a, 24) < 0.12:
			cands.append([3.5 + _hash_p(a, 25) * 2.0, sf, Vector2.ZERO, "shop", Vector2.ZERO])
	# 2) Quayside promenades: facing the water, a walkway left along the edge.
	var s := 0.0
	for qs: Array in _quay_segs:
		var a: Vector2 = qs[0]
		var c: Vector2 = qs[1]
		var len := a.distance_to(c)
		var dd := (c - a) / len
		var nrm := Vector2(dd.y, -dd.x)
		var t := fposmod(-s, 30.0)
		while t < len:
			var q := a + dd * t
			var to_sea := nrm if _in_layer(_sea, q + nrm * 3.0) else -nrm
			if not _in_layer(_sea, q - to_sea * 3.0): # not a pier tip
				for sz: Vector2 in GARDEN_SIZES:
					var center := q - to_sea * (3.4 + sz.y * 0.5)
					cands.append([6.0 + _hash_p(q, 21) * 2.0 + sz.x * 0.1, center, to_sea, "quay", sz])
			t += 30.0
		s += len
	# 3) Plazas and 4) parks: open ground.
	for p: Vector2 in _lattice(_pedestrian, 8.0):
		cands.append([5.0 + _hash_p(p, 22) * 2.0, p, Vector2.ZERO, "plaza", Vector2.ZERO])
	for p: Vector2 in _lattice(_park, 8.0):
		cands.append([4.5 + _hash_p(p, 23) * 2.0, p, Vector2.ZERO, "park", Vector2.ZERO])
	cands.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])

	var per_cat := {"cafe": 6, "quay": 4, "plaza": 4, "park": 4, "shop": 4}
	var got := {}
	var placed := 0
	for cd: Array in cands:
		if placed >= GARDEN_MAX:
			break
		var cat: String = cd[3]
		if int(got.get(cat, 0)) >= int(per_cat[cat]):
			continue
		var opts: Array = [] # [center, fwd, size]
		match cat:
			"cafe", "shop":
				var sf: Array = cd[1]
				if _too_close(sf[0], "garden", GARDEN_SPACING - 10.0):
					continue
				var fg := _front_garden(sf, 2.2 if cat == "cafe" else 2.8)
				if fg.is_empty():
					continue
				opts.append(fg)
			"quay":
				opts.append([cd[1], cd[2], cd[4]])
			"plaza", "park":
				if _too_close(cd[1], "garden", GARDEN_SPACING):
					continue
				var fwd := _open_dir(cd[1]) if cat == "plaza" else _park_dir(cd[1])
				if fwd == Vector2.ZERO:
					continue
				for sz: Vector2 in GARDEN_SIZES:
					opts.append([cd[1], fwd, sz])
		for op: Array in opts:
			var c: Vector2 = op[0]
			var fwd: Vector2 = op[1]
			var sz: Vector2 = op[2]
			if _too_close(c, "garden", GARDEN_SPACING):
				break
			# Open-ground gardens keep a 2 m passage on every side (they never
			# seal a street); shop-front ones were sized to leave one.
			var margin := 0.3 if cat == "cafe" or cat == "shop" else 2.0
			if not _land_ok(c, fwd, sz.x, sz.y, margin, 0.7, cat == "park"):
				continue
			var y := _ground_y(c)
			if not _physics_clear(c, fwd, sz.x + 0.6, sz.y + 0.6, y + 0.75, y + 2.6):
				continue
			var seed := _hash_i(roundi(c.x * 10.0), roundi(c.y * 10.0), 91)
			var node := _make_garden(sz.x, sz.y, seed)
			if node == null:
				continue
			node.name = "CayGarden_%d_%s" % [placed, cat]
			_attach(holder, node, c, fwd, y, 220.0)
			_register("garden", c, fwd, sz.x, sz.y, y, cat)
			got[cat] = int(got.get(cat, 0)) + 1
			placed += 1
			break
	return placed


## Garden in front of a shop wall: width along the wall, depth out to the
## street leaving a passage. Returns [center, fwd, size] or [].
func _front_garden(sf: Array, min_depth: float) -> Array:
	var a: Vector2 = sf[0]
	var c: Vector2 = sf[1]
	var nrm: Vector2 = sf[2]
	var len := a.distance_to(c)
	if len < 4.0:
		return []
	var mid := (a + c) * 0.5
	var pr := _probe(mid + nrm * 0.05, nrm, 16.0)
	var passage := 1.8 if pr[1] == "road" else 3.0
	var depth := minf(float(pr[0]) - 0.6 - passage, 6.0)
	var width := minf(len - 0.8, 9.0)
	if depth < min_depth or width < 3.5:
		return []
	return [mid + nrm * (0.6 + depth * 0.5), nrm, Vector2(width, depth)]


## Park gardens face the nearest way out of the park (the path / street).
func _park_dir(p: Vector2) -> Vector2:
	var best := Vector2.from_angle(_hash_p(p, 26) * TAU)
	var best_d := INF
	for k in 8:
		var dir := Vector2.from_angle(k * TAU / 8.0)
		var t := 2.0
		while t < 24.0 and _in_layer(_park, p + dir * t):
			t += 2.0
		if t < best_d:
			best_d = t
			best = dir
	return best


# --- Fishing boats ------------------------------------------------------------------

func _place_boats(holder: Node3D) -> int:
	if _quay_segs.is_empty() or (_sea["v"] as PackedVector2Array).is_empty():
		return 0
	# Quay polylines as arc-length paths.
	var paths: Array = [] # PackedVector2Array per quay line
	for line: Array in _data.get("quay", []):
		var pts := PackedVector2Array()
		for i in range(0, line.size() - 1, 2):
			var q := Vector2(line[i], line[i + 1])
			if pts.is_empty() or pts[pts.size() - 1].distance_to(q) > 0.05:
				pts.append(q)
		if pts.size() >= 2:
			paths.append(pts)
	# Fish restaurants (OSM names) pull clusters toward them (Karaköy, Eminönü).
	var fish: Array[Vector2] = []
	var bi := 0
	for bd: Dictionary in _data.get("buildings", []):
		var nm := String(bd.get("n", "")).to_lower()
		for wd: String in FISH_WORDS:
			if nm.contains(wd):
				fish.append(_brects[bi].get_center())
				break
		bi += 1
	# Cluster anchors every 25 m along the quay.
	var anchors: Array = [] # [score, path index, arc s]
	for pi in paths.size():
		var pts: PackedVector2Array = paths[pi]
		var total := _path_len(pts)
		var s := 12.0
		while s < total - 12.0:
			var q: Vector2 = _path_at(pts, s)[0]
			var score := _hash_p(q, 31) * 2.0
			score += 3.0 * exp(-q.distance_to(_spawn) / 900.0)
			for f in fish:
				if f.distance_to(q) < 180.0:
					score += 3.0
					break
			anchors.append([score, pi, s])
			s += 25.0
	anchors.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])

	var placed := 0
	var clusters: Array[Vector2] = []
	var proto_len := 8.0
	var proto_beam := 2.6
	for an: Array in anchors:
		if placed >= BOAT_MAX:
			break
		var pts: PackedVector2Array = paths[an[1]]
		var s0: float = an[2]
		var q0: Vector2 = _path_at(pts, s0)[0]
		var far := true
		for cq in clusters:
			if cq.distance_to(q0) < BOAT_CLUSTER_SPACING:
				far = false
		if not far:
			continue
		var h := _hash_p(q0, 33)
		var bow_out := h < 0.5
		var want := 3 + int(_hash_p(q0, 34) * 4.0) # 3..6
		want = mini(want, BOAT_MAX - placed)
		var step := (proto_beam + 1.3) if bow_out else (proto_len + 2.5)
		var in_cluster := 0
		var k := 0
		while in_cluster < want and k < want + 3:
			var s := s0 + (k - want * 0.5) * step
			k += 1
			if s < 2.0 or s > _path_len(pts) - 2.0:
				continue
			var seed := _hash_i(roundi(s * 10.0), int(an[1]), 1453)
			var boat := _make_boat(seed)
			var blen := float(boat.get_meta("length", proto_len))
			var beam := float(boat.get_meta("beam", proto_beam))
			var at: Array = _path_at(pts, s)
			var q: Vector2 = at[0]
			var tan: Vector2 = at[1]
			var nrm := Vector2(tan.y, -tan.x)
			if not _in_layer(_sea, q + nrm * 3.0):
				nrm = -nrm
			if not _in_layer(_sea, q + nrm * 3.0):
				boat.free()
				_reject_why("boat_no_sea")
				continue
			var jitter := (_hash_p(q, 35) - 0.5) * deg_to_rad(12.0)
			var fwd: Vector2
			var center: Vector2
			if bow_out:
				fwd = nrm.rotated(jitter)
				center = q + nrm * (blen * 0.5 + 0.8)
			else:
				fwd = (tan if _hash_p(q, 36) < 0.5 else -tan).rotated(jitter * 0.4)
				center = q + nrm * (beam * 0.5 + 0.7)
			if not _water_ok(center, fwd, beam, blen):
				boat.free()
				continue
			boat.name = "FishingBoat_%d" % placed
			_attach(holder, boat, center, fwd, SEA_Y, 450.0, false)
			_register("boat", center, fwd, beam, blen, SEA_Y)
			placed += 1
			in_cluster += 1
		if in_cluster > 0:
			clusters.append(q0)
	return placed


func _water_ok(c: Vector2, fwd: Vector2, beam: float, blen: float) -> bool:
	if _seg_dist(c, _bridges) < blen * 0.5 + 12.0:
		return _reject_why("boat_bridge")
	for z: Array in _sea_zones:
		if c.distance_to(z[0]) < float(z[1]) + blen * 0.5:
			return _reject_why("boat_sea_traffic")
	for p in _rect_samples(c, fwd, beam, blen, 0.4, 1.0):
		if not _in_layer(_sea, p):
			return _reject_why("boat_land")
		if _quay_dist(p) < 0.25:
			return _reject_why("boat_quay")
	if _overlaps_placed(c, fwd, beam, blen, 0.3):
		return _reject_why("boat_overlap")
	return true


static func _path_len(pts: PackedVector2Array) -> float:
	var t := 0.0
	for i in pts.size() - 1:
		t += pts[i].distance_to(pts[i + 1])
	return t


## [point, unit tangent] at arc length `s` along a polyline; the tangent is
## averaged over +-4 m so boats follow the general quay line.
static func _path_at(pts: PackedVector2Array, s: float) -> Array:
	var p := _path_point(pts, s)
	var tan := _path_point(pts, s + 4.0) - _path_point(pts, s - 4.0)
	if tan.length() < 0.01:
		tan = pts[pts.size() - 1] - pts[0]
	return [p, tan.normalized()]


static func _path_point(pts: PackedVector2Array, s: float) -> Vector2:
	var t := maxf(s, 0.0)
	for i in pts.size() - 1:
		var l := pts[i].distance_to(pts[i + 1])
		if t <= l:
			return pts[i].lerp(pts[i + 1], t / maxf(l, 1e-6))
		t -= l
	return pts[pts.size() - 1]


# --- Prop construction ------------------------------------------------------------

func _make_cart(seed: int) -> Node3D:
	if _has_builder(_street_script, "build_simit_cart"):
		var n: Variant = _street_script.call("build_simit_cart", seed)
		if n is Node3D:
			return n
	return _placeholder(Vector3(CART_SIZE.x, 1.1, CART_SIZE.y), Color(0.85, 0.3, 0.2))


func _make_garden(w: float, d: float, seed: int) -> Node3D:
	if _has_builder(_street_script, "build_cay_garden"):
		var n: Variant = _street_script.call("build_cay_garden", w, d, seed)
		if n is Node3D:
			return n
	return _placeholder(Vector3(w, 0.8, d), Color(0.2, 0.6, 0.3))


func _make_boat(seed: int) -> Node3D:
	if _has_builder(_ship_script, "build_fishing_boat"):
		var n: Variant = _ship_script.call("build_fishing_boat", seed)
		if n is Node3D:
			return n
	var b := _placeholder(Vector3(2.6, 1.2, 8.0), Color(0.2, 0.35, 0.8), -0.4)
	b.set_meta("length", 8.0)
	b.set_meta("beam", 2.6)
	return b


static func _placeholder(size: Vector3, col: Color, y0 := 0.0) -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	bm.material = mat
	mi.mesh = bm
	mi.position = Vector3(0, y0 + size.y * 0.5, 0)
	root.add_child(mi)
	# Marker pointing to local -Z (the front).
	var nose := MeshInstance3D.new()
	var nm := BoxMesh.new()
	nm.size = Vector3(0.3, 0.3, 0.6)
	nm.material = mat
	nose.mesh = nm
	nose.position = Vector3(0, y0 + size.y + 0.15, -size.z * 0.5)
	root.add_child(nose)
	return root


## Adds `node` to `holder` with its footprint centred on `c` (XZ), local -Z
## along `fwd`, origin at height `y`. Sets a visibility range on meshes that
## have none.
func _attach(holder: Node3D, node: Node3D, c: Vector2, fwd: Vector2, y: float, vis_end: float, recentre := true) -> void:
	var b := _basis_facing(fwd)
	var off := Vector3.ZERO
	if recentre:
		var box := _local_aabb(node)
		if box.size != Vector3.ZERO:
			var cc := box.get_center()
			off = b * Vector3(cc.x, 0, cc.z)
	node.transform = Transform3D(b, Vector3(c.x, y, c.y) - off)
	holder.add_child(node)
	for mi in node.find_children("*", "GeometryInstance3D", true, false):
		var gi := mi as GeometryInstance3D
		if gi.visibility_range_end <= 0.0:
			gi.visibility_range_end = vis_end
			gi.visibility_range_end_margin = 15.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


## Merged AABB of every visual instance under `root`, in root space.
static func _local_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for n in root.find_children("*", "VisualInstance3D", true, false):
		var vi := n as VisualInstance3D
		var xf := Transform3D.IDENTITY
		var cur: Node = vi
		while cur != null and cur != root:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var bb := xf * vi.get_aabb()
		if first:
			out = bb
			first = false
		else:
			out = out.merge(bb)
	return out


## Cart body collider (only when the builder did not add one).
func _add_box_collider(node: Node3D) -> void:
	if not node.find_children("*", "CollisionObject3D", true, false).is_empty():
		return
	var box := _local_aabb(node)
	if box.size == Vector3.ZERO:
		return
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.collision_layer = PhysicsLayers.WORLD
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	var top := minf(box.end.y, 1.3) # wheels / counter, not the parasol
	shape.size = Vector3(box.size.x, maxf(0.3, top - maxf(box.position.y, 0.0)), box.size.z)
	cs.shape = shape
	cs.position = Vector3(box.get_center().x, maxf(box.position.y, 0.0) + shape.size.y * 0.5, box.get_center().z)
	body.add_child(cs)
	node.add_child(body)


func _register(kind: String, c: Vector2, fwd: Vector2, w: float, d: float, y: float, where := "") -> void:
	(_placed[kind] as Array).append(c)
	_occupied.append([c, Vector2(w, d).length() * 0.5])
	if _ctx != null and _ctx.has_method("reserve"):
		var r := maxf(w, d) * 0.5
		_ctx.reserve(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), "istanbul_props_" + kind)
	_samples.append({"kind": kind, "position": Vector3(c.x, y, c.y), "facing": Vector3(fwd.x, 0, fwd.y), "size": Vector2(w, d), "where": where,
		"spawn_dist": c.distance_to(_spawn)})
