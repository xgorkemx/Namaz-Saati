extends Node3D
## Vehicle handling bench: flat ground, scripted throttle → brake → reverse.
## Prints ride height, 0-100 km/h time, top speed reached, braking distance.
##   godot --headless --path . res://scenes/tests/vehicle_handling_test.tscn [-- --vehicle=res://data/vehicles/x.tres]
## With --turn: steady-state cornering. For each speed the car is brought up to
## speed in a straight line, then steered fully left (and right) for 4 s while
## holding the speed. Prints the peak body roll, lateral acceleration and
## whether the car rolled over; quits with code 1 if any run rolled over.

var car: VehicleController
var t := 0.0
var phase := 0
var log_t := 0.0
var t100 := -1.0
var brake_start := Vector3.ZERO
var turn_mode := false
const TURN_SPEEDS := [20.0, 35.0, 50.0, 70.0, 90.0, 110.0]
var turn_runs: Array = [] # [speed, dir]
var turn_i := 0
var max_roll := 0.0
var max_lat := 0.0
var flips := 0


func _ready() -> void:
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(4000, 1, 4000)
	cs.shape = b
	cs.position.y = -0.5
	ground.add_child(cs)
	add_child(ground)
	car = load("res://scenes/vehicles/vehicle.tscn").instantiate()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--vehicle="):
			car.spec = load(arg.trim_prefix("--vehicle="))
	# --set=property:value overrides a spec number (tuning experiments).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--set="):
			if car.spec == null:
				car.spec = load("res://data/vehicles/sedan.tres")
			car.spec = car.spec.duplicate()
			var kv := arg.trim_prefix("--set=").split(":")
			car.spec.set(kv[0], float(kv[1]))
			print("HANDLING override %s=%s" % [kv[0], kv[1]])
	add_child(car)
	print("HANDLING vehicle=%s" % car.spec.id)
	car.global_position = Vector3(0, 0.3, 0)
	var dummy := Node3D.new()
	add_child(dummy)
	car.set_driver(dummy)
	turn_mode = "--turn" in OS.get_cmdline_user_args()
	if turn_mode:
		for sp in TURN_SPEEDS:
			for d in [1.0, -1.0]:
				turn_runs.append([sp, d])


func _release_all() -> void:
	for a in ["vehicle_throttle", "vehicle_brake", "vehicle_steer_left", "vehicle_steer_right"]:
		Input.action_release(a)


func _turn_step(delta: float) -> void:
	var run: Array = turn_runs[turn_i]
	var target: float = run[0]
	var kmh := car.get_speed_kmh()
	match phase:
		0: # reset and settle
			if t < 0.1:
				_release_all()
				car.global_transform = Transform3D(Basis.IDENTITY, Vector3(turn_i * 150.0 - 1500.0, 0.5, -1500.0))
				car.linear_velocity = Vector3.ZERO
				car.angular_velocity = Vector3.ZERO
				car.repair()
			if t > 1.5:
				phase = 1
				t = 0
		1: # accelerate straight
			if kmh < target:
				Input.action_press("vehicle_throttle")
			else:
				Input.action_release("vehicle_throttle")
				phase = 2
				t = 0
				max_roll = 0.0
				max_lat = 0.0
			if t > 30.0:
				print("TURN %s %.0f km/h: could not reach speed (%.0f)" % [car.spec.id, target, kmh])
				phase = 2
				t = 0
		2: # full lock, hold speed
			Input.action_press("vehicle_steer_left" if run[1] > 0 else "vehicle_steer_right")
			if kmh < target - 2.0:
				Input.action_press("vehicle_throttle")
			else:
				Input.action_release("vehicle_throttle")
			var up := car.global_basis.y
			var roll := rad_to_deg(acos(clampf(up.dot(Vector3.UP), -1.0, 1.0)))
			max_roll = maxf(max_roll, roll)
			var lat := absf((car.linear_velocity - car._prev_velocity).dot(car.global_basis.x)) / delta
			if t > 0.3:
				max_lat = maxf(max_lat, lat)
			if roll > 70.0 or t > 4.0:
				var flipped := roll > 70.0
				if flipped:
					flips += 1
				print("TURN %s %3.0f km/h %s: %s peak roll %.1f° lateral %.1f m/s² speed now %.0f" % [
					car.spec.id, target, "left " if run[1] > 0 else "right", "ROLLED OVER" if flipped else "ok", max_roll, max_lat, kmh])
				_release_all()
				turn_i += 1
				phase = 0
				t = 0
				if turn_i >= turn_runs.size():
					print("TURN SUMMARY %s rollovers=%d" % [car.spec.id, flips])
					get_tree().quit(1 if flips > 0 else 0)


func _physics_process(delta: float) -> void:
	t += delta
	if turn_mode:
		_turn_step(delta)
		return
	match phase:
		0:
			if t > 1.5:
				print("HANDLING ride_height_y=%.3f (target 0.0)" % car.global_position.y)
				Input.action_press("vehicle_throttle")
				phase = 1
				t = 0
		1:
			log_t += delta
			if log_t >= 1.0:
				log_t = 0
				print("HANDLING  accel t=%.0f speed=%.1f gear=%d rpm=%d eng=%.0f skid=%.2f" % [t, car.get_speed_kmh(), car.gear, car.rpm, car.engine_force, car._skid])
			if t100 < 0 and car.get_speed_kmh() >= 100.0:
				t100 = t
			if t > 12.0:
				print("HANDLING 0-100=%.2fs speed_after_12s=%.1f km/h gear=%d" % [t100, car.get_speed_kmh(), car.gear])
				Input.action_release("vehicle_throttle")
				Input.action_press("vehicle_brake")
				brake_start = car.global_position
				phase = 2
				t = 0
		2:
			log_t += delta
			if log_t > 0.5:
				log_t = 0
				print("HANDLING  brake t=%.1f speed=%.1f" % [t, car.get_speed_kmh()])
			if car.get_speed_kmh() < 1.0 and phase == 2:
				print("HANDLING stop_time=%.2fs distance=%.1fm" % [t, brake_start.distance_to(car.global_position)])
				phase = 3
				t = 0
		3:
			if t > 3.0:
				print("HANDLING reverse_speed=%.1f km/h gear=%d" % [car.get_speed_kmh(), car.gear])
				Input.action_release("vehicle_brake")
				get_tree().quit()
