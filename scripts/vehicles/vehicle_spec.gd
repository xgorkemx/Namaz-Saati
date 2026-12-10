class_name VehicleSpec
extends Resource
## Data definition for a drivable car. New vehicles are added by creating a
## .tres with a different model and numbers — no code changes.

@export var id := "sedan"
@export var display_name := "Sedan"
@export_file("*.fbx", "*.gltf", "*.glb") var model_path := ""
## Node-name suffixes of the wheel meshes inside the model.
@export var front_left_wheel := "_FrontLeftWheel"
@export var front_right_wheel := "_FrontRightWheel"
@export var rear_axle := "_BackWheels"
## Detailed models (tools/blender/cars): separate rear wheels. When both are
## set, `rear_axle` is ignored.
@export var rear_left_wheel := ""
@export var rear_right_wheel := ""
## Brake calipers named <prefix>FL/FR/RL/RR: they follow steering and
## suspension but do not spin with the wheel.
@export var caliper_prefix := ""
## Material set of the Blender car generator (Paint, Glass, LightLens,
## Headlight, TailLight, ...) instead of the low-poly pack's names.
@export var detailed_materials := false
## Paint override for the "Blue"/body material (alpha 0 keeps the original).
@export var paint := Color(0, 0, 0, 0)

@export_group("Cabin & lights")
## Driver seat (character anchor) in the car's local space.
@export var seat_offset := Vector3(0.38, 0.25, 0.05)
@export var driver_door_offset := Vector3(1.05, 0.5, 0.15)
## Headlight spot height and lateral spread (fraction of the model width).
@export var headlight_height := 0.62
@export var headlight_spread := 0.33
## Hood camera position (zero = the camera's default).
@export var hood_camera := Vector3.ZERO

@export_group("Body")
@export var mass := 1320.0
@export var center_of_mass := Vector3(0, 0.38, 0.05)
@export var body_size := Vector3(1.78, 0.62, 4.15)
@export var body_offset := Vector3(0, 0.55, 0.0)
@export var cabin_size := Vector3(1.55, 0.42, 2.1)
@export var cabin_offset := Vector3(0, 1.0, -0.25)

@export_group("Engine")
@export var max_engine_force := 8200.0 # N at the wheels in 1st gear peak
@export var max_speed_kmh := 182.0
@export var reverse_speed_kmh := 32.0
@export var gear_ratios: PackedFloat32Array = [3.4, 2.15, 1.5, 1.12, 0.88, 0.72]
@export var final_drive := 3.6
@export var idle_rpm := 850.0
@export var redline_rpm := 6600.0
@export var drive_rear := true
@export var drive_front := false

@export_group("Brakes & steering")
@export var brake_force := 46.0
@export var handbrake_force := 70.0
@export var max_steer_deg := 34.0
@export var high_speed_steer_deg := 8.0
@export var steer_speed := 3.2

@export_group("Wheels & suspension")
@export var wheel_radius := 0.262
@export var suspension_rest := 0.16
## Expected static compression; the wheel mounts are raised by this much so
## the body rests at its modelled ride height.
@export var static_sag := 0.1
@export var suspension_travel := 0.18
@export var suspension_stiffness := 42.0
@export var suspension_max_force := 9000.0
@export var damping_compression := 1.6
@export var damping_relaxation := 2.1
## Tyre grip (Godot caps the tyre impulse at grip × wheel load, so this is
## roughly the friction coefficient: ~1.0 street tyres on dry asphalt). Much
## higher values let a car corner at 2–3 g, past its rollover limit.
@export var friction_slip := 1.0
@export var rear_handbrake_slip := 0.45
@export var roll_influence := 0.12

@export_group("Damage")
@export var max_health := 100.0
@export var damage_per_ms := 2.2 # health lost per m/s of impact above threshold
@export var damage_threshold_ms := 4.0
