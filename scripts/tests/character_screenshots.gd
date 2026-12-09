extends Node
## Captures the player character in the real game:
##   godot --path . -- --charshots=DIR --no-mouse-capture --no-npcs
## Portraits use a free camera around the player; the action shots use the
## game's own third-person camera.

var main: Node
var p: PlayerController
var c: CombatController
var rig: ThirdPersonCamera
var cam: Camera3D
var dir := ""


func _ready() -> void:
	main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--charshots="):
			dir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return cond.call()


func _shot(name: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_jpg("%s/%s.jpg" % [dir, name], 0.9)
	print("SHOT ", name)


## Free camera at a player-local offset (+Z is where she faces) looking at a
## player-local point.
func _look(from: Vector3, at: Vector3, fov := 40.0) -> void:
	cam.fov = fov
	cam.current = true
	var t: Transform3D = p.model.global_transform
	cam.global_position = t * from
	cam.look_at(t * at, Vector3.UP)


func _run() -> void:
	await _wait(1.5)
	p = main.player
	c = main.combat
	rig = main.camera_rig
	c.use_device_input = false
	main.environment.set("cycle_enabled", false)
	main.environment.set("time_of_day", 15.5)
	p.teleport_to(Vector3(-3.0, 0.0, 30.0))
	p.model.rotation.y = 0.0
	rig.yaw = PI
	rig.pitch = -6.0
	await _wait(4.0) # region banner fades

	cam = Camera3D.new()
	cam.near = 0.02
	main.add_child(cam)
	main.hud.visible = false
	_look(Vector3(0.9, 1.25, 2.6), Vector3(0.0, 0.95, 0.0), 38.0)
	await _shot("karakter_on_capraz")
	_look(Vector3(-0.6, 1.0, -2.7), Vector3(0.0, 0.95, 0.0), 38.0)
	await _shot("karakter_arka")
	_look(Vector3(0.25, 1.62, 0.75), Vector3(0.0, 1.55, 0.0), 32.0)
	await _shot("karakter_yuz")
	_look(Vector3(0.9, 0.35, 1.2), Vector3(0.0, 0.2, 0.0), 40.0)
	await _shot("karakter_ayakkabi")
	cam.current = false
	main.hud.visible = true

	# Gameplay camera: jog away, then aim a pistol.
	c.use_device_input = true
	Input.action_press("move_forward")
	await _wait(1.0)
	await _shot("karakter_kosu")
	Input.action_release("move_forward")
	await _wait(0.8)
	c.use_device_input = false
	c.request_equip(&"pistol_std")
	await _until(func() -> bool: return c.state == "idle", 3.0)
	c.input_aim = true
	await _wait(0.8)
	await _shot("karakter_nisan")
	c.input_aim = false
	print("CHARSHOTS DONE")
	get_tree().quit(0)
