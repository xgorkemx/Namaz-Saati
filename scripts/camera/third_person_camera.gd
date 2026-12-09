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
## * Weapon aim (set by CombatController): close over-the-shoulder framing,
##   aim FOV, shoulder swap, recoil kick with natural recovery and a scope
##   mode that moves the camera to the character's eye.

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
@export_group("Vehicle views")
## C cycles: near chase (vehicle_distance/height), far chase, hood view.
@export var vehicle_far_distance := 10.5
@export var vehicle_far_height := 2.9
## Hood camera position in the car's local space (+Z = forward).
@export var hood_offset := Vector3(0.0, 1.32, 0.35)
@export_group("Aim")
@export var aim_distance := 1.75
@export var aim_height := 1.62
@export var aim_shoulder := 0.78
@export var crouch_drop := 0.45

@onready var pitch_pivot: Node3D = $Pitch
@onready var spring: SpringArm3D = $Pitch/SpringArm3D
@onready var camera: Camera3D = $Pitch/SpringArm3D/Camera3D

var yaw := 0.0
var pitch := -12.0
var zoom := 1.0
var vehicle_mode := false

signal vehicle_view_changed(view_name: String)
enum VehicleView { NEAR, FAR, HOOD }
const VEHICLE_VIEW_NAMES := ["Yakın takip", "Uzak takip", "Kaput"]
var vehicle_view := VehicleView.NEAR
var _hood_w := 0.0
var _idle_t := 0.0
var _distance := 3.4
var _height := 1.55
var _shoulder := 0.45
var _prev_target_pos := Vector3.ZERO

## 0..1, driven by the combat controller.
var aim_weight := 0.0
var aim_fov := 55.0
## Scope: camera at `scope_eye` with `scope_fov`, character hidden.
var scoped := false
var scope_fov := 14.0
var scope_eye := Vector3.ZERO
## Mouse sensitivity multiplier (weapon aim sensitivity).
var sensitivity_scale := 1.0
## +1 right shoulder, -1 left shoulder.
var shoulder_side := 1.0
var crouching := false
var _side := 1.0
var _crouch := 0.0
var _scope_w := 0.0
## Recoil the camera still has to recover (degrees, + = kicked up / right).
var _recoil_pitch := 0.0
var _recoil_yaw := 0.0
var _recoil_hold := 0.0
var _recoil_rate := 6.0
var _shake := 0.0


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
		var s := GameSettings.mouse_sensitivity * _aim_sensitivity()
		yaw -= event.relative.x * s
		var dp := -rad_to_deg(event.relative.y * s)
		pitch = clampf(pitch + dp, min_pitch, max_pitch)
		# Pulling down against the climb counts as recovered recoil.
		if dp < 0.0 and _recoil_pitch > 0.0:
			_recoil_pitch = maxf(_recoil_pitch + dp, 0.0)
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
		var ss := _aim_sensitivity()
		yaw -= stick.x * 3.0 * delta * ss
		pitch = clampf(pitch - stick.y * 120.0 * delta * ss, min_pitch, max_pitch)
		_idle_t = 0.0
	else:
		_idle_t += delta

	var target_pos := target.global_position
	var target_vel := (target_pos - _prev_target_pos) / maxf(delta, 1e-4)
	_prev_target_pos = target_pos
	var speed := Vector2(target_vel.x, target_vel.z).length()

	var hood_on := vehicle_mode and vehicle_view == VehicleView.HOOD
	_hood_w = lerpf(_hood_w, 1.0 if hood_on else 0.0, 1.0 - exp(-12.0 * delta))
	if vehicle_mode:
		_auto_center(delta, speed)

	_recover_recoil(delta)
	var aim := 0.0 if vehicle_mode else aim_weight
	_side = lerpf(_side, shoulder_side, 1.0 - exp(-10.0 * delta))
	_crouch = lerpf(_crouch, 1.0 if crouching and not vehicle_mode else 0.0, 1.0 - exp(-8.0 * delta))
	_scope_w = lerpf(_scope_w, 1.0 if scoped and not vehicle_mode else 0.0, 1.0 - exp(-18.0 * delta))
	var k := 1.0 - exp(-6.0 * delta)
	var ka := 1.0 - exp(-14.0 * delta)
	var foot_d := lerpf(foot_distance * zoom, aim_distance, aim)
	var foot_h := lerpf(foot_height, aim_height, aim) - crouch_drop * _crouch
	var foot_s := lerpf(foot_shoulder, aim_shoulder, aim) * _side
	var veh_d: float = [vehicle_distance * zoom, vehicle_far_distance * zoom, 0.0][vehicle_view]
	var hood_off := _hood_offset()
	var veh_h: float = [vehicle_height, vehicle_far_height, hood_off.y][vehicle_view]
	_distance = lerpf(_distance, veh_d if vehicle_mode else foot_d, ka if (aim > 0.01 or hood_on) else k)
	_height = lerpf(_height, veh_h if vehicle_mode else foot_h, ka if (aim > 0.01 or hood_on) else k)
	_shoulder = lerpf(_shoulder, 0.0 if vehicle_mode else foot_s, ka if aim > 0.01 else k)

	# The hood view is rigidly attached to the car (no follow lag).
	global_position = global_position.lerp(_focus_point(), lerpf(1.0 - exp(-follow_sharpness * delta), 1.0, _hood_w))
	var look_back := Input.is_action_pressed("camera_look_back")
	rotation = Vector3(0, yaw + (PI if look_back else 0.0), 0)
	pitch_pivot.rotation = Vector3(deg_to_rad(pitch), 0, 0)
	spring.spring_length = _distance * (1.0 - _scope_w)
	spring.position = Vector3(_shoulder * (1.0 - _scope_w), 0, 0)
	if _scope_w > 0.01:
		# Scope: slide the rig pivot to the eye so the view is from the optic.
		global_position = global_position.lerp(scope_eye, _scope_w)
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 3.0, 0.0)
		camera.h_offset = randf_range(-1, 1) * _shake * 0.02
		camera.v_offset = randf_range(-1, 1) * _shake * 0.02
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	var fov_target := base_fov
	if vehicle_mode:
		fov_target += vehicle_fov_boost * clampf((speed - 8.0) / 30.0, 0.0, 1.0)
	elif speed > 5.5:
		fov_target += sprint_fov_boost * clampf((speed - 5.5) / 1.5, 0.0, 1.0)
	if not vehicle_mode:
		fov_target = lerpf(fov_target, aim_fov, aim_weight)
		fov_target = lerpf(fov_target, scope_fov, _scope_w)
	var fov_k := 12.0 if (aim_weight > 0.01 or _scope_w > 0.01) else 3.0
	camera.fov = lerpf(camera.fov, fov_target, 1.0 - exp(-fov_k * delta))


func _aim_sensitivity() -> float:
	if vehicle_mode:
		return 1.0
	# Slower when zoomed so the crosshair moves the same on screen.
	var zoom_scale := lerpf(1.0, camera.fov / base_fov, maxf(aim_weight, _scope_w))
	return lerpf(1.0, sensitivity_scale, aim_weight) * zoom_scale


## Weapon recoil: the view climbs immediately, then recovers on its own
## after a short hold (unless the player already pulled down).
func add_recoil(pitch_deg: float, yaw_deg: float, recovery_rate: float, shake := 0.0) -> void:
	pitch = clampf(pitch + pitch_deg, min_pitch, max_pitch)
	yaw -= deg_to_rad(yaw_deg)
	_recoil_pitch += pitch_deg
	_recoil_yaw += yaw_deg
	_recoil_hold = 0.09
	_recoil_rate = recovery_rate
	_shake = maxf(_shake, shake)


func _recover_recoil(delta: float) -> void:
	if _recoil_hold > 0.0:
		_recoil_hold -= delta
		return
	if _recoil_pitch > 0.0:
		var r := minf(_recoil_pitch, (_recoil_rate + _recoil_pitch * 3.0) * delta)
		_recoil_pitch -= r
		pitch = clampf(pitch - r, min_pitch, max_pitch)
	if absf(_recoil_yaw) > 0.0:
		var ry := minf(absf(_recoil_yaw), (_recoil_rate * 0.6 + absf(_recoil_yaw) * 3.0) * delta) * signf(_recoil_yaw)
		_recoil_yaw -= ry
		yaw += deg_to_rad(ry)


## Centre-screen ray in world space: [origin, direction].
func aim_ray() -> Array:
	var vp := camera.get_viewport()
	var c := vp.get_visible_rect().size * 0.5
	return [camera.project_ray_origin(c), camera.project_ray_normal(c)]


func swap_shoulder() -> void:
	shoulder_side = -shoulder_side


func _focus_point() -> Vector3:
	var p := target.global_position + Vector3.UP * _height
	if _hood_w > 0.001 and vehicle_mode:
		var off := _hood_offset()
		var hood := target.global_transform * Vector3(off.x, _height, off.z)
		p = p.lerp(hood, _hood_w)
	return p


## Per-car hood camera (VehicleSpec.hood_camera) or the default offset.
func _hood_offset() -> Vector3:
	if target != null and "spec" in target:
		var sp: Variant = target.get("spec")
		if sp != null and "hood_camera" in sp and (sp.hood_camera as Vector3) != Vector3.ZERO:
			return sp.hood_camera
	return hood_offset


## C in a vehicle: near chase -> far chase -> hood view -> near chase.
func cycle_vehicle_view() -> void:
	vehicle_view = ((vehicle_view + 1) % VEHICLE_VIEW_NAMES.size()) as VehicleView
	if vehicle_view == VehicleView.HOOD and is_instance_valid(target):
		yaw = target.global_rotation.y + PI
		pitch = -4.0
	vehicle_view_changed.emit(VEHICLE_VIEW_NAMES[vehicle_view])


## Swing behind the car when the player isn't steering the camera.
func _auto_center(delta: float, speed: float) -> void:
	if vehicle_view == VehicleView.HOOD:
		# Hood view looks down the road; mouse look springs back quickly.
		if _idle_t > 0.35:
			yaw = lerp_angle(yaw, target.global_rotation.y + PI, 1.0 - exp(-10.0 * delta))
			pitch = lerpf(pitch, -4.0, 1.0 - exp(-6.0 * delta))
		return
	if _idle_t < auto_center_delay or speed < 2.0:
		return
	var behind := target.global_rotation.y + PI
	var strength := clampf(speed / 15.0, 0.2, 1.0) * 2.5
	yaw = lerp_angle(yaw, behind, 1.0 - exp(-strength * delta))
	pitch = lerpf(pitch, -10.0, 1.0 - exp(-1.5 * delta))
