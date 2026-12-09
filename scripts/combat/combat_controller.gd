class_name CombatController
extends Node
## Player weapon handling: the glue between input, WeaponInventory (ammo),
## WeaponRig (pose + action clips), ThirdPersonCamera (aim, recoil, scope),
## Ballistics, WeaponFX and WeaponAudio.
##
## State machine (exposed as `state` string for the HUD):
##   unarmed → drawing → idle / aiming / firing / sprinting
##           → reloading → idle …   → holstering → unarmed
##   switching = holster of the current weapon followed by the next draw.
## Only one action clip can run at a time, so draw / reload / pump / bolt /
## holster can never overlap: requests that arrive during an action are
## queued (weapon switch) or refused (fire during a reload, except shotgun
## shell loading, which a trigger pull interrupts).

signal hit_confirmed(killed: bool, headshot: bool)
signal fired(id: StringName)
signal dry_fire(id: StringName)
signal state_changed(new_state: String)

enum S { UNARMED, DRAWING, READY, RELOADING, CYCLING, HOLSTERING }

const MECH_DB := -14.0
## Seconds the weapon stays raised after hip fire (GTA-style combat stance).
const STANCE_TIME := 1.6

var player: PlayerController
var camera: ThirdPersonCamera
var inventory: WeaponInventory
var rig: WeaponRig
var fx: WeaponFX
var audio: WeaponAudio
## Weapon wheel: while it is open the trigger and aim are ignored.
var wheel: Control

## When false, input comes only from the `input_*` fields (automated tests).
var use_device_input := true
var input_aim := false
var input_fire := false

# --- HUD contract ---
var state := "unarmed"
var aim_weight := 0.0
var crosshair_offset := Vector2.ZERO
## "none" | "enemy" | "dead"
var target_kind := "none"
## Screen point of an obstruction between muzzle and crosshair target, or null.
var obstruction_point: Variant = null
var reload_progress := 0.0

var _s := S.UNARMED
var _pending: StringName = &"" # weapon to draw after the current holster
var _pending_holster := false
var _cooldown := 0.0
var _burst_left := 0
var _consecutive := 0
var _since_shot := 10.0
var _bloom := 0.0
var _stance := 0.0
var _sprint := 0.0
var _fire_modes := {} # id -> FireMode currently selected
var _reload_empty := false
var _shell_stop := false
var _needs_cycle := false
var _rng := RandomNumberGenerator.new()
var _aim_target := Vector3.ZERO
var _aim_hit: Dictionary = {}
var _trigger_was := false
var _queued := 0.0
var _raise := 0.0
var _shots_fired := 0
var _hits := 0


func setup(p_player: PlayerController, p_camera: ThirdPersonCamera, p_inventory: WeaponInventory,
		p_fx: WeaponFX, p_audio: WeaponAudio) -> void:
	player = p_player
	camera = p_camera
	inventory = p_inventory
	fx = p_fx
	audio = p_audio
	rig = WeaponRig.new()
	rig.name = "WeaponRig"
	player.add_child(rig)
	var skel: Skeleton3D = player.model.find_child("Skeleton3D", true, false)
	rig.setup(skel, player.model)
	rig.anim_event.connect(_on_anim_event)
	rig.clip_finished.connect(_on_clip_finished)
	player.combat = self
	_rng.randomize()


# --- Queries -------------------------------------------------------------------

func is_armed() -> bool:
	return _s != S.UNARMED


func data() -> WeaponData:
	return rig.data if rig else null


func is_scoped() -> bool:
	var d := data()
	return d != null and d.scope and aim_weight > 0.85 and _s in [S.READY, S.CYCLING]


func wants_strafe() -> bool:
	return is_armed() and (aim_weight > 0.05 or _stance > 0.0) and _s != S.HOLSTERING


func blocks_sprint() -> bool:
	return is_armed() and (_aim_input() or _stance > 0.0 or _fire_input())


func move_speed_scale() -> float:
	var d := data()
	if d == null:
		return 1.0
	return d.move_speed_multiplier


## Current cone (degrees) the next bullet can deviate by.
func current_spread_deg() -> float:
	var d := data()
	if d == null:
		return 2.0
	var base := lerpf(d.spread_hip, d.spread_aim, aim_weight)
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	base += d.spread_moving * clampf(speed / 4.0, 0.0, 1.5)
	if player.crouching:
		base *= 0.75
	if not player.is_on_floor():
		base += d.spread_moving * 2.0
	return minf(base + _bloom, d.spread_max + d.spread_hip)


func current_fire_mode() -> int:
	var d := data()
	if d == null:
		return WeaponData.FireMode.SEMI
	return _fire_modes.get(d.id, d.fire_mode)


func stats() -> Dictionary:
	return {"shots": _shots_fired, "hits": _hits}


# --- Requests ------------------------------------------------------------------

## Equips `id` (draw, or holster + draw when another weapon is out).
## Empty id holsters. Safe to call at any time: never overlaps clips.
func request_equip(id: StringName) -> void:
	if id != &"" and not inventory.has(id):
		return
	if player.is_driving():
		return
	if _s == S.UNARMED:
		if id != &"":
			_draw(id)
		return
	if rig.data and rig.data.id == id and not _pending_holster:
		_pending = &""
		return
	_pending = id
	_pending_holster = true
	if _s in [S.READY, S.RELOADING, S.CYCLING]:
		_holster()


func request_holster() -> void:
	request_equip(&"")


func request_reload() -> void:
	var d := data()
	if d == null or _s != S.READY or not inventory.can_reload(d.id):
		return
	_reload_empty = inventory.mag(d.id) == 0
	_set_state(S.RELOADING)
	if d.reload_per_round:
		_shell_stop = false
		rig.play(&"shell_start", 0.35)
	elif d.category == WeaponData.Category.PISTOL:
		rig.play(&"reload_pistol_empty" if _reload_empty else &"reload_pistol",
			d.empty_reload_time if _reload_empty else d.reload_time)
	else:
		rig.play(&"reload_rifle_empty" if _reload_empty else &"reload_rifle",
			d.empty_reload_time if _reload_empty else d.reload_time)


func cycle_fire_mode() -> void:
	var d := data()
	if d == null:
		return
	if d.fire_mode == WeaponData.FireMode.AUTO or d.fire_mode == WeaponData.FireMode.BURST:
		var cur := current_fire_mode()
		var nxt := WeaponData.FireMode.SEMI if cur != WeaponData.FireMode.SEMI else d.fire_mode
		_fire_modes[d.id] = nxt
		_mech("switch_click", -8.0)


## Instantly removes the weapon (entering a vehicle, death).
func force_unarm() -> void:
	rig.stop_clip()
	rig.unequip()
	_pending = &""
	_pending_holster = false
	inventory.set_equipped(&"")
	_set_state(S.UNARMED)


## Player hit reaction (bullets / melee against the player).
func on_player_hit(info: DamageInfo) -> void:
	var headshot := info != null and info.is_headshot()
	rig.flinch(1.4 if headshot else 1.0)
	player.animator.hit_react(headshot)
	camera.add_recoil(randf_range(0.6, 1.4), randf_range(-1.0, 1.0), 8.0, 0.6)


# --- Frame update ----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not use_device_input or player == null or player.is_driving():
		return
	if event.is_action_pressed("reload"):
		request_reload()
	elif event.is_action_pressed("weapon_holster"):
		request_holster()
	elif event.is_action_pressed("shoulder_swap"):
		camera.swap_shoulder()
	elif event.is_action_pressed("fire_mode"):
		cycle_fire_mode()
	elif event.is_action_pressed("weapon_next"):
		_cycle_weapon(1)
	else:
		for c in 5:
			if event.is_action_pressed("weapon_cat_%d" % (c + 1)):
				_select_category(c)
				break


func _process(delta: float) -> void:
	if player == null:
		return
	if player.is_driving():
		if is_armed():
			force_unarm()
		camera.aim_weight = 0.0
		camera.scoped = false
		return
	var d := data()
	_cooldown -= delta
	_since_shot += delta
	_stance = maxf(_stance - delta, 0.0)
	if d:
		_bloom = maxf(_bloom - d.spread_recovery * delta * (0.4 if _since_shot < 0.15 else 1.0), 0.0)
		if _since_shot > d.seconds_per_shot() * 2.5 + 0.1:
			_consecutive = 0

	# Aim weight: real aim (zoom) vs. combat stance (weapon raised, no zoom).
	var aiming := _aim_input() and _s in [S.READY, S.RELOADING, S.CYCLING] and player.is_on_floor()
	var aim_speed := 1.0 / maxf(d.aim_time if d else 0.2, 0.05)
	aim_weight = move_toward(aim_weight, 1.0 if aiming else 0.0, aim_speed * delta)
	var sprinting := is_armed() and Input.is_action_pressed("sprint") and not blocks_sprint() \
		and Vector2(player.velocity.x, player.velocity.z).length() > 4.6 and use_device_input
	_sprint = move_toward(_sprint, 1.0 if sprinting else 0.0, delta * 5.0)

	_update_aim_target()
	if is_armed():
		_handle_trigger(delta)
	_update_state_name(sprinting)

	# Rig inputs.
	if rig.has_weapon():
		var raise_to := maxf(aim_weight, 1.0 if _stance > 0.0 else 0.0)
		_raise = move_toward(_raise, raise_to, delta * 7.0)
		rig.aim_weight = smoothstep(0.0, 1.0, maxf(aim_weight, _raise)) * (0.35 if _s == S.RELOADING else 1.0) \
			* (0.0 if _s in [S.DRAWING, S.HOLSTERING] else 1.0)
		rig.sprint_weight = _sprint
		rig.aim_dir = camera.aim_ray()[1]
		rig.aim_point = _aim_target
		rig.update_pose(delta)
	reload_progress = rig.clip_progress() if _s == S.RELOADING else 0.0

	# Camera.
	camera.aim_weight = aim_weight
	camera.crouching = player.crouching
	if d:
		camera.aim_fov = d.aim_fov
		camera.scope_fov = d.scope_fov
		camera.sensitivity_scale = d.aim_sensitivity
	var scoped := is_scoped()
	camera.scoped = scoped
	if scoped:
		camera.scope_eye = rig.head_position() + camera.aim_ray()[1] * 0.12
	player.model.visible = not (scoped and camera.camera.fov < 30.0)
	if audio and is_armed():
		audio.update_environment(player.global_position + Vector3.UP * 1.5,
			player.get_world_3d().direct_space_state, [player.get_rid()])


func _aim_input() -> bool:
	if _wheel_open():
		return false
	return Input.is_action_pressed("aim") if use_device_input else input_aim


func _fire_input() -> bool:
	if _wheel_open():
		return false
	return Input.is_action_pressed("attack") if use_device_input else input_fire


func _wheel_open() -> bool:
	return wheel != null and wheel.has_method("is_open") and wheel.is_open()


func _update_state_name(sprinting: bool) -> void:
	var n := "unarmed"
	match _s:
		S.DRAWING:
			n = "switching" if _pending_holster else "drawing"
		S.HOLSTERING:
			n = "switching" if _pending != &"" else "holstering"
		S.RELOADING:
			n = "reloading"
		S.READY, S.CYCLING:
			if _since_shot < 0.12:
				n = "firing"
			elif sprinting or _sprint > 0.5:
				n = "sprinting"
			elif aim_weight > 0.5:
				n = "aiming"
			else:
				n = "idle"
	if n != state:
		state = n
		state_changed.emit(n)


## Camera-centre ray: what the crosshair is on, and whether the muzzle has a
## clear line to it (obstruction marker for the HUD).
func _update_aim_target() -> void:
	var ray: Array = camera.aim_ray()
	var o: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	var space := player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(o, o + dir * 1500.0, PhysicsLayers.BULLET_MASK, [player.get_rid()])
	q.collide_with_areas = true
	var hit := space.intersect_ray(q)
	_aim_hit = hit
	# Skip targets between the camera and the character (camera is behind).
	var min_d := camera.global_position.distance_to(player.global_position) * 0.5
	if not hit.is_empty() and o.distance_to(hit.position) > min_d:
		_aim_target = hit.position
	else:
		_aim_target = o + dir * 600.0
	target_kind = "none"
	if not hit.is_empty() and hit.collider is Hitbox:
		var ch: Node = (hit.collider as Hitbox).get_character()
		target_kind = "dead" if ch and ch.has_method("is_dead") and ch.is_dead() else "enemy"
	obstruction_point = null
	if rig.has_weapon() and rig.holster_t < 0.05 and (aim_weight > 0.3 or _stance > 0.0):
		var m := rig.muzzle_transform().origin
		var q2 := PhysicsRayQueryParameters3D.create(m, _aim_target, PhysicsLayers.WORLD | PhysicsLayers.VEHICLE, [player.get_rid()])
		var h2 := space.intersect_ray(q2)
		if not h2.is_empty() and (h2.position as Vector3).distance_to(_aim_target) > 0.6:
			var cam := camera.camera
			if not cam.is_position_behind(h2.position):
				obstruction_point = cam.unproject_position(h2.position) - cam.get_viewport().get_visible_rect().size * 0.5


# --- Trigger / firing ------------------------------------------------------------

func _handle_trigger(_delta: float) -> void:
	var d := data()
	var pressed := _fire_input()
	var just := pressed and not _trigger_was
	_trigger_was = pressed
	_queued = maxf(_queued - _delta, 0.0)
	if d == null:
		return
	# A trigger pull ends shotgun shell loading early (if a round is in).
	if just and _s == S.RELOADING and d.reload_per_round and inventory.mag(d.id) > 0:
		_shell_stop = true
	if pressed:
		_stance = STANCE_TIME
	if _s != S.READY or _cooldown > 0.0:
		return
	if rig.holster_t > 0.05:
		return
	var mode := current_fire_mode()
	if just and mode != WeaponData.FireMode.AUTO:
		_queued = 0.35
		if mode == WeaponData.FireMode.BURST:
			_burst_left = d.burst_count
	var want := _burst_left > 0 or _queued > 0.0 or (mode == WeaponData.FireMode.AUTO and pressed)
	# Raise the weapon before the first hip-fire round leaves the barrel.
	if want and _raise < 0.75:
		return
	if want:
		_queued = 0.0
		_fire_once(d)


func _fire_once(d: WeaponData) -> void:
	if _burst_left > 0:
		_burst_left -= 1
	if inventory.mag(d.id) <= 0:
		_burst_left = 0
		_cooldown = 0.25
		_mech("dry_fire", -6.0)
		dry_fire.emit(d.id)
		if inventory.can_reload(d.id):
			request_reload()
		return
	inventory.consume_round(d.id)
	_cooldown = d.seconds_per_shot()
	_since_shot = 0.0
	_shots_fired += 1
	var growth := minf(1.0 + d.recoil_growth * _consecutive, 2.2)
	_consecutive += 1

	var muzzle := rig.muzzle_transform()
	var from := muzzle.origin
	var space := player.get_world_3d().direct_space_state
	var exclude: Array[RID] = [player.get_rid()]
	var base_dir := (_aim_target - from).normalized()
	var spread := current_spread_deg()
	for i in d.pellets:
		var dir := Ballistics.spread_dir(base_dir, spread, _rng)
		if d.pellets > 1:
			dir = Ballistics.spread_dir(dir, d.pellet_spread, _rng)
		if d.projectile:
			var p := BallisticProjectile.new()
			player.get_tree().current_scene.add_child(p)
			p.launch(d, from, dir, exclude, player, fx)
			p.resolved.connect(_on_result)
			if fx and _rng.randf() < maxf(d.tracer_chance, 0.5):
				fx.tracer(from, from + dir * minf(d.range_max, from.distance_to(_aim_target) + 2.0), d.muzzle_velocity)
		else:
			var res := Ballistics.trace(space, from, dir, d, exclude, player, fx)
			_on_result(res)
			if fx and (i == 0 or d.pellets <= 1) and _rng.randf() < d.tracer_chance:
				fx.tracer(from, res.end, 520.0)

	# Effects.
	if fx:
		fx.muzzle_flash(muzzle, d.muzzle_flash_scale, d.suppressed)
		fx.muzzle_smoke(muzzle, 1.0 if _consecutive > 3 else 0.5)
		if d.fire_mode != WeaponData.FireMode.PUMP and d.fire_mode != WeaponData.FireMode.BOLT:
			fx.eject_casing(rig.eject_transform(), d.casing, player.velocity)
	if audio:
		audio.play_gunshot(WeaponAudio.load_stream(d.shot_sound), WeaponAudio.load_stream(d.distant_sound),
			from, camera.camera.global_position)
	# Recoil: camera climb + weapon/shoulder kick, growing with sustained fire.
	var aim_k := lerpf(1.25, 1.0, aim_weight) * (0.8 if player.crouching else 1.0)
	camera.add_recoil(d.recoil_vertical * growth * aim_k,
		_rng.randf_range(-d.recoil_horizontal, d.recoil_horizontal) * growth * aim_k,
		d.recoil_recovery, 0.15 * d.recoil_rating / 10.0)
	rig.kick(growth * 0.8 + 0.2)
	_bloom = minf(_bloom + d.spread_per_shot, d.spread_max)
	_stance = STANCE_TIME
	NpcCharacter.alert_nearby(player.get_tree(), from, 12.0 if d.suppressed else 45.0)
	fired.emit(d.id)

	var empty := inventory.mag(d.id) == 0
	if d.action_kind == "slide" and empty:
		rig.slide_locked = true
	# Manual actions.
	if d.fire_mode == WeaponData.FireMode.PUMP or d.fire_mode == WeaponData.FireMode.BOLT:
		if not empty:
			_set_state(S.CYCLING)
			var clip := &"pump" if d.fire_mode == WeaponData.FireMode.PUMP else &"bolt"
			var t := d.seconds_per_shot() * 0.8
			get_tree().create_timer(0.08).timeout.connect(func() -> void:
				if _s == S.CYCLING and rig.data == d:
					rig.play(clip, t))
		else:
			_needs_cycle = true
	if empty and inventory.can_reload(d.id) and _burst_left == 0:
		get_tree().create_timer(0.25).timeout.connect(func() -> void:
			if _s == S.READY and rig.data == d and inventory.mag(d.id) == 0:
				request_reload())


func _on_result(res: Dictionary) -> void:
	if res.get("character") != null:
		_hits += 1
		hit_confirmed.emit(res.killed, res.headshot)


# --- Draw / holster ----------------------------------------------------------------

func _draw(id: StringName) -> void:
	var d := WeaponRegistry.get_weapon(id)
	if d == null:
		return
	inventory.set_equipped(id)
	rig.equip(d)
	rig.slide_locked = d.action_kind == "slide" and inventory.mag(id) == 0
	_set_state(S.DRAWING)
	_consecutive = 0
	_bloom = d.spread_hip * 0.5
	rig.play(&"draw", d.draw_time)


func _holster() -> void:
	var d := data()
	_burst_left = 0
	_set_state(S.HOLSTERING)
	rig.play(&"holster", d.holster_time if d else 0.4)


func _select_category(c: int) -> void:
	var list := inventory.owned_in_category(c)
	if list.is_empty():
		return
	var cur := data()
	var idx := 0
	if cur and cur.category == c and not _pending_holster:
		idx = (list.find(cur) + 1) % list.size()
		if list.size() == 1:
			return
	request_equip(list[idx].id)


func _cycle_weapon(step: int) -> void:
	var ids := inventory.owned_ids()
	if ids.is_empty():
		return
	var cur := data()
	var i := ids.find(cur.id) if cur else -1
	request_equip(ids[(i + step + ids.size()) % ids.size()])


func _on_clip_finished(clip: StringName) -> void:
	var d := data()
	match clip:
		&"draw":
			_pending_holster = false
			_set_state(S.READY)
			if _pending != &"" and d and _pending != d.id:
				_pending_holster = true
				_holster()
			elif d and inventory.mag(d.id) == 0:
				if inventory.can_reload(d.id):
					request_reload()
			elif d and _needs_cycle:
				_needs_cycle = false
		&"holster":
			rig.unequip()
			var next := _pending
			_pending = &""
			_pending_holster = false
			inventory.set_equipped(&"")
			_set_state(S.UNARMED)
			if next != &"":
				_draw(next)
		&"shell_start", &"shell_insert":
			if d == null:
				return
			if _shell_stop or not inventory.can_reload(d.id):
				rig.play(&"shell_end", 0.3)
			else:
				rig.play(&"shell_insert", d.round_load_time)
		&"shell_end":
			_set_state(S.READY)
			if _reload_empty or _needs_cycle:
				_needs_cycle = false
				_set_state(S.CYCLING)
				rig.play(&"pump", d.seconds_per_shot() * 0.8)
		&"reload_pistol", &"reload_pistol_empty", &"reload_rifle", &"reload_rifle_empty":
			_set_state(S.READY)
			_needs_cycle = false
			if d and d.fire_mode == WeaponData.FireMode.BOLT and _reload_empty:
				_set_state(S.CYCLING)
				rig.play(&"bolt", d.seconds_per_shot() * 0.8)
		&"pump", &"bolt", &"charge":
			_set_state(S.READY)
	if _pending_holster and _s == S.READY:
		_holster()


func _on_anim_event(event: String) -> void:
	var d := data()
	if d == null:
		return
	var set_name := "pistol" if d.category == WeaponData.Category.PISTOL else "rifle"
	match event:
		"grab":
			_mech("draw_weapon", -6.0)
		"stowed":
			_mech("holster_weapon", -6.0)
		"mag_out":
			_mech("mag_out_" + set_name)
		"mag_in":
			inventory.load_rounds(d.id)
			_mech("mag_in_" + set_name)
		"slide_release":
			rig.slide_locked = false
			_mech("slide_release")
		"charge":
			rig.slide_locked = false
			_mech("bolt_cycle" if d.action_kind == "bolt" else "charging_handle")
		"shell":
			inventory.load_rounds(d.id, 1)
			_mech("shell_insert")
		"pump":
			_mech("shotgun_pump", -8.0)
			if fx:
				fx.eject_casing(rig.eject_transform(), d.casing, player.velocity)
		"bolt":
			_mech("bolt_cycle", -8.0)
			if fx:
				fx.eject_casing(rig.eject_transform(), d.casing, player.velocity)


func _mech(sound: String, db := MECH_DB) -> void:
	if audio == null or not rig.has_weapon():
		return
	var s := WeaponAudio.load_stream(sound)
	if s:
		audio.play_3d(s, rig.weapon.global_position, db, randf_range(0.97, 1.03), "Weapons", 40.0, 2.0)


func _set_state(s: S) -> void:
	_s = s
	if s != S.READY:
		_burst_left = 0 if s != S.CYCLING else _burst_left
