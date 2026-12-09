class_name NpcCharacter
extends CharacterBody3D
## Civilian / target pedestrian.
##
## * Look: the same modular Quaternius rig as the player (CharacterAppearance +
##   CharacterAnimator), with a random male/female head, hair and outfit
##   recolours chosen from `appearance_seed` before the model builds itself.
## * Damage: per-bone Hitbox areas (HITBOX layer) built in code on
##   BoneAttachment3D nodes, so bullets hit the animated body. Hitboxes forward
##   to apply_damage() → HealthComponent → hit reaction / death.
## * Brain: IDLE ↔ WANDER around `home_position` (steering + ray obstacle
##   avoidance, no navmesh), FLEE from a threat when shot at or damaged,
##   DEAD → corpse (does not block anyone) → respawn at home after
##   `respawn_time`.

signal died(npc: NpcCharacter)
signal damaged(npc: NpcCharacter, info: DamageInfo)
signal respawned(npc: NpcCharacter)

enum State { IDLE, WANDER, FLEE, DEAD }

const MALE_HEAD := "res://assets/characters/universal_base_characters/Superhero_Male_FullBody.gltf"
const FEMALE_HEAD := "res://assets/characters/universal_base_characters/Superhero_Female_FullBody.gltf"
const HAIR_DIR := "res://assets/characters/universal_base_characters/hair/"
const MALE_HAIR: Array[String] = ["Hair_SimpleParted.gltf", "Hair_Buzzed.gltf", "Hair_SimpleParted.gltf", ""]
const FEMALE_HAIR: Array[String] = ["Hair_Long.gltf", "Hair_Buns.gltf", "Hair_BuzzedFemale.gltf", "Hair_Long.gltf"]
const HAIR_COLORS: Array[Color] = [
	Color(0.05, 0.04, 0.035), Color(0.09, 0.065, 0.05), Color(0.2, 0.12, 0.06),
	Color(0.35, 0.24, 0.12), Color(0.55, 0.42, 0.25), Color(0.32, 0.31, 0.3),
]
## Outfit recolour palettes; HSV windows match T_Peasant_BaseColor:
## 0 = light shirt cloth, 1 = orange leather (vest trim, boots), 2 = dark
## brown cloth (vest / trousers).
const SHIRT_COLORS: Array[Color] = [
	Color(0.17, 0.22, 0.3), Color(0.75, 0.75, 0.72), Color(0.45, 0.12, 0.1),
	Color(0.2, 0.33, 0.22), Color(0.55, 0.5, 0.38), Color(0.12, 0.3, 0.42),
	Color(0.5, 0.35, 0.45), Color(0.62, 0.55, 0.2), Color(0.25, 0.25, 0.27),
]
const ACCENT_COLORS: Array[Color] = [
	Color(0.2, 0.13, 0.085), Color(0.1, 0.1, 0.11), Color(0.3, 0.2, 0.12),
	Color(0.18, 0.2, 0.25), Color(0.35, 0.3, 0.25),
]
const DARK_COLORS: Array[Color] = [
	Color(0.13, 0.135, 0.15), Color(0.08, 0.1, 0.16), Color(0.16, 0.14, 0.11),
	Color(0.2, 0.2, 0.2), Color(0.1, 0.13, 0.1), Color(0.22, 0.17, 0.12),
]

## Hitbox layout in skeleton space at the rest (T) pose. Each entry is
## attached to `bone`; capsules run from bone `a` to bone `b` (plus `extend`
## metres past b), spheres/boxes sit at `center`.
const HITBOXES := [
	{"name": "Head", "bone": "Head", "zone": DamageInfo.Zone.HEAD, "sphere": 0.125, "center": Vector3(0, 1.705, 0.02)},
	{"name": "Neck", "bone": "neck_01", "zone": DamageInfo.Zone.BODY, "capsule": 0.065, "a": "neck_01", "b": "Head", "extend": 0.0},
	{"name": "Chest", "bone": "spine_03", "zone": DamageInfo.Zone.BODY, "box": Vector3(0.36, 0.22, 0.25), "center": Vector3(0, 1.415, -0.005)},
	{"name": "Belly", "bone": "spine_02", "zone": DamageInfo.Zone.BODY, "box": Vector3(0.33, 0.13, 0.24), "center": Vector3(0, 1.245, 0.0)},
	{"name": "Waist", "bone": "spine_01", "zone": DamageInfo.Zone.BODY, "box": Vector3(0.32, 0.14, 0.24), "center": Vector3(0, 1.115, -0.005)},
	{"name": "Pelvis", "bone": "pelvis", "zone": DamageInfo.Zone.BODY, "box": Vector3(0.34, 0.22, 0.25), "center": Vector3(0, 0.94, -0.02)},
	{"name": "UpperArmL", "bone": "upperarm_l", "zone": DamageInfo.Zone.LIMB, "capsule": 0.065, "a": "upperarm_l", "b": "lowerarm_l", "extend": 0.0},
	{"name": "LowerArmL", "bone": "lowerarm_l", "zone": DamageInfo.Zone.LIMB, "capsule": 0.055, "a": "lowerarm_l", "b": "hand_l", "extend": 0.14},
	{"name": "UpperArmR", "bone": "upperarm_r", "zone": DamageInfo.Zone.LIMB, "capsule": 0.065, "a": "upperarm_r", "b": "lowerarm_r", "extend": 0.0},
	{"name": "LowerArmR", "bone": "lowerarm_r", "zone": DamageInfo.Zone.LIMB, "capsule": 0.055, "a": "lowerarm_r", "b": "hand_r", "extend": 0.14},
	{"name": "ThighL", "bone": "thigh_l", "zone": DamageInfo.Zone.LIMB, "capsule": 0.105, "a": "thigh_l", "b": "calf_l", "extend": 0.0},
	{"name": "CalfL", "bone": "calf_l", "zone": DamageInfo.Zone.LIMB, "capsule": 0.08, "a": "calf_l", "b": "foot_l", "extend": 0.0},
	{"name": "FootL", "bone": "foot_l", "zone": DamageInfo.Zone.LIMB, "box": Vector3(0.1, 0.1, 0.24), "center": Vector3(0.09, 0.05, 0.02)},
	{"name": "ThighR", "bone": "thigh_r", "zone": DamageInfo.Zone.LIMB, "capsule": 0.105, "a": "thigh_r", "b": "calf_r", "extend": 0.0},
	{"name": "CalfR", "bone": "calf_r", "zone": DamageInfo.Zone.LIMB, "capsule": 0.08, "a": "calf_r", "b": "foot_r", "extend": 0.0},
	{"name": "FootR", "bone": "foot_r", "zone": DamageInfo.Zone.LIMB, "box": Vector3(0.1, 0.1, 0.24), "center": Vector3(-0.09, 0.05, 0.02)},
]

@export_group("Movement")
@export var walk_speed := 1.3
@export var flee_speed := 4.4
@export var sprint_chance := 0.5
@export var sprint_speed := 6.2
@export var wander_radius := 10.0
@export var turn_speed := 8.0
@export var accel := 8.0
@export var step_height := 0.32
@export_group("Behaviour")
@export var idle_time := Vector2(2.0, 6.0)
@export var flee_time := Vector2(6.0, 10.0)
@export var respawn_time := 20.0
## -1 = random look; any other value gives a reproducible look.
@export var appearance_seed := -1
@export var show_hitboxes := false

@onready var model: CharacterAppearance = $Model
@onready var animator: CharacterAnimator = $CharacterAnimator
@onready var health: HealthComponent = $HealthComponent
@onready var collision: CollisionShape3D = $CollisionShape3D
@onready var corpse_collision: CollisionShape3D = $CorpseShape

var state := State.IDLE
var home_position := Vector3.ZERO
var threat_position := Vector3.ZERO
var hitboxes: Array[Hitbox] = []
var is_female := false
var _home_set := false
var _appearance_done := false
var _rng := RandomNumberGenerator.new()
var _state_left := 0.0
var _target := Vector3.ZERO
var _move_dir := Vector3.ZERO
var _speed := 0.0
var _steer_t := 0.0
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
var _push := Vector3.ZERO
var _was_on_floor := true
var _respawn_left := 0.0
var _debug_meshes: Array[MeshInstance3D] = []
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _enter_tree() -> void:
	# Runs before the children's _ready(), so the appearance is configured
	# before CharacterAppearance assembles the model.
	if _appearance_done:
		return
	_appearance_done = true
	_rng.seed = appearance_seed if appearance_seed >= 0 else randi()
	_randomize_appearance(get_node("Model") as CharacterAppearance)


func _ready() -> void:
	add_to_group("npcs")
	collision_layer = PhysicsLayers.NPC
	collision_mask = PhysicsLayers.WORLD | PhysicsLayers.VEHICLE | PhysicsLayers.NPC | PhysicsLayers.BOUNDARY | PhysicsLayers.PLAYER
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50.0)
	corpse_collision.disabled = true
	if not _home_set:
		home_position = global_position
	health.damaged.connect(_on_damaged)
	health.died.connect(_on_died)
	_build_hitboxes()
	if show_hitboxes:
		set_debug_hitboxes(true)
	model.rotation.y = _rng.randf() * TAU
	_last_pos = global_position
	_enter_idle()


func set_home(pos: Vector3) -> void:
	home_position = pos
	_home_set = true


# --- Appearance -------------------------------------------------------------

func _randomize_appearance(m: CharacterAppearance) -> void:
	is_female = _rng.randf() < 0.45
	m.head_source = FEMALE_HEAD if is_female else MALE_HEAD
	var acc: Array[String] = []
	var hair: String = (FEMALE_HAIR if is_female else MALE_HAIR)[_rng.randi() % 4]
	if hair != "":
		acc.append(HAIR_DIR + hair)
	if not is_female and _rng.randf() < 0.4:
		acc.append(HAIR_DIR + "Hair_Beard.gltf")
	m.accessories = acc
	m.hair_color = HAIR_COLORS[_rng.randi() % HAIR_COLORS.size()]
	var tint := func(c: Color) -> Color:
		return c.lightened(_rng.randf_range(-0.1, 0.12)) if _rng.randf() < 0.5 else c.darkened(_rng.randf_range(0.0, 0.15))
	m.recolors = [
		{"hue": [0.0, 0.2], "sat": [0.0, 0.42], "val": [0.42, 1.0], "color": tint.call(SHIRT_COLORS[_rng.randi() % SHIRT_COLORS.size()])},
		{"hue": [0.05, 0.19], "sat": [0.36, 1.0], "val": [0.36, 1.0], "color": tint.call(ACCENT_COLORS[_rng.randi() % ACCENT_COLORS.size()])},
		{"hue": [0.95, 0.13], "sat": [0.3, 1.0], "val": [0.0, 0.36], "color": tint.call(DARK_COLORS[_rng.randi() % DARK_COLORS.size()])},
	]
	# Slight height variety (also scales hitboxes, which live under the model).
	var s := _rng.randf_range(0.94, 1.04) * (0.96 if is_female else 1.0)
	m.scale = Vector3.ONE * s


# --- Hitboxes ---------------------------------------------------------------

func _build_hitboxes() -> void:
	var skel := model.skeleton if model.skeleton else model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		push_error("NpcCharacter: no skeleton")
		return
	for def: Dictionary in HITBOXES:
		var bone := skel.find_bone(def.bone)
		if bone < 0:
			continue
		var desired := Transform3D()
		var shape: Shape3D
		if def.has("sphere"):
			var sp := SphereShape3D.new()
			sp.radius = def.sphere
			shape = sp
			desired.origin = def.center
		elif def.has("box"):
			var bx := BoxShape3D.new()
			bx.size = def.box
			shape = bx
			desired.origin = def.center
		else:
			var a := skel.get_bone_global_rest(skel.find_bone(def.a)).origin
			var b := skel.get_bone_global_rest(skel.find_bone(def.b)).origin
			var axis := (b - a).normalized()
			b += axis * float(def.extend)
			var cap := CapsuleShape3D.new()
			cap.radius = def.capsule
			cap.height = a.distance_to(b) + cap.radius
			shape = cap
			desired = Transform3D(_basis_from_y(axis), (a + b) * 0.5)
		var attach := BoneAttachment3D.new()
		attach.name = "HB_" + String(def.name)
		attach.bone_name = def.bone
		skel.add_child(attach)
		var hb := Hitbox.new()
		hb.name = String(def.name)
		hb.zone = def.zone
		hb.character = self
		hb.health = health
		hb.transform = skel.get_bone_global_rest(bone).affine_inverse() * desired
		var cs := CollisionShape3D.new()
		cs.shape = shape
		hb.add_child(cs)
		attach.add_child(hb)
		hitboxes.append(hb)


static func _basis_from_y(y: Vector3) -> Basis:
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


func get_hitbox(hitbox_name: String) -> Hitbox:
	for hb in hitboxes:
		if hb.name == hitbox_name:
			return hb
	return null


## Debug: translucent meshes on every hitbox shape (red head, yellow body,
## cyan limbs).
func set_debug_hitboxes(on: bool) -> void:
	for mi in _debug_meshes:
		mi.queue_free()
	_debug_meshes.clear()
	if not on:
		return
	for hb in hitboxes:
		var cs := hb.get_child(0) as CollisionShape3D
		var mesh: Mesh
		if cs.shape is SphereShape3D:
			var sm := SphereMesh.new()
			sm.radius = (cs.shape as SphereShape3D).radius
			sm.height = sm.radius * 2.0
			mesh = sm
		elif cs.shape is BoxShape3D:
			var bm := BoxMesh.new()
			bm.size = (cs.shape as BoxShape3D).size
			mesh = bm
		else:
			var cm := CapsuleMesh.new()
			cm.radius = (cs.shape as CapsuleShape3D).radius
			cm.height = (cs.shape as CapsuleShape3D).height
			mesh = cm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.no_depth_test = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var col := Color(0.2, 0.9, 1.0)
		if hb.zone == DamageInfo.Zone.HEAD:
			col = Color(1.0, 0.15, 0.1)
		elif hb.zone == DamageInfo.Zone.BODY:
			col = Color(1.0, 0.85, 0.1)
		mat.albedo_color = Color(col, 0.35)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cs.add_child(mi)
		_debug_meshes.append(mi)


# --- Damage -----------------------------------------------------------------

## Entry point for hitboxes and for area damage (explosions, vehicles).
func apply_damage(info: DamageInfo) -> void:
	if state == State.DEAD:
		return
	health.apply_damage(info)


## Compatibility with the Phase-1 `take_hit` receivers (player punches).
func take_hit(amount: float, at: Vector3, dir: Vector3) -> void:
	var info := DamageInfo.new()
	info.amount = amount
	info.position = at
	info.direction = dir.normalized() if dir.length() > 0.001 else Vector3.FORWARD
	info.zone = DamageInfo.Zone.BODY
	info.impulse = 2.0
	apply_damage(info)


## Something dangerous happened at `threat_pos` (gunshot, explosion): run.
func alert(threat_pos: Vector3) -> void:
	if state == State.DEAD:
		return
	threat_position = threat_pos
	_enter_flee()


## Alerts every living NPC within `radius` of `threat_pos`.
static func alert_nearby(tree: SceneTree, threat_pos: Vector3, radius: float) -> void:
	for n in tree.get_nodes_in_group("npcs"):
		var npc := n as NpcCharacter
		if npc and npc.global_position.distance_to(threat_pos) <= radius:
			npc.alert(threat_pos)


func is_dead() -> bool:
	return state == State.DEAD


func _on_damaged(info: DamageInfo, _hp: float) -> void:
	damaged.emit(self, info)
	if health.is_dead():
		return
	animator.hit_react(info.is_headshot())
	var dir := Vector3(info.direction.x, 0, info.direction.z)
	if dir.length() > 0.01:
		_push = dir.normalized() * (1.6 + info.impulse * 0.15)
	var threat := info.position - info.direction * 10.0
	if info.source is Node3D:
		threat = (info.source as Node3D).global_position
	alert(threat)


func _on_died(info: DamageInfo) -> void:
	state = State.DEAD
	_respawn_left = respawn_time
	animator.die()
	for hb in hitboxes:
		hb.set_enabled(false)
	# The corpse keeps only a small collider resting on the world; nothing
	# (player, vehicles, other NPCs) collides with it.
	collision.set_deferred("disabled", true)
	corpse_collision.set_deferred("disabled", false)
	collision_layer = 0
	collision_mask = PhysicsLayers.WORLD
	var dir := Vector3(info.direction.x, 0, info.direction.z)
	_push = dir.normalized() * 1.2 if dir.length() > 0.01 else Vector3.ZERO
	died.emit(self)


## Back to life at home with full health (also used by the respawn timer).
func respawn() -> void:
	model.visible = false
	health.reset()
	animator.revive()
	collision.disabled = false
	corpse_collision.disabled = true
	collision_layer = PhysicsLayers.NPC
	collision_mask = PhysicsLayers.WORLD | PhysicsLayers.VEHICLE | PhysicsLayers.NPC | PhysicsLayers.BOUNDARY | PhysicsLayers.PLAYER
	for hb in hitboxes:
		hb.set_enabled(true)
	global_position = home_position + Vector3.UP * 0.05
	velocity = Vector3.ZERO
	_push = Vector3.ZERO
	_last_pos = global_position
	_enter_idle()
	# Show again next frame, once the skeleton has left the death pose.
	get_tree().create_timer(0.1).timeout.connect(func() -> void: model.visible = true)
	respawned.emit(self)


# --- Brain ------------------------------------------------------------------

func _enter_idle() -> void:
	state = State.IDLE
	_state_left = _rng.randf_range(idle_time.x, idle_time.y)
	_speed = 0.0


func _enter_wander() -> void:
	state = State.WANDER
	var ang := _rng.randf() * TAU
	var r := sqrt(_rng.randf()) * wander_radius
	_target = home_position + Vector3(cos(ang), 0, sin(ang)) * r
	_state_left = 25.0
	_speed = walk_speed
	_stuck_t = 0.0
	_steer_t = 0.0


func _enter_flee() -> void:
	var was_fleeing := state == State.FLEE
	state = State.FLEE
	_state_left = _rng.randf_range(flee_time.x, flee_time.y)
	if not was_fleeing:
		_speed = sprint_speed if _rng.randf() < sprint_chance else flee_speed
	_stuck_t = 0.0
	_steer_t = 0.0


func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		_dead_process(delta)
		return
	_state_left -= delta
	var want := Vector3.ZERO
	match state:
		State.IDLE:
			if _state_left <= 0.0:
				_enter_wander()
			elif _rng.randf() < delta * 0.25:
				# Idle variation: glance around.
				_move_dir = Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU)
		State.WANDER:
			var to := _target - global_position
			to.y = 0.0
			if to.length() < 0.6 or _state_left <= 0.0:
				_enter_idle()
			else:
				want = to.normalized()
		State.FLEE:
			if _state_left <= 0.0:
				_enter_idle()
			else:
				var away := global_position - threat_position
				away.y = 0.0
				if away.length() < 0.1:
					away = Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU)
				want = away.normalized()

	if want != Vector3.ZERO:
		_steer_t -= delta
		if _steer_t <= 0.0:
			_steer_t = 0.15
			_move_dir = _avoid(want)
		_track_stuck(delta)
	var target_vel := _move_dir * _speed if want != Vector3.ZERO else Vector3.ZERO
	var horizontal := Vector3(velocity.x, 0, velocity.z).move_toward(target_vel, accel * delta * maxf(_speed, 2.0))
	horizontal += _push
	_push = _push.move_toward(Vector3.ZERO, 6.0 * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if is_on_floor():
		velocity.y = minf(velocity.y, 0.0)
	else:
		velocity.y -= _gravity * delta

	var face := _move_dir if _move_dir != Vector3.ZERO else Vector3.ZERO
	if face != Vector3.ZERO:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(face.x, face.z), 1.0 - exp(-turn_speed * delta))
	var pre := velocity
	move_and_slide()
	_try_step_up(pre, delta)
	_was_on_floor = is_on_floor()
	var ground_speed := Vector2(velocity.x, velocity.z).length()
	animator.set_locomotion(ground_speed if want != Vector3.ZERO or _push.length() > 0.1 else minf(ground_speed, 0.4), false)


func _dead_process(delta: float) -> void:
	velocity.x = _push.x
	velocity.z = _push.z
	_push = _push.move_toward(Vector3.ZERO, 3.0 * delta)
	velocity.y = 0.0 if is_on_floor() else velocity.y - _gravity * delta
	move_and_slide()
	_respawn_left -= delta
	if _respawn_left <= 0.0:
		respawn()


## Picks the free direction closest to `want` by casting rays at hip height.
func _avoid(want: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var origin := global_position + Vector3.UP * 0.55
	var look := clampf(_speed * 0.6, 1.2, 3.0)
	var mask := PhysicsLayers.WORLD | PhysicsLayers.VEHICLE | PhysicsLayers.BOUNDARY | PhysicsLayers.NPC | PhysicsLayers.PLAYER
	var best := want
	var best_free := -1.0
	for deg: float in [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 135.0, -135.0]:
		var d := want.rotated(Vector3.UP, deg_to_rad(deg))
		var q := PhysicsRayQueryParameters3D.create(origin, origin + d * look, mask, [get_rid()])
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return d
		var free := origin.distance_to(hit.position) - absf(deg) * 0.004
		if free > best_free:
			best_free = free
			best = d
	return best


func _track_stuck(delta: float) -> void:
	_stuck_t += delta
	if _stuck_t < 1.5:
		return
	var moved := global_position.distance_to(_last_pos)
	_last_pos = global_position
	_stuck_t = 0.0
	if moved < 0.3:
		if state == State.WANDER:
			_enter_wander()
		elif state == State.FLEE:
			# Cornered: run sideways for a while.
			threat_position = global_position - _move_dir.rotated(Vector3.UP, PI * 0.5 * (1.0 if _rng.randf() < 0.5 else -1.0)) * 5.0


## Kerbs and steps (same idea as PlayerController._try_step_up).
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
		global_position = advanced.origin + col.get_travel()
		velocity.x = pre_velocity.x
		velocity.z = pre_velocity.z
		apply_floor_snap()
