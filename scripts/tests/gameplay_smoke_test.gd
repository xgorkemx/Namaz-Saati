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


## Presses and releases a physical keyboard key, so the Input Map itself is
## exercised (not just the action).
func _key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		# Buffered input is flushed once per process frame: at low frame rates
		# several physics steps can pass before the event is delivered.
		await get_tree().physics_frame
		await get_tree().process_frame
		await get_tree().process_frame


func _keys_of(action: String) -> Array[Key]:
	var out: Array[Key] = []
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			out.append((ev as InputEventKey).physical_keycode)
	return out


## Two actions in the same context (on foot / vehicle) sharing a key is a
## conflict; the same key in different contexts is intended (C crouch on foot,
## C camera in the car). UI keys (F-keys, Esc, Tab) must be unique everywhere.
func _key_conflicts() -> Array[String]:
	var by_key := {}
	for action in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue
		for code in _keys_of(action):
			if not by_key.has(code):
				by_key[code] = []
			by_key[code].append(String(action))
	var global_actions := ["pause", "toggle_help", "toggle_debug", "quick_save", "quick_load",
		"quality_cycle", "time_advance", "time_cycle_toggle", "weather_cycle", "ezan_play", "camera_look_back", "weapon_wheel"]
	var out: Array[String] = []
	for code: Key in by_key:
		var acts: Array = by_key[code]
		if acts.size() < 2:
			continue
		var veh := acts.filter(func(a: String) -> bool: return a.begins_with("vehicle_"))
		var foot := acts.filter(func(a: String) -> bool: return not a.begins_with("vehicle_") and not a in global_actions)
		var glob := acts.filter(func(a: String) -> bool: return a in global_actions)
		if veh.size() > 1 or foot.size() > 1 or not glob.is_empty():
			out.append("%s: %s" % [OS.get_keycode_string(code), acts])
	return out


func _shot(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	img.save_png("%s/%s.png" % [shots_dir, name])
	print("SMOKE shot ", name)


## Test positions. Regions can supply "test_anchors" in their data package
## (the OpenStreetMap converter does); the defaults are the Port Solano
## downtown spots these checks were written for.
func _anchor(name: String) -> Dictionary:
	var region: RegionRoot = WorldManager.loaded_regions.get(WorldManager.start_region)
	var a: Dictionary = region.data.get("test_anchors", {}).get(name, {}) if region else {}
	if not a.is_empty():
		return a
	match name:
		"kerb":
			return {"position": [-3.0, 0.0, 40.0], "yaw_degrees": -90.0, "kerb_line": [-6.0, 40.0]}
		"sprint":
			return {"position": [-3.0, 0.0, 30.0], "yaw_degrees": 0.0}
		"boundary":
			var b := WorldManager.world_bounds
			return {"position": [b.end.x - 4.0, 0.0, -78.0], "yaw_degrees": 90.0, "axis": [1, 0], "edge": b.end.x}
	return {}


func _ground_at(pos: Vector3) -> float:
	var region: Node = WorldManager.loaded_regions.get(WorldManager.start_region)
	if region and region.has_method("height_at"):
		return region.height_at(pos.x, pos.z)
	return 0.0


func _face(p: PlayerController, yaw_degrees: float) -> void:
	p.model.rotation.y = deg_to_rad(yaw_degrees)
	main.camera_rig.yaw = p.model.rotation.y + PI


func _run() -> void:
	var p: PlayerController = main.player
	await _wait(1.5)
	_check("spawn_on_ground", p.is_on_floor(), "pos=%s" % p.global_position)
	await _shot("01_spawn")

	# Walk forward (camera-relative).
	var start := p.global_position
	await _hold("move_forward", 2.0)
	var walked := start.distance_to(p.global_position)
	# Walking is the default pace (no run key held): ~1.9 m/s, clearly below a jog.
	_check("walk_forward", walked > 2.2 and walked < 5.5, "distance=%.2f" % walked)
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
	var kerb := _anchor("kerb")
	var kp: Array = kerb["position"]
	p.teleport_to(Vector3(kp[0], kp[1], kp[2]))
	_face(p, kerb["yaw_degrees"])
	await _wait(0.6)
	# On sloped (DEM) terrain compare heights above the ground, not absolute y.
	var road_y := p.global_position.y - _ground_at(p.global_position)
	await _hold("move_forward", 1.6)
	var kdir := Vector3(sin(deg_to_rad(kerb["yaw_degrees"])), 0, cos(deg_to_rad(kerb["yaw_degrees"])))
	var kl: Array = kerb["kerb_line"]
	var past := (p.global_position - Vector3(kl[0], 0, kl[1])).dot(kdir)
	_check("kerb_step_up", p.global_position.y - _ground_at(p.global_position) > road_y + 0.06 and past > 0.2,
		"road_y=%.2f now=%s past_kerb=%.2f" % [road_y, p.global_position, past])

	# Sprint along the avenue (open road, no props in the way).
	var sprint := _anchor("sprint")
	var sp: Array = sprint["position"]
	p.teleport_to(Vector3(sp[0], sp[1], sp[2]))
	_face(p, sprint["yaw_degrees"])
	await _wait(0.6)
	start = p.global_position
	Input.action_press("sprint")
	await _hold("move_forward", 1.5)
	Input.action_release("sprint")
	var sprinted := start.distance_to(p.global_position)
	_check("sprint", sprinted > 8.0, "distance=%.2f in 1.5s" % sprinted)
	await _wait(0.4)

	# Punch. The AnimationTree applies the request on its next idle step; at
	# very low frame rates (software rendering of the big OSM map) the 0.4 s
	# one-shot can start and finish inside one frame, so a fired request
	# (punch counter) counts as well as an active one-shot.
	var punches0: int = p.animator._punch_index
	await _tap("attack")
	var seen := p.animator.is_attacking()
	for k in 2:
		await get_tree().process_frame
		seen = seen or p.animator.is_attacking()
	_check("punch_animation", seen or p.animator._punch_index > punches0, "on_floor=%s pos=%s armed=%s" % [p.is_on_floor(), p.global_position,
		p.combat != null and p.combat.is_armed()])
	await _wait(0.6)

	# Enter the car.
	var car: VehicleController = main.vehicles[0] if main.vehicles.size() > 0 else null
	_check("vehicle_spawned", car != null)
	if car == null:
		_finish()
		return
	# Settled on its wheels at road level (Port Solano roads sit at -0.15, the
	# OpenStreetMap carriageway at 0): not sinking, floating or still falling.
	# Terrain regions (İstanbul DEM): measure against the ground under the car.
	var ground := _ground_at(car.global_position)
	var dy := car.global_position.y - ground
	_check("vehicle_resting", dy > -0.3 and dy < 0.12
		and absf(car.linear_velocity.y) < 0.1, "car=%s ground=%.2f" % [car.global_position, ground])
	p.teleport_to(car.get_driver_door_position() + car.global_basis.x * 0.8)
	await _wait(0.4)
	await _shot("03_car_side")
	# Part 3 control map: F enters / exits, never E; no same-context clashes.
	_check("input_f_enters_exits", _keys_of("vehicle_enter_exit") == [KEY_F] and not InputMap.has_action("interact"),
		"keys=%s" % [_keys_of("vehicle_enter_exit")])
	var e_actions: Array[String] = []
	for a in InputMap.get_actions():
		# "ui_" actions are only read while the pause menu is open.
		if KEY_E in _keys_of(a) and not String(a).begins_with("ui_"):
			e_actions.append(String(a))
	_check("input_e_only_headlights", e_actions == ["vehicle_headlights"], "E -> %s" % [e_actions])
	_check("input_vehicle_keys", _keys_of("vehicle_camera") == [KEY_C] and _keys_of("vehicle_engine") == [KEY_R]
		and KEY_SPACE in _keys_of("vehicle_handbrake") and KEY_W in _keys_of("vehicle_throttle")
		and KEY_S in _keys_of("vehicle_brake") and KEY_A in _keys_of("vehicle_steer_left")
		and KEY_D in _keys_of("vehicle_steer_right"))
	var conflicts := _key_conflicts()
	_check("input_no_key_conflicts", conflicts.is_empty(), "%s" % [conflicts])
	_check("hint_enter_text", p._hint == "F — Araca Bin" and main.hud._hint.text == "F — Araca Bin",
		"hint=%s hud=%s" % [p._hint, main.hud._hint.text])
	await _key(KEY_E)
	await _wait(0.6)
	_check("e_does_not_enter", not p.is_driving())
	await _key(KEY_F)
	await _wait(1.2)
	_check("enter_vehicle", p.is_driving() and car.driver == p)
	_check("hint_exit_text", main.hud._hint.text == "F — Araçtan İn", "hint=%s" % main.hud._hint.text)
	_check("engine_auto_start", car.engine_on)

	# In-vehicle controls: C camera views, E headlights, R engine.
	var cam: ThirdPersonCamera = main.camera_rig
	await _key(KEY_C)
	var far_ok := cam.vehicle_view == ThirdPersonCamera.VehicleView.FAR
	await _key(KEY_C)
	var hood_ok := cam.vehicle_view == ThirdPersonCamera.VehicleView.HOOD
	await _wait(0.6)
	var hood_local := car.global_transform.affine_inverse() * cam.camera.global_position
	await _shot("03b_hood_camera")
	await _key(KEY_C)
	await _wait(0.5)
	_check("c_cycles_vehicle_camera", far_ok and hood_ok and cam.vehicle_view == ThirdPersonCamera.VehicleView.NEAR
		and not p.crouching and hood_local.z > 0.0 and absf(hood_local.y - cam.hood_offset.y) < 0.15,
		"hood_cam_local=%s" % hood_local)
	var lights0 := car.headlights_on
	await _key(KEY_E)
	var lights1 := car.headlights_on
	await _key(KEY_E)
	_check("e_toggles_headlights", lights1 != lights0 and car.headlights_on == lights0 and p.is_driving())
	await _key(KEY_R)
	_check("r_stops_engine", not car.engine_on and p.is_driving())
	await _hold("vehicle_throttle", 1.5)
	var off_kmh := car.get_speed_kmh()
	_check("no_drive_with_engine_off", off_kmh < 3.0 and car.rpm < 200.0, "speed=%.1f rpm=%d" % [off_kmh, car.rpm])
	await _key(KEY_R)
	_check("r_starts_engine", car.engine_on)
	await _wait(0.6)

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

	# Exit with F (E must not exit).
	await _key(KEY_E)
	await _wait(0.4)
	var still_in := p.is_driving()
	await _key(KEY_E) # restore the headlights state
	await _key(KEY_F)
	await _wait(1.0)
	_check("exit_vehicle", still_in and not p.is_driving() and p.is_on_floor(), "player=%s" % p.global_position)
	_check("camera_back_on_player", main.camera_rig.target == p)
	_check("engine_stops_on_exit", not car.engine_on)
	# On foot again: C crouches (not the car camera), F re-enters the same car.
	await _key(KEY_C)
	var crouched := p.crouching
	await _key(KEY_C)
	_check("c_crouches_on_foot", crouched and not p.crouching)
	await _wait(0.3)
	_check("hint_enter_again", p._hint == "F — Araca Bin", "hint=%s" % p._hint)
	await _key(KEY_F)
	await _wait(1.2)
	var reentered := p.is_driving()
	await _key(KEY_F)
	await _wait(1.0)
	_check("reenter_and_exit_again", reentered and not p.is_driving())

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

	# Boundary wall physically blocks walking off the map edge.
	var edge := _anchor("boundary")
	var ep: Array = edge["position"]
	var axis := Vector3(edge["axis"][0], 0, edge["axis"][1])
	p.teleport_to(Vector3(ep[0], ep[1], ep[2]))
	_face(p, edge["yaw_degrees"])
	await _wait(0.5)
	await _hold("move_forward", 3.0)
	var along := p.global_position.dot(axis)
	var limit: float = float(edge["edge"]) * (axis.x + axis.z)
	_check("boundary_wall_blocks", along < limit + 0.5, "pos=%s edge=%.1f" % [p.global_position, limit])
	await _shot("05_boundary")
	_finish()


func _finish() -> void:
	print("SMOKE SUMMARY %d checks, %d failed" % [results.size(), failures])
	get_tree().quit(1 if failures > 0 else 0)
