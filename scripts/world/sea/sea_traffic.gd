class_name SeaTraffic
extends Node3D
## Ambient sea traffic for the Istanbul OpenStreetMap regions: Şehir Hatları
## style ferries on scheduled routes between the real piers (Karaköy,
## Eminönü, Sirkeci; Kadıköy / Üsküdar off the map), cargo ships transiting
## the Bosphorus traffic lanes, fishing boats anchored or pottering near the
## quays and a motorboat looping through the Golden Horn mouth.
##
## World coordinates are the shared OSM region frame (metres, X = east,
## Z = south, origin 41.0295 N 28.979 E). Pier and route positions come from
## the OpenStreetMap ferry terminals / ferry route ways of data/osm/*.json and
## were fitted to the regions' sea polygons. At setup every path is checked
## again against the sea triangles and bridge decks of the loaded regions
## (hull rectangle along the whole path); a path that would cross land or a
## bridge is dropped with a warning. The Galata Bridge deck sits 1.5 m above
## the water, so no route goes west of it (inner Golden Horn).
##
## Usage (once; the node should outlive region streaming, e.g. under the world
## root):
##   var traffic := SeaTraffic.new()
##   world_root.add_child(traffic)
##   traffic.setup(osm_region)        # any built OSM region node
##
## Ship meshes come from ShipModels (res://scripts/world/sea/ship_models.gd),
## loaded at runtime so this file parses without it; placeholder boxes are
## used when it is missing.

const SHIP_MODELS_PATH := "res://scripts/world/sea/ship_models.gd"
const DEFAULT_SEA_Y := 0.0
const MAX_SHIPS := 14
const BUCKET := 64.0
const HORN_RATE := 22050.0
const HORN_SECONDS := 1.5

enum Mode { SHUTTLE, TRANSIT, LOOP, ANCHORED }
enum State { MOVING, DOCKED, DEPARTING }

## Route data (piers, ferry lines, cargo lanes, loops, anchorages): see the
## file for the format. Positions are [x, z] pairs in the world frame.
## Docks: "p" berth centre, "dir" departure direction (unit, out of the
## berth), "n" sea-side normal used to move the berth out for a wider hull
## ([0, 0] for off-map piers such as Kadıköy / Üsküdar).
## Ferries are double-ended: the heading flips while docked.
const ROUTES_PATH := "res://data/istanbul/sea_routes.json"

## Visibility range (m) per kind: LOD for the hulls and their wakes.
const VIS_RANGE := {"ferry": 3000.0, "cargo": 5500.0, "fishing": 800.0, "motorboat": 900.0}
const FALLBACK_SIZE := {"ferry": Vector2(70, 14), "cargo": Vector2(160, 24), "fishing": Vector2(9, 3), "motorboat": Vector2(7, 2.4)}


class Ship:
	var name := ""
	var kind := ""
	var mode := Mode.LOOP
	var state := State.MOVING
	var root: Node3D
	var model: Node3D
	var wake: MeshInstance3D
	var horn: AudioStreamPlayer3D
	var horn_pb: AudioStreamGeneratorPlayback
	var horn_pos := -1
	var horn_t := 0.0
	var curve: Curve3D
	var length_m := 0.0 # path length
	var s := 0.0
	var dir := 1.0
	var speed := 0.0
	var cruise := 5.0
	var accel := 0.3
	var timer := 0.0
	var wait := 0.0
	var dwell := Vector2(20, 40)
	var yaw := 0.0
	var anchor_yaw := 0.0
	var anchor_pos := Vector3.ZERO
	var hull := Vector2(10, 3) # length, beam
	var phase := 0.0
	var bob_amp := 0.1
	var roll_amp := 0.02
	var lean := 0.0
	var far_acc := 0.0
	var rng := RandomNumberGenerator.new()


var sea_y := DEFAULT_SEA_Y
var ships: Array[Ship] = []
## Route validation results: {name: "ok" | reason}.
var report: Dictionary = {}

var _ship_script: Script
var _tris: Array[PackedVector2Array] = []
var _buckets: Dictionary = {} # Vector2i -> PackedInt32Array of triangle ids
var _bridges: Array = [] # [PackedVector2Array, half width]
var _known_rects: Array[Rect2] = []
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _frame := 0
var _built := false
# Route data from ROUTES_PATH (see _load_routes), shared by all instances.
static var _routes_loaded := false
static var DOCKS: Dictionary = {}
static var FERRY_ROUTES: Array = []
static var CARGO_LANES: Array = []
static var CARGO_SHIPS: Array = []
static var LOOPS: Array = []
static var ANCHORED: Array = []

static var _horn_samples: PackedVector2Array
static var _wake_material: ShaderMaterial


## Reads the region's sea data (and that of every other loaded OSM region),
## validates the routes and spawns the ships. Calling it again with another
## region only adds that region's sea data.
func setup(region: Node) -> void:
	if region != null:
		var consts: Dictionary = region.get_script().get_script_constant_map() if region.get_script() else {}
		sea_y = float(consts.get("SEA_Y", DEFAULT_SEA_Y))
		_add_region_data(region)
	var wm := get_node_or_null("/root/WorldManager")
	if wm != null:
		for r: Node in (wm.get("loaded_regions") as Dictionary).values():
			if r != region:
				_add_region_data(r)
	if _built:
		return
	_built = true
	_rng.seed = 90210
	_load_routes()
	if ResourceLoader.exists(SHIP_MODELS_PATH):
		_ship_script = load(SHIP_MODELS_PATH) as Script
	_spawn_all()


## Reads ROUTES_PATH; [x, z] pairs become Vector2 (lists of them
## PackedVector2Array-compatible Arrays of Vector2).
static func _load_routes() -> void:
	if _routes_loaded:
		return
	_routes_loaded = true
	var f := FileAccess.open(ROUTES_PATH, FileAccess.READ)
	if f == null:
		push_warning("SeaTraffic: no route data at %s" % ROUTES_PATH)
		return
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	for id: String in d.get("docks", {}):
		DOCKS[id] = _vec_dict(d["docks"][id])
	for r: Dictionary in d.get("ferries", []):
		FERRY_ROUTES.append(_vec_dict(r))
	for l: Dictionary in d.get("cargo_lanes", []):
		CARGO_LANES.append(_vec_list(l["pts"]))
	for c: Dictionary in d.get("cargo_ships", []):
		CARGO_SHIPS.append(c)
	for l: Dictionary in d.get("loops", []):
		LOOPS.append(_vec_dict(l))
	for a: Dictionary in d.get("anchored", []):
		ANCHORED.append(_vec_dict(a))


static func _vec_dict(src: Dictionary) -> Dictionary:
	var out := {}
	for k: String in src:
		var v: Variant = src[k]
		if v is Array and v.size() == 2 and not (v[0] is Array):
			out[k] = Vector2(float(v[0]), float(v[1]))
		elif v is Array and v.size() > 0 and v[0] is Array:
			out[k] = _vec_list(v)
		else:
			out[k] = v
	return out


static func _vec_list(src: Array) -> Array:
	var out: Array = []
	for q: Array in src:
		out.append(Vector2(float(q[0]), float(q[1])))
	return out


func ship_count() -> int:
	return ships.size()


## Positions / states for tests and debug overlays.
func debug_ships() -> Array:
	var out := []
	for sh in ships:
		out.append({"name": sh.name, "kind": sh.kind, "pos": sh.root.global_position, "state": State.keys()[sh.state],
			"speed": snappedf(sh.speed, 0.01), "water": water_state(Vector2(sh.root.global_position.x, sh.root.global_position.z))})
	return out


## Berths and loops other placers (moored boats, props) should keep clear of:
## [[centre: Vector2, radius: float], ...].
static func reserved_zones() -> Array:
	_load_routes()
	var out := []
	for id: String in DOCKS:
		out.append([DOCKS[id]["p"], 45.0])
	for l: Dictionary in LOOPS:
		for p: Vector2 in l["pts"]:
			out.append([p, 25.0])
	for a: Dictionary in ANCHORED:
		out.append([a["p"], 15.0])
	return out


# --- Sea data ----------------------------------------------------------------------

func _add_region_data(region: Node) -> void:
	var data: Variant = region.get("data")
	if typeof(data) != TYPE_DICTIONARY or not (data as Dictionary).has("sea"):
		return
	var b: Dictionary = data.get("bounds", {})
	if b.is_empty():
		return
	var rect := Rect2(Vector2(b["min"][0], b["min"][1]), Vector2(b["max"][0] - b["min"][0], b["max"][1] - b["min"][1]))
	for r in _known_rects:
		if r.is_equal_approx(rect):
			return
	_known_rects.append(rect)
	var sea: Dictionary = data["sea"]
	var v: Array = sea.get("v", [])
	var idx: Array = sea.get("i", [])
	for t in range(0, idx.size() - 2, 3):
		var tri := PackedVector2Array()
		for k in 3:
			var i := int(idx[t + k])
			tri.append(Vector2(v[i * 2], v[i * 2 + 1]))
		var id := _tris.size()
		_tris.append(tri)
		var lo := Vector2(minf(tri[0].x, minf(tri[1].x, tri[2].x)), minf(tri[0].y, minf(tri[1].y, tri[2].y)))
		var hi := Vector2(maxf(tri[0].x, maxf(tri[1].x, tri[2].x)), maxf(tri[0].y, maxf(tri[1].y, tri[2].y)))
		for bx in range(floori(lo.x / BUCKET), floori(hi.x / BUCKET) + 1):
			for bz in range(floori(lo.y / BUCKET), floori(hi.y / BUCKET) + 1):
				var key := Vector2i(bx, bz)
				if not _buckets.has(key):
					_buckets[key] = PackedInt32Array()
				var arr: PackedInt32Array = _buckets[key]
				arr.append(id)
				_buckets[key] = arr
	for br: Dictionary in data.get("bridges", []):
		var p: Array = br.get("p", [])
		var pts := PackedVector2Array()
		for i in range(0, p.size() - 1, 2):
			pts.append(Vector2(p[i], p[i + 1]))
		_bridges.append([pts, float(br.get("w", 10.0)) * 0.5])


## 1 = open water, 0 = land / quay / bridge, -1 = unknown (an Istanbul region
## whose data is not loaded). Outside every enabled region the sea plane is
## open water (the Bosphorus / Marmara beyond the map frame).
func water_state(p: Vector2) -> int:
	var known := false
	for r in _known_rects:
		if r.has_point(p):
			known = true
			break
	if not known:
		var wm := get_node_or_null("/root/WorldManager")
		if wm != null:
			for def: Variant in (wm.get("regions") as Dictionary).values():
				if def.enabled and def.bounds.has_point(p):
					return -1
		return 1
	for br: Array in _bridges:
		var pts: PackedVector2Array = br[0]
		for i in pts.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) <= br[1] + 1.0:
				return 0
	var key := Vector2i(floori(p.x / BUCKET), floori(p.y / BUCKET))
	if _buckets.has(key):
		for id in _buckets[key]:
			var t := _tris[id]
			if Geometry2D.point_is_inside_triangle(p, t[0], t[1], t[2]):
				return 1
	return 0


## Hull rectangle (with margin) is on water everywhere along the curve.
## Returns "" or the first failing position.
func _validate_curve(curve: Curve3D, hull: Vector2, margin: float) -> String:
	var total := curve.get_baked_length()
	var hl := hull.x * 0.5 + margin
	var hb := hull.y * 0.5 + margin
	var d := 0.0
	while d <= total:
		var a := curve.sample_baked(maxf(d - 2.0, 0.0))
		var b := curve.sample_baked(minf(d + 2.0, total))
		var c := curve.sample_baked(d)
		var f := Vector2(b.x - a.x, b.z - a.z)
		if f.length_squared() > 1e-6:
			f = f.normalized()
			var n := Vector2(-f.y, f.x)
			var cc := Vector2(c.x, c.z)
			for o: Vector2 in [Vector2(0, 0), Vector2(hl, hb), Vector2(hl, -hb), Vector2(-hl, hb), Vector2(-hl, -hb),
					Vector2(0, hb), Vector2(0, -hb), Vector2(hl, 0), Vector2(-hl, 0)]:
				var q := cc + f * o.x + n * o.y
				if water_state(q) == 0:
					return "land at (%.0f, %.0f)" % [q.x, q.y]
		d += 4.0
	return ""


# --- Paths -----------------------------------------------------------------------

## Smooth curve through the points (Catmull-Rom handles, clamped so short
## berth leads do not overshoot next to long legs).
func _make_curve(pts: PackedVector2Array, closed: bool) -> Curve3D:
	var c := Curve3D.new()
	c.bake_interval = 2.0 if not closed else 1.0
	var n := pts.size()
	var count := n + 1 if closed else n
	for k in count:
		var i := k % n
		var prev := pts[(i - 1 + n) % n] if (closed or i > 0) else pts[i]
		var next := pts[(i + 1) % n] if (closed or i < n - 1) else pts[i]
		var h := (next - prev) / 6.0
		var l1 := pts[i].distance_to(prev) if (closed or i > 0) else INF
		var l2 := pts[i].distance_to(next) if (closed or i < n - 1) else INF
		var lim := 0.4 * minf(l1, l2)
		if h.length() > lim:
			h = h.normalized() * lim
		var h3 := Vector3(h.x, 0, h.y)
		c.add_point(Vector3(pts[i].x, sea_y, pts[i].y), -h3, h3)
	return c


func _ferry_points(r: Dictionary, push_a: float, push_b: float) -> PackedVector2Array:
	var a: Dictionary = DOCKS[r["a"]]
	var b: Dictionary = DOCKS[r["b"]]
	var pa: Vector2 = a["p"] + a["n"] * push_a
	var pb: Vector2 = b["p"] + b["n"] * push_b
	var pts := PackedVector2Array([pa])
	if r["lead_a"] > 0.0:
		pts.append(pa + a["dir"] * r["lead_a"])
	for p: Vector2 in r["via"]:
		pts.append(p)
	if r["lead_b"] > 0.0:
		pts.append(pb + b["dir"] * r["lead_b"])
	pts.append(pb)
	return pts


# --- Spawning --------------------------------------------------------------------

func _spawn_all() -> void:
	for r: Dictionary in FERRY_ROUTES:
		var sh := _new_ship(r["name"], "ferry", int(r["seed"]))
		# A wider / longer hull than the berths were fitted for (70 x 14 m)
		# moves the berth out along its sea normal.
		var push := maxf(0.0, (sh.hull.y - 14.0) * 0.5)
		var curve: Curve3D
		var why := ""
		for attempt in 5:
			curve = _make_curve(_ferry_points(r, push + attempt * 2.0, push + attempt * 2.0), false)
			why = _validate_curve(curve, sh.hull, 0.5)
			if why == "":
				break
		if not _accept(sh, why):
			continue
		sh.mode = Mode.SHUTTLE
		sh.curve = curve
		sh.length_m = curve.get_baked_length()
		sh.cruise = r["speed"]
		sh.accel = 0.22
		sh.dwell = Vector2(20, 40)
		var ph: float = r["phase"]
		if ph < 0.0:
			sh.state = State.DOCKED
			sh.s = 0.0
			sh.dir = 1.0
			sh.timer = sh.rng.randf_range(4.0, 12.0)
		else:
			sh.s = ph * sh.length_m
			sh.dir = 1.0 if sh.rng.randf() < 0.5 else -1.0
			sh.speed = sh.cruise
		_add_horn(sh)
		_finish(sh)
	for c: Dictionary in CARGO_SHIPS:
		var sh := _new_ship("Cargo_%d" % c["seed"], "cargo", int(c["seed"]))
		var lane: Array = CARGO_LANES[c["lane"]]
		var curve := _make_curve(PackedVector2Array(lane), false)
		curve.bake_interval = 4.0
		if not _accept(sh, _validate_curve(curve, sh.hull, 2.0)):
			continue
		sh.mode = Mode.TRANSIT
		sh.curve = curve
		sh.length_m = curve.get_baked_length()
		sh.cruise = c["speed"]
		sh.speed = sh.cruise
		sh.s = float(c["phase"]) * sh.length_m
		_finish(sh)
	for l: Dictionary in LOOPS:
		var sh := _new_ship("%s_%d" % [l["kind"], l["seed"]], l["kind"], int(l["seed"]))
		var curve := _make_curve(PackedVector2Array(l["pts"]), true)
		if not _accept(sh, _validate_curve(curve, sh.hull, 1.0)):
			continue
		sh.mode = Mode.LOOP
		sh.curve = curve
		sh.length_m = curve.get_baked_length()
		sh.cruise = l["speed"]
		sh.speed = sh.cruise
		sh.s = sh.rng.randf() * sh.length_m
		_finish(sh)
	for a: Dictionary in ANCHORED:
		var sh := _new_ship("anchored_%d" % a["seed"], "fishing", int(a["seed"]))
		var p: Vector2 = a["p"]
		var f: Vector2 = (a["fwd"] as Vector2).normalized()
		var c := Curve3D.new()
		c.add_point(Vector3(p.x - f.x, sea_y, p.y - f.y))
		c.add_point(Vector3(p.x + f.x, sea_y, p.y + f.y))
		# Swinging at anchor: check a circle of the hull length.
		var why := ""
		for k in 8:
			var q := p + Vector2.from_angle(k * TAU / 8.0) * (sh.hull.x * 0.6 + 1.0)
			if water_state(q) == 0:
				why = "anchorage on land"
		if not _accept(sh, why):
			continue
		sh.mode = Mode.ANCHORED
		sh.state = State.DOCKED
		sh.anchor_pos = Vector3(p.x, sea_y, p.y)
		sh.anchor_yaw = atan2(-f.x, -f.y)
		sh.yaw = sh.anchor_yaw
		_finish(sh)
	print_verbose("SeaTraffic: %d ships, %s" % [ships.size(), JSON.stringify(report)])


func _new_ship(ship_name: String, kind: String, seed: int) -> Ship:
	var sh := Ship.new()
	sh.name = ship_name
	sh.kind = kind
	sh.rng.seed = seed
	sh.phase = sh.rng.randf() * TAU
	sh.model = _make_ship(kind, seed)
	var fb: Vector2 = FALLBACK_SIZE[kind]
	sh.hull = Vector2(float(sh.model.get_meta("length", fb.x)), float(sh.model.get_meta("beam", fb.y)))
	# Bigger hulls bob and roll less.
	sh.bob_amp = clampf(1.2 / sh.hull.x, 0.012, 0.12)
	sh.roll_amp = clampf(0.4 / sh.hull.x, 0.003, 0.05)
	return sh


func _accept(sh: Ship, why: String) -> bool:
	if why == "" and ships.size() < MAX_SHIPS:
		report[sh.name] = "ok"
		return true
	report[sh.name] = why if why != "" else "ship cap"
	if why != "":
		push_warning("SeaTraffic: %s dropped: %s" % [sh.name, why])
	sh.model.free()
	return false


func _finish(sh: Ship) -> void:
	sh.root = Node3D.new()
	sh.root.name = sh.name.validate_node_name()
	add_child(sh.root)
	sh.root.add_child(sh.model)
	_set_lod(sh.model, VIS_RANGE[sh.kind])
	if sh.mode != Mode.ANCHORED:
		sh.wake = _make_wake(sh)
		sh.root.add_child(sh.wake)
	ships.append(sh)
	_place(sh, 0.0, true)


func _make_ship(kind: String, seed: int) -> Node3D:
	if _ship_script != null:
		var n: Variant = _ship_script.call("build_" + ("fishing_boat" if kind == "fishing" else ("cargo_ship" if kind == "cargo" else kind)), seed)
		if n is Node3D:
			return n
	# Placeholder hull: a box on the waterline with a marker at the bow (-Z).
	var fb: Vector2 = FALLBACK_SIZE[kind]
	var root := Node3D.new()
	var col := {"ferry": Color(0.92, 0.92, 0.88), "cargo": Color(0.5, 0.15, 0.12), "fishing": Color(0.2, 0.4, 0.75), "motorboat": Color(0.95, 0.95, 0.95)}[kind] as Color
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	var hull := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var h := clampf(fb.x * 0.08, 1.0, 9.0)
	bm.size = Vector3(fb.y, h, fb.x)
	bm.material = mat
	hull.mesh = bm
	hull.position = Vector3(0, h * 0.5 - h * 0.25, 0)
	root.add_child(hull)
	var bow := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(fb.y * 0.4, h * 0.6, fb.x * 0.15)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.85, 0.2, 0.1)
	bb.material = bmat
	bow.mesh = bb
	bow.position = Vector3(0, h * 0.75 + h * 0.3, -fb.x * 0.4)
	root.add_child(bow)
	root.set_meta("length", fb.x)
	root.set_meta("beam", fb.y)
	return root


func _set_lod(n: Node, range_end: float) -> void:
	if n is GeometryInstance3D:
		var g := n as GeometryInstance3D
		if g.visibility_range_end <= 0.0 or g.visibility_range_end > range_end:
			g.visibility_range_end = range_end
			g.visibility_range_end_margin = range_end * 0.08
			g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for c in n.get_children():
		_set_lod(c, range_end)


# --- Wake --------------------------------------------------------------------------

func _make_wake(sh: Ship) -> MeshInstance3D:
	if _wake_material == null:
		var sh_code := Shader.new()
		sh_code.code = WAKE_SHADER
		_wake_material = ShaderMaterial.new()
		_wake_material.shader = sh_code
	var mi := MeshInstance3D.new()
	mi.name = "Wake"
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	mi.mesh = pm
	mi.material_override = _wake_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = minf(VIS_RANGE[sh.kind], 1400.0)
	mi.visible = false
	return mi


const WAKE_SHADER := """
shader_type spatial;
// Foam wake behind a moving ship: a churned centre trail plus the two
// diverging Kelvin arms, scrolling noise, fading with distance from the stern.
// UV.x across the quad, UV.y from the stern (0) to the end of the wake (1).
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
instance uniform float strength = 0.0;
instance uniform float seed = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	float y = UV.y;
	float tw = mix(0.16, 0.42, sqrt(y));
	float trail = 1.0 - smoothstep(tw * 0.35, tw, x);
	float ax = mix(0.22, 0.96, y);
	float arm = (1.0 - smoothstep(0.0, 0.07, abs(x - ax))) * 0.75;
	vec2 q = vec2(UV.x * 14.0 + seed, y * 26.0 - TIME * 1.6);
	float n = vnoise(q) * 0.6 + vnoise(q * 2.7 + 3.1) * 0.4;
	float fade = (1.0 - y) * (1.0 - y) * smoothstep(0.0, 0.04, y);
	float a = (trail * (0.45 + 0.55 * n) + arm * smoothstep(0.35, 0.8, n)) * fade * strength;
	ALBEDO = vec3(0.9, 0.94, 0.95);
	ROUGHNESS = 0.7;
	SPECULAR = 0.2;
	ALPHA = clamp(a, 0.0, 0.85);
}
"""


# --- Horn --------------------------------------------------------------------------

func _add_horn(sh: Ship) -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = HORN_RATE
	gen.buffer_length = 0.4
	var p := AudioStreamPlayer3D.new()
	p.name = "Horn"
	p.stream = gen
	p.unit_size = 45.0
	p.max_distance = 2500.0
	p.volume_db = 4.0
	p.attenuation_filter_cutoff_hz = 9000.0
	p.position = Vector3(0, 12.0, 0)
	sh.horn = p
	sh.model.add_child(p)


## Ferry horn (vapur düdüğü): a deep two-tone chord (~130 / 165 Hz) with
## harmonics, a slight pitch scoop at the onset, vibrato and breath noise.
static func horn_samples() -> PackedVector2Array:
	if not _horn_samples.is_empty():
		return _horn_samples
	var n := int(HORN_SECONDS * HORN_RATE)
	var out := PackedVector2Array()
	out.resize(n)
	var amps := [1.0, 0.6, 0.42, 0.26, 0.16, 0.1, 0.06]
	var norm := 0.0
	for a: float in amps:
		norm += a
	var ph1 := 0.0
	var ph2 := 0.0
	var noise := RandomNumberGenerator.new()
	noise.seed = 7
	var lp := 0.0
	for i in n:
		var t := i / HORN_RATE
		var scoop := 0.96 + 0.04 * smoothstep(0.0, 0.18, t)
		var vib := 1.0 + 0.0035 * sin(TAU * 5.3 * t)
		ph1 += TAU * 130.0 * scoop * vib / HORN_RATE
		ph2 += TAU * 165.0 * scoop * vib / HORN_RATE
		var s := 0.0
		for h in amps.size():
			s += amps[h] * (sin(ph1 * (h + 1)) + 0.85 * sin(ph2 * (h + 1) + 0.6))
		s /= norm * 1.85
		lp += (noise.randf_range(-1.0, 1.0) - lp) * 0.08
		s += lp * 0.05
		var env := smoothstep(0.0, 0.1, t) * (1.0 - smoothstep(HORN_SECONDS - 0.35, HORN_SECONDS, t))
		var v := tanh(1.8 * s) * 0.85 * env
		out[i] = Vector2(v, v)
	_horn_samples = out
	return out


func _blow_horn(sh: Ship) -> void:
	if sh.horn == null or not sh.horn.is_inside_tree():
		return
	sh.horn.play()
	sh.horn_pb = sh.horn.get_stream_playback() as AudioStreamGeneratorPlayback
	sh.horn_pos = 0
	sh.horn_t = 0.0


func _feed_horn(sh: Ship, delta: float) -> void:
	sh.horn_t += delta
	var samples := horn_samples()
	if sh.horn_pb != null and sh.horn_pos < samples.size():
		var k := mini(sh.horn_pb.get_frames_available(), samples.size() - sh.horn_pos)
		if k > 0:
			sh.horn_pb.push_buffer(samples.slice(sh.horn_pos, sh.horn_pos + k))
			sh.horn_pos += k
	if sh.horn_t > HORN_SECONDS + 0.6:
		sh.horn.stop()
		sh.horn_pos = -1
		sh.horn_pb = null


# --- Simulation ------------------------------------------------------------------

func _process(delta: float) -> void:
	if ships.is_empty():
		return
	_time += delta
	_frame += 1
	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam else Vector3.ZERO
	for sh in ships:
		if sh.horn_pos >= 0:
			# Real time: the generator drains at the audio rate, not game time.
			_feed_horn(sh, delta / maxf(Engine.time_scale, 0.001))
		var dist := sh.root.global_position.distance_to(cam_pos) if cam else 0.0
		var moving := sh.state != State.DOCKED or sh.mode == Mode.ANCHORED
		if sh.state == State.DOCKED:
			_update_docked(sh, delta, cam, dist)
		if not moving and dist > 900.0:
			continue
		if sh.mode == Mode.ANCHORED and dist > 900.0:
			continue
		# Far moving ships: update every 4th frame with the accumulated time.
		sh.far_acc += delta
		if dist > 1800.0 and (_frame + sh.phase * 10.0) as int % 4 != 0:
			continue
		var dt := sh.far_acc
		sh.far_acc = 0.0
		_step(sh, dt)
		_place(sh, dt, false, dist)


func _update_docked(sh: Ship, delta: float, cam: Camera3D, dist: float) -> void:
	if sh.mode != Mode.SHUTTLE:
		return
	sh.timer -= delta
	if sh.timer > 0.0:
		return
	if sh.state == State.DOCKED:
		# Double-ended ferry: the heading flips while docked. Done out of
		# the player's close view when possible (waits up to 15 s).
		var seen := cam != null and dist < 350.0 and cam.is_position_in_frustum(sh.root.global_position)
		sh.wait += delta
		if seen and sh.wait < 15.0:
			return
		sh.wait = 0.0
		sh.dir = -sh.dir
		sh.yaw = _heading_yaw(sh)
		sh.state = State.DEPARTING
		sh.timer = 1.4
		_blow_horn(sh)


func _heading_yaw(sh: Ship) -> float:
	var a := sh.curve.sample_baked(clampf(sh.s - 3.0, 0.0, sh.length_m))
	var b := sh.curve.sample_baked(clampf(sh.s + 3.0, 0.0, sh.length_m))
	var f := (b - a) * sh.dir
	return atan2(-f.x, -f.z)


func _step(sh: Ship, dt: float) -> void:
	match sh.mode:
		Mode.ANCHORED:
			return
		Mode.LOOP:
			sh.s = fposmod(sh.s + sh.speed * dt, sh.length_m)
		Mode.TRANSIT:
			sh.s += sh.speed * dt
			if sh.s >= sh.length_m:
				sh.s = 0.0 # far out of sight at both lane ends
				sh.yaw = _heading_yaw(sh)
		Mode.SHUTTLE:
			if sh.state == State.DOCKED:
				return
			if sh.state == State.DEPARTING:
				sh.timer -= dt
				if sh.timer > 0.0:
					return
				sh.state = State.MOVING
			var remaining := (sh.length_m - sh.s) if sh.dir > 0.0 else sh.s
			# Brake to the berth: v^2 = 2 a d.
			var cap := sqrt(2.0 * sh.accel * maxf(remaining - 0.5, 0.0)) + 0.25
			sh.speed = minf(minf(sh.cruise, cap), sh.speed + sh.accel * dt)
			sh.s = clampf(sh.s + sh.speed * dt * sh.dir, 0.0, sh.length_m)
			if remaining - sh.speed * dt <= 0.3:
				sh.s = sh.length_m if sh.dir > 0.0 else 0.0
				sh.speed = 0.0
				sh.state = State.DOCKED
				sh.timer = sh.rng.randf_range(sh.dwell.x, sh.dwell.y)


func _place(sh: Ship, dt: float, snap: bool, dist := 0.0) -> void:
	var t := _time + sh.phase
	var pos: Vector3
	if sh.mode == Mode.ANCHORED:
		# Swing slowly around the anchor and drift a little.
		sh.yaw = sh.anchor_yaw + 0.25 * sin(t * 0.05) + 0.08 * sin(t * 0.17)
		pos = sh.anchor_pos + Vector3(sin(t * 0.04) * 1.5, 0, cos(t * 0.031) * 1.5)
	else:
		pos = sh.curve.sample_baked(sh.s)
		var target := _heading_yaw(sh)
		if snap:
			sh.yaw = target
			sh.lean = 0.0
		else:
			var dy := wrapf(target - sh.yaw, -PI, PI)
			sh.yaw += dy * minf(1.0, dt * 2.5)
			# Lean outward in turns (fast boats lean inward like planing hulls).
			var rate := dy * minf(1.0, dt * 2.5) / maxf(dt, 0.001)
			var want := clampf(rate * sh.speed * (0.02 if sh.kind == "motorboat" else -0.012), -0.12, 0.12)
			sh.lean = lerpf(sh.lean, want, minf(1.0, dt * 1.5))
	pos.y = sea_y
	sh.root.position = pos
	sh.root.rotation = Vector3(0, sh.yaw, 0)
	# Bob / roll / pitch on the model only (the wake stays on the water).
	if dist < 1500.0 or snap:
		var sp := 1.0 + sh.speed * 0.15
		sh.model.position.y = sh.bob_amp * (sin(t * 1.1 * sp) + 0.4 * sin(t * 2.3 + 1.7))
		sh.model.rotation.z = sh.roll_amp * sin(t * 0.8 + 0.5) + sh.lean
		sh.model.rotation.x = sh.roll_amp * 0.5 * sin(t * 0.65) + (0.02 if sh.kind == "motorboat" and sh.speed > 6.0 else 0.0)
	if sh.wake:
		var k := clampf((sh.speed - 0.4) / maxf(sh.cruise * 0.6, 0.5), 0.0, 1.0)
		sh.wake.visible = k > 0.01
		if sh.wake.visible:
			var wl := clampf(sh.hull.x * 0.6 + sh.speed * 9.0, 10.0, 140.0)
			var ww := sh.hull.y * 3.2
			sh.wake.scale = Vector3(ww, 1.0, wl)
			sh.wake.position = Vector3(0, 0.06, sh.hull.x * 0.5 - 1.0 + wl * 0.5)
			sh.wake.set_instance_shader_parameter("strength", k)
			sh.wake.set_instance_shader_parameter("seed", sh.phase * 7.0)
