extends Node3D
## Visual regression helper: builds the downtown region with the environment
## and saves screenshots from fixed cameras, then quits.
## Usage: godot --path . res://scenes/tests/city_preview.tscn -- --out=/abs/dir

const SHOTS := [
	["aerial", Vector3(-170, 120, 170), Vector3(0, 0, 0)],
	["avenue", Vector3(-3, 1.7, 55), Vector3(-1, 5, -60)],
	["crossing", Vector3(14, 2.0, 14), Vector3(-6, 3, -4)],
	["skyline", Vector3(-70, 3, 100), Vector3(0, 30, -20)],
	["sidewalk", Vector3(-7.5, 1.6, 30), Vector3(-7.2, 1.2, 55)],
	["boundary", Vector3(72, 3, 92), Vector3(72, 1, 112)],
]

var _cam: Camera3D
var _frame := 0
var _shot := 0
var _out := "user://"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.get_slice("=", 1) + "/"
	var env: Node3D = preload("res://scenes/environment/environment.tscn").instantiate()
	add_child(env)
	var t0 := Time.get_ticks_msec()
	var region: Node3D = preload("res://scenes/world/regions/downtown_core.tscn").instantiate()
	region.setup(WorldManager.get_region("downtown_core"), {})
	add_child(region)
	print("REGION_BUILD_MS ", Time.get_ticks_msec() - t0)
	print("REGION_STATS ", JSON.stringify(region.stats))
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
