extends Node3D
## Vehicle handling bench: flat ground, scripted throttle → brake → reverse.
## Prints ride height, 0-100 km/h time, top speed reached, braking distance.
##   godot --headless --path . res://scenes/tests/vehicle_handling_test.tscn [-- --vehicle=res://data/vehicles/x.tres]

var car: VehicleController
var t := 0.0
var phase := 0
var log_t := 0.0
var t100 := -1.0
var brake_start := Vector3.ZERO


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
	add_child(car)
	print("HANDLING vehicle=%s" % car.spec.id)
	car.global_position = Vector3(0, 0.3, 0)
	var dummy := Node3D.new()
	add_child(dummy)
	car.set_driver(dummy)


func _physics_process(delta: float) -> void:
	t += delta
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
