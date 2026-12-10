class_name PlayerController
extends CharacterBody3D
## Third-person on-foot controller.
##
## * Camera-relative movement with walk / jog / sprint / crouch speeds,
##   acceleration and turn smoothing.
## * Jump with coyote time and jump buffering; landing detection.
## * Step-up for kerbs and small ledges (kit kerbs are 15 cm).
## * Punch (alternating jab/cross) that pushes physics bodies it hits.
## * Enter / exit the nearest vehicle (group "vehicles").
## * Save/load through the "persist" group.

signal vehicle_entered(vehicle: Node3D)
signal vehicle_exited(vehicle: Node3D)
signal interaction_hint_changed(text: String)

const HINT_ENTER := "F — Araca Bin"
const HINT_EXIT := "F — Araçtan İn"

enum State { ON_FOOT, ENTERING_VEHICLE, DRIVING, EXITING_VEHICLE }

@export_group("Speeds (m/s)")
@export var walk_speed := 1.9
@export var jog_speed := 4.2
@export var sprint_speed := 6.8
@export var crouch_speed := 1.4
@export_group("Feel")
@export var ground_accel := 14.0
@export var ground_decel := 18.0
@export var air_control := 2.5
@export var turn_speed := 11.0
@export var jump_velocity := 4.9
@export var coyote_time := 0.12
@export var jump_buffer := 0.15
@export var step_height := 0.32
@export var punch_reach := 1.1
@export var punch_impulse := 5.0
@export var vehicle_interact_radius := 3.2
@export var aim_walk_speed := 2.1

@onready var model: Node3D = $Model
@onready var animator: CharacterAnimator = $CharacterAnimator
@onready var collision: CollisionShape3D = $CollisionShape3D

var state := State.ON_FOOT
var camera: Node3D # set by main; provides get_yaw()
## CombatController (set by it in setup); null = no weapon system.
var combat: Node
## Optional player health (bullets route through apply_damage).
var health: HealthComponent
var current_vehicle: Node3D
var crouching := false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _air_time := 0.0
var _jump_buffer_t := 0.0
var _was_on_floor := true
var _hint := ""
var _attack_cooldown := 0.0
var _stand_height := 1.8


func _ready() -> void:
	add_to_group("persist")
	add_to_group("player")
	collision_layer = PhysicsLayers.PLAYER
	collision_mask = PhysicsLayers.CHARACTER_MASK
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50.0)
	_stand_height = (collision.shape as CapsuleShape3D).height


func get_save_id() -> String:
	return "player"


func _physics_process(delta: float) -> void:
	match state:
		State.ON_FOOT:
			_on_foot(delta)
		State.DRIVING, State.ENTERING_VEHICLE, State.EXITING_VEHICLE:
			_follow_seat()


func _unhandled_input(event: InputEvent) -> void:
	if state == State.ON_FOOT:
		if event.is_action_pressed("jump"):
			_jump_buffer_t = jump_buffer
		elif event.is_action_pressed("crouch"):
			_set_crouch(not crouching)
		elif event.is_action_pressed("attack"):
			if combat == null or not combat.is_armed():
				_punch()
		elif event.is_action_pressed("vehicle_enter_exit"):
			var v := _nearest_vehicle()
			if v:
				enter_vehicle(v)
	elif state == State.DRIVING:
		if event.is_action_pressed("vehicle_enter_exit"):
			exit_vehicle()
		elif event.is_action_pressed("vehicle_camera") and camera and camera.has_method("cycle_vehicle_view"):
			camera.cycle_vehicle_view()


# --- On foot ----------------------------------------------------------------

func _on_foot(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var yaw: float = camera.get_yaw() if camera else rotation.y
	var wish := Vector3(input.x, 0, input.y).rotated(Vector3.UP, yaw)
	var strength := minf(wish.length(), 1.0)
	if strength > 0.0:
		wish = wish.normalized()

	var strafing: bool = combat != null and combat.wants_strafe()
	# Walking is the default; Shift runs, Alt jogs.
	var target_speed := walk_speed
	if crouching:
		target_speed = crouch_speed
	elif Input.is_action_pressed("sprint") and not (combat != null and combat.blocks_sprint()):
		target_speed = sprint_speed
	elif Input.is_action_pressed("jog"):
		target_speed = jog_speed
	if animator.is_attacking():
		target_speed = minf(target_speed, walk_speed)
	if combat != null and combat.is_armed():
		if combat.aim_weight > 0.5:
			target_speed = minf(target_speed, aim_walk_speed)
		elif strafing:
			target_speed = minf(target_speed, jog_speed * 0.85)
		target_speed *= combat.move_speed_scale()
	target_speed *= strength

	var on_floor := is_on_floor()
	var horizontal := Vector3(velocity.x, 0, velocity.z)
	var desired := wish * target_speed
	var accel := (ground_accel if desired.length() > horizontal.length() else ground_decel) if on_floor else air_control
	horizontal = horizontal.move_toward(desired, accel * delta * maxf(target_speed, 2.0))
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	# Gravity, coyote time and buffered jump.
	if on_floor:
		_air_time = 0.0
	else:
		_air_time += delta
		velocity.y -= _gravity * delta
	_jump_buffer_t -= delta
	if _jump_buffer_t > 0.0 and _air_time <= coyote_time and not crouching:
		velocity.y = jump_velocity
		_jump_buffer_t = 0.0
		_air_time = coyote_time + 0.01
		floor_snap_length = 0.0
		on_floor = false

	var loco_sign := 1.0
	if strafing:
		# Upper body faces the aim; legs turn toward the movement within
		# limits (the spine twist covers the rest) and walk backwards when
		# moving away from the aim.
		var aim_yaw := yaw + PI
		var face := aim_yaw
		if strength > 0.05:
			var rel := wrapf(atan2(wish.x, wish.z) - aim_yaw, -PI, PI)
			if absf(rel) <= deg_to_rad(105.0):
				face = aim_yaw + clampf(rel, -deg_to_rad(70.0), deg_to_rad(70.0))
			else:
				loco_sign = -1.0
				face = aim_yaw + clampf(rel - signf(rel) * PI, -deg_to_rad(55.0), deg_to_rad(55.0))
		model.rotation.y = lerp_angle(model.rotation.y, face, 1.0 - exp(-turn_speed * 1.4 * delta))
	elif strength > 0.05:
		var face_yaw := atan2(wish.x, wish.z)
		model.rotation.y = lerp_angle(model.rotation.y, face_yaw, 1.0 - exp(-turn_speed * delta))

	var pre_move_velocity := velocity
	move_and_slide()
	_try_step_up(pre_move_velocity, delta)

	if is_on_floor():
		floor_snap_length = 0.35
		if not _was_on_floor and _air_time > 0.25:
			animator.land()
	_was_on_floor = is_on_floor()

	if not is_on_floor() and _air_time > 0.18:
		animator.set_airborne()
	else:
		animator.set_locomotion(Vector2(velocity.x, velocity.z).length() * loco_sign, crouching)

	_attack_cooldown -= delta
	_update_hint()


## Kerbs and steps: when blocked by a wall while grounded, try the same
## horizontal motion from `step_height` higher and drop back down.
func _try_step_up(pre_velocity: Vector3, delta: float) -> void:
	if not (is_on_wall() and _was_on_floor):
		return
	var horizontal := Vector3(pre_velocity.x, 0, pre_velocity.z)
	if horizontal.length() < 0.3:
		return
	var motion := horizontal * delta
	if motion.length() < 0.08:
		motion = motion.normalized() * 0.08
	var start := global_transform
	var up := Vector3.UP * step_height
	if test_move(start, up):
		return
	var raised := start.translated(up)
	if test_move(raised, motion):
		return
	var advanced := raised.translated(motion)
	var col := KinematicCollision3D.new()
	if test_move(advanced, -up * 1.05, col):
		if col.get_normal().y < cos(floor_max_angle):
			return
		var drop := col.get_travel()
		global_position = advanced.origin + drop
		velocity.x = pre_velocity.x
		velocity.z = pre_velocity.z
		apply_floor_snap()


func _set_crouch(on: bool) -> void:
	if not on:
		# Only stand up when there is room above.
		if test_move(global_transform, Vector3.UP * 0.6):
			return
	crouching = on
	var capsule := collision.shape as CapsuleShape3D
	capsule.height = _stand_height * (0.65 if on else 1.0)
	collision.position.y = capsule.height * 0.5


func _punch() -> void:
	if _attack_cooldown > 0.0 or not is_on_floor():
		return
	_attack_cooldown = 0.42
	animator.punch()
	get_tree().create_timer(0.16).timeout.connect(_punch_hit)


func _punch_hit() -> void:
	var forward := model.global_basis.z.normalized()
	var origin := global_position + Vector3.UP * 1.3
	var q := PhysicsRayQueryParameters3D.create(origin, origin + forward * punch_reach,
		PhysicsLayers.VEHICLE | PhysicsLayers.NPC | PhysicsLayers.WORLD, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var body: Object = hit.collider
	if body is RigidBody3D:
		(body as RigidBody3D).apply_impulse(forward * punch_impulse, hit.position - (body as RigidBody3D).global_position)
	if body.has_method("take_hit"):
		body.take_hit(8.0, hit.position, forward)


# --- Vehicles ---------------------------------------------------------------

func _nearest_vehicle() -> Node3D:
	var best: Node3D
	var best_d := vehicle_interact_radius
	for v: Node3D in get_tree().get_nodes_in_group("vehicles"):
		if v.has_method("can_enter") and not v.can_enter():
			continue
		var d: float = v.get_driver_door_position().distance_to(global_position)
		if d < best_d:
			best_d = d
			best = v
	return best


func _update_hint() -> void:
	var v := _nearest_vehicle()
	var text := HINT_ENTER if v else ""
	if text != _hint:
		_hint = text
		interaction_hint_changed.emit(text)


func enter_vehicle(v: Node3D) -> void:
	if state != State.ON_FOOT:
		return
	if combat != null and combat.is_armed():
		combat.force_unarm()
	_set_crouch(false)
	current_vehicle = v
	state = State.ENTERING_VEHICLE
	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 0
	collision.disabled = true
	_hint = ""
	interaction_hint_changed.emit(HINT_EXIT)
	v.set_driver(self)
	animator.enter_seat()
	vehicle_entered.emit(v)
	var t := animator.clip_length("Sitting_Enter")
	get_tree().create_timer(clampf(t * 0.6, 0.3, 1.0)).timeout.connect(func() -> void:
		if state == State.ENTERING_VEHICLE:
			state = State.DRIVING
			# The low-poly car has opaque tinted glass and a 1.2 m roof: the seated
			# driver would clip through it, so the body is hidden while driving.
			model.visible = false
			animator.drive())


func exit_vehicle() -> void:
	if state != State.DRIVING or current_vehicle == null:
		return
	var v := current_vehicle
	if v.has_method("can_exit") and not v.can_exit():
		return
	state = State.EXITING_VEHICLE
	v.set_driver(null)
	model.visible = true
	animator.exit_seat()
	get_tree().create_timer(0.45).timeout.connect(_finish_exit.bind(v))


func _finish_exit(v: Node3D) -> void:
	var pos: Vector3 = v.get_exit_position(self)
	state = State.ON_FOOT
	current_vehicle = null
	model.visible = true
	collision.disabled = false
	collision_layer = PhysicsLayers.PLAYER
	collision_mask = PhysicsLayers.CHARACTER_MASK
	global_position = pos
	model.rotation = Vector3(0, v.global_rotation.y, 0)
	rotation = Vector3.ZERO
	velocity = Vector3.ZERO
	animator.reset_to_locomotion()
	interaction_hint_changed.emit("")
	vehicle_exited.emit(v)


func _follow_seat() -> void:
	if current_vehicle == null:
		return
	var seat: Transform3D = current_vehicle.get_seat_transform()
	global_position = seat.origin
	rotation = Vector3.ZERO
	model.global_basis = seat.basis


## Bullets / melee hitting the player (through its hitbox or directly).
func apply_damage(info: DamageInfo) -> void:
	if health:
		health.apply_damage(info)
	if combat:
		combat.on_player_hit(info)


func is_driving() -> bool:
	return state != State.ON_FOOT


## Called by WorldManager's bounds fail-safe and by save loading.
func teleport_to(pos: Vector3) -> void:
	if is_driving() and current_vehicle:
		current_vehicle.teleport_to(pos)
		return
	global_position = pos
	velocity = Vector3.ZERO


# --- Persistence ------------------------------------------------------------

func save_state() -> Dictionary:
	return {
		"position": [global_position.x, global_position.y, global_position.z],
		"yaw": model.rotation.y,
		"vehicle": String(current_vehicle.get_save_id()) if current_vehicle and is_driving() else "",
	}


func load_state(data: Dictionary) -> void:
	if is_driving():
		exit_vehicle_immediately()
	var p: Array = data.get("position", [])
	if p.size() == 3:
		teleport_to(Vector3(p[0], p[1], p[2]))
	model.rotation.y = float(data.get("yaw", model.rotation.y))
	var vid: String = data.get("vehicle", "")
	if vid != "":
		for v: Node3D in get_tree().get_nodes_in_group("vehicles"):
			if v.get_save_id() == vid:
				# Vehicles load their own transform first (same frame); defer the seat.
				enter_vehicle.call_deferred(v)


func exit_vehicle_immediately() -> void:
	if current_vehicle:
		current_vehicle.set_driver(null)
		state = State.EXITING_VEHICLE
		_finish_exit(current_vehicle)
