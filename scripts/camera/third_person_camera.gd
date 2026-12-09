class_name ThirdPersonCamera
extends Node3D
## Orbit camera for characters and vehicles.
##
## Rig: self (follows target, yaw) → Pitch (Node3D) → SpringArm3D → Camera3D.
## * Mouse / right stick orbit with pitch limits and smoothing.
## * Over-the-shoulder offset on foot, centred and further back in vehicles.
## * Spring-arm collision against WORLD so walls never block the view.
## * Wheel zoom, look-back (V), speed-based FOV.
## * In vehicles the camera re-centres behind the car after a short idle.

@export var target: Node3D
@export var foot_distance := 3.4
@export var foot_height := 1.55
@export var foot_shoulder := 0.45
@export var vehicle_distance := 6.8
@export var vehicle_height := 1.9
@export var min_pitch := -70.0
@export var max_pitch := 50.0
@export var follow_sharpness := 18.0
@export var base_fov := 70.0
@export var sprint_fov_boost := 8.0
@export var vehicle_fov_boost := 14.0
@export var auto_center_delay := 1.4

@onready var pitch_pivot: Node3D = $Pitch
@onready var spring: SpringArm3D = $Pitch/SpringArm3D
@onready var camera: Camera3D = $Pitch/SpringArm3D/Camera3D

var yaw := 0.0
var pitch := -12.0
var zoom := 1.0
var vehicle_mode := false
var _idle_t := 0.0
var _distance := 3.4
var _height := 1.55
var _shoulder := 0.45
var _prev_target_pos := Vector3.ZERO


func _ready() -> void:
	top_level = true
	spring.collision_mask = PhysicsLayers.WORLD
	spring.margin = 0.2
	var sphere := SphereShape3D.new()
	sphere.radius = 0.22
	spring.shape = sphere
	camera.fov = base_fov
	camera.near = 0.05
	camera.far = 3000.0
	camera.current = true
	if target:
		set_target(target, false)


func set_target(new_target: Node3D, is_vehicle: bool) -> void:
	target = new_target
	vehicle_mode = is_vehicle
	spring.clear_excluded_objects()
	if target is CollisionObject3D:
		spring.add_excluded_object((target as CollisionObject3D).get_rid())
	for p in get_tree().get_nodes_in_group("player"):
		spring.add_excluded_object((p as CollisionObject3D).get_rid())
	_prev_target_pos = target.global_position
	global_position = _focus_point()
	if is_vehicle:
		yaw = target.global_rotation.y + PI
	_idle_t = 0.0


func get_yaw() -> float:
	return yaw


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s := GameSettings.mouse_sensitivity
		yaw -= event.relative.x * s
		pitch = clampf(pitch - rad_to_deg(event.relative.y * s), min_pitch, max_pitch)
		_idle_t = 0.0
	elif event.is_action_pressed("camera_zoom_in"):
		zoom = clampf(zoom - 0.1, 0.6, 1.8)
	elif event.is_action_pressed("camera_zoom_out"):
		zoom = clampf(zoom + 0.1, 0.6, 1.8)


func _process(delta: float) -> void:
	if not is_instance_valid(target):
		return
	var stick := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	if stick.length() > 0.05:
		yaw -= stick.x * 3.0 * delta
		pitch = clampf(pitch - stick.y * 120.0 * delta, min_pitch, max_pitch)
		_idle_t = 0.0
	else:
		_idle_t += delta

	var target_pos := target.global_position
	var target_vel := (target_pos - _prev_target_pos) / maxf(delta, 1e-4)
	_prev_target_pos = target_pos
	var speed := Vector2(target_vel.x, target_vel.z).length()

	if vehicle_mode:
		_auto_center(delta, speed)

	var k := 1.0 - exp(-6.0 * delta)
	_distance = lerpf(_distance, (vehicle_distance if vehicle_mode else foot_distance) * zoom, k)
	_height = lerpf(_height, vehicle_height if vehicle_mode else foot_height, k)
	_shoulder = lerpf(_shoulder, 0.0 if vehicle_mode else foot_shoulder, k)

	global_position = global_position.lerp(_focus_point(), 1.0 - exp(-follow_sharpness * delta))
	var look_back := Input.is_action_pressed("camera_look_back")
	rotation = Vector3(0, yaw + (PI if look_back else 0.0), 0)
	pitch_pivot.rotation = Vector3(deg_to_rad(pitch), 0, 0)
	spring.spring_length = _distance
	spring.position = Vector3(_shoulder, 0, 0)

	var fov_target := base_fov
	if vehicle_mode:
		fov_target += vehicle_fov_boost * clampf((speed - 8.0) / 30.0, 0.0, 1.0)
	elif speed > 5.5:
		fov_target += sprint_fov_boost * clampf((speed - 5.5) / 1.5, 0.0, 1.0)
	camera.fov = lerpf(camera.fov, fov_target, 1.0 - exp(-3.0 * delta))


func _focus_point() -> Vector3:
	return target.global_position + Vector3.UP * _height


## Swing behind the car when the player isn't steering the camera.
func _auto_center(delta: float, speed: float) -> void:
	if _idle_t < auto_center_delay or speed < 2.0:
		return
	var behind := target.global_rotation.y + PI
	var strength := clampf(speed / 15.0, 0.2, 1.0) * 2.5
	yaw = lerp_angle(yaw, behind, 1.0 - exp(-strength * delta))
	pitch = lerpf(pitch, -10.0, 1.0 - exp(-1.5 * delta))
