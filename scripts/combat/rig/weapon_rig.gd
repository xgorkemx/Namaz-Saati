class_name WeaponRig
extends Node3D
## Puts a weapon in the character's hands and animates it.
##
## The weapon is posed procedurally every frame relative to the character's
## *current* animated shoulders, so it works on top of any locomotion clip
## (idle, walk, jog, crouch, landing ...). Both arms are then solved onto it
## with TwoBoneIK3D and the hands are oriented + fingers curled around the
## grip / handguard by HandPoseModifier. AimSpineModifier twists and bends
## the upper body toward the aim.
##
## Pose layers (blended by weights the combat controller sets):
##   ready  – weapon low/at the chest, muzzle down (weapon idle)
##   aim    – stock in the shoulder pocket (long guns) or arms extended
##            (pistols), bore pointed exactly at `aim_point`
##   sprint – long guns across the chest, pistols down by the hip
## + holster blend to a body socket (thigh / chest / back) for draw/holster,
## + clip offsets from the AnimationPlayer (reloads, pump, bolt ...),
## + a recoil spring (kick back + muzzle climb), turn sway and hit flinch.

signal anim_event(event: String)
signal clip_finished(clip: StringName)

const RIGHT_GRIP_BASIS := Basis(Vector3(1, 0, 0), Vector3(0, -0.35, -0.937), Vector3(0, 0.937, -0.35))
const RIGHT_WRIST := Vector3(0.036, 0.032, 0.058)
const LEFT_GUARD_BASIS := Basis(Vector3(0, 1, 0), Vector3(0.6, 0, -0.8), Vector3(-0.8, 0, -0.6))
const LEFT_GUARD_WRIST := Vector3(-0.036, -0.05, 0.05)
const LEFT_CUP_BASIS := Basis(Vector3(1, 0, 0), Vector3(0, -0.6, -0.8), Vector3(0, 0.8, -0.6))
const LEFT_CUP_WRIST := Vector3(-0.026, 0.03, 0.05)
const LEFT_MAG_BASIS := Basis(Vector3(0, 1, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0))
const LEFT_TOP_BASIS := Basis(Vector3(0, -1, 0), Vector3(0.5, 0, -0.866), Vector3(0.866, 0, 0.5))
## Weapon pointing forward in skeleton space (+Z forward, character right = -X).
const FORWARD := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1))
const ARM_REACH := 0.47

# --- Animated properties (AnimationPlayer tracks) --------------------------------
var holster_t := 1.0
var rh_w := 0.0
var lh_w := 0.0
var lh_mag := 0.0
var lh_pouch := 0.0
var lh_action := 0.0
var rh_action := 0.0
var mag_off := Vector3.ZERO
var mag_hand := 0.0
var mag_vis := 1.0
var action_t := 0.0
var clip_pos := Vector3.ZERO
var clip_rot := Vector3.ZERO

# --- Inputs from the combat controller -----------------------------------------
## 0..1 aim / combat stance.
var aim_weight := 0.0
## 0..1 sprint carry.
var sprint_weight := 0.0
## World point the bore should point at when aiming.
var aim_point := Vector3.ZERO
## World aim direction (camera forward).
var aim_dir := Vector3.FORWARD
## Pistol slide locked back (empty magazine).
var slide_locked := false
## Seconds the left hand is released (e.g. while vaulting); 0 = normal.
var left_free := 0.0

var data: WeaponData
var weapon: Node3D
var skeleton: Skeleton3D
var model: Node3D
var player: AnimationPlayer

var _spine: AimSpineModifier
var _pose: WeaponPoseModifier
var _ik_r: TwoBoneIK3D
var _ik_l: TwoBoneIK3D
var _hands: HandPoseModifier
var _rt: Node3D # right wrist target (child of weapon)
var _lt: Node3D # left wrist target (top level)
var _rp: Node3D
var _lp: Node3D
var _mag: Node3D
var _mag_rest := Transform3D.IDENTITY
var _mag_grip := Transform3D.IDENTITY
var _action: Node3D
var _action_rest := Transform3D.IDENTITY
var _bones := {}
var _socket_local := {}
var _clip := &""

# Recoil spring: x = back (m), y = muzzle climb (rad), z = roll (rad)
const SPRING_STEP := 1.0 / 240.0
var _kick := Vector3.ZERO
var _kick_v := Vector3.ZERO
var _kick_yaw := 0.0
var _kick_yaw_v := 0.0
var _fire_slide := 0.0
var _sway := Vector2.ZERO
var _sway_v := Vector2.ZERO
var _prev_yaw := 0.0
var _flinch := Vector3.ZERO
var _smoothed_ready := 0.0


func setup(skel: Skeleton3D, model_root: Node3D) -> void:
	skeleton = skel
	model = model_root
	for n in ["upperarm_r", "upperarm_l", "spine_03", "thigh_r", "pelvis", "Head", "hand_r", "hand_l", "clavicle_l"]:
		_bones[n] = skel.find_bone(n)
	_build_sockets()

	_rt = Node3D.new()
	_rt.name = "RightHandTarget"
	_lt = _top_node("LeftHandTarget")
	_rp = _top_node("RightPole")
	_lp = _top_node("LeftPole")

	_spine = AimSpineModifier.new()
	_spine.name = "AimSpine"
	skel.add_child(_spine)
	_pose = WeaponPoseModifier.new()
	_pose.name = "WeaponPose"
	_pose.rig = self
	skel.add_child(_pose)
	_ik_r = _make_ik("ArmIK_R", "r")
	_ik_l = _make_ik("ArmIK_L", "l")
	_hands = HandPoseModifier.new()
	_hands.name = "HandPose"
	skel.add_child(_hands)
	_hands.left_target = _lt
	_set_modifiers(0.0, 0.0, 0.0)

	player = AnimationPlayer.new()
	player.name = "WeaponActions"
	add_child(player)
	player.root_node = NodePath("..")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.add_animation_library(&"", WeaponAnimLibrary.build())
	player.animation_finished.connect(_on_clip_finished)
	_prev_yaw = model.global_rotation.y


func _top_node(n: String) -> Node3D:
	var node := Node3D.new()
	node.name = n
	node.top_level = true
	add_child(node)
	return node


func _make_ik(n: String, side: String) -> TwoBoneIK3D:
	var ik := TwoBoneIK3D.new()
	ik.name = n
	skeleton.add_child(ik)
	ik.set_setting_count(1)
	ik.set_root_bone_name(0, "upperarm_" + side)
	ik.set_middle_bone_name(0, "lowerarm_" + side)
	ik.set_end_bone_name(0, "hand_" + side)
	var target := _rt if side == "r" else _lt
	if side == "r":
		add_child(_rt) # re-parented under the weapon on equip
	ik.set_target_node(0, ik.get_path_to(target))
	ik.set_pole_node(0, ik.get_path_to(_rp if side == "r" else _lp))
	return ik


## Holster sockets, defined in skeleton space at rest and converted to the
## owning bone's local space so they follow the animated body.
func _build_sockets() -> void:
	# Pistol: drop-leg holster on the outside of the right thigh, muzzle down,
	# grip angled back so the hand can grab it.
	var thigh := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)), Vector3(-0.175, 0.86, -0.03))
	# Compact SMG: slung on the chest, muzzle down-left.
	var d_chest := Vector3(0.55, -0.83, 0.08).normalized()
	var chest := Transform3D(_basis_from(-d_chest, Vector3(0, 0, 1)), Vector3(-0.1, 1.12, 0.2))
	# Long guns: diagonally across the back, muzzle up over the left shoulder.
	var d_back := Vector3(0.5, 0.86, 0.0).normalized()
	var back_b := _basis_from(-d_back, Vector3(0, 0, -1))
	var back := Transform3D(back_b, Vector3(0.0, 1.22, -0.18) - d_back * 0.15)
	_socket_local["thigh"] = [_bones["thigh_r"], _to_bone_local(_bones["thigh_r"], thigh)]
	_socket_local["chest"] = [_bones["spine_03"], _to_bone_local(_bones["spine_03"], chest)]
	_socket_local["back"] = [_bones["spine_03"], _to_bone_local(_bones["spine_03"], back)]


## Basis whose +Z is `z` and +Y is as close as possible to `up`.
static func _basis_from(z: Vector3, up: Vector3) -> Basis:
	z = z.normalized()
	var x := up.cross(z).normalized()
	var y := z.cross(x).normalized()
	return Basis(x, y, z)


func _to_bone_local(b: int, skel_xf: Transform3D) -> Transform3D:
	return skeleton.get_bone_global_rest(b).affine_inverse() * skel_xf


# --- Equip / clips ----------------------------------------------------------------

func equip(new_data: WeaponData) -> void:
	unequip()
	data = new_data
	weapon = WeaponModelBuilder.instantiate(data)
	weapon.top_level = true
	add_child(weapon)
	_rt.get_parent().remove_child(_rt)
	weapon.add_child(_rt)
	_rt.transform = Transform3D(RIGHT_GRIP_BASIS, RIGHT_WRIST)
	_ik_r.set_target_node(0, _ik_r.get_path_to(_rt))
	_hands.right_target = _rt
	_mag = weapon.get_node_or_null("Magazine")
	_action = weapon.get_node_or_null("Action")
	if _mag:
		_mag_rest = _mag.transform
		var aabb := (_mag as MeshInstance3D).get_aabb()
		var bottom := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
		_mag_grip = Transform3D(LEFT_MAG_BASIS, bottom + LEFT_MAG_BASIS * Vector3(-0.026, -0.06, 0))
	if _action:
		_action_rest = _action.transform
	_hands.right_curl = {"index": 18.0, "fingers": 80.0, "thumb": 32.0}
	if _is_pistol():
		_hands.left_curl = {"index": 50.0, "fingers": 58.0, "thumb": 20.0}
	else:
		_hands.left_curl = {"index": 48.0, "fingers": 66.0, "thumb": 30.0}
	_reset_anim_props(true)
	_kick = Vector3.ZERO
	_kick_v = Vector3.ZERO
	weapon.global_transform = _socket_world(data.holster)


func unequip() -> void:
	if player and player.is_playing():
		player.stop()
	_clip = &""
	if weapon:
		_rt.get_parent().remove_child(_rt)
		add_child(_rt)
		weapon.queue_free()
		weapon = null
	data = null
	_mag = null
	_action = null
	if _hands:
		_hands.right_target = null
	_set_modifiers(0.0, 0.0, 0.0)


func has_weapon() -> bool:
	return weapon != null


## Plays an action clip over `duration` seconds.
func play(clip: StringName, duration: float) -> void:
	if player == null or not player.has_animation(clip):
		return
	_clip = clip
	player.play(clip, 0.0, 1.0 / maxf(duration, 0.05))
	player.seek(0.0, true)


func stop_clip() -> void:
	if player.is_playing():
		player.stop()
	_clip = &""
	_reset_anim_props(holster_t > 0.5)


func current_clip() -> StringName:
	return _clip


func is_playing() -> bool:
	return _clip != &""


func clip_progress() -> float:
	return player.current_animation_position / maxf(player.current_animation_length, 1e-3) if is_playing() else 0.0


func _on_clip_finished(clip: StringName) -> void:
	_clip = &""
	_reset_anim_props(clip == &"holster")
	clip_finished.emit(clip)


func _reset_anim_props(holstered: bool) -> void:
	for k: String in WeaponAnimLibrary.REST:
		set(k, WeaponAnimLibrary.REST[k])
	if holstered:
		holster_t = 1.0
		rh_w = 0.0
		lh_w = 0.0


## Called from method tracks.
func _anim_event(event: String) -> void:
	if event == "mag_drop":
		_drop_magazine()
	anim_event.emit(event)


# --- Effects inputs --------------------------------------------------------------

## Shot recoil impulse. `scale` grows with sustained fire.
func kick(scale := 1.0) -> void:
	if data == null:
		return
	var s := scale * randf_range(0.85, 1.15)
	_kick_v.x += data.kick_back * 38.0 * s
	_kick_v.y += deg_to_rad(data.kick_up_deg) * 34.0 * s
	_kick_v.z += deg_to_rad(randf_range(-2.0, 2.0)) * 20.0 * s
	_kick_yaw_v += deg_to_rad(randf_range(-1.0, 1.0) * data.recoil_horizontal * 3.0) * 30.0
	if data.action_kind == "slide":
		_fire_slide = 1.0


## Hit reaction: knocks the weapon and the upper body.
func flinch(strength := 1.0) -> void:
	_flinch = Vector3(randf_range(-1, 1), randf_range(0.3, 1.0), randf_range(-1, 1)) * 0.12 * strength
	_kick_v.y += 3.5 * strength
	_kick_v.z += randf_range(-3.0, 3.0) * strength


func muzzle_transform() -> Transform3D:
	var m := weapon.get_node("Muzzle") as Node3D
	return m.global_transform


func eject_transform() -> Transform3D:
	var m := weapon.get_node("Eject") as Node3D
	return m.global_transform


## Eye position used by the scope camera (head bone, world space).
func head_position() -> Vector3:
	var b: int = _bones["Head"]
	return skeleton.global_transform * skeleton.get_bone_global_pose(b).origin


# --- Per-frame pose ---------------------------------------------------------------

## Called every frame by the combat controller (before the skeleton update):
## advances the action clip and the springs and sets the modifier weights.
## The geometric solve happens in `_solve`, inside the modifier pass.
func update_pose(delta: float) -> void:
	if weapon == null or skeleton == null:
		return
	if player.is_playing():
		player.advance(delta)
	_update_springs(delta)
	var a := aim_weight * (1.0 - holster_t)
	var s := sprint_weight * (1.0 - a)
	var left_on := lh_w * (1.0 - (s if _is_pistol() else 0.0)) * (0.0 if left_free > 0.0 else 1.0)
	left_free = maxf(left_free - delta, 0.0)
	_set_modifiers(1.0, rh_w, left_on)
	_pose.active = true


func _solve(_delta: float) -> void:
	if weapon == null or skeleton == null:
		return
	var skel_xf := skeleton.global_transform
	var model_yaw := model.global_rotation.y
	var aim_yaw := atan2(aim_dir.x, aim_dir.z)
	var twist := wrapf(aim_yaw - model_yaw, -PI, PI)
	var a := aim_weight * (1.0 - holster_t)
	var pitch_up := clampf(asin(clampf(aim_dir.y, -1.0, 1.0)), deg_to_rad(-70), deg_to_rad(70))

	# Upper-body aim layer.
	var long_gun := not _is_pistol()
	var blade := (-0.42 if long_gun else -0.1) * a + (-0.12 if long_gun else 0.0) * (1.0 - a)
	var chest_twist := twist * a + blade * (1.0 - holster_t)
	_spine.twist = chest_twist
	_spine.pitch_axis = Basis(Vector3.UP, twist * a) * Vector3.RIGHT
	_spine.roll_axis = Basis(Vector3.UP, twist * a) * Vector3.BACK
	_spine.pitch = -pitch_up * a * 0.85
	_spine.head_pitch = -pitch_up * a * 0.15 + (deg_to_rad(8.0) if long_gun else 0.0) * a
	_spine.roll = (deg_to_rad(-5.0) if long_gun else 0.0) * a
	_spine.recoil_lean = _kick.y * (0.35 if long_gun else 0.2) + _flinch.y * 0.5

	# Frames: A = body yaw rotated toward the aim by the aim weight (world).
	var frame_yaw := model_yaw + twist * a
	var a_flat := Basis(Vector3.UP, frame_yaw)
	var a_pitch := a_flat * Basis(Vector3.RIGHT, -pitch_up * a)
	var sh_r := skel_xf * skeleton.get_bone_global_pose(_bones["upperarm_r"]).origin
	var sh_l := skel_xf * skeleton.get_bone_global_pose(_bones["upperarm_l"]).origin

	# --- Pose layers ---
	var aim_xf: Transform3D
	var ready_xf: Transform3D
	var sprint_xf: Transform3D
	if long_gun:
		var stock := data.stock()
		var pocket := sh_r + a_pitch * Vector3(0.085, 0.0, 0.06)
		var to_t := aim_point - pocket
		if to_t.length() < 2.0:
			to_t = aim_dir
		var b := Basis.looking_at(to_t.normalized(), a_pitch.y)
		aim_xf = Transform3D(b, pocket - b * stock)
		var low := a_flat * FORWARD * Basis.from_euler(Vector3(deg_to_rad(-30), deg_to_rad(20), deg_to_rad(-12)))
		var low_pocket := sh_r + a_flat * Vector3(0.09, -0.11, 0.05)
		ready_xf = Transform3D(low, low_pocket - low * stock)
		var carry := a_flat * FORWARD * Basis.from_euler(Vector3(deg_to_rad(-28), deg_to_rad(58), deg_to_rad(-35)))
		var carry_pocket := sh_r + a_flat * Vector3(0.06, -0.2, 0.06)
		sprint_xf = Transform3D(carry, carry_pocket - carry * stock)
	else:
		var grip := sh_r + a_pitch * Vector3(0.12, 0.05, 0.42)
		var to_t := aim_point - grip
		if to_t.length() < 2.0:
			to_t = aim_dir
		var b := Basis.looking_at(to_t.normalized(), a_pitch.y)
		aim_xf = Transform3D(b, grip)
		var low := a_flat * FORWARD * Basis.from_euler(Vector3(deg_to_rad(-42), deg_to_rad(8), 0))
		ready_xf = Transform3D(low, sh_r + a_flat * Vector3(0.15, -0.3, 0.3))
		var down := a_flat * FORWARD * Basis.from_euler(Vector3(deg_to_rad(-62), deg_to_rad(-5), deg_to_rad(10)))
		sprint_xf = Transform3D(down, sh_r + a_flat * Vector3(-0.06, -0.52, 0.12))

	var s := sprint_weight * (1.0 - a)
	var xf := ready_xf.interpolate_with(sprint_xf, s).interpolate_with(aim_xf, a)

	# Turn sway (weapon lags fast camera turns) + recoil + clip offsets.
	var local := Transform3D(Basis.from_euler(Vector3(
		_kick.y + deg_to_rad(clip_rot.x) + _sway.y + _flinch.x * 0.5,
		_kick_yaw + deg_to_rad(clip_rot.y) + _sway.x,
		_kick.z + deg_to_rad(clip_rot.z) + _flinch.z * 0.6)),
		clip_pos + Vector3(0, 0, _kick.x))
	# Rotate about a pivot between the hands so recoil climbs at the muzzle.
	var pivot := Vector3(0, 0.03, -0.08 if long_gun else 0.0)
	xf = xf * Transform3D(Basis.IDENTITY, pivot) * local * Transform3D(Basis.IDENTITY, -pivot)

	# Holster blend along an arc from the body socket.
	if holster_t > 0.001:
		var sock := _socket_world(data.holster)
		var arc := _arc(data.holster)
		var h := smoothstep(0.0, 1.0, holster_t)
		var p := xf.origin.lerp(sock.origin, h) + a_flat * arc * sin(PI * h)
		var q := xf.basis.get_rotation_quaternion().slerp(sock.basis.get_rotation_quaternion(), h)
		xf = Transform3D(Basis(q), p)
	weapon.global_transform = xf

	_update_parts()
	_update_left(xf, a_flat, sh_l, long_gun, s)
	_update_poles(sh_r, sh_l, a_flat, a, long_gun)



func _update_springs(delta: float) -> void:
	# Recoil / sway springs, integrated in small fixed sub-steps so they stay
	# stable at any frame rate (a long frame hitch must not flip the weapon).
	var dt := minf(delta, 0.1)
	var steps := maxi(1, ceili(dt / SPRING_STEP))
	var h := dt / steps
	var k := 320.0
	var c := 26.0
	# Sway from yaw rate.
	var yaw := model.global_rotation.y
	var rate := wrapf(yaw - _prev_yaw, -PI, PI) / maxf(delta, 1e-4)
	var target := Vector2(clampf(-rate * 0.012, -0.08, 0.08), 0.0)
	_prev_yaw = yaw
	for i in steps:
		_kick_v += (-k * _kick - c * _kick_v) * h
		_kick += _kick_v * h
		_kick_yaw_v += (-k * _kick_yaw - c * _kick_yaw_v) * h
		_kick_yaw += _kick_yaw_v * h
		_sway_v += ((target - _sway) * 120.0 - _sway_v * 18.0) * h
		_sway += _sway_v * h
	_fire_slide = maxf(_fire_slide - delta / 0.07, 0.0)
	_flinch = _flinch.lerp(Vector3.ZERO, 1.0 - exp(-6.0 * delta))


func _socket_world(kind: String) -> Transform3D:
	var entry: Array = _socket_local.get(kind, _socket_local["thigh"])
	var bone_xf := skeleton.get_bone_global_pose(entry[0])
	return skeleton.global_transform * bone_xf * (entry[1] as Transform3D)


## Draw path bulge (frame space) so the weapon swings out around the body.
func _arc(kind: String) -> Vector3:
	match kind:
		"back":
			return Vector3(-0.35, 0.22, 0.1)
		"chest":
			return Vector3(-0.08, 0.06, 0.18)
	return Vector3(-0.1, 0.04, 0.12)


func _update_parts() -> void:
	if _action:
		var travel := maxf(action_t, _fire_slide)
		if slide_locked and data.action_kind == "slide":
			travel = maxf(travel, 1.0)
		_action.transform = _action_rest.translated_local(data.action_travel * travel)
	if _mag:
		_mag.visible = mag_vis > 0.5
		if mag_hand > 0.5:
			# Magazine follows the support hand (via the hand's mag grip frame).
			var hand := _lt.global_transform
			_mag.transform = weapon.global_transform.affine_inverse() * hand * _mag_grip.affine_inverse() * _mag_rest
		else:
			_mag.transform = _mag_rest.translated(mag_off)


func _update_left(w: Transform3D, a_flat: Basis, sh_l: Vector3, long_gun: bool, _sprint: float) -> void:
	var support: Transform3D
	if long_gun:
		var sp := data.support()
		if data.action_kind == "pump":
			sp += data.action_travel * action_t
		support = Transform3D(LEFT_GUARD_BASIS, sp + LEFT_GUARD_WRIST)
		# Slide the hand back along the handguard if the arm can't reach.
		var world := w * support
		var over := world.origin.distance_to(sh_l) - ARM_REACH
		if over > 0.0:
			var back_z := clampf(over, 0.0, 0.18)
			support.origin.z += back_z
	else:
		support = Transform3D(LEFT_CUP_BASIS, data.support() + LEFT_CUP_WRIST)
	var lt := w * support
	if lh_mag > 0.001 and _mag:
		var mg := w * Transform3D(Basis.IDENTITY, mag_off) * _mag_grip
		lt = lt.interpolate_with(mg, lh_mag)
	elif lh_mag > 0.001:
		var mg2 := w * Transform3D(LEFT_MAG_BASIS, data.magazine_centre() + Vector3(0, -0.08, 0.06))
		lt = lt.interpolate_with(mg2, lh_mag)
	if lh_action > 0.001:
		var pt: Vector3
		if data.reload_per_round:
			pt = Vector3(0, -0.06, -0.06) # shotgun loading port
		elif data.action_box.size != Vector3.ZERO:
			pt = data.action_centre() + data.action_travel * action_t
		else:
			pt = data.eject()
		var top := Transform3D(LEFT_TOP_BASIS, pt + Vector3(0.0, 0.035, 0.065))
		lt = lt.interpolate_with(w * top, lh_action)
	if lh_pouch > 0.001:
		var pouch_b := a_flat * Basis(Vector3(-1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, 1))
		var pelvis := skeleton.global_transform * skeleton.get_bone_global_pose(_bones["pelvis"]).origin
		var pouch := Transform3D(pouch_b, pelvis + a_flat * Vector3(0.17, 0.08, 0.1))
		lt = lt.interpolate_with(pouch, lh_pouch)
	_lt.global_transform = lt

	# Right hand to the bolt handle for bolt-action cycling.
	var r := Transform3D(RIGHT_GRIP_BASIS, RIGHT_WRIST)
	if rh_action > 0.001 and data.action_box.size != Vector3.ZERO:
		var bolt := Transform3D(RIGHT_GRIP_BASIS, data.action_centre() + data.action_travel * action_t + Vector3(0.06, 0.03, 0.05))
		r = r.interpolate_with(bolt, rh_action)
	_rt.transform = r


func _update_poles(sh_r: Vector3, sh_l: Vector3, a_flat: Basis, a: float, long_gun: bool) -> void:
	# Elbows: right out and down (raised a little for long guns when aiming),
	# left down under the handguard.
	var r_dir := Vector3(-0.8, -0.6, -0.15).lerp(Vector3(-0.85, -0.3, -0.1) if long_gun else Vector3(-0.6, -0.75, 0.0), a)
	var l_dir := Vector3(0.6, -0.8, 0.0).lerp(Vector3(0.2, -0.95, 0.2) if long_gun else Vector3(0.6, -0.75, 0.0), a)
	_rp.global_position = sh_r + a_flat * r_dir * 0.6
	_lp.global_position = sh_l + a_flat * l_dir * 0.6


func _set_modifiers(spine: float, right: float, left: float) -> void:
	if _spine == null:
		return
	_spine.weight = spine
	_spine.active = spine > 0.001
	_ik_r.influence = clampf(right, 0.0, 1.0)
	_ik_r.active = right > 0.001
	_ik_l.influence = clampf(left, 0.0, 1.0)
	_ik_l.active = left > 0.001
	_hands.right_weight = right
	_hands.left_weight = left
	_hands.active = right > 0.001 or left > 0.001
	_pose.active = spine > 0.001


func _is_pistol() -> bool:
	return data != null and data.category == WeaponData.Category.PISTOL


## Spawns a falling copy of the magazine (pistol reloads drop the old one).
func _drop_magazine() -> void:
	if _mag == null:
		return
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = PhysicsLayers.WORLD
	body.mass = 0.2
	var mi := MeshInstance3D.new()
	mi.mesh = (_mag as MeshInstance3D).mesh
	body.add_child(mi)
	var aabb := mi.mesh.get_aabb()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = aabb.size.max(Vector3(0.01, 0.01, 0.01))
	col.shape = box
	col.position = aabb.get_center()
	body.add_child(col)
	get_tree().current_scene.add_child(body)
	body.global_transform = _mag.global_transform
	body.linear_velocity = weapon.global_basis * Vector3(0.1, -1.2, 0.2)
	body.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-2, 2), randf_range(-4, 4))
	get_tree().create_timer(12.0).timeout.connect(body.queue_free)
