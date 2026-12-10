extends Node3D
## Visual regression helper: builds a region with the environment and saves
## screenshots from fixed cameras, then quits.
## Usage: godot --path . res://scenes/tests/city_preview.tscn -- --out=/abs/dir
##   [--region=istanbul_beyoglu|downtown_core] (default: the world's start region)
##   [--only=avenue,crossing] [--time=21.5] [--east] (downtown: also build commercial_east)
##   [--cam=name:x,y,z:tx,ty,tz] extra camera (repeatable), heights above ground

## Istanbul (Beyoğlu–Galata–Karaköy, OpenStreetMap) cameras.
const ISTANBUL_SHOTS := [
	["ist_aerial", Vector3(-250, 520, 1450), Vector3(-80, 0, 150)],
	["ist_galata", Vector3(-250, 95, 640), Vector3(-402, 35, 427)],
	["ist_spawn", Vector3(-388, 1.7, 445), Vector3(-402, 25, 427)],
	["ist_istiklal", Vector3(-299, 1.7, -49), Vector3(-260, 3, -194)],
	["ist_karakoy", Vector3(-180, 4, 900), Vector3(-402, 30, 470)],
	["ist_tarlabasi", Vector3(-200, 1.8, -680), Vector3(100, 3, -760)],
	["ist_mosque", Vector3(220, 30, 420), Vector3(163, 12, 341)],
	["ist_street", Vector3(-370, 1.7, 330), Vector3(-342, 3, 446)],
	["ist_roofs", Vector3(-330, 45, 300), Vector3(-250, 18, 190)],
]

const SULTANAHMET_SHOTS := [
	["sa_aerial", Vector3(-700, 420, 900), Vector3(-150, 0, 2300)],
	["sa_ayasofya", Vector3(-30, 48, 2440), Vector3(101, 22, 2311)],
	["sa_bluemosque", Vector3(-60, 18, 2520), Vector3(-185, 28, 2665)],
	["sa_hippodrome", Vector3(-245, 1.7, 2480), Vector3(-200, 15, 2640)],
	["sa_bridge", Vector3(-520, 6, 1150), Vector3(-430, 4, 880)],
	["sa_eminonu", Vector3(-560, 14, 1220), Vector3(-639, 18, 1371)],
	["sa_divanyolu", Vector3(-250, 1.7, 2375), Vector3(-90, 4, 2378)],
	["sa_seam", Vector3(-300, 140, 1250), Vector3(-430, 0, 900)],
]

## Bosphorus regions (Kabataş, Beşiktaş, Ortaköy, Beylerbeyi) and the bridge.
const BOSPHORUS_SHOTS := [
	["bo_aerial", Vector3(4150, 150, -1250), Vector3(4700, 45, -1830)],
	["bo_bridge_side", Vector3(3950, 18, -1208), Vector3(4650, 50, -1768)],
	["bo_ortakoy", Vector3(4070, 9, -1770), Vector3(4031, 25, -1968)],
	["bo_besiktas", Vector3(2500, 160, -650), Vector3(1950, 0, -1250)],
	["bo_kabatas", Vector3(2300, 260, 700), Vector3(1500, 0, -300)],
]

const ALL_SHOTS := [
	["aerial", Vector3(-170, 120, 170), Vector3(0, 0, 0)],
	["avenue", Vector3(-3, 1.7, 55), Vector3(-1, 5, -60)],
	["crossing", Vector3(14, 2.0, 14), Vector3(-6, 3, -4)],
	["skyline", Vector3(-70, 3, 100), Vector3(0, 30, -20)],
	["sidewalk", Vector3(-7.5, 1.6, 30), Vector3(-7.2, 1.2, 55)],
	["boundary", Vector3(72, 3, 92), Vector3(72, 1, 112)],
	["intersection_top", Vector3(0.5, 34, 22), Vector3(0, 0, 0.5)],
	["side_street", Vector3(-68, 1.8, 20), Vector3(-73, 1.5, 60)],
	["signal_close", Vector3(-4, 1.8, 26), Vector3(3, 4.5, 8)],
	["park", Vector3(-30, 12, 70), Vector3(-36, 0, 98)],
	["plaza", Vector3(14, 9, 14), Vector3(40, 0, 40)],
	["parking", Vector3(-110, 12, -20), Vector3(-82, 0, 8)],
	["east_aerial", Vector3(80, 140, 200), Vector3(250, 0, 0)],
	["east_street", Vector3(100, 1.7, 3), Vector3(170, 4, -2)],
]

var SHOTS: Array = []

var _cam: Camera3D
var _region: Node3D
var _regions: Array[Node3D] = []
var _frame := 0
## Frames to wait on each shot (temporal effects: TAA, SDFGI, auto exposure).
var _settle := 8
var _shot := 0
var _out := "user://"


func _ready() -> void:
	var only: PackedStringArray = []
	var time := -1.0
	var east := false
	var also: PackedStringArray = []
	var extra_shots: Array = []
	var region_id := WorldManager.start_region
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1) + "/"
		elif a.begins_with("--only="):
			only = a.get_slice("=", 1).split(",")
		elif a.begins_with("--time="):
			time = float(a.get_slice("=", 1))
		elif a == "--east":
			east = true
		elif a.begins_with("--region="):
			region_id = a.get_slice("=", 1)
		elif a.begins_with("--settle="):
			_settle = maxi(1, int(a.get_slice("=", 1)))
		elif a.begins_with("--also="):
			also = a.get_slice("=", 1).split(",")
		elif a.begins_with("--cam="):
			# --cam=name:x,y,z:tx,ty,tz  (heights are above the ground)
			var c := a.get_slice("=", 1).split(":")
			if c.size() == 3:
				var f := c[1].split_floats(",")
				var t := c[2].split_floats(",")
				extra_shots.append([c[0], Vector3(f[0], f[1], f[2]), Vector3(t[0], t[1], t[2])])
		elif a.begins_with("--slowmo="):
			# Software rendering runs at ~1 fps: slow the simulation so
			# short-lived effects (rain splashes) are captured as in real time.
			Engine.time_scale = clampf(float(a.get_slice("=", 1)), 0.001, 1.0)
	var shot_list: Array = ALL_SHOTS
	if region_id == "istanbul_beyoglu":
		shot_list = ISTANBUL_SHOTS
	elif region_id == "istanbul_sultanahmet":
		shot_list = SULTANAHMET_SHOTS
	elif region_id in ["istanbul_kabatas", "istanbul_besiktas", "istanbul_ortakoy", "istanbul_beylerbeyi"]:
		shot_list = BOSPHORUS_SHOTS
	for s in shot_list:
		if only.is_empty() or only.has(s[0]):
			SHOTS.append(s)
	SHOTS.append_array(extra_shots)
	var env: Node3D = preload("res://scenes/environment/environment.tscn").instantiate()
	add_child(env)
	if time >= 0.0:
		env.set("time_of_day", time)
	var t0 := Time.get_ticks_msec()
	var def := WorldManager.get_region(region_id)
	var region: Node3D = load(def.scene_path).instantiate()
	region.setup(def, {})
	add_child(region)
	_region = region
	_regions.append(region)
	for extra in also:
		var r_extra: Node3D = load(WorldManager.get_region(extra).scene_path).instantiate()
		r_extra.setup(WorldManager.get_region(extra), {})
		add_child(r_extra)
		_regions.append(r_extra)
	print("REGION_BUILD_MS ", Time.get_ticks_msec() - t0)
	var ids: Array = [region_id] + Array(also)
	if ids.has("istanbul_ortakoy") or ids.has("istanbul_beylerbeyi"):
		var br := BosphorusBridge.new()
		br.end_heights = BosphorusBridge.LAND_END_HEIGHTS
		print("BRIDGE_BUILD ", br.build())
		add_child(br)
		if only.is_empty() or only.has("bo_deck"):
			SHOTS.append(["bo_deck", br._axis3(260.0, -4.0, 1.7), br._axis3(900.0, -4.0, 6.0)])
	if "--sea" in OS.get_cmdline_user_args():
		var sea := SeaTraffic.new()
		add_child(sea)
		for r: Node in _regions:
			sea.setup(r)
		print("SEA_SHIPS ", sea.ship_count(), " ", JSON.stringify(sea.report))
	print("REGION_STATS ", JSON.stringify(region.stats))
	# Shots aimed at generated details nearest the spawn (absolute heights).
	var st: Dictionary = region.stats
	if only.has("laundry") and not region.get("laundry_spots").is_empty():
		# Camera picked once physics is up (see _pick_laundry).
		SHOTS.append(["laundry", Vector3.ZERO, Vector3.FORWARD, true, "pick"])
	if only.has("flag") and st.has("flag_sample"):
		var p: Vector3 = st["flag_sample"][0]
		var out: Vector3 = st["flag_sample"][1]
		var side := Vector3(out.z, 0, -out.x)
		var cam := p + out * 7.0 + side * 4.0
		cam.y = _ground(cam) + 1.7
		SHOTS.append(["flag", cam, p + out * 1.0 + Vector3(0, 0.3, 0), true])
	if SHOTS.is_empty():
		push_error("no shots selected")
	if east:
		var r2: Node3D = load("res://scenes/world/regions/commercial_east.tscn").instantiate()
		r2.setup(WorldManager.get_region("commercial_east"), {})
		add_child(r2)
	_cam = Camera3D.new()
	_cam.far = 4000.0
	add_child(_cam)
	_place(0)


func _place(i: int) -> void:
	var s: Array = SHOTS[i]
	var from: Vector3 = s[1]
	var to: Vector3 = s[2]
	# Terrain regions: shot heights are relative to the ground below.
	if s.size() < 4:
		from.y += _ground(from)
		to.y += _ground(to)
	_cam.look_at_from_position(from, to)


func _ground(p: Vector3) -> float:
	for r in _regions:
		var d: RegionDefinition = r.get("definition")
		if r.has_method("height_at") and (d == null or d.bounds.has_point(Vector2(p.x, p.z))):
			return r.height_at(p.x, p.z)
	return 0.0


## A washing line seen from the street: the nearest one to the spawn whose
## view from 8-11 m down the street is not blocked by a building.
func _pick_laundry() -> void:
	var space := get_viewport().world_3d.direct_space_state
	var spots: Array = _region.get("laundry_spots")
	var sp: Array = _region.data.get("player_spawn", {}).get("position", [0, 0, 0])
	var spawn := Vector3(float(sp[0]), 0, float(sp[2]))
	spots.sort_custom(func(x: Array, y: Array) -> bool:
		return Vector2(x[0].x - spawn.x, x[0].z - spawn.z).length() < Vector2(y[0].x - spawn.x, y[0].z - spawn.z).length())
	for spot: Array in spots.slice(0, 600):
		var p: Vector3 = spot[0]
		var along: Vector3 = spot[1]
		for k: float in [11.0, -11.0, 8.0, -8.0]:
			var cam := p + along * k
			cam.y = _ground(cam) + 1.7
			if cam.y > p.y - 2.0:
				continue
			var q := PhysicsRayQueryParameters3D.create(cam, p - Vector3(0, 0.6, 0))
			if not space.intersect_ray(q).is_empty():
				continue
			var up := PhysicsRayQueryParameters3D.create(cam, cam + Vector3(0, 4, 0))
			if not space.intersect_ray(up).is_empty():
				continue
			SHOTS[_shot] = ["laundry", cam, p - Vector3(0, 0.6, 0), true]
			_place(_shot)
			return
	push_warning("no clear laundry view found")
	var first: Array = spots[0]
	var fb: Vector3 = first[0] + first[1] * 8.0
	fb.y = _ground(fb) + 1.7
	SHOTS[_shot] = ["laundry", fb, first[0], true]
	_place(_shot)


func _process(_d: float) -> void:
	if SHOTS[_shot].size() > 4:
		_pick_laundry()
		return
	_frame += 1
	if _frame < _settle:
		return
	_frame = 0
	var img := get_viewport().get_texture().get_image()
	img.save_png(_out + "city_%s.png" % SHOTS[_shot][0])
	print("SHOT ", SHOTS[_shot][0], " fps=", Engine.get_frames_per_second(),
		" draw_calls=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		" prims=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	_shot += 1
	if _shot >= SHOTS.size():
		get_tree().quit()
	else:
		_place(_shot)
