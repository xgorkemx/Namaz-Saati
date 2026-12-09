extends Node
## Automated gameplay smoke test. Run with:
##   godot --path . -- --autotest [--shots=DIR]
## Drives the real main scene with simulated input and prints PASS/FAIL lines:
## walking, sprinting, jumping, kerb step-up, punching, entering / driving /
## steering / braking / reversing / exiting the car, map-bound fail-safe and
## quick save / load. Exits with code 0 when every check passes.

var main: Node
var results: Array[String] = []
var failures := 0
var shots_dir := ""


func _ready() -> void:
	main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	var line := "%s %s %s" % ["PASS" if ok else "FAIL", name, detail]
	print("SMOKE ", line)
	results.append(line)
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _hold(action: String, seconds: float) -> void:
	Input.action_press(action)
	await _wait(seconds)
	Input.action_release(action)


func _tap(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().physics_frame
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	await get_tree().physics_frame


func _shot(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	img.save_png("%s/%s.png" % [shots_dir, name])
	print("SMOKE shot ", name)


func _run() -> void:
	var p: PlayerController = main.player
	await _wait(1.5)
	_check("spawn_on_ground", p.is_on_floor(), "pos=%s" % p.global_position)
	await _shot("01_spawn")

	# Walk forward (camera-relative).
	var start := p.global_position
	await _hold("move_forward", 2.0)
	var walked := start.distance_to(p.global_position)
	_check("jog_forward", walked > 4.0, "distance=%.2f" % walked)
	await _shot("02_jog")

	# Jump.
	await _wait(0.5)
	var y0 := p.global_position.y
	await _tap("jump")
	await _wait(0.25)
	_check("jump", p.global_position.y > y0 + 0.4, "dy=%.2f" % (p.global_position.y - y0))
	await _wait(1.0)
	_check("landed", p.is_on_floor())

	# Kerb step-up: start on the road and walk onto the sidewalk.
	p.teleport_to(Vector3(-3.0, 0.0, 40.0))
	p.model.rotation.y = -PI / 2.0
	main.camera_rig.yaw = -PI / 2.0 + PI
	await _wait(0.6)
	var road_y := p.global_position.y
	await _hold("move_forward", 1.6)
	_check("kerb_step_up", p.global_position.y > road_y + 0.1 and p.global_position.x < -6.2,
		"road_y=%.2f now=%s" % [road_y, p.global_position])

	# Sprint along the avenue (open road, no props in the way).
	p.teleport_to(Vector3(-3.0, 0.0, 30.0))
	p.model.rotation.y = 0.0
	main.camera_rig.yaw = PI
	await _wait(0.6)
	start = p.global_position
	Input.action_press("sprint")
	await _hold("move_forward", 1.5)
	Input.action_release("sprint")
	var sprinted := start.distance_to(p.global_position)
	_check("sprint", sprinted > 8.0, "distance=%.2f in 1.5s" % sprinted)
	await _wait(0.4)

	# Punch.
	await _tap("attack")
	# The AnimationTree applies the request on its next idle step; at low
	# frame rates several physics frames can pass before that happens.
	await get_tree().process_frame
	await get_tree().process_frame
	_check("punch_animation", p.animator.is_attacking())
	await _wait(0.6)

	# Enter the car.
	var car: VehicleController = main.vehicles[0] if main.vehicles.size() > 0 else null
	_check("vehicle_spawned", car != null)
	if car == null:
		_finish()
		return
	_check("vehicle_resting", absf(car.global_position.y + 0.15) < 0.06, "car=%s" % car.global_position)
	p.teleport_to(car.get_driver_door_position() + car.global_basis.x * 0.8)
	await _wait(0.4)
	await _shot("03_car_side")
	await _tap("interact")
	await _wait(1.2)
	_check("enter_vehicle", p.is_driving() and car.driver == p)

	# Accelerate.
	var car_start := car.global_position
	await _hold("vehicle_throttle", 4.0)
	var kmh := car.get_speed_kmh()
	_check("accelerate", kmh > 30.0, "speed=%.1f km/h gear=%d rpm=%d" % [kmh, car.gear, car.rpm])
	await _shot("04_driving")
	_check("camera_follows_car", main.camera_rig.target == car)

	# Brake to a stop.
	await _hold("vehicle_brake", 2.5)
	_check("brake", car.get_speed_kmh() < 8.0, "speed=%.1f" % car.get_speed_kmh())
	# Steering while moving.
	var yaw0 := car.global_rotation.y
	Input.action_press("vehicle_throttle")
	await _hold("vehicle_steer_left", 1.5)
	Input.action_release("vehicle_throttle")
	var dyaw := angle_difference(yaw0, car.global_rotation.y)
	_check("steer_left_turns_left", dyaw > 0.15, "dyaw=%.2f" % dyaw)
	await _hold("vehicle_brake", 2.0)
	# Reverse.
	var before_rev := car.global_position
	await _hold("vehicle_brake", 2.0)
	var back := (car.global_position - before_rev).dot(car.global_basis.z)
	_check("reverse", back < -1.0 and car.gear == -1, "moved=%.2f" % back)
	_check("vehicle_moved_total", car_start.distance_to(car.global_position) > 15.0)
	await _wait(1.0)

	# Exit.
	await _tap("interact")
	await _wait(1.0)
	_check("exit_vehicle", not p.is_driving() and p.is_on_floor(), "player=%s" % p.global_position)
	_check("camera_back_on_player", main.camera_rig.target == p)

	# Map bounds fail-safe: push the player outside the world.
	var b := WorldManager.world_bounds
	p.global_position = Vector3(b.end.x + 20.0, 1.0, 0.0)
	await _wait(0.3)
	_check("bounds_failsafe", WorldManager.is_inside_world(p.global_position), "pos=%s" % p.global_position)
	await _wait(0.6)

	# Quick save / load.
	SaveSystem.save_game("smoke_test")
	var saved_pos := p.global_position
	p.teleport_to(saved_pos + Vector3(10, 0, 0))
	await _wait(0.3)
	SaveSystem.load_game("smoke_test")
	await _wait(0.3)
	_check("save_load_restores_position", p.global_position.distance_to(saved_pos) < 1.0,
		"saved=%s now=%s" % [saved_pos, p.global_position])

	# Boundary wall physically blocks walking off the map edge (east arm).
	p.teleport_to(Vector3(b.end.x - 4.0, 0.0, -78.0))
	p.model.rotation.y = PI / 2.0
	main.camera_rig.yaw = PI / 2.0 + PI
	await _wait(0.5)
	await _hold("move_forward", 3.0)
	_check("boundary_wall_blocks", p.global_position.x < b.end.x + 0.5, "x=%.2f bound=%.1f" % [p.global_position.x, b.end.x])
	await _shot("05_boundary")
	_finish()


func _finish() -> void:
	print("SMOKE SUMMARY %d checks, %d failed" % [results.size(), failures])
	get_tree().quit(1 if failures > 0 else 0)
