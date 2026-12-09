extends Node3D
## Visual regression helper: builds the downtown region with the environment
## and saves screenshots from fixed cameras, then quits.
## Usage: godot --path . res://scenes/tests/city_preview.tscn -- --out=/abs/dir
##   [--only=avenue,crossing] [--time=21.5] [--east] (also build commercial_east)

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
var _frame := 0
var _shot := 0
var _out := "user://"


func _ready() -> void:
	var only: PackedStringArray = []
	var time := -1.0
	var east := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1) + "/"
		elif a.begins_with("--only="):
			only = a.get_slice("=", 1).split(",")
		elif a.begins_with("--time="):
			time = float(a.get_slice("=", 1))
		elif a == "--east":
			east = true
	for s in ALL_SHOTS:
		if only.is_empty() or only.has(s[0]):
			SHOTS.append(s)
	var env: Node3D = preload("res://scenes/environment/environment.tscn").instantiate()
	add_child(env)
	if time >= 0.0:
		env.set("time_of_day", time)
	var t0 := Time.get_ticks_msec()
	var region: Node3D = preload("res://scenes/world/regions/downtown_core.tscn").instantiate()
	region.setup(WorldManager.get_region("downtown_core"), {})
	add_child(region)
	print("REGION_BUILD_MS ", Time.get_ticks_msec() - t0)
	print("REGION_STATS ", JSON.stringify(region.stats))
	if east:
		var r2: Node3D = load("res://scenes/world/regions/commercial_east.tscn").instantiate()
		r2.setup(WorldManager.get_region("commercial_east"), {})
		add_child(r2)
	_cam = Camera3D.new()
	_cam.far = 2000.0
	add_child(_cam)
	_place(0)


func _place(i: int) -> void:
	var s: Array = SHOTS[i]
	_cam.look_at_from_position(s[1], s[2])


func _process(_d: float) -> void:
	_frame += 1
	if _frame % 8 != 0:
		return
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
