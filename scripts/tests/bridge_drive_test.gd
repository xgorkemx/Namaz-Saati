extends Node
## Bosphorus bridge drive test in the real main scene:
##   godot --path . -- --bridgetest --no-mouse-capture [--shots=DIR] [--reverse]
## Streams in Ortaköy / Beylerbeyi, checks the bridge was built by main.gd,
## samples the road surface across both deck ends (step check), then puts the
## player in a car on the approach and drives it across the whole bridge with
## simulated steering / throttle. Prints BRIDGE PASS/FAIL lines and quits with
## code 0 when every check passes.

const LANE := 7.0 # metres right of the axis (middle lane of the right carriageway)
const CRUISE_KMH := 70.0
const APPROACH := 45.0 # start this far before the deck end

var main: Node
var failures := 0
var shots_dir := ""
var reverse := false


func _ready() -> void:
	main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Software rendering runs at ~1 fps: let each rendered frame advance more
	# fixed physics steps (same 60 Hz step, only fewer frames drawn).
	Engine.max_physics_steps_per_frame = 30
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
		elif a == "--reverse":
			reverse = true
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	print("BRIDGE %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await get_tree().physics_frame
		await get_tree().process_frame
		await get_tree().process_frame


func _finish() -> void:
	for a in ["vehicle_throttle", "vehicle_brake", "vehicle_steer_left", "vehicle_steer_right"]:
		Input.action_release(a)
	print("BRIDGE SUMMARY %d failed" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _ray_y(x: float, z: float, from_y: float) -> float:
	var space: PhysicsDirectSpaceState3D = main.get_viewport().get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, -50.0, z))
	q.collision_mask = PhysicsLayers.WORLD
	var hit := space.intersect_ray(q)
	return hit.position.y if hit else NAN


func _run() -> void:
	await _wait(1.0)
	var p: Node3D = main.player
	var car: VehicleController = main.vehicles[0] if main.vehicles.size() > 0 else null
	if car == null:
		_check("vehicle_available", false)
		_finish()
		return
	# Stream the bridge regions in around a marker at the west end.
	var marker := Node3D.new()
	main.world_root.add_child(marker)
	marker.global_position = Vector3(4300, 60, -2200)
	WorldManager.set_tracked_target(marker)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 300000:
		if WorldManager.loaded_regions.has("istanbul_ortakoy") \
				and WorldManager.loaded_regions.has("istanbul_beylerbeyi") \
				and main.bosphorus_bridge != null:
			break
		await _wait(0.5)
	var br: BosphorusBridge = main.bosphorus_bridge
	_check("regions_streamed", WorldManager.loaded_regions.has("istanbul_ortakoy")
		and WorldManager.loaded_regions.has("istanbul_beylerbeyi"),
		"loaded=%s in %.0fs" % [WorldManager.loaded_regions.keys(), (Time.get_ticks_msec() - t0) / 1000.0])
	_check("bridge_built_by_main", br != null and br.is_inside_tree())
	if br == null:
		_finish()
		return
	await _wait(1.0)

	# Surface profile across both deck ends (land → deck), both lanes.
	var worst := 0.0
	var worst_at := ""
	for end_t in [0.0, br._len]:
		for s in [-LANE, LANE]:
			var prev := NAN
			var line := []
			for i in range(-12, 13):
				var tt: float = end_t + i * 2.5
				var q := br._axis3(tt, s)
				var y := _ray_y(q.x, q.z, br.deck_y(clampf(tt, 0.0, br._len)) + 25.0)
				line.append("%.1f" % y)
				if not is_nan(prev) and not is_nan(y) and absf(y - prev) > worst:
					worst = absf(y - prev)
					worst_at = "t=%.1f s=%.0f" % [tt, s]
				prev = y
			print("BRIDGE profile end_t=%.0f s=%.0f : %s" % [end_t, s, " ".join(line)])
	_check("no_step_at_deck_ends", worst < 0.45, "max jump between 2.5 m samples=%.2f m at %s" % [worst, worst_at])

	# Car on the approach, facing along the bridge.
	var dir3 := Vector3(br._dir.x, 0, br._dir.y)
	var start_t := -APPROACH
	var lane := LANE
	if reverse:
		dir3 = -dir3
		start_t = br._len + APPROACH
		lane = -LANE
	var sp := br._axis3(start_t, lane)
	var gy := _ray_y(sp.x, sp.z, br.deck_y(0.0) + 30.0)
	_check("approach_has_ground", not is_nan(gy), "ground=%.2f" % gy)
	if is_nan(gy):
		_finish()
		return
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	car.global_transform = Transform3D(Basis.looking_at(-dir3, Vector3.UP), Vector3(sp.x, gy + 0.6, sp.z))
	await _wait(1.5)
	p.teleport_to(car.get_driver_door_position() + car.global_basis.x * 0.8)
	await _wait(0.8)
	await _key(KEY_F)
	await _wait(1.2)
	_check("enter_vehicle", p.is_driving() and car.driver == p)
	marker.queue_free()

	# Drive across with a simple lane-keeping controller.
	var min_dy := INF
	var max_dy := -INF
	var max_lat := 0.0
	var top := 0.0
	var log_acc := 0.0
	var shot_done := false
	var sim := 0.0
	var crossed := false
	var end_t := br._len + 40.0 if not reverse else -40.0
	while sim < 240.0:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		sim += dt
		var pos := car.global_position
		var rel := Vector2(pos.x, pos.z) - br.axis_a
		var t := rel.dot(br._dir)
		var s := rel.dot(br._side)
		var fwd := Vector3(car.global_basis.z.x, 0, car.global_basis.z.z).normalized()
		var want := (dir3 + Vector3(br._side.x, 0, br._side.y) * clampf((lane - s) * 0.06, -0.5, 0.5)).normalized()
		var err := fwd.signed_angle_to(want, Vector3.UP)
		var steer := clampf(err * 2.5, -1.0, 1.0)
		if steer > 0.02:
			Input.action_press("vehicle_steer_left", steer)
		else:
			Input.action_release("vehicle_steer_left")
		if steer < -0.02:
			Input.action_press("vehicle_steer_right", -steer)
		else:
			Input.action_release("vehicle_steer_right")
		if car.get_speed_kmh() < CRUISE_KMH:
			Input.action_press("vehicle_throttle")
		else:
			Input.action_release("vehicle_throttle")
		top = maxf(top, car.get_speed_kmh())
		if t > 5.0 and t < br._len - 5.0:
			var dy := pos.y - br.deck_y(t)
			min_dy = minf(min_dy, dy)
			max_dy = maxf(max_dy, dy)
			max_lat = maxf(max_lat, absf(s - lane))
		log_acc += dt
		if log_acc >= 2.0:
			log_acc = 0.0
			var dyp := pos.y - br.deck_y(clampf(t, 0.0, br._len))
			print("BRIDGE drive sim=%.0fs t=%.0f/%.0f s=%.1f y=%.1f dy=%.2f kmh=%.0f" % [sim, t, br._len, s, pos.y, dyp, car.get_speed_kmh()])
		if not shot_done and shots_dir != "" and absf(t - br._len * 0.5) < 15.0:
			shot_done = true
			await get_tree().process_frame
			main.get_viewport().get_texture().get_image().save_png(shots_dir.path_join("bridge_drive_mid.png"))
		if (not reverse and t > end_t) or (reverse and t < end_t):
			crossed = true
			break
		if pos.y < -5.0:
			break
	Input.action_release("vehicle_throttle")
	Input.action_release("vehicle_steer_left")
	Input.action_release("vehicle_steer_right")
	_check("crossed_bridge", crossed, "sim=%.0fs top=%.0f km/h" % [sim, top])
	_check("stayed_on_deck", min_dy > -0.5 and max_dy < 2.0, "car_y - deck_y in [%.2f, %.2f]" % [min_dy, max_dy])
	_check("kept_lane", max_lat < 4.0, "max lane error=%.1f m" % max_lat)
	Input.action_press("vehicle_brake")
	await _wait(2.0)
	Input.action_release("vehicle_brake")
	_finish()
