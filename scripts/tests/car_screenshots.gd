extends Node
## Stages and captures screenshots of the Solano cars in the real game:
##   godot --path . -- --carshots=DIR --no-mouse-capture --no-npcs
## Close-ups use a free camera placed relative to each parked car; the
## driving shots use the game's own chase and hood cameras.

const CARS := ["aurora_gt", "terra_ev", "vento_r"]

var main: Node
var dir := ""
var cam: Camera3D


func _ready() -> void:
	main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--carshots="):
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


func _car(id: String) -> VehicleController:
	for v: VehicleController in main.vehicles:
		if v.spec and v.spec.id == id:
			return v
	return null


## Places the free camera at a car-local position looking at a car-local point
## (+Z is the car's front, +X its driver side).
func _look(v: VehicleController, from: Vector3, at: Vector3, fov := 50.0) -> void:
	cam.fov = fov
	cam.current = true
	var t := v.global_transform
	cam.global_position = t * from
	cam.look_at(t * at, Vector3.UP)


func _front_wheel(v: VehicleController) -> Vector3:
	for w in v.get_children():
		if w is VehicleWheel3D and w.position.x > 0.0 and w.position.z > 0.0:
			return w.position
	return Vector3(0.8, 0.35, 1.3)


func _run() -> void:
	await _until(func() -> bool: return main.vehicles.size() >= 4, 30.0)
	await _wait(2.5)
	cam = Camera3D.new()
	cam.near = 0.03
	main.add_child(cam)
	main.hud.visible = false
	main.environment.set("cycle_enabled", false)
	main.environment.set("time_of_day", 15.5)
	# Keep the player out of the close-ups.
	main.player.teleport_to(Vector3(-9.0, 0.0, 40.0))
	await _wait(1.0)

	for id: String in CARS:
		var v := _car(id)
		if v == null:
			push_error("car missing: " + id)
			continue
		var s: VehicleSpec = v.spec
		_look(v, Vector3(3.3, 1.25, 4.4), Vector3(0.0, 0.55, 0.2))
		await _shot("%s_on_capraz" % id)
		_look(v, Vector3(3.0, 1.45, -4.6), Vector3(0.0, 0.6, -0.3))
		await _shot("%s_arka_capraz" % id)
		var w := _front_wheel(v)
		_look(v, w + Vector3(2.1, 0.3, 1.3), w + Vector3(0.0, 0.0, -0.15), 45.0)
		await _shot("%s_jant" % id)
		# Between the front seats at the driver's eye height (the hood camera's).
		var seat := s.seat_offset
		var eye := s.hood_camera.y + 0.02
		_look(v, Vector3(-0.05, eye, seat.z - 0.5), Vector3(0.22, eye - 0.38, seat.z + 1.4), 72.0)
		await _shot("%s_kabin" % id)

	# Dusk with the headlights on, looking up the kerb at all three cars.
	main.environment.set("time_of_day", 20.6)
	for id: String in CARS:
		_car(id).set_headlights(true)
	var a := _car("aurora_gt")
	_look(a, Vector3(2.2, 1.35, 6.8), Vector3(0.0, 0.6, -6.0), 45.0)
	await _wait(0.5)
	await _shot("aksam_farlar")
	for id: String in CARS:
		_car(id).set_headlights(false)
	main.environment.set("time_of_day", 15.5)

	# Drive the coupe with the game's cameras: it is first in the parked row,
	# with the open crossing ahead.
	var drive_car := _car("aurora_gt")
	main.hud.visible = true
	cam.current = false
	main.player.teleport_to(drive_car.get_driver_door_position())
	await _wait(0.5)
	main.player.enter_vehicle(drive_car)
	await _until(func() -> bool: return main.player.is_driving(), 5.0)
	await _until(func() -> bool: return drive_car.engine_on, 3.0)
	Input.action_press("vehicle_throttle")
	await _wait(2.6)
	await _shot("aurora_gt_surus")
	main.camera_rig.cycle_vehicle_view()
	main.camera_rig.cycle_vehicle_view()
	await _wait(0.4)
	await _shot("aurora_gt_kaput_kamerasi")
	Input.action_release("vehicle_throttle")
	Input.action_press("vehicle_brake")
	await _wait(2.0)
	Input.action_release("vehicle_brake")
	print("CARSHOTS DONE")
	get_tree().quit(0)
