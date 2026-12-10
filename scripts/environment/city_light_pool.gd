class_name CityLightPool
extends Node3D
## Shared pool of real-time lights for the city at night. Regions register
## light points (see RegionBuildContext.add_light); every few frames the pool
## moves its fixed set of OmniLights / SpotLights to the points nearest the
## active camera, fading them in/out with distance so nothing pops. By day
## (city_night ~ 0) all pool lights are hidden: zero cost.

const MAX_OMNI := 72
const MAX_SPOT := 4
const RADIUS := 170.0
const UPDATE_INTERVAL := 0.2
## Real-time lights / shadow-casting lamps per quality preset (LOW..MAX).
const OMNI_BY_QUALITY := [16, 32, 48, 64, 72]
const SHADOWS_BY_QUALITY := [0, 0, 2, 4, 6]

static var _instance: CityLightPool
## Night level 0..1, set by EnvironmentController (same value as the
## `city_night` shader global).
static var night_level := 0.0

var _points: Array[Dictionary] = []
var _omni: Array[OmniLight3D] = []
var _spot: Array[SpotLight3D] = []
var _timer := 0.0


## The pool for the current scene tree (created on first use).
static func get_pool(from: Node) -> CityLightPool:
	if is_instance_valid(_instance) and _instance.is_inside_tree():
		return _instance
	if from == null or not from.is_inside_tree():
		return null
	_instance = CityLightPool.new()
	_instance.name = "CityLightPool"
	from.get_tree().root.add_child.call_deferred(_instance)
	return _instance


func _init() -> void:
	for i in MAX_OMNI:
		var l := OmniLight3D.new()
		l.shadow_enabled = false
		l.visible = false
		l.light_specular = 0.7
		l.omni_attenuation = 1.0
		l.shadow_bias = 0.08
		l.shadow_normal_bias = 1.5
		l.distance_fade_enabled = true
		l.distance_fade_begin = RADIUS - 40.0
		l.distance_fade_length = 40.0
		_omni.append(l)
		add_child(l)
	for i in MAX_SPOT:
		var s := SpotLight3D.new()
		s.shadow_enabled = false
		s.visible = false
		s.spot_angle = 50.0
		_spot.append(s)
		add_child(s)


## Registers points owned by `owner` (removed again when the owner leaves the tree).
func add_points(owner: Node, points: Array[Dictionary]) -> void:
	var id := owner.get_instance_id()
	for p: Dictionary in points:
		var q := p.duplicate()
		q["owner"] = id
		_points.append(q)
	if not owner.tree_exiting.is_connected(_remove_owner):
		owner.tree_exiting.connect(_remove_owner.bind(id))


func _remove_owner(id: int) -> void:
	_points = _points.filter(func(p: Dictionary) -> bool: return p["owner"] != id)


func point_count() -> int:
	return _points.size()


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = UPDATE_INTERVAL
	var night := night_level
	var cam := get_viewport().get_camera_3d()
	if night < 0.02 or cam == null:
		for l in _omni:
			l.visible = false
		for s in _spot:
			s.visible = false
		return
	var origin := cam.global_position
	var q := GameSettings.quality if is_instance_valid(GameSettings) else 4
	var max_omni: int = OMNI_BY_QUALITY[clampi(q, 0, 4)]
	var max_shadow: int = SHADOWS_BY_QUALITY[clampi(q, 0, 4)]
	var near: Array = []
	for p: Dictionary in _points:
		var d: float = (p["position"] as Vector3).distance_to(origin)
		if d < RADIUS:
			near.append([d, p])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var oi := 0
	var si := 0
	for item: Array in near:
		var d: float = item[0]
		var p: Dictionary = item[1]
		var fade := clampf((RADIUS - d) / 30.0, 0.0, 1.0) * night
		if p["kind"] == "billboard":
			if si >= MAX_SPOT:
				continue
			var s := _spot[si]
			si += 1
			s.global_position = p["position"]
			var dir: Vector3 = p["direction"]
			s.look_at(s.global_position + dir, Vector3.UP if absf(dir.y) < 0.95 else Vector3.FORWARD)
			s.light_color = p["color"]
			s.light_energy = float(p["energy"]) * fade
			s.spot_range = p["range"]
			s.visible = true
		else:
			if oi >= max_omni:
				continue
			var l := _omni[oi]
			# The nearest street lamps cast shadows (lamp posts, people, cars).
			l.shadow_enabled = oi < max_shadow and p["kind"] == "street_lamp"
			oi += 1
			l.global_position = p["position"]
			l.light_color = p["color"]
			l.light_energy = float(p["energy"]) * 2.6 * fade
			l.light_indirect_energy = 0.6
			l.omni_range = p["range"] * 1.5
			l.visible = true
	for i in range(oi, MAX_OMNI):
		_omni[i].visible = false
	for i in range(si, MAX_SPOT):
		_spot[i].visible = false
